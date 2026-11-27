/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import <CocoaLumberjack.h>

#import <Twinlife/TLAttributeNameValue.h>
#import <Twinlife/TLTwincodeOutboundService.h>
#import <Twinlife/TLRepositoryService.h>

#import "TLAuthenticatorProtocol.h"
#import "TLAuthenticator.h"
#import "TLInvitation.h"
#import "TLJsonWebToken.h"

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

#define AUTHENTICATOR_PROTOCOL_PARAM_SERVICE_TWINCODE     @"serviceTwincode"
#define AUTHENTICATOR_PROTOCOL_PARAM_CHALLENGE_SIGNATURE  @"challengeSignature"
#define AUTHENTICATOR_PROTOCOL_PARAM_REQUEST_TIMESTAMP    @"requestTimestamp"
#define AUTHENTICATOR_PROTOCOL_PARAM_REQUEST_NONCE        @"requestNonce"
#define AUTHENTICATOR_PROTOCOL_PARAM_DEADLINE             @"deadline"
#define AUTHENTICATOR_PROTOCOL_PARAM_PUBLIC_KEY           @"publicKey"
#define AUTHENTICATOR_PROTOCOL_PARAM_JWT                  @"jwt"
#define AUTHENTICATOR_PROTOCOL_PARAM_VERSION              @"version"

#define AUTHENTICATOR_PROTOCOL_ACTION_AUTH_INVITE   @"auth::invite"
#define AUTHENTICATOR_PROTOCOL_ACTION_AUTH_REQUEST  @"auth::request"
#define AUTHENTICATOR_PROTOCOL_ACTION_AUTH_BIND     @"auth::bind"
#define AUTHENTICATOR_PROTOCOL_ACTION_AUTH_RESPONSE @"auth::response"
#define AUTHENTICATOR_PROTOCOL_ACTION_AUTH_UNBIND   @"auth::unbind"

#define AUTHENTICATOR_PROTOCOL_PURPOSE_BIND_CHALLENGE @"bind-challenge"
#define AUTHENTICATOR_PROTOCOL_PURPOSE_BIND           @"bind"
#define AUTHENTICATOR_PROTOCOL_PURPOSE_AUTHENTICATE   @"authenticate"

static const int64_t AUTHENTICATOR_PROTOCOL_MAX_DEADLINE = 15 * 60 * 1000LL; // ms

//
// Implementation: TLAuthenticatorProtocol
//

#undef LOG_TAG
#define LOG_TAG @"TLAuthenticatorProtocol"

@implementation TLAuthenticatorProtocol

+ (nonnull NSString *)ACTION_AUTH_INVITE {

    return AUTHENTICATOR_PROTOCOL_ACTION_AUTH_INVITE;
}

+ (nonnull NSString *)ACTION_AUTH_REQUEST {

    return AUTHENTICATOR_PROTOCOL_ACTION_AUTH_REQUEST;
}

+ (nonnull NSString *)ACTION_AUTH_BIND {

    return AUTHENTICATOR_PROTOCOL_ACTION_AUTH_BIND;
}

+ (nonnull NSString *)ACTION_AUTH_RESPONSE {

    return AUTHENTICATOR_PROTOCOL_ACTION_AUTH_RESPONSE;
}

+ (nonnull NSString *)ACTION_AUTH_UNBIND {

    return AUTHENTICATOR_PROTOCOL_ACTION_AUTH_UNBIND;
}

+ (nonnull NSString *)PURPOSE_BIND_CHALLENGE {

    return AUTHENTICATOR_PROTOCOL_PURPOSE_BIND_CHALLENGE;
}

+ (nonnull NSString *)PURPOSE_BIND {

    return AUTHENTICATOR_PROTOCOL_PURPOSE_BIND;
}

+ (nonnull NSString *)PURPOSE_AUTHENTICATE {

    return AUTHENTICATOR_PROTOCOL_PURPOSE_AUTHENTICATE;
}

+ (int64_t)MAX_DEADLINE {

    return AUTHENTICATOR_PROTOCOL_MAX_DEADLINE;
}

