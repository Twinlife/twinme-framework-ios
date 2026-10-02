/*
 *  Copyright (c) 2020-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLAbstractTimeoutTwinmeExecutor.h"

//
// Interface: TLChangeProfileTwincodeExecutor
//

@class TLTwinmeContext;
@class TLProfile;

@interface TLChangeProfileTwincodeExecutor : TLAbstractTimeoutTwinmeExecutor

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext profile:(nonnull TLProfile *)profile withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, TLProfile * _Nullable profile))block;

@end
