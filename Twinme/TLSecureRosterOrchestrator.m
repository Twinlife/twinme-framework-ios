/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import <CocoaLumberjack.h>

#import <Twinlife/TLTwinlife.h>
#import <Twinlife/TLTwinlifeContext.h>
#import <Twinlife/TLTwinlifeContext+Protected.h>
#import <Twinlife/TLTwincodeInboundService.h>
#import <Twinlife/TLConversationService.h>
#import <Twinlife/TLGroupProtocol.h>

#import "TLSecureRosterOrchestrator.h"
#import "TLTwinmeContextImpl.h"
#import "TLGroup.h"
#import "TLNotificationCenter.h"
#import "TLRefreshRosterExecutor.h"

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

//
// Interface: TLSecureRosterOrchestrator ()
//

@interface TLSecureRosterOrchestrator () <TLConversationServiceDelegate>

@property (readonly, nonnull) TLTwinmeContext *twinmeContext;
@property (weak, nullable) TLTwinlife *twinlife;

- (TLBaseServiceErrorCode)onInvokeTwincodeWithInvocation:(nonnull TLTwincodeInvocation *)invocation;

@end

//
// Implementation: TLSecureRosterOrchestrator
//

#undef LOG_TAG
#define LOG_TAG @"TLSecureRosterOrchestrator"

@implementation TLSecureRosterOrchestrator

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext {
    DDLogVerbose(@"%@ initWithTwinmeContext: %@", LOG_TAG, twinmeContext);
    
    self = [super init];
    if (self) {
        _twinmeContext = twinmeContext;
    }
    return self;
}

- (void)onTwinlifeReady {
    DDLogVerbose(@"%@ onTwinlifeReady", LOG_TAG);

    self.twinlife = self.twinmeContext.twinlife;

    TLTwincodeInvocationListener invocationListener = ^TLBaseServiceErrorCode(TLTwincodeInvocation *invocation) {
        return [self onInvokeTwincodeWithInvocation:invocation];
    };
    TLTwincodeInboundService *twincodeInboundService = [self.twinlife getTwincodeInboundService];
    [twincodeInboundService addListenerWithAction:[TLGroupProtocol ACTION_ROSTER_UPDATE] listener:invocationListener];
    [twincodeInboundService addListenerWithAction:[TLGroupProtocol ACTION_ROSTER_LEAVE] listener:invocationListener];

    TLConversationService *conversationService = [self.twinlife getConversationService];
    [conversationService addDelegate:self];
}

#pragma mark - TLConversationServiceDelegate

- (void)onJoinGroupResponseWithRequestId:(int64_t)requestId group:(nonnull id<TLGroupConversation>)group invitation:(nullable TLInvitationDescriptor *)invitation {
    DDLogVerbose(@"%@ onJoinGroupResponseWithRequestId: %lld group: %@ invitation: %@", LOG_TAG, requestId, group, invitation);

    if (invitation != nil) {
        // Get the group to proceed
        TLGroup *tlGroup = (TLGroup *)group.subject;
        if (tlGroup) {
            DDLogInfo(@"%@ Now member of %@ (%@) as %@", LOG_TAG, tlGroup.name, tlGroup.groupTwincodeOutboundId, tlGroup.uuid);

            [self.twinmeContext.notificationCenter onJoinGroupWithGroup:tlGroup conversationId:group.uuid];
        }
    }
}

- (void)onDeleteGroupConversationWithRequestId:(int64_t)requestId conversationId:(nonnull NSUUID *)conversationId groupId:(nonnull NSUUID *)groupId {
    DDLogVerbose(@"%@ onDeleteGroupConversationWithRequestId: %lld conversationId: %@ groupId: %@", LOG_TAG, requestId, conversationId, groupId);

    // Get the group to proceed to the final group cleanup.
    [self.twinmeContext getGroupWithGroupId:groupId withBlock:^(TLBaseServiceErrorCode errorCode, TLGroup *group) {
        // The group conversation was deleted, delete the group object and group member twincode.
        if (errorCode == TLBaseServiceErrorCodeSuccess && group != nil) {
            [self.twinmeContext deleteGroupWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] group:group];
        }
    }];
}

- (TLBaseServiceErrorCode)onInvokeTwincodeWithInvocation:(nonnull TLTwincodeInvocation *)invocation {
    DDLogVerbose(@"%@ onInvokeTwincodeWithInvocation: %@", LOG_TAG, invocation);

    if ([[TLGroupProtocol ACTION_ROSTER_UPDATE] isEqualToString:invocation.action]
            || [[TLGroupProtocol ACTION_ROSTER_LEAVE] isEqualToString:invocation.action]) {
        if (![invocation.subject isKindOfClass:[TLGroup class]]) {
            return TLBaseServiceErrorCodeBadRequest;
        }

        TLGroup *group = (TLGroup *)invocation.subject;
        TLTwincodeOutbound *groupTwincodeOutbound = group.groupTwincodeOutbound;
        if (groupTwincodeOutbound == nil) {
            [self.twinmeContext deleteGroupWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] group:group];
            return TLBaseServiceErrorCodeSuccess;
        }

        TLRefreshRosterExecutor *refreshRosterExecutor = [[TLRefreshRosterExecutor alloc] initWithTwinmeContext:self.twinmeContext group:group withBlock:^(TLBaseServiceErrorCode errorCode) {
            [[self.twinmeContext getTwincodeInboundService] acknowledgeInvocationWithInvocationId:invocation.invocationId errorCode:errorCode];
        }];
        dispatch_async([self.twinlife twinlifeQueue], ^{
            [refreshRosterExecutor start];
        });
        return TLBaseServiceErrorCodeQueued;
    }
    return TLBaseServiceErrorCodeSuccess;
}

@end
