/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import <CocoaLumberjack.h>

#import <Twinlife/TLTwinlife.h>
#import <Twinlife/TLRepositoryService.h>
#import <Twinlife/TLTwincodeOutboundService.h>
#import <Twinlife/TLCryptoService.h>
#import <Twinlife/TLAttributeNameValue.h>

#import "TLCreateAuthenticatorExecutor.h"
#import "TLTwinmeContextImpl.h"
#import "TLAuthenticator.h"
#import "TLAuthenticatorProtocol.h"
#import "TLInvitation.h"
#import "TLSpace.h"
#import "TLJsonWebToken.h"

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

//
// Executor and delegates are running in the twinlife serial queue provided by the twinlife library
// Executor and delegates are retained between start() and stop() calls
//
// Called as background operation: must be connected and no timeout.
//

static const int GET_SERVICE_TWINCODE = 1 << 1;
static const int GET_SERVICE_TWINCODE_DONE = 1 << 2;
static const int VERIFY_CHALLENGE = 1 << 3;
static const int SET_CERTIFIED = 1 << 4;
static const int SIGN_CHALLENGE = 1 << 5;
static const int CREATE_AUTHENTICATOR_OBJECT = 1 << 6;
static const int CREATE_AUTHENTICATOR_OBJECT_DONE = 1 << 7;
static const int INVOKE_TWINCODE_OUTBOUND = 1 << 8;
static const int INVOKE_TWINCODE_OUTBOUND_DONE = 1 << 9;
static const int DELETE_INVITATION = 1 << 10;
static const int DELETE_INVITATION_DONE = 1 << 11;
static const int ON_ERROR_INVOKE_TWINCODE_OUTBOUND = 1 << 12;
static const int ON_ERROR_INVOKE_TWINCODE_OUTBOUND_DONE = 1 << 13;

//
// Interface: TLCreateAuthenticatorExecutor ()
//

@interface TLCreateAuthenticatorExecutor ()

@property (nonatomic, readonly, nonnull) TLAuthenticatorBindRequest *request;
@property (nonatomic, readonly, nonnull) TLInvitation *invitation;
@property (nonatomic, readonly, nullable) TLSpace *space;
@property (nonatomic, readonly, nullable) NSUUID *serviceTwincodeId;
@property (nonatomic, readonly, nullable) NSString *servicePublicKey;
@property (nonatomic, readonly, nullable) TLTwincodeOutbound *identityTwincodeOutbound;
// Identifier format of the relation chosen by the service (see TLJsonWebToken).
@property (nonatomic, readonly) int version;
@property (nonatomic, readonly, nonnull) void (^complete)(TLBaseServiceErrorCode errorCode, TLAuthenticator * _Nullable authenticator);

// The challenge code is only kept until the challenge is signed.
@property (nonatomic, nullable) NSString *challengeCode;
@property (nonatomic, nullable) NSString *challengeSignature;
@property (nonatomic, nullable) NSString *jwt;
@property (nonatomic, nullable) TLAuthenticator *authenticator;
@property (nonatomic, nullable) TLTwincodeOutbound *serviceTwincodeOutbound;
@property (nonatomic) BOOL creationError;

- (void)onTwinlifeOnline;

- (void)onOperation;

- (void)onGetServiceTwincode:(nullable TLTwincodeOutbound *)twincodeOutbound errorCode:(TLBaseServiceErrorCode)errorCode;

- (TLBaseServiceErrorCode)verifyWithRequest:(nonnull TLAuthenticatorBindRequest *)request challengeCode:(nullable NSString *)challengeCode;

- (TLBaseServiceErrorCode)signChallenge;

- (void)onCreateObject:(nullable id<TLRepositoryObject>)object errorCode:(TLBaseServiceErrorCode)errorCode;

- (void)onInvokeTwincode:(nullable NSUUID *)invocationId errorCode:(TLBaseServiceErrorCode)errorCode;

- (void)onDeleteInvitationWithRequestId:(int64_t)requestId invitationId:(nonnull NSUUID *)invitationId;

- (void)onErrorWithOperationId:(int)operationId errorCode:(TLBaseServiceErrorCode)errorCode errorParameter:(nullable NSString *)errorParameter;

@end

//
// Implementation: TLCreateAuthenticatorExecutor
//

