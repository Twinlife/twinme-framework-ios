/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import <CocoaLumberjack.h>

#import <Twinlife/TLSecureRosterService.h>
#import <Twinlife/TLTwincodeOutboundService.h>
#import <Twinlife/TLTwincodeInboundService.h>
#import <Twinlife/TLCryptoService.h>
#import <Twinlife/TLConversationService.h>

#import "TLRefreshRosterExecutor.h"
#import "TLGroup.h"

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

//
// Executor and delegates are running in the twinlife serial queue provided by the twinlife library
// Executor and delegates are retained between start() and stop() calls
//
// version: 1.0
//
// Called as background operation: must be connected and no timeout.

static const int REFRESH_GROUP_TWINCODE = 1;
static const int REFRESH_GROUP_TWINCODE_DONE = 1 << 1;
static const int REFRESH_ROSTER = 1 << 2;
static const int REFRESH_ROSTER_DONE = 1 << 3;
static const int GET_PEER_TWINCODE = 1 << 4;
static const int GET_PEER_TWINCODE_DONE = 1 << 5;

//
// Interface: TLRefreshRosterExecutor ()
//

@interface TLRefreshRosterExecutor ()

@property (nonatomic, nullable, readonly) TLTwincodeOutbound *groupTwincode;
@property (nonatomic, nonnull, readonly) TLGroup *group;
@property (nonatomic, nonnull, readonly) TLTwincodeInvocation *invocation;
@property (nonatomic, readonly, nonnull) void (^consumer) (TLBaseServiceErrorCode status);
@property (nonatomic, nullable) TLRosterId *rosterId;
@property (nonatomic, nullable) NSMutableDictionary<NSUUID *, TLTwincodeOutbound *> *memberTwincodes;
@property (nonatomic, nullable) NSMutableArray<TLRosterMember *> *members;
@property (nonatomic, nullable) NSArray<TLSignedRosterGroup *> *rosterGroups;
@property (nonatomic, nullable) TLRosterMember *checkMember;
@property (nonatomic, nullable) id<TLGroupConversation> groupConversation;
@property (nonatomic) int groupIndex;
@property (nonatomic) int memberIndex;

- (void)onRefreshGroupTwincode:(TLBaseServiceErrorCode)errorCode attributes:(nullable NSMutableArray<TLAttributeNameValue *> *)attributes;
- (void)onListRoster:(TLBaseServiceErrorCode)errorCode secureRoster:(nullable TLSecureRoster *)secureRoster;
- (void)onGetMemberTwincode:(TLBaseServiceErrorCode)errorCode memberTwincode:(nullable TLTwincodeOutbound *)memberTwincode;
- (void)nextRosterMember;

@end

//
// Implementation: TLRefreshRosterExecutor
//

#undef LOG_TAG
#define LOG_TAG @"TLRefreshRosterExecutor"

@implementation TLRefreshRosterExecutor

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext
                                      group:(nonnull TLGroup *)group
                                   withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode))block {
    DDLogVerbose(@"%@ initWithTwinmeContext: %@ group: %@", LOG_TAG, twinmeContext, group);

    self = [super initWithTwinmeContext:twinmeContext requestId:[TLBaseService DEFAULT_REQUEST_ID]];
    if (self) {
        _group = group;
        _groupTwincode = group.groupTwincodeOutbound;
        _rosterId = group.secureRosterId;
        _memberTwincodes = [[NSMutableDictionary alloc] init];
        _members = [[NSMutableArray alloc] init];
        _groupIndex = 0;
        _memberIndex = 0;
        _consumer = block;
        [group setRefreshing:YES];
    }
    return self;
}

- (void)onTwinlifeOnline {
    DDLogVerbose(@"%@ onTwinlifeOnline", LOG_TAG);

    if (self.restarted) {
        if ((self.state & REFRESH_GROUP_TWINCODE) != 0 && (self.state & REFRESH_GROUP_TWINCODE_DONE) == 0) {
            self.state &= ~REFRESH_GROUP_TWINCODE;
        }
        if ((self.state & REFRESH_ROSTER) != 0 && (self.state & REFRESH_ROSTER_DONE) == 0) {
            self.state &= ~REFRESH_ROSTER;
        }
        if ((self.state & GET_PEER_TWINCODE) != 0 && (self.state & GET_PEER_TWINCODE_DONE) == 0) {
            self.state &= ~GET_PEER_TWINCODE;
        }
    }
    [super onTwinlifeOnline];
}