+ (void)setChallengeSignature:(nonnull NSMutableArray<TLAttributeNameValue *> *)attributes challengeSignature:(nonnull NSString *)challengeSignature {
    DDLogVerbose(@"%@ setChallengeSignature: %@", LOG_TAG, challengeSignature);

    [attributes addObject:[[TLAttributeNameStringValue alloc] initWithName:AUTHENTICATOR_PROTOCOL_PARAM_CHALLENGE_SIGNATURE stringValue:challengeSignature]];
}

+ (void)setJwt:(nonnull NSMutableArray<TLAttributeNameValue *> *)attributes jwt:(nonnull NSString *)jwt {
    DDLogVerbose(@"%@ setJwt: %@", LOG_TAG, jwt);

    [attributes addObject:[[TLAttributeNameStringValue alloc] initWithName:AUTHENTICATOR_PROTOCOL_PARAM_JWT stringValue:jwt]];
}

+ (int64_t)getDeadlineWithAttributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes {
    DDLogVerbose(@"%@ getDeadlineWithAttributes: %@", LOG_TAG, attributes);

    return [TLAttributeNameValue getLongAttributeWithName:AUTHENTICATOR_PROTOCOL_PARAM_DEADLINE list:attributes defaultValue:0];
}

+ (nullable NSString *)getChallengeSignatureWithAttributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes {
    DDLogVerbose(@"%@ getChallengeSignatureWithAttributes: %@", LOG_TAG, attributes);

    return [TLAttributeNameValue getStringAttributeWithName:AUTHENTICATOR_PROTOCOL_PARAM_CHALLENGE_SIGNATURE list:attributes];
}

+ (nullable NSString *)getRequestNonceWithAttributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes {
    DDLogVerbose(@"%@ getRequestNonceWithAttributes: %@", LOG_TAG, attributes);

    return [TLAttributeNameValue getStringAttributeWithName:AUTHENTICATOR_PROTOCOL_PARAM_REQUEST_NONCE list:attributes];
}

+ (int64_t)getRequestTimestampWithAttributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes {
    DDLogVerbose(@"%@ getRequestTimestampWithAttributes: %@", LOG_TAG, attributes);

    return [TLAttributeNameValue getLongAttributeWithName:AUTHENTICATOR_PROTOCOL_PARAM_REQUEST_TIMESTAMP list:attributes defaultValue:0];
}

+ (int)getVersionWithAttributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes {
    DDLogVerbose(@"%@ getVersionWithAttributes: %@", LOG_TAG, attributes);

    return (int)[TLAttributeNameValue getLongAttributeWithName:AUTHENTICATOR_PROTOCOL_PARAM_VERSION list:attributes defaultValue:[TLJsonWebToken VERSION_CLEAR]];
}

+ (nullable NSString *)getPublicKeyWithAttributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes {
    DDLogVerbose(@"%@ getPublicKeyWithAttributes: %@", LOG_TAG, attributes);

    return [TLAttributeNameValue getStringAttributeWithName:AUTHENTICATOR_PROTOCOL_PARAM_PUBLIC_KEY list:attributes];
}

+ (nullable NSUUID *)getServiceTwincodeIdWithAttributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes {
    DDLogVerbose(@"%@ getServiceTwincodeIdWithAttributes: %@", LOG_TAG, attributes);

    return [TLAttributeNameValue getUUIDAttributeWithName:AUTHENTICATOR_PROTOCOL_PARAM_SERVICE_TWINCODE list:attributes];
}

+ (nullable NSDictionary<NSString *, id> *)createBindChallengeWithVersion:(int)version signerTwincodeId:(nonnull NSUUID *)signerTwincodeId peerTwincodeId:(nonnull NSUUID *)peerTwincodeId deviceTwincodeId:(nonnull NSUUID *)deviceTwincodeId requestNonce:(nonnull NSString *)requestNonce requestTimestamp:(int64_t)requestTimestamp purpose:(nonnull NSString *)purpose challengeCode:(nonnull NSString *)challengeCode {
    DDLogVerbose(@"%@ createBindChallengeWithVersion: %d signerTwincodeId: %@ peerTwincodeId: %@ deviceTwincodeId: %@ purpose: %@", LOG_TAG, version, signerTwincodeId, peerTwincodeId, deviceTwincodeId, purpose);

    return [TLJsonWebToken createChallengeWithVersion:version audienceTwincodeId:peerTwincodeId issuerTwincodeId:signerTwincodeId deviceTwincodeId:deviceTwincodeId nonce:requestNonce purpose:purpose statement:challengeCode now:requestTimestamp];
}