#undef LOG_TAG
#define LOG_TAG @"TLCreateAuthenticatorExecutor"

@implementation TLCreateAuthenticatorExecutor

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext request:(nonnull TLAuthenticatorBindRequest *)request challengeCode:(nonnull NSString *)challengeCode withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, TLAuthenticator * _Nullable authenticator))block {
    DDLogVerbose(@"%@ initWithTwinmeContext: %@ request: %@", LOG_TAG, twinmeContext, request);

    self = [super initWithTwinmeContext:twinmeContext requestId:[TLBaseService DEFAULT_REQUEST_ID]];

    if (self) {
        _request = request;
        _invitation = request.invitation;
        _space = request.invitation.space;
        _serviceTwincodeId = request.serviceTwincodeId;
        _servicePublicKey = request.servicePublicKey;
        _identityTwincodeOutbound = request.invitation.twincodeOutbound;
        _version = request.version;
        _challengeCode = challengeCode;
        _complete = block;

        // No space for this invitation, delete the invitation and force an unbind to notify the service.
        _creationError = _space == nil || _serviceTwincodeId == nil || _servicePublicKey == nil;
    }
    return self;
}

#pragma mark - TLTwinmeContextDelegate

- (void)onDeleteInvitationWithRequestId:(int64_t)requestId invitationId:(nonnull NSUUID *)invitationId {
    DDLogVerbose(@"%@ onDeleteInvitationWithRequestId: %lld invitationId: %@", LOG_TAG, requestId, invitationId);

    int operationId = [self getOperationWithRequestId:requestId];
    if (operationId) {
        self.state |= DELETE_INVITATION_DONE;
        [self onOperation];
    }
}

#pragma mark - Private methods

- (void)onTwinlifeOnline {
    DDLogVerbose(@"%@ onTwinlifeOnline", LOG_TAG);

    if (self.restarted) {
        if ((self.state & GET_SERVICE_TWINCODE) != 0 && (self.state & GET_SERVICE_TWINCODE_DONE) == 0) {
            self.state &= ~GET_SERVICE_TWINCODE;
        }
        if ((self.state & INVOKE_TWINCODE_OUTBOUND) != 0 && (self.state & INVOKE_TWINCODE_OUTBOUND_DONE) == 0) {
            self.state &= ~INVOKE_TWINCODE_OUTBOUND;
        }
        if ((self.state & ON_ERROR_INVOKE_TWINCODE_OUTBOUND) != 0 && (self.state & ON_ERROR_INVOKE_TWINCODE_OUTBOUND_DONE) == 0) {
            self.state &= ~ON_ERROR_INVOKE_TWINCODE_OUTBOUND;
        }
    }
    [super onTwinlifeOnline];
}

