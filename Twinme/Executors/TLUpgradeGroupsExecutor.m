/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import <CocoaLumberjack.h>

#import <Twinlife/TLFilter.h>
#import <Twinlife/TLTwincodeInboundService.h>
#import <Twinlife/TLTwincodeOutboundService.h>
#import <Twinlife/TLSecureRosterService.h>
#import <Twinlife/TLConversationService.h>
#import <Twinlife/TLGroupProtocol.h>

#import "TLUpgradeGroupsExecutor.h"
#import "TLGroup.h"
#import "TLGroupMember.h"
#import "TLTwinmeAttributes.h"

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

//
// Executor and delegates are running in the twinlife serial queue provided by the twinlife library
// Executor and delegates are retained between start() and stop() calls
//
// version: 1.1
//
// User foreground operation: must be connected with a timeout if connection does not work.

static const int SYNC_TWINCODES = 1;
static const int SYNC_TWINCODES_DONE = 1 << 1;
static const int GET_GROUPS = 1 << 2;
static const int GET_GROUPS_DONE = 1 << 3;
static const int CREATE_PRIVATE_KEY = 1 << 4;
static const int CREATE_PRIVATE_KEY_DONE = 1 << 5;
static const int CREATE_ROSTER = 1 << 6;
static const int CREATE_ROSTER_DONE = 1 << 7;
static const int ADD_ROSTER_KEY = 1 << 8;
static const int ADD_ROSTER_KEY_DONE = 1 << 9;
static const int ADD_ROSTER_MEMBER = 1 << 10;
static const int ADD_ROSTER_MEMBER_DONE = 1 << 11;
static const int UPDATE_GROUP_TWINCODE = 1 << 12;
static const int UPDATE_GROUP_TWINCODE_DONE = 1 << 13;

//
// Interface: TLUpgradeGroupsExecutor ()
//

@interface TLUpgradeGroupsExecutor ()

@property (nonatomic, nullable) NSMutableArray<TLGroup *> *groups;
@property (nonatomic, nullable) TLGroup *group;
@property (nonatomic, nullable) TLRosterId *secureRosterId;
@property (nonatomic, nullable) TLTwincodeOutbound *groupTwincodeOutbound;
@property (nonatomic, nullable) id<TLGroupConversation> groupConversation;

- (void)onFindGroups:(nullable NSMutableArray<TLGroup *> *)groups;
- (void)onCreatePrivateKey:(TLBaseServiceErrorCode)errorCode twincodeOutbound:(nullable TLTwincodeOutbound *)twincodeOutbound;
- (void)onCreateRoster:(TLBaseServiceErrorCode)errorCode rosterId:(nullable TLRosterId *)rosterId;
- (void)onSetRosterPublicKey:(TLBaseServiceErrorCode)errorCode;
- (void)onAddMember:(TLBaseServiceErrorCode)errorCode;
- (void)onUpdateGroupTwincode:(TLBaseServiceErrorCode)errorCode twincodeOutbound:(nullable TLTwincodeOutbound *)twincodeOutbound;
- (void)nextGroup;
- (BOOL)hasLegacyMembers;
- (void)onOperation;

@end

//
// Implementation: TLUpgradeGroupsExecutor
//

#undef LOG_TAG
#define LOG_TAG @"TLUpgradeGroupsExecutor"

@implementation TLUpgradeGroupsExecutor

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext requestId:(int64_t)requestId {
    DDLogVerbose(@"%@ initWithTwinmeContext: %@ requestId: %lld", LOG_TAG, twinmeContext, requestId);

    self = [super initWithTwinmeContext:twinmeContext requestId:requestId];
    if (self) {
        _groups = nil;
        _group = nil;
        _secureRosterId = nil;
        _groupTwincodeOutbound = nil;
        _groupConversation = nil;
    }
    return self;
}

- (void)onTwinlifeOnline {
    DDLogVerbose(@"%@ onTwinlifeOnline", LOG_TAG);

    if (self.restarted) {
        if ((self.state & SYNC_TWINCODES) != 0 && (self.state & SYNC_TWINCODES_DONE) == 0) {
            self.state &= ~SYNC_TWINCODES;
        }
        if ((self.state & CREATE_PRIVATE_KEY) != 0 && (self.state & CREATE_PRIVATE_KEY_DONE) == 0) {
            self.state &= ~CREATE_PRIVATE_KEY;
        }
        if ((self.state & CREATE_ROSTER) != 0 && (self.state & CREATE_ROSTER_DONE) == 0) {
            self.state &= ~CREATE_ROSTER;
        }
        if ((self.state & ADD_ROSTER_KEY) != 0 && (self.state & ADD_ROSTER_KEY_DONE) == 0) {
            self.state &= ~ADD_ROSTER_KEY;
        }
        if ((self.state & ADD_ROSTER_MEMBER) != 0 && (self.state & ADD_ROSTER_MEMBER_DONE) == 0) {
            self.state &= ~ADD_ROSTER_MEMBER;
        }
        if ((self.state & UPDATE_GROUP_TWINCODE) != 0 && (self.state & UPDATE_GROUP_TWINCODE_DONE) == 0) {
            self.state &= ~UPDATE_GROUP_TWINCODE;
        }
    }
    [super onTwinlifeOnline];
}

