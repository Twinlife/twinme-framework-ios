/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import <CocoaLumberjack.h>

#import <Twinlife/TLTwinlife.h>
#import <Twinlife/TLTwincodeOutboundService.h>
#import <Twinlife/TLTwincodeInboundService.h>
#import <Twinlife/TLRepositoryService.h>
#import <Twinlife/TLImageService.h>
#import <Twinlife/TLCryptoService.h>
#import <Twinlife/TLAttributeNameValue.h>
#import <Twinlife/TLResult.h>

#import "TLTwinmeContextImpl.h"
#import "TLAuthenticatorOrchestrator.h"
#import "TLNotificationCenter.h"

#import "TLAuthenticator.h"
#import "TLAuthenticatorProtocol.h"
#import "TLInvitation.h"
#import "TLJsonWebToken.h"

#import "TLCreateAuthenticatorExecutor.h"
#import "TLDeleteAuthenticatorExecutor.h"
#import "TLAuthenticateExecutor.h"

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

/// Repository content type of a bind request saved near the invitation.
static const int TYPE_REQUEST = 1;

/// Repository content type of an authenticate request saved near the authenticator.
static const int TYPE_AUTHENTICATE = 2;

//
// Interface: TLAuthenticatorOrchestrator ()
//

@interface TLAuthenticatorOrchestrator ()

@property (readonly, nonnull) TLTwinmeContext *twinmeContext;
@property (weak, nullable) TLTwinlife *twinlife;

- (TLBaseServiceErrorCode)onInvokeTwincodeWithInvocation:(nonnull TLTwincodeInvocation *)invocation;

- (void)removeRequest:(nonnull TLAuthenticatorRequest *)authRequest;

- (TLBaseServiceErrorCode)onCreateAuthenticatorRequestWithInvocation:(nonnull TLTwincodeInvocation *)invocation;

- (TLBaseServiceErrorCode)onAuthenticateRequestWithInvocation:(nonnull TLTwincodeInvocation *)invocation;

- (TLBaseServiceErrorCode)onUnbindRequestWithInvocation:(nonnull TLTwincodeInvocation *)invocation;

- (void)notifyAuthenticateRequest:(nonnull TLAuthenticatorRequest *)request;

@end

//
// Implementation: TLAuthenticatorOrchestrator
//

#undef LOG_TAG
#define LOG_TAG @"TLAuthenticatorOrchestrator"

@implementation TLAuthenticatorOrchestrator

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext {
    DDLogVerbose(@"%@ initWithTwinmeContext: %@", LOG_TAG, twinmeContext);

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
    [twincodeInboundService addListenerWithAction:[TLAuthenticatorProtocol ACTION_AUTH_INVITE] listener:invocationListener];
    [twincodeInboundService addListenerWithAction:[TLAuthenticatorProtocol ACTION_AUTH_REQUEST] listener:invocationListener];
    [twincodeInboundService addListenerWithAction:[TLAuthenticatorProtocol ACTION_AUTH_UNBIND] listener:invocationListener];
}

- (nullable TLAuthenticatorRequest *)getAuthRequestWithRequestId:(nonnull NSString *)requestId {
    DDLogVerbose(@"%@ getAuthRequestWithRequestId: %@", LOG_TAG, requestId);

    // The request id is made of the subject id and the repository content id.
    NSArray<NSString *> *items = [requestId componentsSeparatedByString:@":"];
    if (items.count != 2) {
        return nil;
    }
    NSUUID *subjectId = [NSUUID toUUID:items[0]];
    if (!subjectId) {
        return nil;
    }
    int64_t contentId = [items[1] longLongValue];

    // The subject is either the invitation that received the bind request or the authenticator.
    NSArray<id<TLRepositoryObjectFactory>> *factories = @[[TLInvitation FACTORY], [TLAuthenticator FACTORY]];
    TLRepositoryService *repositoryService = [self.twinmeContext getRepositoryService];
    TLFindResult *result = [repositoryService findObjectWithInboundId:NO uuid:subjectId factories:factories];
    if (result.errorCode != TLBaseServiceErrorCodeSuccess || !result.object) {
        return nil;
    }

    id<TLRepositoryObject> subject = result.object;
    TLResult<TLRepositoryContent *> *content = [repositoryService getContentWithSubject:subject contentId:contentId];
    if (content.errorCode != TLBaseServiceErrorCodeSuccess || !content.value) {
        return nil;
    }
    TLAuthenticatorRequest *request;
    if ([(NSObject *)subject isKindOfClass:[TLAuthenticator class]]) {
        request = [[TLAuthenticatorAuthRequest alloc] initWithAuthenticator:(TLAuthenticator *)subject content:content.value];

    } else if ([(NSObject *)subject isKindOfClass:[TLInvitation class]]) {
        request = [[TLAuthenticatorBindRequest alloc] initWithInvitation:(TLInvitation *)subject content:content.value];

    } else {
        return nil;
    }
    if ([request isExpired]) {
        [self removeRequest:request];
        return nil;
    }
    return request;
}