+ (nullable NSDictionary<NSString *, id> *)createDeviceAuthenticateChallengeWithVersion:(int)version serviceTwincodeId:(nonnull NSUUID *)serviceTwincodeId deviceTwincodeId:(nonnull NSUUID *)deviceTwincodeId requestNonce:(nonnull NSString *)requestNonce requestTimestamp:(int64_t)requestTimestamp challengeCode:(nonnull NSString *)challengeCode {
    DDLogVerbose(@"%@ createDeviceAuthenticateChallengeWithVersion: %d serviceTwincodeId: %@ deviceTwincodeId: %@", LOG_TAG, version, serviceTwincodeId, deviceTwincodeId);

    return [TLJsonWebToken createChallengeWithVersion:version audienceTwincodeId:serviceTwincodeId issuerTwincodeId:deviceTwincodeId deviceTwincodeId:deviceTwincodeId nonce:requestNonce purpose:AUTHENTICATOR_PROTOCOL_PURPOSE_AUTHENTICATE statement:challengeCode now:requestTimestamp];
}

@end

//
// Implementation: TLAuthenticatorRequest
//

#undef LOG_TAG
#define LOG_TAG @"TLAuthenticatorRequest"

@implementation TLAuthenticatorRequest

- (nonnull instancetype)initWithServiceTwincode:(nullable TLTwincodeOutbound *)serviceTwincode version:(int)version attributes:(nullable NSArray<TLAttributeNameValue *> *)attributes {
    DDLogVerbose(@"%@ initWithServiceTwincode: %@ version: %d attributes: %@", LOG_TAG, serviceTwincode, version, attributes);

    self = [super init];
    if (self) {
        _serviceTwincode = serviceTwincode;
        _version = version;
        if (attributes) {
            _challengeSignature = [TLAuthenticatorProtocol getChallengeSignatureWithAttributes:attributes];
            _requestNonce = [TLAuthenticatorProtocol getRequestNonceWithAttributes:attributes];
            _requestTimestamp = [TLAuthenticatorProtocol getRequestTimestampWithAttributes:attributes];
            _deadline = [TLAuthenticatorProtocol getDeadlineWithAttributes:attributes];
        }
    }
    return self;
}

- (nonnull instancetype)initWithServiceTwincode:(nullable TLTwincodeOutbound *)serviceTwincode version:(int)version content:(nonnull TLRepositoryContent *)content {
    DDLogVerbose(@"%@ initWithServiceTwincode: %@ version: %d content: %@", LOG_TAG, serviceTwincode, version, content);

    self = [self initWithServiceTwincode:serviceTwincode version:version attributes:[content attributes]];
    if (self) {
        _repositoryContent = content;
    }
    return self;
}

- (nullable NSString *)serviceName {
    DDLogVerbose(@"%@ serviceName", LOG_TAG);

    return self.serviceTwincode ? self.serviceTwincode.name : nil;
}

- (BOOL)isExpired {
    DDLogVerbose(@"%@ isExpired", LOG_TAG);

    int64_t now = [[NSDate date] timeIntervalSince1970] * 1000;
    return self.deadline <= now || self.deadline >= now + [TLAuthenticatorProtocol MAX_DEADLINE];
}

- (BOOL)isValid {
    DDLogVerbose(@"%@ isValid", LOG_TAG);

    return self.serviceTwincode != nil && self.challengeSignature != nil && self.requestNonce != nil && self.requestTimestamp > 0
        && [TLJsonWebToken isSupportedVersion:self.version];
}

- (nonnull NSString *)requestId {
    DDLogVerbose(@"%@ requestId", LOG_TAG);

    TLRepositoryContent *content = self.repositoryContent;
    if (content) {
        return [NSString stringWithFormat:@"%@:%lld", [content.subject.objectId toString], content.id];
    }
    return @"?";
}