- (void)onOperation {
    DDLogVerbose(@"%@ onOperation", LOG_TAG);

    if (self.stopped) {
        return;
    }

    if ((self.state & SYNC_TWINCODES) == 0) {
        self.state |= SYNC_TWINCODES;
        [[self.twinmeContext getTwincodeInboundService] syncTwincodesWithBlock:^(TLBaseServiceErrorCode errorCode) {
            [self onSyncTwincodes:errorCode];
        }];
        return;
    }
    if ((self.state & SYNC_TWINCODES_DONE) == 0) {
        return;
    }

    if ((self.state & GET_GROUPS) == 0) {
        self.state |= GET_GROUPS;

        [self.twinmeContext findGroupsWithFilter:[[TLFilter alloc] init] withBlock:^(NSMutableArray<TLGroup *> *groups) {
            [self onFindGroups:groups];
        }];
        return;
    }
    if ((self.state & GET_GROUPS_DONE) == 0) {
        return;
    }

    if (self.groupTwincodeOutbound != nil) {
        // If the group twincode does not have a private/public key create one.
        if ((self.state & CREATE_PRIVATE_KEY) == 0) {
            self.state |= CREATE_PRIVATE_KEY;

            if (!self.groupTwincodeOutbound.isSigned) {
                TLTwincodeInbound *twincodeInbound = [[self.twinmeContext getTwincodeInboundService] getTwincodeWithTwincodeOutbound:self.groupTwincodeOutbound];
                if (twincodeInbound != nil) {
                    [[self.twinmeContext getTwincodeOutboundService] createPrivateKeyWithTwincode:twincodeInbound withBlock:^(TLBaseServiceErrorCode errorCode, TLTwincodeOutbound *twincodeOutbound) {
                        [self onCreatePrivateKey:errorCode twincodeOutbound:twincodeOutbound];
                    }];
                    return;
                }
            }
            self.state |= CREATE_PRIVATE_KEY_DONE;
        }
        if ((self.state & CREATE_PRIVATE_KEY_DONE) == 0) {
            return;
        }

        //
        // Step 1: create the secure roster for the group:
        // - if we have group members that don't have a public key, use the LEGACY_SCHEMA_ID
        // - for others use the normal group schema and don't allow empty keys.
        //
        if ((self.state & CREATE_ROSTER) == 0) {
            self.state |= CREATE_ROSTER;

            BOOL hasLegacyMembers = [self hasLegacyMembers];
            NSUUID *schemaId = hasLegacyMembers ? [TLGroup LEGACY_SCHEMA_ID] : [TLGroup SCHEMA_ID];
            int createOptions = hasLegacyMembers ? TLSecureRosterServiceAllowEmptyKey : 0;
            
            [[self.twinmeContext getSecureRosterService] createRosterWithCreateOptions:createOptions rosterSchemaId:schemaId signingTwincode:self.groupTwincodeOutbound complete:^(TLBaseServiceErrorCode errorCode, TLRosterId *rosterId) {
                [self onCreateRoster:errorCode rosterId:rosterId];
            }];
            return;
        }
        if ((self.state & CREATE_ROSTER_DONE) == 0) {
            return;
        }

        //
        // Step 2: register our public key to sign members.
        //
        if (self.secureRosterId != nil) {
            if ((self.state & ADD_ROSTER_KEY) == 0) {
                self.state |= ADD_ROSTER_KEY;
                [[self.twinmeContext getSecureRosterService] setRosterPublicKeyWithRosterId:self.secureRosterId signingMember:self.groupTwincodeOutbound newSigningTwincode:self.groupTwincodeOutbound complete:^(TLBaseServiceErrorCode errorCode) {
                    [self onSetRosterPublicKey:errorCode];
                }];
                return;
            }
            if ((self.state & ADD_ROSTER_KEY_DONE) == 0) {
                return;
            }

            //
            // Step 3: register every member that we know.
            //
            if ((self.state & ADD_ROSTER_MEMBER) == 0) {
                self.state |= ADD_ROSTER_MEMBER;
                if (self.groupConversation != nil) {
                    [[self.twinmeContext getSecureRosterService] addMembersWithRosterId:self.secureRosterId signingMember:self.groupTwincodeOutbound groupConversation:self.groupConversation complete:^(TLBaseServiceErrorCode errorCode) {
                        [self onAddMember:errorCode];
                    }];
                    return;
                }
                self.state |= ADD_ROSTER_MEMBER_DONE;
            }
            if ((self.state & ADD_ROSTER_MEMBER_DONE) == 0) {
                return;
            }

            //
            // Step 4: save the roster ID in the group twincode.
            //
            if ((self.state & UPDATE_GROUP_TWINCODE) == 0) {
                self.state |= UPDATE_GROUP_TWINCODE;

                NSMutableArray<TLAttributeNameValue *> *twincodeOutboundAttributes = [[NSMutableArray alloc] init];
                [TLGroupProtocol setSecureRosterId:twincodeOutboundAttributes rosterId:self.secureRosterId];
                if (self.groupConversation) {
                    [TLGroupProtocol setJoinPermissions:twincodeOutboundAttributes permissions:self.groupConversation.joinPermissions];
                }

                DDLogVerbose(@"%@ updateTwincodeWithTwincode: %@ twincodeOutboundAttributes: %@", LOG_TAG, self.groupTwincodeOutbound, twincodeOutboundAttributes);
                [[self.twinmeContext getTwincodeOutboundService] updateTwincodeWithTwincode:self.groupTwincodeOutbound attributes:twincodeOutboundAttributes deleteAttributeNames:nil withBlock:^(TLBaseServiceErrorCode errorCode, TLTwincodeOutbound *twincodeOutbound) {
                    [self onUpdateGroupTwincode:errorCode twincodeOutbound:twincodeOutbound];
                }];
                return;
            }
            if ((self.state & UPDATE_GROUP_TWINCODE_DONE) == 0) {
                return;
            }
        }
    }

    [self.twinmeContext.twinlife finishMigrationWithTag:[TLTwinlife GROUP_SECURE_ROSTER_MIGRATION]];
    [self stop];
}

