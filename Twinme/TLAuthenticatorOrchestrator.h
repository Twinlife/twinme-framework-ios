/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import <Twinlife/TLTwinlifeContext.h>

//
// Interface: TLAuthenticatorOrchestrator
//

@class TLTwinmeContext;
@class TLAuthenticator;
@class TLAuthenticatorRequest;

/**
 * Manages orchestration of authenticator relations.
 * Handles the following invocations:
 * - auth::invite,
 * - auth::request,
 * - auth::unbind
 * When these invocation are received, an authentication request is saved in a repository content near the
 * invitation or the authenticator and a notification is posted.  The user has 5 minutes to accept or reject
 * the request (this delay is defined by the service that is doing the authentication request).
 */
@interface TLAuthenticatorOrchestrator : NSObject

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext;

- (void)onTwinlifeReady;

/// Get the pending bind or authenticate request associated with the request id (the subject id
/// and the repository content id separated by ':').  Returns nil if there is none.
- (nullable TLAuthenticatorRequest *)getAuthRequestWithRequestId:(nonnull NSString *)requestId;

/// Create the authenticator for the pending bind request after the user entered the challenge code.
/// The service challenge signature is verified with the challenge code and the service public key:
/// when it is valid, the service is trusted and the authenticator is created and the `auth::bind`
/// invocation is sent to the service with our challenge signature and JWT token.
- (void)createAuthenticatorWithRequestId:(nonnull NSString *)authRequestId challengeCode:(nonnull NSString *)challengeCode withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, TLAuthenticator * _Nullable authenticator))block;

/// Decline the pending bind request: the request is forgotten and the service will get a timeout.
- (void)declineAuthenticatorWithRequestId:(nonnull NSString *)authRequestId;

- (void)deleteAuthenticatorWithRequestId:(int64_t)requestId authenticator:(nonnull TLAuthenticator *)authenticator;

/// Authenticate the pending authenticate request after the user entered the challenge code.  If the service
/// challenge signature is not verified, the BAD_SIGNATURE error is reported and the request is kept to allow
/// the user to enter another code.  In all other cases, the authenticate challenge is signed and the JWT token
/// is forwarded to the service with the `auth::response` invocation when every check passed.  The request is
/// then removed.
- (void)authenticateWithRequestId:(nonnull NSString *)authRequestId challengeCode:(nonnull NSString *)challengeCode withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, TLAuthenticator * _Nullable authenticator))block;

@end