- (void)createAuthenticatorWithRequestId:(nonnull NSString *)authRequestId challengeCode:(nonnull NSString *)challengeCode withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, TLAuthenticator * _Nullable authenticator))block {
    DDLogVerbose(@"%@ createAuthenticatorWithRequestId: %@", LOG_TAG, authRequestId);

    TLAuthenticatorRequest *request = [self getAuthRequestWithRequestId:authRequestId];
    if (![request isKindOfClass:[TLAuthenticatorBindRequest class]]) {
        block(TLBaseServiceErrorCodeItemNotFound, nil);
        return;
    }

    // The service gives up after the deadline: never sign an expired challenge, forget the request.
    if ([request isExpired]) {
        [self removeRequest:request];
        block(TLBaseServiceErrorCodeExpired, nil);
        return;
    }

    TLAuthenticatorBindRequest *bindRequest = (TLAuthenticatorBindRequest *)request;
    if (!bindRequest.invitation.twincodeOutbound) {
        [self removeRequest:request];
        block(TLBaseServiceErrorCodeItemNotFound, nil);
        return;
    }

    TLCreateAuthenticatorExecutor *createAuthenticatorExecutor = [[TLCreateAuthenticatorExecutor alloc] initWithTwinmeContext:self.twinmeContext request:bindRequest challengeCode:challengeCode withBlock:^(TLBaseServiceErrorCode errorCode, TLAuthenticator * _Nullable authenticator) {
        // Keep the auth request when the service signature is not verified: give a chance to the user to enter a new challenge code.
        if (errorCode != TLBaseServiceErrorCodeBadSignature) {
            [self removeRequest:request];
        }
        block(errorCode, authenticator);
    }];
    dispatch_async([self.twinlife twinlifeQueue], ^{
        [createAuthenticatorExecutor start];
    });
}

- (void)declineAuthenticatorWithRequestId:(nonnull NSString *)authRequestId {
    DDLogVerbose(@"%@ declineAuthenticatorWithRequestId: %@", LOG_TAG, authRequestId);

    TLAuthenticatorRequest *request = [self getAuthRequestWithRequestId:authRequestId];
    if (request) {
        [self removeRequest:request];
    }
}

- (void)deleteAuthenticatorWithRequestId:(int64_t)requestId authenticator:(nonnull TLAuthenticator *)authenticator {
    DDLogVerbose(@"%@ deleteAuthenticatorWithRequestId: %lld authenticator: %@", LOG_TAG, requestId, authenticator);

    TLDeleteAuthenticatorExecutor *deleteAuthenticatorExecutor = [[TLDeleteAuthenticatorExecutor alloc] initWithTwinmeContext:self.twinmeContext requestId:requestId authenticator:authenticator timeout:DEFAULT_TIMEOUT];
    dispatch_async([self.twinlife twinlifeQueue], ^{
        [deleteAuthenticatorExecutor start];
    });
}

- (void)authenticateWithRequestId:(nonnull NSString *)authRequestId challengeCode:(nonnull NSString *)challengeCode withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, TLAuthenticator * _Nullable authenticator))block {
    DDLogVerbose(@"%@ authenticateWithRequestId: %@", LOG_TAG, authRequestId);

    TLAuthenticatorRequest *request = [self getAuthRequestWithRequestId:authRequestId];
    if (![request isKindOfClass:[TLAuthenticatorAuthRequest class]]) {
        block(TLBaseServiceErrorCodeItemNotFound, nil);
        return;
    }

    // The service gives up after the deadline: never sign an expired challenge, forget the request.
    if ([request isExpired]) {
        [self removeRequest:request];
        block(TLBaseServiceErrorCodeExpired, nil);
        return;
    }

    TLAuthenticatorAuthRequest *authRequest = (TLAuthenticatorAuthRequest *)request;
    TLAuthenticateExecutor *authenticateExecutor = [[TLAuthenticateExecutor alloc] initWithTwinmeContext:self.twinmeContext request:authRequest challengeCode:challengeCode withBlock:^(TLBaseServiceErrorCode errorCode, TLAuthenticator * _Nullable authenticator) {
        // Keep the auth request when the service signature is not verified: give a chance to the user to enter a new challenge code.
        if (errorCode != TLBaseServiceErrorCodeBadSignature) {
            [self removeRequest:request];
        }
        block(errorCode, authenticator);
    }];
    dispatch_async([self.twinlife twinlifeQueue], ^{
        [authenticateExecutor start];
    });
}