- (void)onSyncTwincodes:(TLBaseServiceErrorCode)errorCode {
    DDLogVerbose(@"%@ onSyncTwincodes: errorCode=%d", LOG_TAG, errorCode);

    if (errorCode != TLBaseServiceErrorCodeSuccess) {
        [self onErrorWithOperationId:SYNC_TWINCODES errorCode:errorCode errorParameter:nil];
        return;
    }

    self.state |= SYNC_TWINCODES_DONE;
    [self onOperation];
}

- (void)onFindGroups:(nullable NSMutableArray<TLGroup *> *)groups {
    DDLogVerbose(@"%@ onFindGroups: groups=%@", LOG_TAG, groups);

    self.state |= GET_GROUPS_DONE;
    _groups = groups;
    [self nextGroup];
    [self onOperation];
}

- (void)onCreatePrivateKey:(TLBaseServiceErrorCode)errorCode twincodeOutbound:(nullable TLTwincodeOutbound *)twincodeOutbound {
    DDLogVerbose(@"%@ onCreatePrivateKey: errorCode=%d twincodeOutbound=%@", LOG_TAG, errorCode, twincodeOutbound);

    if (errorCode != TLBaseServiceErrorCodeSuccess || twincodeOutbound == nil) {
        [self onErrorWithOperationId:CREATE_PRIVATE_KEY errorCode:errorCode errorParameter:nil];
        return;
    }

    self.state |= CREATE_PRIVATE_KEY_DONE;
    [self onOperation];
}

- (void)onCreateRoster:(TLBaseServiceErrorCode)errorCode rosterId:(nullable TLRosterId *)rosterId {
    DDLogVerbose(@"%@ onCreateRoster: errorCode=%d rosterId=%@", LOG_TAG, errorCode, rosterId);

    if (errorCode != TLBaseServiceErrorCodeSuccess || rosterId == nil) {
        [self onErrorWithOperationId:CREATE_ROSTER errorCode:errorCode errorParameter:nil];
        return;
    }

    self.state |= CREATE_ROSTER_DONE;
    _secureRosterId = rosterId;
    [self onOperation];
}

- (void)onSetRosterPublicKey:(TLBaseServiceErrorCode)errorCode {
    DDLogVerbose(@"%@ onSetRosterPublicKey: errorCode=%d", LOG_TAG, errorCode);

    if (errorCode != TLBaseServiceErrorCodeSuccess) {
        [self onErrorWithOperationId:ADD_ROSTER_KEY errorCode:errorCode errorParameter:nil];
        return;
    }

    self.state |= ADD_ROSTER_KEY_DONE;
    [self onOperation];
}

