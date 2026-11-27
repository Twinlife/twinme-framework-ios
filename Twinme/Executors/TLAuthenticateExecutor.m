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
#import <Twinlife/TLCryptoService.h>
#import <Twinlife/TLAttributeNameValue.h>

#import "TLAuthenticateExecutor.h"
#import "TLTwinmeContextImpl.h"
#import "TLAuthenticator.h"
#import "TLAuthenticatorProtocol.h"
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
// version: 1.2
//
// User foreground operation: must be connected with a timeout if connection does not work.
//

static const int VERIFY_CHALLENGE = 1;
static const int SIGN_CHALLENGE = 1 << 1;
static const int INVOKE_TWINCODE_OUTBOUND = 1 << 2;
static const int INVOKE_TWINCODE_OUTBOUND_DONE = 1 << 3;

//
// Interface: TLAuthenticateExecutor ()
//

@interface TLAuthenticateExecutor ()

@property (nonatomic, readonly, nonnull) TLAuthenticatorAuthRequest *request;
@property (nonatomic, readonly, nonnull) TLAuthenticator *authenticator;
@property (nonatomic, readonly, nullable) TLTwincodeOutbound *serviceTwincode;
@property (nonatomic, readonly, nullable) TLTwincodeOutbound *identityTwincode;
@property (nonatomic, readonly, nonnull) void (^complete)(TLBaseServiceErrorCode errorCode, TLAuthenticator * _Nullable authenticator);

// The challenge code is only kept until the challenge is signed.
@property (nonatomic, nullable) NSString *challengeCode;
@property (nonatomic, nullable) NSString *challengeSignature;
@property (nonatomic, nullable) NSString *jwt;

- (void)onTwinlifeOnline;

- (void)onOperation;

- (TLBaseServiceErrorCode)verifyWithRequest:(nonnull TLAuthenticatorAuthRequest *)request challengeCode:(nullable NSString *)challengeCode;

- (TLBaseServiceErrorCode)signChallenge;

- (void)onInvokeTwincode:(nullable NSUUID *)invocationId errorCode:(TLBaseServiceErrorCode)errorCode;

- (void)onErrorWithOperationId:(int)operationId errorCode:(TLBaseServiceErrorCode)errorCode errorParameter:(nullable NSString *)errorParameter;

- (void)fireErrorWithErrorCode:(TLBaseServiceErrorCode)errorCode;

@end

//
// Implementation: TLAuthenticateExecutor
//

#undef LOG_TAG
#define LOG_TAG @"TLAuthenticateExecutor"

@implementation TLAuthenticateExecutor

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext request:(nonnull TLAuthenticatorAuthRequest *)request challengeCode:(nonnull NSString *)challengeCode withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, TLAuthenticator * _Nullable authenticator))block {
    DDLogVerbose(@"%@ initWithTwinmeContext: %@ request: %@", LOG_TAG, twinmeContext, request);

    self = [super initWithTwinmeContext:twinmeContext requestId:[TLBaseService DEFAULT_REQUEST_ID] timeout:DEFAULT_TIMEOUT];

    if (self) {
        _request = request;
        _authenticator = request.authenticator;
        _serviceTwincode = request.serviceTwincode ? request.serviceTwincode : request.authenticator.peerTwincodeOutbound;
        _identityTwincode = request.authenticator.twincodeOutbound;
        _challengeCode = challengeCode;
        _complete = block;
    }
    return self;
}

#pragma mark - Private methods

