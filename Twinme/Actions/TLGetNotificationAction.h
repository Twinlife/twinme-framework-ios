/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import "TLTwinmeAction.h"

@class TLNotification;

@interface TLGetNotificationAction : TLTwinmeAction

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext notificationId:(nonnull NSUUID *)notificationId withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, TLNotification * _Nullable notification))block;

@end
