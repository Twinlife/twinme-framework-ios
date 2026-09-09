/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLAbstractTimeoutTwinmeExecutor.h"

//
// Interface: TLUpdateGroupPermissionsxecutor
//

@class TLTwinmeContext;
@class TLGroup;
@class TLSpace;
@class TLCapabilities;

@interface TLUpdateGroupPermissionsExecutor : TLAbstractTimeoutTwinmeExecutor

/// Initialize the executor to update the group member permissions.
- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext requestId:(int64_t)requestId group:(nonnull TLGroup *)group memberPermissions:(int64_t)memberPermissions;

@end