- (void)onOperation {
    DDLogVerbose(@"%@ onOperation", LOG_TAG);

    if (self.stopped) {
        return;
    }

    //
    // Step 1: refresh the group twincode to make sure we have the correct secure roster attributes.
    //
    if (self.groupTwincode != nil) {
        if ((self.state & REFRESH_GROUP_TWINCODE) == 0) {
            self.state |= REFRESH_GROUP_TWINCODE;

            DDLogVerbose(@"%@ refreshTwincodeWithTwincode: %@", LOG_TAG, self.groupTwincode);
            [[self.twinmeContext getTwincodeOutboundService] refreshTwincodeWithTwincode:self.groupTwincode withBlock:^(TLBaseServiceErrorCode errorCode, NSMutableArray<TLAttributeNameValue *> *updatedAttributes) {
                [self onRefreshGroupTwincode:errorCode attributes:updatedAttributes];
            }];
            return;
        }
        if ((self.state & REFRESH_GROUP_TWINCODE_DONE) == 0) {
            return;
        }
        self.groupConversation = [[self.twinmeContext getConversationService] getGroupConversationWithGroupTwincodeId:self.groupTwincode.uuid];
    }

    //
    // Step 2: get the list of members of the secure roster.
    //
    if (self.rosterId != nil && self.groupTwincode) {
        if ((self.state & REFRESH_ROSTER) == 0) {
            self.state |= REFRESH_ROSTER;
            DDLogVerbose(@"%@ listRosterWithRosterId: %@", LOG_TAG, self.rosterId);
            [[self.twinmeContext getSecureRosterService] listRosterWithRosterId:self.rosterId signingTwincode:self.groupTwincode afterCreationTime:0 complete:^(TLBaseServiceErrorCode errorCode, TLSecureRoster *secureRoster) {
                [self onListRoster:errorCode secureRoster:secureRoster];
            }];
            return;
        }
        if ((self.state & REFRESH_ROSTER_DONE) == 0) {
            return;
        }
    }

    //
    // Step 3: get the twincode representing each twincode member of the secure roster.
    //
    if (self.checkMember != nil) {
        if ((self.state & GET_PEER_TWINCODE) == 0) {
            self.state |= GET_PEER_TWINCODE;

            if ([self.checkMember.publicKey isEmpty]) {
                DDLogVerbose(@"%@ getTwincodeWithTwincodeId: %@", LOG_TAG, self.checkMember.memberTwincodeId);
                [[self.twinmeContext getTwincodeOutboundService] getTwincodeWithTwincodeId:self.checkMember.memberTwincodeId refreshPeriod:TL_REFRESH_PERIOD withBlock:^(TLBaseServiceErrorCode errorCode, TLTwincodeOutbound *memberTwincode) {
                    [self onGetMemberTwincode:errorCode memberTwincode:memberTwincode];
                }];
            } else {
                DDLogVerbose(@"%@ getSignedTwincodeWithTwincodeId: %@ publicKey: %@", LOG_TAG, self.checkMember.memberTwincodeId, self.checkMember.publicKey);
                [[self.twinmeContext getTwincodeOutboundService] getSignedTwincodeWithTwincodeId:self.checkMember.memberTwincodeId publicKey:[[NSString alloc] initWithData:self.checkMember.publicKey.publicKey encoding:NSUTF8StringEncoding] trustMethod:TLTrustMethodPeer withBlock:^(TLBaseServiceErrorCode errorCode, TLTwincodeOutbound *memberTwincode) {
                    [self onGetMemberTwincode:errorCode memberTwincode:memberTwincode];
                }];
            }
            return;
        }
        if ((self.state & GET_PEER_TWINCODE_DONE) == 0) {
            return;
        }
    }

    //
    // Step 4: refresh the conversations representing group members.
    //
    if (self.state & REFRESH_ROSTER_DONE) {
        [[self.twinmeContext getConversationService] refreshWithGroup:self.group members:self.members memberTwincodes:self.memberTwincodes];
        [self.group markMemberRefreshedWithTwinmeContext:self.twinmeContext];
    } else {
        [self.group setRefreshing:NO];
    }

    self.consumer(TLBaseServiceErrorCodeSuccess);

    //
    // Last Step
    //
    [self stop];
}

- (void)onRefreshGroupTwincode:(TLBaseServiceErrorCode)errorCode attributes:(nullable NSMutableArray<TLAttributeNameValue *> *)attributes {
    DDLogVerbose(@"%@ onRefreshGroupTwincode: errorCode=%d", LOG_TAG, errorCode);

    if (errorCode != TLBaseServiceErrorCodeSuccess) {
        [self onErrorWithOperationId:REFRESH_GROUP_TWINCODE errorCode:errorCode errorParameter:nil];
        return;
    }

    self.state |= REFRESH_GROUP_TWINCODE_DONE;
    self.rosterId = self.group.secureRosterId;
    [self onOperation];
}

