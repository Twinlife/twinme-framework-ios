/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLAbstractTwinmeExecutor.h"

//
// Interface: TLCreateAuthenticatorExecutor
//

@class TLTwinmeContext;
@class TLAuthenticator;
@class TLAuthenticatorBindRequest;

/**
 * Executor to create the authenticator after the user entered the challenge code of a pending bind request.
 * The service challenge signature is verified with the challenge code and the service public key: when it is
 * valid, the service is trusted, the authenticator is created with the invitation identity twincode and the
 * `auth::bind` invocation is sent to the service with our challenge signature and JWT token.
 */
@interface TLCreateAuthenticatorExecutor : TLAbstractConnectedTwinmeExecutor

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext request:(nonnull TLAuthenticatorBindRequest *)request challengeCode:(nonnull NSString *)challengeCode withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, TLAuthenticator * _Nullable authenticator))block;

@end