@end

//
// Implementation: TLAuthenticatorBindRequest
//

#undef LOG_TAG
#define LOG_TAG @"TLAuthenticatorBindRequest"

@implementation TLAuthenticatorBindRequest

- (nonnull instancetype)initWithInvitation:(nonnull TLInvitation *)invitation attributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes {
    DDLogVerbose(@"%@ initWithInvitation: %@ attributes: %@", LOG_TAG, invitation, attributes);

    self = [super initWithServiceTwincode:invitation.peerTwincodeOutbound version:[TLAuthenticatorProtocol getVersionWithAttributes:attributes] attributes:attributes];
    if (self) {
        _invitation = invitation;
        _servicePublicKey = [TLAuthenticatorProtocol getPublicKeyWithAttributes:attributes];
        _serviceTwincodeId = [TLAuthenticatorProtocol getServiceTwincodeIdWithAttributes:attributes];
    }
    return self;
}

- (nonnull instancetype)initWithInvitation:(nonnull TLInvitation *)invitation content:(nonnull TLRepositoryContent *)content {
    DDLogVerbose(@"%@ initWithInvitation: %@ content: %@", LOG_TAG, invitation, content);

    // The invocation attributes, including the identifier format `version`, were saved in the repository content.
    NSArray<TLAttributeNameValue *> *attributes = [content attributes];
    int version = attributes ? [TLAuthenticatorProtocol getVersionWithAttributes:attributes] : [TLJsonWebToken VERSION_CLEAR];
    self = [super initWithServiceTwincode:invitation.peerTwincodeOutbound version:version content:content];
    if (self) {
        _invitation = invitation;
        _servicePublicKey = attributes ? [TLAuthenticatorProtocol getPublicKeyWithAttributes:attributes] : nil;
        _serviceTwincodeId = attributes ? [TLAuthenticatorProtocol getServiceTwincodeIdWithAttributes:attributes] : nil;
    }
    return self;
}

- (nonnull NSUUID *)invitationId {
    DDLogVerbose(@"%@ invitationId", LOG_TAG);

    return self.invitation.uuid;
}

- (NSString *)description {

    return [NSString stringWithFormat:@"AuthenticatorBindRequest[%@ serviceTwincode=%@ version=%d requestTimestamp=%lld deadline=%lld]", [self requestId], self.serviceTwincode ? self.serviceTwincode.uuid : nil, self.version, self.requestTimestamp, self.deadline];
}

@end

//
// Implementation: TLAuthenticatorAuthRequest
//

#undef LOG_TAG
#define LOG_TAG @"TLAuthenticatorAuthRequest"

@implementation TLAuthenticatorAuthRequest

- (nonnull instancetype)initWithAuthenticator:(nonnull TLAuthenticator *)authenticator attributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes {
    DDLogVerbose(@"%@ initWithAuthenticator: %@ attributes: %@", LOG_TAG, authenticator, attributes);

    // The identifier format is the one recorded for the relation at bind time: it is not negotiated again.
    self = [super initWithServiceTwincode:authenticator.peerTwincodeOutbound version:[authenticator authVersion] attributes:attributes];
    if (self) {
        _authenticator = authenticator;
    }
    return self;
}

- (nonnull instancetype)initWithAuthenticator:(nonnull TLAuthenticator *)authenticator content:(nonnull TLRepositoryContent *)content {
    DDLogVerbose(@"%@ initWithAuthenticator: %@ content: %@", LOG_TAG, authenticator, content);

    self = [super initWithServiceTwincode:authenticator.peerTwincodeOutbound version:[authenticator authVersion] content:content];
    if (self) {
        _authenticator = authenticator;
    }
    return self;
}

- (NSString *)description {

    return [NSString stringWithFormat:@"AuthenticatorAuthRequest[%@ authenticator=%@ serviceTwincode=%@ version=%d requestTimestamp=%lld deadline=%lld]", [self requestId], self.authenticator.uuid, self.serviceTwincode ? self.serviceTwincode.uuid : nil, self.version, self.requestTimestamp, self.deadline];
}

@end