#pragma mark - Private methods

- (TLBaseServiceErrorCode)onInvokeTwincodeWithInvocation:(nonnull TLTwincodeInvocation *)invocation {
    DDLogVerbose(@"%@ onInvokeTwincodeWithInvocation: %@", LOG_TAG, invocation);

    if ([invocation.action isEqualToString:[TLAuthenticatorProtocol ACTION_AUTH_INVITE]]) {
        return [self onCreateAuthenticatorRequestWithInvocation:invocation];
    }
    if ([invocation.action isEqualToString:[TLAuthenticatorProtocol ACTION_AUTH_REQUEST]]) {
        return [self onAuthenticateRequestWithInvocation:invocation];
    }
    if ([invocation.action isEqualToString:[TLAuthenticatorProtocol ACTION_AUTH_UNBIND]]) {
        return [self onUnbindRequestWithInvocation:invocation];
    }

    return TLBaseServiceErrorCodeBadRequest;
}

- (void)removeRequest:(nonnull TLAuthenticatorRequest *)authRequest {
    DDLogVerbose(@"%@ removeRequest: %@", LOG_TAG, authRequest);

    TLRepositoryContent *content = authRequest.repositoryContent;
    if (content) {
        [[self.twinmeContext getRepositoryService] deleteContentWithContent:content];
    }
}

/// An invocation request is received to create an authenticator.  The invocation contains the service twincode
/// that represents the service needing authentication, the service public key and the challenge signature
/// to verify the service and the device.  After extracting information, the signed service twincode is
/// retrieved (it is not trusted yet), the service avatar is fetched, the bind request is saved in a repository
/// content near the invitation and a notification is posted: the user can accept the creation after giving
/// the challenge code that was shared outside of twinme & Skred.
/// If the user validates and the challenge code is correct, the authenticator is created.
- (TLBaseServiceErrorCode)onCreateAuthenticatorRequestWithInvocation:(nonnull TLTwincodeInvocation *)invocation {
    DDLogVerbose(@"%@ onCreateAuthenticatorRequestWithInvocation: %@", LOG_TAG, invocation);

    NSMutableArray<TLAttributeNameValue *> *attributes = invocation.attributes;
    if (![(NSObject *)invocation.subject isKindOfClass:[TLInvitation class]] || !attributes) {
        return TLBaseServiceErrorCodeBadRequest;
    }

    TLInvitation *invitation = (TLInvitation *)invocation.subject;
    TLAuthenticatorBindRequest *request = [[TLAuthenticatorBindRequest alloc] initWithInvitation:invitation attributes:attributes];
    NSString *publicKey = request.servicePublicKey;
    NSUUID *serviceTwincodeId = request.serviceTwincodeId;
    if (!serviceTwincodeId || !request.challengeSignature || !request.requestNonce || !publicKey || [[[TLPublicKeyData alloc] initWithString:publicKey] isEmpty] || request.requestTimestamp <= 0) {
        return TLBaseServiceErrorCodeBadRequest;
    }
    // The service chooses the identifier format of the relation (format 1 when absent): refuse a format we don't know.
    if (![TLJsonWebToken isSupportedVersion:request.version]) {
        return TLBaseServiceErrorCodeBadRequest;
    }
    int64_t deadline = request.deadline;
    if ([request isExpired]) {
        return TLBaseServiceErrorCodeExpired;
    }

    // Get the signed service twincode: it is verified with the public key but not trusted until the challenge is verified.
    [[self.twinlife getTwincodeOutboundService] getSignedTwincodeWithTwincodeId:serviceTwincodeId publicKey:publicKey trustMethod:TLTrustMethodNone withBlock:^(TLBaseServiceErrorCode errorCode, TLTwincodeOutbound * _Nullable twincodeOutbound) {

        if (errorCode != TLBaseServiceErrorCodeSuccess || !twincodeOutbound) {
            [self.twinmeContext acknowledgeInvocationWithInvocationId:invocation.invocationId errorCode:errorCode];
            return;
        }

        if (!invitation.twincodeOutbound) {
            [self.twinmeContext acknowledgeInvocationWithInvocationId:invocation.invocationId errorCode:TLBaseServiceErrorCodeExpired];
            return;
        }

        // Get the service avatar before posting the notification so that we have the thumbnail.
        TLImageId *avatarId = twincodeOutbound.avatarId;
        if (!avatarId) {
            [self.twinmeContext acknowledgeInvocationWithInvocationId:invocation.invocationId errorCode:TLBaseServiceErrorCodeBadRequest];
            return;
        }

        [[self.twinlife getImageService] getImageWithImageId:avatarId kind:TLImageServiceKindThumbnail withBlock:^(TLBaseServiceErrorCode imageErrorCode, UIImage * _Nullable image) {
            // If we fail to get the image, consider as an error and don't post the notification.
            if (imageErrorCode != TLBaseServiceErrorCodeSuccess || !image) {
                [self.twinmeContext acknowledgeInvocationWithInvocationId:invocation.invocationId errorCode:imageErrorCode];
                return;
            }

            // Save the request near the invitation object.
            [attributes addObject:[[TLAttributeNameUUIDValue alloc] initWithName:@"serviceTwincodeId" uuidValue:twincodeOutbound.uuid]];
            TLResult<TLRepositoryContent *> *result = [[self.twinmeContext getRepositoryService] createContentWithObject:invitation type:TYPE_REQUEST attributes:attributes descriptorId:nil expirationDate:deadline];
            if (result.value) {
                request.repositoryContent = result.value;
                request.serviceTwincode = twincodeOutbound;
                [self notifyAuthenticateRequest:request];
            }
            [self.twinmeContext acknowledgeInvocationWithInvocationId:invocation.invocationId errorCode:TLBaseServiceErrorCodeSuccess];
        }];
    }];
    return TLBaseServiceErrorCodeQueued;
}