- (void)onListRoster:(TLBaseServiceErrorCode)errorCode secureRoster:(nullable TLSecureRoster *)secureRoster {
    DDLogVerbose(@"%@ onListRoster: errorCode=%d rosterGroups=%@", LOG_TAG, errorCode, secureRoster.groups);

    if (errorCode != TLBaseServiceErrorCodeSuccess || secureRoster == nil) {
        [self onErrorWithOperationId:REFRESH_ROSTER errorCode:errorCode errorParameter:nil];
        return;
    }

    self.state |= REFRESH_ROSTER_DONE;
    _rosterGroups = secureRoster.groups;
    _groupIndex = 0;
    _memberIndex = 0;
    [self.group setNumberWithName:TL_MAX_GROUP_MEMBERS value:secureRoster.maxMemberCount twinmeContext:self.twinmeContext];
    [self nextRosterMember];
    [self onOperation];
}

- (void)nextRosterMember {
    DDLogVerbose(@"%@ nextRosterMember", LOG_TAG);

    self.state &= ~(GET_PEER_TWINCODE | GET_PEER_TWINCODE_DONE);
    BOOL allowEmptyKey = self.rosterId != nil && [self.rosterId.schemaId isEqual:[TLGroup LEGACY_SCHEMA_ID]];

    while (self.rosterGroups != nil && self.groupIndex < self.rosterGroups.count) {
        TLSignedRosterGroup *rosterGroup = self.rosterGroups[self.groupIndex];
        if (rosterGroup != nil) {
            while (self.memberIndex < rosterGroup.members.count) {
                TLRosterMember *member = rosterGroup.members[self.memberIndex];
                self.memberIndex = self.memberIndex + 1;
                if (member != nil) {
                    // Accept only verified members and members with a public key or a legacy group member.
                    if (member.verified && (member.publicKey.publicKey.length != 0 || allowEmptyKey)) {
                        _checkMember = member;
                        return;
                    }
                }
            }
        }
        self.groupIndex = self.groupIndex + 1;
        self.memberIndex = 0;
    }
    _rosterGroups = nil;
    _checkMember = nil;
}

- (void)onGetMemberTwincode:(TLBaseServiceErrorCode)errorCode memberTwincode:(nullable TLTwincodeOutbound *)memberTwincode {
    DDLogVerbose(@"%@ onGetMemberTwincode: errorCode=%d memberTwincode=%@", LOG_TAG, errorCode, memberTwincode);

    if (errorCode != TLBaseServiceErrorCodeSuccess || memberTwincode == nil) {
        [self onErrorWithOperationId:GET_PEER_TWINCODE errorCode:errorCode errorParameter:nil];
        return;
    }

    self.state |= GET_PEER_TWINCODE_DONE;

    [self.memberTwincodes setObject:memberTwincode forKey:memberTwincode.uuid];
    [self.members addObject:self.checkMember];
    [self nextRosterMember];
    [self onOperation];
}

- (void)onErrorWithOperationId:(int)operationId errorCode:(TLBaseServiceErrorCode)errorCode errorParameter:(nullable NSString *)errorParameter {
    DDLogVerbose(@"%@ onErrorWithOperationId: %d errorCode=%d errorParameter=%@", LOG_TAG, operationId, errorCode, errorParameter);

    // Wait for reconnection
    if (errorCode == TLBaseServiceErrorCodeTwinlifeOffline) {
        self.restarted = YES;
        return;
    }

    // If we fail to get a member twincode because the twincode no longer exist, ignore that member.
    if (errorCode == TLBaseServiceErrorCodeItemNotFound || errorCode == TLBaseServiceErrorCodeExpired) {
        // If the peer member is not found, remove it from the secure roster
        // (the result is ignored and we don't even retry if we are disconnected).
        if (operationId == GET_PEER_TWINCODE) {
            if (self.checkMember && self.rosterId && self.groupConversation && [self.groupConversation hasPermissionWithPermission:TLPermissionTypeRemoveMember]) {
                [[self.twinmeContext getSecureRosterService] deleteMemberWithRosterId:self.rosterId.rosterId memberId:self.checkMember.memberTwincodeId complete:^(TLBaseServiceErrorCode status) {
                    
                }];
            }
            [self nextRosterMember];
            [self onOperation];
            return;
        }

        // If the group twincode or secure roster are not found, the group must be deleted.
        [self.twinmeContext deleteGroupWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] group:self.group];
    }
    [self.group setRefreshing:NO];
    self.consumer(errorCode);

    [super onErrorWithOperationId:operationId errorCode:errorCode errorParameter:errorParameter];
}

@end