- (void)onOperation {
    DDLogVerbose(@"%@ onOperation", LOG_TAG);

    if (self.stopped) {
        return;
    }

    //
    // Step 0: when an error occurs, invoke peer to unbind the relation on its side and cleanup to
    // delete the authenticator object and invitation object with their twincodes.
    //
    if (self.creationError) {

        if ((self.state & ON_ERROR_INVOKE_TWINCODE_OUTBOUND) == 0) {
            self.state |= ON_ERROR_INVOKE_TWINCODE_OUTBOUND;

            // The service twincode is not known: there is nobody to notify.
            TLTwincodeOutbound *serviceTwincodeOutbound = self.serviceTwincodeOutbound;
            if (!serviceTwincodeOutbound) {
                self.state |= ON_ERROR_INVOKE_TWINCODE_OUTBOUND_DONE;
            } else {
                DDLogVerbose(@"%@ invokeTwincodeWithTwincode: %@", LOG_TAG, serviceTwincodeOutbound);
                // No need to sign and encrypt that invocation: there are no attributes (the server must also be able to make that invocation).
                [[self.twinmeContext getTwincodeOutboundService] invokeTwincodeWithTwincode:serviceTwincodeOutbound options:TLInvokeTwincodeUrgent action:[TLAuthenticatorProtocol ACTION_AUTH_UNBIND] attributes:nil withBlock:^(TLBaseServiceErrorCode errorCode, NSUUID *invocationId) {
                    [self onInvokeTwincode:invocationId errorCode:errorCode];
                }];
                return;
            }
        }
        if ((self.state & ON_ERROR_INVOKE_TWINCODE_OUTBOUND_DONE) == 0) {
            return;
        }

        if (self.authenticator) {
            [self.twinmeContext deleteAuthenticatorWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] authenticator:self.authenticator];
        }
        [self.twinmeContext deleteInvitationWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] invitation:self.invitation];

        self.complete(TLBaseServiceErrorCodeItemNotFound, nil);
        [self stop];
        return;
    }

    //
    // Step 1: get the service twincode signed with the service public key.
    //
    if (self.serviceTwincodeId && self.servicePublicKey) {
        if ((self.state & GET_SERVICE_TWINCODE) == 0) {
            self.state |= GET_SERVICE_TWINCODE;

            DDLogVerbose(@"%@ getSignedTwincodeWithTwincodeId: %@", LOG_TAG, self.serviceTwincodeId);
            [[self.twinmeContext getTwincodeOutboundService] getSignedTwincodeWithTwincodeId:self.serviceTwincodeId publicKey:self.servicePublicKey trustMethod:TLTrustMethodInvitationCode withBlock:^(TLBaseServiceErrorCode errorCode, TLTwincodeOutbound * _Nullable twincodeOutbound) {
                [self onGetServiceTwincode:twincodeOutbound errorCode:errorCode];
            }];
            return;
        }
        if ((self.state & GET_SERVICE_TWINCODE_DONE) == 0) {
            return;
        }
    }

    //
    // Step 2: verify the service challenge signature with the user entered challenge code.
    //
    if ((self.state & VERIFY_CHALLENGE) == 0) {
        self.state |= VERIFY_CHALLENGE;

        TLBaseServiceErrorCode errorCode = [self verifyWithRequest:self.request challengeCode:self.challengeCode];
        if (errorCode != TLBaseServiceErrorCodeSuccess) {
            self.complete(errorCode, nil);
            [self stop];
            return;
        }
    }

    //
    // Step 3: we trust the service twincode and its public key because the signed challenge was verified.
    // Mark the relation and service twincode as certified and trusted.  We can consider this is the same level as LINK trust method
    // because some external data was exchanged outside of the signaling server and outside of the application.
    //
    if ((self.state & SET_CERTIFIED) == 0 && self.identityTwincodeOutbound && self.serviceTwincodeOutbound) {
        self.state |= SET_CERTIFIED;

        [[self.twinmeContext getTwincodeOutboundService] setCertifiedWithTwincode:self.identityTwincodeOutbound peerTwincode:self.serviceTwincodeOutbound trustMethod:TLTrustMethodLink];
    }

    //
    // Step 4: sign the bind challenge with our private key and build the JWT token.
    // This is done before creating the authenticator so that a signing failure has nothing to clean.
    //
    if ((self.state & SIGN_CHALLENGE) == 0) {
        self.state |= SIGN_CHALLENGE;

        TLBaseServiceErrorCode errorCode = [self signChallenge];
        self.challengeCode = nil;
        if (errorCode != TLBaseServiceErrorCodeSuccess) {
            self.complete(errorCode, nil);
            [self stop];
            return;
        }
    }

    //
    // Step 5: create the authenticator object and re-use the same invitation twincode.
    // The authenticating service already knows the public key and twincode.
    //
    if ((self.state & CREATE_AUTHENTICATOR_OBJECT) == 0) {
        self.state |= CREATE_AUTHENTICATOR_OBJECT;

        NSString *serviceName = [self.serviceTwincodeOutbound name];
        if (!serviceName) {
            [self.twinmeContext assertionWithAssertPoint:[TLExecutorAssertPoint INVALID_TWINCODE], [TLAssertValue initWithTwincodeOutbound:self.serviceTwincodeOutbound], nil];

            serviceName = NSLocalizedString(@"anonymous", nil);
        }

        [[self.twinmeContext getRepositoryService] createObjectWithFactory:[TLAuthenticator FACTORY] accessRights:TLRepositoryServiceAccessRightsPrivate withInitializer:^(id<TLRepositoryObject> object) {
            if ([object isKindOfClass:[TLAuthenticator class]]) {
                TLAuthenticator *authenticator = (TLAuthenticator *)object;
                authenticator.name = serviceName;
                [authenticator setIdentityWithInvitation:self.invitation];
                authenticator.peerTwincodeOutbound = self.serviceTwincodeOutbound;
                authenticator.space = self.space;
                // Record the identifier format of the relation: it is used for every later authentication.
                [authenticator setAuthVersion:self.version];
            }
        } withBlock:^(TLBaseServiceErrorCode errorCode, id<TLRepositoryObject> object) {
            [self onCreateObject:object errorCode:errorCode];
        }];
        return;
    }
    if ((self.state & CREATE_AUTHENTICATOR_OBJECT_DONE) == 0) {
        return;
    }

    //
    // Step 6: invoke the service twincode with our challenge signature and the JWT token.
    //
    if (self.identityTwincodeOutbound && self.serviceTwincodeOutbound && self.challengeSignature && self.jwt) {
        if ((self.state & INVOKE_TWINCODE_OUTBOUND) == 0) {
            self.state |= INVOKE_TWINCODE_OUTBOUND;

            NSMutableArray<TLAttributeNameValue *> *attributes = [[NSMutableArray alloc] init];
            [TLAuthenticatorProtocol setChallengeSignature:attributes challengeSignature:self.challengeSignature];
            [TLAuthenticatorProtocol setJwt:attributes jwt:self.jwt];
            DDLogVerbose(@"%@ invokeTwincodeWithTwincode: %@ attributes: %@", LOG_TAG, self.serviceTwincodeOutbound, attributes);

            if (self.version == 1) {
                [[self.twinmeContext getTwincodeOutboundService] invokeTwincodeWithTwincode:self.serviceTwincodeOutbound options:TLInvokeTwincodeUrgent action:[TLAuthenticatorProtocol ACTION_AUTH_BIND] attributes:attributes withBlock:^(TLBaseServiceErrorCode errorCode, NSUUID *invocationId) {
                    [self onInvokeTwincode:invocationId errorCode:errorCode];
                }];
            } else {
                [[self.twinmeContext getTwincodeOutboundService] secureInvokeTwincodeWithTwincode:self.identityTwincodeOutbound senderTwincode:self.identityTwincodeOutbound receiverTwincode:self.serviceTwincodeOutbound options:TLInvokeTwincodeUrgent action:[TLAuthenticatorProtocol ACTION_AUTH_BIND] attributes:attributes withBlock:^(TLBaseServiceErrorCode errorCode, NSUUID *invocationId) {
                    [self onInvokeTwincode:invocationId errorCode:errorCode];
                }];
            }
            return;
        }
        if ((self.state & INVOKE_TWINCODE_OUTBOUND_DONE) == 0) {
            return;
        }
    } else {
        [self onErrorWithOperationId:INVOKE_TWINCODE_OUTBOUND errorCode:TLBaseServiceErrorCodeItemNotFound errorParameter:nil];
        return;
    }

    //
    // Step 7: delete the invitation object because we don't need it anymore.
    //
    if ((self.state & DELETE_INVITATION) == 0) {
        self.state |= DELETE_INVITATION;

        int64_t requestId = [self newOperation:DELETE_INVITATION];
        DDLogVerbose(@"%@ deleteInvitationWithRequestId: %lld invitation: %@", LOG_TAG, requestId, self.invitation);

        [self.twinmeContext deleteInvitationWithRequestId:requestId invitation:self.invitation];
        return;
    }
    if ((self.state & DELETE_INVITATION_DONE) == 0) {
        return;
    }

    //
    // Last Step
    //
    TL_ASSERT_NOT_NULL(self.twinmeContext, self.authenticator, [TLExecutorAssertPoint PARAMETER], [TLAssertValue initWithNumber:1], nil);

    self.complete(TLBaseServiceErrorCodeSuccess, self.authenticator);

    [self stop];
}