- (void)onAddMember:(TLBaseServiceErrorCode)errorCode {
    DDLogVerbose(@"%@ onAddMember: errorCode=%d", LOG_TAG, errorCode);

    if (errorCode != TLBaseServiceErrorCodeSuccess) {
        [self onErrorWithOperationId:ADD_ROSTER_MEMBER errorCode:errorCode errorParameter:nil];
        return;
    }

    self.state |= ADD_ROSTER_MEMBER_DONE;
    [self onOperation];
}

- (void)onUpdateGroupTwincode:(TLBaseServiceErrorCode)errorCode twincodeOutbound:(nullable TLTwincodeOutbound *)twincodeOutbound {
    DDLogVerbose(@"%@ onUpdateGroupTwincode: errorCode=%d twincodeOutbound=%@", LOG_TAG, errorCode, twincodeOutbound);

    if (errorCode != TLBaseServiceErrorCodeSuccess || twincodeOutbound == nil) {
        [self onErrorWithOperationId:UPDATE_GROUP_TWINCODE errorCode:errorCode errorParameter:nil];
        return;
    }

    self.state |= UPDATE_GROUP_TWINCODE_DONE;
    [self nextGroup];
    [self onOperation];
}

- (void)nextGroup {
    DDLogVerbose(@"%@ nextGroup", LOG_TAG);

    if (self.groups != nil) {
        while (self.groups.count > 0) {
            self.group = [self.groups lastObject];
            [self.groups removeLastObject];
            // Only migrate the group that we created.
            if (self.group.groupTwincodeFactoryId != nil) {
                self.groupTwincodeOutbound = self.group.groupTwincodeOutbound;
                self.groupConversation = self.groupTwincodeOutbound == nil ? nil : [[self.twinmeContext getConversationService] getGroupConversationWithGroupTwincodeId:self.groupTwincodeOutbound.uuid];
                if (self.groupTwincodeOutbound == nil || self.groupConversation == nil) {
                    [self.twinmeContext deleteGroupWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] group:self.group];
                } else if (self.group.secureRosterId == nil) {
                    _secureRosterId = nil;
                    self.state = GET_GROUPS | GET_GROUPS_DONE;
                    return;
                }
            }
        }
    }

    _group = nil;
    _groupTwincodeOutbound = nil;
    _secureRosterId = nil;
    _groupConversation = nil;
}

- (BOOL)hasLegacyMembers {
    DDLogVerbose(@"%@ hasLegacyMembers: %@", LOG_TAG, self.groupTwincodeOutbound);

    if (self.groupConversation == nil) {
        return NO;
    }

    NSArray<id<TLGroupMemberConversation>> *groupMembers = [self.groupConversation groupMembersWithFilter:TLGroupMemberFilterTypeAllMembers];
    for (id<TLGroupMemberConversation> groupMember in groupMembers) {
        if (groupMember.peerTwincodeOutbound != nil && !groupMember.peerTwincodeOutbound.isSigned) {
            return YES;
        }
    }
    return NO;
}

- (void)onErrorWithOperationId:(int)operationId errorCode:(TLBaseServiceErrorCode)errorCode errorParameter:(nullable NSString *)errorParameter {
    DDLogVerbose(@"%@ onErrorWithOperationId: %d errorCode=%d errorParameter=%@", LOG_TAG, operationId, errorCode, errorParameter);

    // Wait for reconnection
    if (errorCode == TLBaseServiceErrorCodeTwinlifeOffline) {
        self.restarted = YES;
        return;
    }

    // If we fail to update the group twincode because the twincode no longer exist, delete this group.
    if (errorCode == TLBaseServiceErrorCodeItemNotFound || errorCode == TLBaseServiceErrorCodeExpired) {
        if (self.group != nil) {
            [self.twinmeContext deleteGroupWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] group:self.group];
        }
        [self nextGroup];
        [self onOperation];
        return;
    }

    // If we failed to created/have a public key for the group twincode, the creation of secure roster cannot be made.
    if (errorCode == TLBaseServiceErrorCodeNoPublicKey && operationId == CREATE_ROSTER) {
        TL_ASSERTION(self.twinmeContext, [TLExecutorAssertPoint UPGRADE_GROUP_NO_PUBLIC_KEY], [TLAssertValue initWithTwincodeOutbound:self.groupTwincodeOutbound], nil);

        [self nextGroup];
        [self onOperation];
        return;
    }

    TL_ASSERTION(self.twinmeContext, [TLExecutorAssertPoint UPGRADE_GROUP_ERROR], [TLAssertValue initWithSubject:self.group], [TLAssertValue initWithErrorCode:errorCode], [TLAssertValue initWithOperationId:operationId], nil);

    [super onErrorWithOperationId:operationId errorCode:errorCode errorParameter:errorParameter];
}

@end
