/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLAbstractTimeoutTwinmeExecutor.h"

//
// Interface: TLAuthenticateExecutor
//

@class TLTwinmeContext;
@class TLAuthenticator;
@class TLAuthenticatorAuthRequest;

/**
 * Executor to authenticate the device for a service after the user entered the challenge code of a pending
 * authenticate request.  The service challenge signature is verified with the challenge code and the service
 * public key: when it is valid, the authenticate challenge is signed with the device private key and the
 * `auth::response` invocation is sent to the service with our challenge signature and JWT token.
 *
 * User foreground operation: must be connected with a timeout if connection does not work.
 */
@interface TLAuthenticateExecutor : TLAbstractTimeoutTwinmeExecutor

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext request:(nonnull TLAuthenticatorAuthRequest *)request challengeCode:(nonnull NSString *)challengeCode withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, TLAuthenticator * _Nullable authenticator))block;

@end