/// Verify that the bind challenge was correctly signed by the service with its private key.
/// This is used to validate the service public key.  The challenge code was entered by the
/// user and is shared outside of twinme & Skred between the user and the service.
/// If the verification succeeds, we can trust the service and its twincode public key.
- (TLBaseServiceErrorCode)verifyWithRequest:(nonnull TLAuthenticatorBindRequest *)request challengeCode:(nullable NSString *)challengeCode {
    DDLogVerbose(@"%@ verifyWithRequest: %@", LOG_TAG, request);

    if (!challengeCode || ![TLJsonWebToken isSupportedVersion:self.version]) {
        return TLBaseServiceErrorCodeBadRequest;
    }

    TLTwincodeOutbound *deviceTwincode = request.invitation.twincodeOutbound;
    TLTwincodeOutbound *serviceTwincode = self.serviceTwincodeOutbound;
    NSString *requestNonce = request.requestNonce;
    NSString *challengeSignature = request.challengeSignature;
    if (!deviceTwincode || !serviceTwincode || !self.servicePublicKey || !requestNonce || !challengeSignature) {
        return TLBaseServiceErrorCodeItemNotFound;
    }

    // The service signed the canonical JSON challenge {iss: service, aud: device, purpose: "bind-challenge", statement: code}
    // with the identifiers of the format it chose for the relation.
    NSUUID *deviceTwincodeId = deviceTwincode.uuid;
    NSDictionary<NSString *, id> *challenge = [TLAuthenticatorProtocol createBindChallengeWithVersion:self.version signerTwincodeId:serviceTwincode.uuid peerTwincodeId:deviceTwincodeId deviceTwincodeId:deviceTwincodeId requestNonce:requestNonce requestTimestamp:request.requestTimestamp purpose:[TLAuthenticatorProtocol PURPOSE_BIND_CHALLENGE] challengeCode:challengeCode];
    if (!challenge) {
        return TLBaseServiceErrorCodeBadRequest;
    }

    TLPublicKeyData *servicePublicKey = [[TLPublicKeyData alloc] initWithString:self.servicePublicKey];
    return [TLJsonWebToken verifyChallengeWithCryptoService:[self.twinmeContext.twinlife getCryptoService] publicKey:servicePublicKey challenge:challenge signature:challengeSignature];
}

