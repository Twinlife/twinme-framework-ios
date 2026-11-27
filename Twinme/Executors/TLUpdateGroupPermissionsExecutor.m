/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import <CocoaLumberjack.h>

#import <Twinlife/TLTwinlife.h>
#import <Twinlife/TLTwincodeOutboundService.h>
#import <Twinlife/TLAttributeNameValue.h>
#import <Twinlife/TLGroupProtocol.h>
#import <Twinlife/TLSecureRosterService.h>
#import <Twinlife/TLCryptoService.h>

#import "TLUpdateGroupPermissionsExecutor.h"
#import "TLTwinmeContextImpl.h"
#import "TLTwinmeAttributes.h"
#import "TLGroup.h"

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

//
// Executor and delegates are running in the SingleThreadExecutor provided by the twinlife library
// Executor and delegates are reachable (not eligible for garbage collection) between start() and stop() calls
//
// version: 1.1
//
static const int UPDATE_GROUP_TWINCODE_OUTBOUND = 1;
static const int UPDATE_GROUP_TWINCODE_OUTBOUND_DONE = 1 << 1;
static const int LIST_SECURE_ROSTER = 1 << 2;
static const int LIST_SECURE_ROSTER_DONE = 1 << 3;
static const int UPDATE_MEMBER_PERMISSIONS = 1 << 4;
static const int UPDATE_MEMBER_PERMISSIONS_DONE = 1 << 5;

//
// Interface: TLUpdateGroupPermissionsExecutor ()
//

@interface TLUpdateGroupPermissionsExecutor ()

@property (nonatomic, readonly, nonnull) TLGroup *group;
@property (nonatomic, readonly, nullable) TLTwincodeOutbound *groupTwincodeOutbound;
@property (nonatomic, readonly, nullable) TLTwincodeOutbound *memberTwincodeOutbound;
@property (nonatomic, readonly) int64_t joinPermissions;
@property (nonatomic, readonly, nullable) TLRosterId *rosterId;
@property (nonatomic, nullable) NSMutableArray<TLMemberIdentity *> *members;

- (void)onTwinlifeOnline;

- (void)onOperation;

- (void)onUpdateGroupTwincodeOutbound:(nullable TLTwincodeOutbound *)twincodeOutbound errorCode:(TLBaseServiceErrorCode)errorCode;

- (void)onListRoster:(nullable TLSecureRoster *)secureRoster errorCode:(TLBaseServiceErrorCode)errorCode;

- (void)onUpdatePermissions:(TLBaseServiceErrorCode)errorCode;

@end

//
// Implementation: TLUpdateGroupPermissionsExecutor
//

#undef LOG_TAG
#define LOG_TAG @"TLUpdateGroupPermissionsExecutor"

@implementation TLUpdateGroupPermissionsExecutor

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext requestId:(int64_t)requestId group:(nonnull TLGroup *)group memberPermissions:(int64_t)memberPermissions {
    DDLogVerbose(@"%@ initWithTwinmeContext:: %@ requestId: %lld group: %@ memberPermissions: %lld", LOG_TAG, twinmeContext, requestId, group, memberPermissions);
    
    self = [super initWithTwinmeContext:twinmeContext requestId:requestId timeout:DEFAULT_TIMEOUT];
    if (self) {
        _group = group;
        _joinPermissions = memberPermissions;
        _groupTwincodeOutbound = group.groupTwincodeOutbound;
        _memberTwincodeOutbound = group.twincodeOutbound;
        _rosterId = [TLGroupProtocol getSecureRosterIdWithTwincode:_groupTwincodeOutbound];
    }
    return self;
}

#pragma mark - Private methods

- (void)onTwinlifeOnline {
    DDLogVerbose(@"%@ onTwinlifeOnline", LOG_TAG);
    
    if (self.restarted) {
        if ((self.state & UPDATE_GROUP_TWINCODE_OUTBOUND) != 0 && (self.state & UPDATE_GROUP_TWINCODE_OUTBOUND_DONE) == 0) {
            self.state &= ~UPDATE_GROUP_TWINCODE_OUTBOUND;
        }
        if ((self.state & LIST_SECURE_ROSTER) != 0 && (self.state & LIST_SECURE_ROSTER_DONE) == 0) {
            self.state &= ~LIST_SECURE_ROSTER;
        }
        if ((self.state & UPDATE_MEMBER_PERMISSIONS) != 0 && (self.state & UPDATE_MEMBER_PERMISSIONS_DONE) == 0) {
            self.state &= ~UPDATE_MEMBER_PERMISSIONS;
        }
    }
    [super onTwinlifeOnline];
}