/// An invocation request is received to authenticate the user device for the service.
/// After extracting information, the request is saved in a repository content near the authenticator,
/// a notification is posted and the user can accept the authentication.
- (TLBaseServiceErrorCode)onAuthenticateRequestWithInvocation:(nonnull TLTwincodeInvocation *)invocation {
    DDLogVerbose(@"%@ onAuthenticateRequestWithInvocation: %@", LOG_TAG, invocation);

    NSMutableArray<TLAttributeNameValue *> *attributes = invocation.attributes;
    if (![(NSObject *)invocation.subject isKindOfClass:[TLAuthenticator class]] || !attributes) {
        return TLBaseServiceErrorCodeBadRequest;
    }

    TLAuthenticator *authenticator = (TLAuthenticator *)invocation.subject;
    TLTwincodeOutbound *serviceTwincode = authenticator.peerTwincodeOutbound;
    if (!serviceTwincode) {
        [self deleteAuthenticatorWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] authenticator:authenticator];
        return TLBaseServiceErrorCodeExpired;
    }

    TLAuthenticatorAuthRequest *request = [[TLAuthenticatorAuthRequest alloc] initWithAuthenticator:authenticator attributes:attributes];
    if ([request isExpired]) {
        return TLBaseServiceErrorCodeExpired;
    }

    if (![request isValid]) {
        return TLBaseServiceErrorCodeBadRequest;
    }

    // Save the request near the authenticator object.
    TLResult<TLRepositoryContent *> *result = [[self.twinmeContext getRepositoryService] createContentWithObject:authenticator type:TYPE_AUTHENTICATE attributes:attributes descriptorId:nil expirationDate:request.deadline];
    if (result.value) {
        request.repositoryContent = result.value;
        [self notifyAuthenticateRequest:request];
    }
    return result.errorCode;
}

/// The service issues an `auth::unbind` to break and delete the relation.
/// It is similar to the `pair::unbind` but we use a specific action name.
- (TLBaseServiceErrorCode)onUnbindRequestWithInvocation:(nonnull TLTwincodeInvocation *)invocation {
    DDLogVerbose(@"%@ onUnbindRequestWithInvocation: %@", LOG_TAG, invocation);

    if (![(NSObject *)invocation.subject isKindOfClass:[TLAuthenticator class]]) {
        return TLBaseServiceErrorCodeBadRequest;
    }

    TLAuthenticator *authenticator = (TLAuthenticator *)invocation.subject;
    [self.twinmeContext deleteAuthenticatorWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] authenticator:authenticator];
    return TLBaseServiceErrorCodeSuccess;
}

- (void)notifyAuthenticateRequest:(nonnull TLAuthenticatorRequest *)request {
    DDLogVerbose(@"%@ notifyAuthenticateRequest: %@", LOG_TAG, request);

    id<TLNotificationCenter> notificationCenter = self.twinmeContext.notificationCenter;
    if ([notificationCenter respondsToSelector:@selector(onAuthenticateRequestWithRequest:)]) {
        [notificationCenter onAuthenticateRequestWithRequest:request];
    }
}

@end