/// Sign the bind challenge with the device private key and build the JWT token (see twinlife-auth.md).
/// The device signs the canonical JSON challenge {iss: device, aud: service, purpose: "bind", statement: code}
/// with a pure Ed25519 signature: that signature is sent as the `challengeSignature` attribute and is also
/// embedded with the challenge in the JWT token.
- (TLBaseServiceErrorCode)signChallenge {
    DDLogVerbose(@"%@ signChallenge", LOG_TAG);

    TLTwincodeOutbound *deviceTwincode = self.identityTwincodeOutbound;
    TLTwincodeOutbound *serviceTwincode = self.serviceTwincodeOutbound;
    NSString *challengeCode = self.challengeCode;
    NSString *requestNonce = self.request.requestNonce;
    if (!deviceTwincode || !serviceTwincode || !challengeCode || !requestNonce) {
        return TLBaseServiceErrorCodeItemNotFound;
    }

    TLCryptoService *cryptoService = [self.twinmeContext.twinlife getCryptoService];
    NSUUID *deviceTwincodeId = deviceTwincode.uuid;
    NSUUID *serviceTwincodeId = serviceTwincode.uuid;

    // There is no account yet: the subject is the device twincode being bound.
    NSDictionary<NSString *, id> *challenge = [TLAuthenticatorProtocol createBindChallengeWithVersion:self.version signerTwincodeId:deviceTwincodeId peerTwincodeId:serviceTwincodeId deviceTwincodeId:deviceTwincodeId requestNonce:requestNonce requestTimestamp:self.request.requestTimestamp purpose:[TLAuthenticatorProtocol PURPOSE_BIND] challengeCode:challengeCode];
    if (!challenge) {
        return TLBaseServiceErrorCodeBadRequest;
    }
    NSString *challengeSignature = [TLJsonWebToken signChallengeWithCryptoService:cryptoService twincode:deviceTwincode challenge:challenge];
    if (!challengeSignature) {
        return TLBaseServiceErrorCodeNoPrivateKey;
    }

    int64_t now = [[NSDate date] timeIntervalSince1970];
    NSString *jwt = [TLJsonWebToken createWithCryptoService:cryptoService deviceTwincode:deviceTwincode version:self.version serviceTwincodeId:serviceTwincodeId nonce:requestNonce challenge:challenge challengeSignature:challengeSignature approved:YES now:now];
    if (!jwt) {
        return TLBaseServiceErrorCodeNoPrivateKey;
    }

    self.challengeSignature = challengeSignature;
    self.jwt = jwt;
    return TLBaseServiceErrorCodeSuccess;
}

