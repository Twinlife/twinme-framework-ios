/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import <CocoaLumberjack.h>

#import <Twinlife/TLTwinlife.h>
#import <Twinlife/TLTwincodeOutboundService.h>
#import <Twinlife/TLRepositoryService.h>
#import <Twinlife/TLImageService.h>
#import <Twinlife/TLNotificationService.h>

#import "TLGetNotificationAction.h"
#import "TLTwinmeContextImpl.h"

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

static const int GET_NOTIFICATION = 1 << 0;

//
// Executor and delegates are running in the twinlife serial queue provided by the twinlife library
// Executor and delegates are retained between start() and stop() calls
//
// version: 1.1
//

//
// Interface(): TLGetNotificationAction
//

@interface TLGetNotificationAction ()

@property (nonatomic, readonly, nonnull) NSUUID *notificationId;
@property (nonatomic, nullable) void (^onGetNotificationAction) (TLBaseServiceErrorCode errorCode,  TLNotification * _Nullable notification);

@property (nonatomic) int state;

- (void)onTwinlifeReady;

@end


//
// Implementation: TLGetNotificationAction
//

#undef LOG_TAG
#define LOG_TAG @"TLGetNotificationAction"

@implementation TLGetNotificationAction

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext notificationId:(nonnull NSUUID *)notificationId withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, TLNotification * _Nullable notification))block {
    DDLogVerbose(@"%@ initWithTwinmeContext: %@ notificationId: %@", LOG_TAG, twinmeContext, notificationId.UUIDString);
    
    self = [super initWithTwinmeContext:twinmeContext timeLimit:10.0];
    
    if (self) {
        _notificationId = notificationId;
        _onGetNotificationAction = block;
    }
    return self;
}

- (void)onTwinlifeReady {
    DDLogVerbose(@"%@ onTwinlifeReady", LOG_TAG);

    [self onOperation];
}

- (void)onOperation {
    DDLogVerbose(@"%@ onOperation", LOG_TAG);
    
    // Get the notification.
    if ((self.state & GET_NOTIFICATION) == 0) {
        self.state |= GET_NOTIFICATION;

        DDLogVerbose(@"%@ getNotificationWithNotificationId: %@", LOG_TAG, self.notificationId);
        TLNotification *notification = [self.twinmeContext.getNotificationService getNotificationWithNotificationId:self.notificationId];
        
        TLBaseServiceErrorCode errorCode = notification ? TLBaseServiceErrorCodeSuccess : TLBaseServiceErrorCodeItemNotFound;
        
        self.onGetNotificationAction(errorCode, notification);
        
        [self onFinish];

        return;
    }
}

@end