- (void)onOperation {
    DDLogVerbose(@"%@ onOperation", LOG_TAG);
    
    if (self.stopped) {
        return;
    }

    if (self.groupTwincodeOutbound) {

        //
        // Step 1: update the group join permissions.
        //
        if ((self.state & UPDATE_GROUP_TWINCODE_OUTBOUND) == 0) {
            self.state |= UPDATE_GROUP_TWINCODE_OUTBOUND;

            NSMutableArray *attributes = [NSMutableArray array];
            [TLGroupProtocol setJoinPermissions:attributes permissions:self.joinPermissions];

            DDLogVerbose(@"%@ updateTwincodeWithTwincode: %@ attributes: %@", LOG_TAG, self.groupTwincodeOutbound, attributes);
            [[self.twinmeContext getTwincodeOutboundService] updateTwincodeWithTwincode:self.groupTwincodeOutbound attributes:attributes deleteAttributeNames:nil withBlock:^(TLBaseServiceErrorCode errorCode, TLTwincodeOutbound *twincodeOutbound) {
                [self onUpdateGroupTwincodeOutbound:twincodeOutbound errorCode:errorCode];
            }];
            return;
        }
        if ((self.state & UPDATE_GROUP_TWINCODE_OUTBOUND_DONE) == 0) {
            return;
        }

        //
        // Step 2: list the group members as known by the server.
        //
        if (self.rosterId) {
            if ((self.state & LIST_SECURE_ROSTER) == 0) {
                self.state |= LIST_SECURE_ROSTER;
                
                [[self.twinmeContext getSecureRosterService] listRosterWithRosterId:self.rosterId signingTwincode:self.groupTwincodeOutbound afterCreationTime:0 complete:^(TLBaseServiceErrorCode errorCode, TLSecureRoster *secureRoster) {
                    [self onListRoster:secureRoster errorCode:errorCode];
                }];
                return;
            }

            if ((self.state & LIST_SECURE_ROSTER_DONE) == 0) {
                return;
            }

            //
            // Step 3: update the member permissions.  The server will trigger the invoke twincode for each member
            // so that they will refresh the group members and their permissions.
            //
            if (self.members) {
                if ((self.state & UPDATE_MEMBER_PERMISSIONS) == 0) {
                    self.state |= UPDATE_MEMBER_PERMISSIONS;
                    
                    [[self.twinmeContext getSecureRosterService] updateMembersWithRosterId:self.rosterId signingMember:self.groupTwincodeOutbound members:self.members complete:^(TLBaseServiceErrorCode errorCode) {
                        [self onUpdatePermissions:errorCode];
                    }];
                    return;
                }
                if ((self.state & UPDATE_MEMBER_PERMISSIONS_DONE) == 0) {
                    return;
                }
            }
        }
    }

    //
    // Last Step
    //
    [self.twinmeContext onUpdateGroupWithRequestId:self.requestId group:self.group];
    [self stop];
}

- (void)onUpdateGroupTwincodeOutbound:(nullable TLTwincodeOutbound *)twincodeOutbound errorCode:(TLBaseServiceErrorCode)errorCode {
    DDLogVerbose(@"%@ onUpdateGroupTwincodeOutbound: %@ errorCode: %d", LOG_TAG, twincodeOutbound, errorCode);

    if (errorCode != TLBaseServiceErrorCodeSuccess || !twincodeOutbound) {
        [self onErrorWithOperationId:UPDATE_GROUP_TWINCODE_OUTBOUND errorCode:errorCode errorParameter:nil];
        return;
    }

    self.state |= UPDATE_GROUP_TWINCODE_OUTBOUND_DONE;
    
    [self.group setPeerTwincodeOutbound:twincodeOutbound];
    [self onOperation];
}

- (void)onListRoster:(nullable TLSecureRoster *)secureRoster errorCode:(TLBaseServiceErrorCode)errorCode {
    DDLogVerbose(@"%@ onListRoster: %@ errorCode: %d", LOG_TAG, secureRoster, errorCode);

    if (errorCode != TLBaseServiceErrorCodeSuccess || !secureRoster) {
        [self onErrorWithOperationId:LIST_SECURE_ROSTER errorCode:errorCode errorParameter:nil];
        return;
    }

    self.state |= LIST_SECURE_ROSTER_DONE;
    self.members = [[NSMutableArray alloc] init];
    for (TLSignedRosterGroup *group in secureRoster.groups) {
        for (TLRosterMember *member in group.members) {
            if ([member.memberTwincodeId isEqual:self.memberTwincodeOutbound.uuid]) {
                [self.members addObject:[[TLMemberIdentity alloc] initWithMemberTwincodeId:member.memberTwincodeId memberPermission:TL_ALL_PERMISSIONS memberPublicKey:[member.publicKey publicKey]]];
            } else {
                [self.members addObject:[[TLMemberIdentity alloc] initWithMemberTwincodeId:member.memberTwincodeId memberPermission:self.joinPermissions memberPublicKey:[member.publicKey publicKey]]];
            }
        }
    }
    [self onOperation];
}

- (void)onUpdatePermissions:(TLBaseServiceErrorCode)errorCode {
    DDLogVerbose(@"%@ onUpdatePermissions: %d", LOG_TAG, errorCode);

    if (errorCode != TLBaseServiceErrorCodeSuccess) {
        [self onErrorWithOperationId:UPDATE_MEMBER_PERMISSIONS errorCode:errorCode errorParameter:nil];
        return;
    }

    self.state |= UPDATE_MEMBER_PERMISSIONS_DONE;
    [self onOperation];
}

- (void)onErrorWithOperationId:(int)operationId errorCode:(TLBaseServiceErrorCode)errorCode errorParameter:(nullable NSString *)errorParameter {
    DDLogVerbose(@"%@ onErrorWithOperationId: %d errorCode: %d errorParameter: %@", LOG_TAG, operationId, errorCode, errorParameter);

    // Wait for reconnection
    if (errorCode == TLBaseServiceErrorCodeTwinlifeOffline) {
        self.restarted = YES;
        return;
    }

    [super onErrorWithOperationId:operationId errorCode:errorCode errorParameter:errorParameter];
}

@end
