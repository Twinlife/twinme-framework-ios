/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLDeleteObjectExecutor.h"

//
// Interface: TLDeleteAuthenticatorExecutor
//

@class TLTwinmeContext;
@class TLAuthenticator;

/**
 * Executor to delete the authenticator object: the service is notified with an `auth::unbind` invocation
 * and the authenticator twincodes and object are deleted.
 */
@interface TLDeleteAuthenticatorExecutor : TLDeleteObjectExecutor

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext requestId:(int64_t)requestId authenticator:(nonnull TLAuthenticator *)authenticator timeout:(NSTimeInterval)timeout;

@end
