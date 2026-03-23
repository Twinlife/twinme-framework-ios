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
#import <Twinlife/TLTwincodeOutboundService.h>
#import <Twinlife/TLTwincodeInboundService.h>
#import <Twinlife/TLFilter.h>
#import <Twinlife/TLAttributeNameValue.h>
#import <Twinlife/TLRepositoryService.h>

#import "TLTwinmeContextImpl.h"
#import "TLTwinmeAttributes.h"
#import "TLConferenceOrchestrator.h"
#import "TLNotificationCenter.h"

#import "TLConferenceProtocol.h"

#import "TLCallReceiver.h"

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

//
// Interface: TLConferenceOrchestrator ()
//

@interface TLConferenceOrchestrator ()

@property (readonly, nonnull) TLTwinmeContext *twinmeContext;
@property (weak, nullable) TLTwinlife *twinlife;

- (TLBaseServiceErrorCode)onInvokeTwincodeWithInvocation:(nonnull TLTwincodeInvocation *)invocation;

@end

//
// Implementation: TLConferenceOrchestrator
//

#undef LOG_TAG
#define LOG_TAG @"TLConferenceOrchestrator"

@implementation TLConferenceOrchestrator

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext {
    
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
    [twincodeInboundService addListenerWithAction:[TLConferenceProtocol ACTION_JOIN] listener:invocationListener];
    [twincodeInboundService addListenerWithAction:[TLConferenceProtocol ACTION_START] listener:invocationListener];
    [twincodeInboundService addListenerWithAction:[TLConferenceProtocol ACTION_STOP] listener:invocationListener];
}

- (TLBaseServiceErrorCode)onInvokeTwincodeWithInvocation:(nonnull TLTwincodeInvocation *)invocation {
    DDLogVerbose(@"%@ onInvokeTwincodeWithInvocation: %@", LOG_TAG, invocation);
    
    if (!invocation.subject.twincodeOutbound) {
        return TLBaseServiceErrorCodeExpired;
    }

    if (![invocation.subject isKindOfClass:[TLCallReceiver class]] || !invocation.attributes) {
        return TLBaseServiceErrorCodeBadRequest;
    }

    TLCallReceiver *conference = (TLCallReceiver *)invocation.subject;
    if (![conference hasNotifyJoin]) {
        return TLBaseServiceErrorCodeSuccess;
    }

    TLConversationService *conversationService = [self.twinlife getConversationService];
    int64_t date = [TLAttributeNameValue getLongAttributeWithName:CONFERENCE_PROTOCOL_PARAM_DATE list:invocation.attributes defaultValue:0];
    TLBaseServiceErrorCode errorCode;
    if ([invocation.action isEqualToString:[TLConferenceProtocol ACTION_JOIN]]) {
        id<TLNotificationCenter> notificationCenter = self.twinmeContext.notificationCenter;
        if ([notificationCenter respondsToSelector:@selector(onConferenceEventWithConference:event:date:)]) {
            [notificationCenter onConferenceEventWithConference:conference event:TLConferenceEventJoin date:date];
        }
        errorCode = TLBaseServiceErrorCodeSuccess;

    } else if ([invocation.action isEqualToString:[TLConferenceProtocol ACTION_START]]) {
        errorCode = [conversationService startCallWithSubject:conference startDate:date endDate:0];

    } else if ([invocation.action isEqualToString:[TLConferenceProtocol ACTION_STOP]]) {
        int64_t startDate = [TLAttributeNameValue getLongAttributeWithName:CONFERENCE_PROTOCOL_PARAM_START_DATE list:invocation.attributes defaultValue:0];
        errorCode = [conversationService startCallWithSubject:conference startDate:startDate endDate:date];
        
    } else {
        errorCode = TLBaseServiceErrorCodeLibraryError;
    }
    return errorCode;
}

@end
