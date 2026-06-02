/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLAbstractTwinmeExecutor.h"

@class TLGroup;

//
// Interface: TLRefreshRosterExecutor
//

@interface TLRefreshRosterExecutor : TLAbstractConnectedTwinmeExecutor

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext
                                      group:(nonnull TLGroup *)group
                                    withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode))block;

@end