- (void)onGetServiceTwincode:(nullable TLTwincodeOutbound *)twincodeOutbound errorCode:(TLBaseServiceErrorCode)errorCode {
    DDLogVerbose(@"%@ onGetServiceTwincode: %@ errorCode: %d", LOG_TAG, twincodeOutbound, errorCode);

    if (errorCode != TLBaseServiceErrorCodeSuccess || !twincodeOutbound) {

        [self onErrorWithOperationId:GET_SERVICE_TWINCODE errorCode:errorCode errorParameter:nil];
        return;
    }

    self.state |= GET_SERVICE_TWINCODE_DONE;
    self.serviceTwincodeOutbound = twincodeOutbound;
    [self onOperation];
}

- (void)onCreateObject:(nullable id<TLRepositoryObject>)object errorCode:(TLBaseServiceErrorCode)errorCode {
    DDLogVerbose(@"%@ onCreateObject: %@ errorCode: %d", LOG_TAG, object, errorCode);

    if (errorCode != TLBaseServiceErrorCodeSuccess || ![object isKindOfClass:[TLAuthenticator class]]) {

        [self onErrorWithOperationId:CREATE_AUTHENTICATOR_OBJECT errorCode:errorCode errorParameter:nil];
        return;
    }

    self.state |= CREATE_AUTHENTICATOR_OBJECT_DONE;

    // Invalidate the twincode identity on the invitation so that deleteInvitation will do nothing.
    self.invitation.twincodeInbound = nil;
    self.invitation.twincodeOutbound = nil;
    self.authenticator = (TLAuthenticator *)object;
    [self onOperation];
}

- (void)onInvokeTwincode:(nullable NSUUID *)invocationId errorCode:(TLBaseServiceErrorCode)errorCode {
    DDLogVerbose(@"%@ onInvokeTwincode: %@ errorCode: %d", LOG_TAG, invocationId, errorCode);

    if (errorCode != TLBaseServiceErrorCodeSuccess || invocationId == nil) {

        [self onErrorWithOperationId:self.creationError ? ON_ERROR_INVOKE_TWINCODE_OUTBOUND : INVOKE_TWINCODE_OUTBOUND errorCode:errorCode errorParameter:nil];
        return;
    }

    self.state |= self.creationError ? ON_ERROR_INVOKE_TWINCODE_OUTBOUND_DONE : INVOKE_TWINCODE_OUTBOUND_DONE;
    [self onOperation];
}

- (void)onErrorWithOperationId:(int)operationId errorCode:(TLBaseServiceErrorCode)errorCode errorParameter:(nullable NSString *)errorParameter {
    DDLogVerbose(@"%@ onErrorWithOperationId: %d errorCode: %d errorParameter: %@", LOG_TAG, operationId, errorCode, errorParameter);

    // Wait for reconnection
    if (errorCode == TLBaseServiceErrorCodeTwinlifeOffline) {
        self.restarted = YES;
        return;
    }

    if (operationId == ON_ERROR_INVOKE_TWINCODE_OUTBOUND) {
        self.state |= ON_ERROR_INVOKE_TWINCODE_OUTBOUND_DONE;
        [self onOperation];
        return;

    } else if (operationId == INVOKE_TWINCODE_OUTBOUND || operationId == SET_CERTIFIED || operationId == GET_SERVICE_TWINCODE) {
        if (errorCode == TLBaseServiceErrorCodeItemNotFound || errorCode == TLBaseServiceErrorCodeExpired || errorCode == TLBaseServiceErrorCodeNoPrivateKey || errorCode == TLBaseServiceErrorCodeInvalidPublicKey || errorCode == TLBaseServiceErrorCodeInvalidPrivateKey) {

            self.state |= INVOKE_TWINCODE_OUTBOUND_DONE;

            self.creationError = YES;
            [self onOperation];
            return;
        }
    } else if (operationId == DELETE_INVITATION && (errorCode == TLBaseServiceErrorCodeItemNotFound || errorCode == TLBaseServiceErrorCodeExpired)) {
        self.state |= DELETE_INVITATION_DONE;
        return;
    }

    self.complete(errorCode, nil);
    [super onErrorWithOperationId:operationId errorCode:errorCode errorParameter:errorParameter];
}

@end