- (void)onTwinlifeOnline {
    DDLogVerbose(@"%@ onTwinlifeOnline", LOG_TAG);

    if (self.restarted) {
        if ((self.state & INVOKE_TWINCODE_OUTBOUND) != 0 && (self.state & INVOKE_TWINCODE_OUTBOUND_DONE) == 0) {
            self.state &= ~INVOKE_TWINCODE_OUTBOUND;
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
    // Step 1: verify the service challenge signature with the user entered challenge code.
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
    // Step 2: sign the authenticate challenge with our private key and build the JWT token.
    //
    if ((self.state & SIGN_CHALLENGE) == 0) {
        self.state |= SIGN_CHALLENGE;

        TLBaseServiceErrorCode errorCode = [self signChallenge];
        self.challengeCode = nil;
        if (errorCode != TLBaseServiceErrorCodeSuccess) {
            [self onErrorWithOperationId:SIGN_CHALLENGE errorCode:errorCode errorParameter:nil];
            return;
        }
    }

    //
    // Step 3: invoke the service twincode with our challenge signature and the JWT token.
    //
    if (self.identityTwincode && self.serviceTwincode && self.challengeSignature && self.jwt) {
        if ((self.state & INVOKE_TWINCODE_OUTBOUND) == 0) {
            self.state |= INVOKE_TWINCODE_OUTBOUND;

            NSMutableArray<TLAttributeNameValue *> *attributes = [[NSMutableArray alloc] init];
            [TLAuthenticatorProtocol setChallengeSignature:attributes challengeSignature:self.challengeSignature];
            [TLAuthenticatorProtocol setJwt:attributes jwt:self.jwt];
            DDLogVerbose(@"%@ invokeTwincodeWithTwincode: %@ attributes: %@", LOG_TAG, self.serviceTwincode, attributes);

            if (self.request.version == 1) {
                [[self.twinmeContext getTwincodeOutboundService] invokeTwincodeWithTwincode:self.serviceTwincode options:TLInvokeTwincodeUrgent action:[TLAuthenticatorProtocol ACTION_AUTH_RESPONSE] attributes:attributes withBlock:^(TLBaseServiceErrorCode errorCode, NSUUID *invocationId) {
                    [self onInvokeTwincode:invocationId errorCode:errorCode];
                }];
            } else {
                [[self.twinmeContext getTwincodeOutboundService] secureInvokeTwincodeWithTwincode:self.identityTwincode senderTwincode:self.identityTwincode receiverTwincode:self.serviceTwincode options:TLInvokeTwincodeUrgent action:[TLAuthenticatorProtocol ACTION_AUTH_RESPONSE] attributes:attributes withBlock:^(TLBaseServiceErrorCode errorCode, NSUUID *invocationId) {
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
    // Last Step
    //
    self.complete(TLBaseServiceErrorCodeSuccess, self.authenticator);

    [self stop];
}

/// Verify that the authenticate challenge was correctly signed by the service with its private key.
/// The service public key is the one of the service twincode trusted when the authenticator was created.
/// The challenge code was entered by the user and is shared outside of twinme & Skred between the user
/// and the service: if the verification succeeds, the user has proven that they see the service challenge.
- (TLBaseServiceErrorCode)verifyWithRequest:(nonnull TLAuthenticatorAuthRequest *)request challengeCode:(nullable NSString *)challengeCode {
    DDLogVerbose(@"%@ verifyWithRequest: %@", LOG_TAG, request);

    if (!challengeCode) {
        return TLBaseServiceErrorCodeBadRequest;
    }

    TLTwincodeOutbound *deviceTwincode = self.authenticator.twincodeOutbound;
    TLTwincodeOutbound *serviceTwincode = self.serviceTwincode;
    NSString *requestNonce = request.requestNonce;
    NSString *challengeSignature = request.challengeSignature;
    if (!deviceTwincode || !serviceTwincode || !requestNonce || !challengeSignature) {
        return TLBaseServiceErrorCodeItemNotFound;
    }

    TLCryptoService *cryptoService = [self.twinmeContext.twinlife getCryptoService];
    TLPublicKeyData *servicePublicKey = [cryptoService getRawPublicKeyWithTwincode:serviceTwincode];
    if (!servicePublicKey || [servicePublicKey isEmpty]) {
        return TLBaseServiceErrorCodeNoPublicKey;
    }

    // The service signed the canonical JSON challenge {iss: service, aud: device, purpose: "authenticate", statement: code}
    // with the identifiers of the format recorded for the relation at bind time.
    NSUUID *deviceTwincodeId = deviceTwincode.uuid;
    NSDictionary<NSString *, id> *challenge = [TLAuthenticatorProtocol createBindChallengeWithVersion:request.version signerTwincodeId:serviceTwincode.uuid peerTwincodeId:deviceTwincodeId deviceTwincodeId:deviceTwincodeId requestNonce:requestNonce requestTimestamp:request.requestTimestamp purpose:[TLAuthenticatorProtocol PURPOSE_AUTHENTICATE] challengeCode:challengeCode];
    if (!challenge) {
        return TLBaseServiceErrorCodeBadRequest;
    }

    return [TLJsonWebToken verifyChallengeWithCryptoService:cryptoService publicKey:servicePublicKey challenge:challenge signature:challengeSignature];
}

/// Sign the authenticate challenge with the device private key and build the JWT token (see twinlife-auth.md).
/// The device signs the canonical JSON challenge {iss: device, aud: service, purpose: "authenticate", statement: code}
/// with a pure Ed25519 signature: that signature is sent as the `challengeSignature` attribute and is also
/// embedded with the challenge in the JWT token.
- (TLBaseServiceErrorCode)signChallenge {
    DDLogVerbose(@"%@ signChallenge", LOG_TAG);

    TLTwincodeOutbound *deviceTwincode = self.authenticator.twincodeOutbound;
    TLTwincodeOutbound *serviceTwincode = self.serviceTwincode;
    NSString *challengeCode = self.challengeCode;
    NSString *requestNonce = self.request.requestNonce;
    if (!deviceTwincode || !serviceTwincode || !challengeCode || !requestNonce) {
        return TLBaseServiceErrorCodeItemNotFound;
    }

    TLCryptoService *cryptoService = [self.twinmeContext.twinlife getCryptoService];
    NSUUID *deviceTwincodeId = deviceTwincode.uuid;
    NSUUID *serviceTwincodeId = serviceTwincode.uuid;

    int version = self.request.version;
    NSDictionary<NSString *, id> *challenge = [TLAuthenticatorProtocol createDeviceAuthenticateChallengeWithVersion:version serviceTwincodeId:serviceTwincodeId deviceTwincodeId:deviceTwincodeId requestNonce:requestNonce requestTimestamp:self.request.requestTimestamp challengeCode:challengeCode];
    if (!challenge) {
        return TLBaseServiceErrorCodeBadRequest;
    }
    NSString *challengeSignature = [TLJsonWebToken signChallengeWithCryptoService:cryptoService twincode:deviceTwincode challenge:challenge];
    if (!challengeSignature) {
        return TLBaseServiceErrorCodeNoPrivateKey;
    }

    int64_t now = [[NSDate date] timeIntervalSince1970];
    NSString *jwt = [TLJsonWebToken createWithCryptoService:cryptoService deviceTwincode:deviceTwincode version:version serviceTwincodeId:serviceTwincodeId nonce:requestNonce challenge:challenge challengeSignature:challengeSignature approved:YES now:now];
    if (!jwt) {
        return TLBaseServiceErrorCodeNoPrivateKey;
    }

    self.challengeSignature = challengeSignature;
    self.jwt = jwt;
    return TLBaseServiceErrorCodeSuccess;
}

- (void)onInvokeTwincode:(nullable NSUUID *)invocationId errorCode:(TLBaseServiceErrorCode)errorCode {
    DDLogVerbose(@"%@ onInvokeTwincode: %@ errorCode: %d", LOG_TAG, invocationId, errorCode);

    if (errorCode != TLBaseServiceErrorCodeSuccess || invocationId == nil) {

        [self onErrorWithOperationId:INVOKE_TWINCODE_OUTBOUND errorCode:errorCode errorParameter:nil];
        return;
    }

    self.state |= INVOKE_TWINCODE_OUTBOUND_DONE;
    [self onOperation];
}

- (void)onErrorWithOperationId:(int)operationId errorCode:(TLBaseServiceErrorCode)errorCode errorParameter:(nullable NSString *)errorParameter {
    DDLogVerbose(@"%@ onErrorWithOperationId: %d errorCode: %d errorParameter: %@", LOG_TAG, operationId, errorCode, errorParameter);

    // If some twincode was not found or became invalid, terminate the authenticator and delete it.
    if (errorCode == TLBaseServiceErrorCodeItemNotFound || errorCode == TLBaseServiceErrorCodeExpired) {
        [self.twinmeContext deleteAuthenticatorWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] authenticator:self.authenticator];
    }

    // Wait for reconnection
    if (errorCode == TLBaseServiceErrorCodeTwinlifeOffline) {
        self.restarted = YES;
        return;
    }

    self.complete(errorCode, nil);
    [super onErrorWithOperationId:operationId errorCode:errorCode errorParameter:errorParameter];
}

- (void)fireErrorWithErrorCode:(TLBaseServiceErrorCode)errorCode {
    DDLogVerbose(@"%@ fireErrorWithErrorCode: %d", LOG_TAG, errorCode);

    self.complete(errorCode, self.authenticator);
    [super fireErrorWithErrorCode:errorCode];
}

@end
