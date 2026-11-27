/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import <CocoaLumberjack.h>
#import <CommonCrypto/CommonDigest.h>

#import <Twinlife/TLCryptoService.h>
#import <Twinlife/TLTwincodeOutboundService.h>

#import "TLJsonWebToken.h"

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

#define JSON_WEB_TOKEN_TOKEN_TYPE          @"twinlife-auth+jwt"
#define JSON_WEB_TOKEN_ALGORITHM           @"EdDSA"
#define JSON_WEB_TOKEN_CHALLENGE_TYPE      @"twinlife-auth-challenge"
#define JSON_WEB_TOKEN_CHALLENGE_PREFIX    @"twinlife-auth-challenge/v1"
#define JSON_WEB_TOKEN_CHALLENGE_ALGORITHM @"Ed25519/twinlife-auth-challenge/v1"
#define JSON_WEB_TOKEN_ID_PREFIX           @"twinlife-auth-id/v1"
#define JSON_WEB_TOKEN_ID_ALGORITHM        @"sha256/twinlife-auth-id/v1"

// Format 1: the twincode ids are in clear in the challenge and the token (deprecated).
static const int JSON_WEB_TOKEN_VERSION_CLEAR = 1;
// Format 2: the twincode ids are replaced by their domain-separated SHA-256 digest.
static const int JSON_WEB_TOKEN_VERSION_HASHED = 2;
static const int JSON_WEB_TOKEN_KEY_INDEX = 1;
static const int64_t JSON_WEB_TOKEN_DEFAULT_VALIDITY = 180; // seconds

//
// Interface: TLJsonWebToken ()
//

@interface TLJsonWebToken ()

+ (BOOL)canonicalizeWithValue:(nullable id)value builder:(nonnull NSMutableString *)builder;

+ (void)quoteWithString:(nonnull NSString *)value builder:(nonnull NSMutableString *)builder;

+ (nullable NSString *)encodeWithObject:(nonnull NSDictionary<NSString *, id> *)object;

@end

//
// Implementation: TLJsonWebToken
//

#undef LOG_TAG
#define LOG_TAG @"TLJsonWebToken"

@implementation TLJsonWebToken

+ (nonnull NSString *)TOKEN_TYPE {

    return JSON_WEB_TOKEN_TOKEN_TYPE;
}

+ (nonnull NSString *)ALGORITHM {

    return JSON_WEB_TOKEN_ALGORITHM;
}

+ (nonnull NSString *)CHALLENGE_TYPE {

    return JSON_WEB_TOKEN_CHALLENGE_TYPE;
}

+ (nonnull NSString *)CHALLENGE_PREFIX {

    return JSON_WEB_TOKEN_CHALLENGE_PREFIX;
}

+ (nonnull NSString *)CHALLENGE_ALGORITHM {

    return JSON_WEB_TOKEN_CHALLENGE_ALGORITHM;
}

+ (int)KEY_INDEX {

    return JSON_WEB_TOKEN_KEY_INDEX;
}

+ (int)VERSION_CLEAR {

    return JSON_WEB_TOKEN_VERSION_CLEAR;
}

+ (int)VERSION_HASHED {

    return JSON_WEB_TOKEN_VERSION_HASHED;
}

+ (nonnull NSString *)ID_PREFIX {

    return JSON_WEB_TOKEN_ID_PREFIX;
}

+ (nonnull NSString *)ID_ALGORITHM {

    return JSON_WEB_TOKEN_ID_ALGORITHM;
}

+ (int64_t)DEFAULT_VALIDITY {

    return JSON_WEB_TOKEN_DEFAULT_VALIDITY;
}

+ (nonnull NSString *)stringWithUUID:(nonnull NSUUID *)uuid {

    // The services and the Java implementation use the lower case representation.
    return [uuid.UUIDString lowercaseString];
}

+ (BOOL)isSupportedVersion:(int)version {

    return version == JSON_WEB_TOKEN_VERSION_CLEAR || version == JSON_WEB_TOKEN_VERSION_HASHED;
}

+ (nullable NSString *)identifierWithVersion:(int)version twincodeId:(nonnull NSUUID *)twincodeId {
    DDLogVerbose(@"%@ identifierWithVersion: %d twincodeId: %@", LOG_TAG, version, twincodeId);

    if (version == JSON_WEB_TOKEN_VERSION_CLEAR) {
        return [TLJsonWebToken stringWithUUID:twincodeId];
    }
    if (version != JSON_WEB_TOKEN_VERSION_HASHED) {
        DDLogError(@"%@ identifierWithVersion: unsupported identifier format %d", LOG_TAG, version);
        return nil;
    }

    // base64url(SHA-256("twinlife-auth-id/v1" || 0x00 || uuid-bytes)): the uuid is given by its 16 raw bytes
    // in network order (most significant 64 bits first), never its textual form.
    NSData *prefix = [JSON_WEB_TOKEN_ID_PREFIX dataUsingEncoding:NSASCIIStringEncoding];
    const uint8_t separator = 0;
    uuid_t uuidBytes;
    [twincodeId getUUIDBytes:uuidBytes];

    NSMutableData *content = [[NSMutableData alloc] initWithCapacity:prefix.length + 1 + sizeof(uuidBytes)];
    [content appendData:prefix];
    [content appendBytes:&separator length:1];
    [content appendBytes:uuidBytes length:sizeof(uuidBytes)];

    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(content.bytes, (CC_LONG)content.length, digest);
    return [TLJsonWebToken encodeBase64URLWithData:[NSData dataWithBytes:digest length:CC_SHA256_DIGEST_LENGTH]];
}

+ (nullable NSDictionary<NSString *, id> *)createChallengeWithVersion:(int)version audienceTwincodeId:(nonnull NSUUID *)audienceTwincodeId issuerTwincodeId:(nonnull NSUUID *)issuerTwincodeId deviceTwincodeId:(nonnull NSUUID *)deviceTwincodeId nonce:(nonnull NSString *)nonce purpose:(nonnull NSString *)purpose statement:(nullable NSString *)statement now:(int64_t)now {
    DDLogVerbose(@"%@ createChallengeWithVersion: %d audienceTwincodeId: %@ issuerTwincodeId: %@ deviceTwincodeId: %@ purpose: %@", LOG_TAG, version, audienceTwincodeId, issuerTwincodeId, deviceTwincodeId, purpose);

    NSString *audience = [TLJsonWebToken identifierWithVersion:version twincodeId:audienceTwincodeId];
    NSString *issuer = [TLJsonWebToken identifierWithVersion:version twincodeId:issuerTwincodeId];
    NSString *subject = [TLJsonWebToken identifierWithVersion:version twincodeId:deviceTwincodeId];
    if (!audience || !issuer || !subject) {
        return nil;
    }

    NSMutableDictionary<NSString *, id> *challenge = [[NSMutableDictionary alloc] init];
    challenge[@"v"] = [NSNumber numberWithInt:version];
    challenge[@"type"] = JSON_WEB_TOKEN_CHALLENGE_TYPE;
    challenge[@"aud"] = audience;
    challenge[@"iss"] = issuer;
    challenge[@"sub"] = subject;
    challenge[@"iat"] = [NSNumber numberWithLongLong:now];
    challenge[@"nonce"] = nonce;
    challenge[@"purpose"] = purpose;
    if (statement) {
        challenge[@"statement"] = statement;
    }
    return challenge;
}

+ (nullable NSData *)challengeContentWithChallenge:(nonnull NSDictionary<NSString *, id> *)challenge {
    DDLogVerbose(@"%@ challengeContentWithChallenge: %@", LOG_TAG, challenge);

    NSString *canonical = [TLJsonWebToken canonicalizeWithValue:challenge];
    if (!canonical) {
        return nil;
    }

    NSData *prefix = [JSON_WEB_TOKEN_CHALLENGE_PREFIX dataUsingEncoding:NSASCIIStringEncoding];
    NSData *content = [canonical dataUsingEncoding:NSUTF8StringEncoding];
    if (!prefix || !content) {
        return nil;
    }

    const uint8_t separator = 0;
    NSMutableData *data = [[NSMutableData alloc] initWithCapacity:prefix.length + 1 + content.length];
    [data appendData:prefix];
    [data appendBytes:&separator length:1];
    [data appendData:content];
    return data;
}

+ (nullable NSString *)signChallengeWithCryptoService:(nonnull TLCryptoService *)cryptoService twincode:(nonnull TLTwincodeOutbound *)twincode challenge:(nonnull NSDictionary<NSString *, id> *)challenge {
    DDLogVerbose(@"%@ signChallengeWithCryptoService: %@ twincode: %@", LOG_TAG, cryptoService, twincode);

    NSData *content = [TLJsonWebToken challengeContentWithChallenge:challenge];
    if (!content) {
        DDLogError(@"%@ signChallengeWithCryptoService: cannot canonicalize the challenge %@", LOG_TAG, challenge);
        return nil;
    }

    NSData *signature = [cryptoService signRawWithTwincode:twincode content:content];
    return signature ? [TLJsonWebToken encodeBase64URLWithData:signature] : nil;
}

+ (TLBaseServiceErrorCode)verifyChallengeWithCryptoService:(nonnull TLCryptoService *)cryptoService publicKey:(nonnull TLPublicKeyData *)publicKey challenge:(nonnull NSDictionary<NSString *, id> *)challenge signature:(nonnull NSString *)signature {
    DDLogVerbose(@"%@ verifyChallengeWithCryptoService: %@ publicKey: %@", LOG_TAG, cryptoService, publicKey);

    NSData *rawSignature = [TLJsonWebToken decodeBase64URLWithString:signature];
    if (!rawSignature) {
        return TLBaseServiceErrorCodeBadSignatureFormat;
    }

    NSData *content = [TLJsonWebToken challengeContentWithChallenge:challenge];
    if (!content) {
        DDLogError(@"%@ verifyChallengeWithCryptoService: cannot canonicalize the challenge %@", LOG_TAG, challenge);
        return TLBaseServiceErrorCodeLibraryError;
    }

    return [cryptoService verifyRawWithPublicKey:publicKey content:content signature:rawSignature];
}

+ (nullable NSString *)createWithCryptoService:(nonnull TLCryptoService *)cryptoService deviceTwincode:(nonnull TLTwincodeOutbound *)deviceTwincode version:(int)version serviceTwincodeId:(nonnull NSUUID *)serviceTwincodeId nonce:(nonnull NSString *)nonce challenge:(nonnull NSDictionary<NSString *, id> *)challenge challengeSignature:(nonnull NSString *)challengeSignature approved:(BOOL)approved now:(int64_t)now {
    DDLogVerbose(@"%@ createWithCryptoService: %@ deviceTwincode: %@ version: %d serviceTwincodeId: %@", LOG_TAG, cryptoService, deviceTwincode, version, serviceTwincodeId);

    // The subject is always the device: the service maps it to its account with the pairing record.
    NSString *deviceIdentifier = [TLJsonWebToken identifierWithVersion:version twincodeId:deviceTwincode.uuid];
    NSString *serviceIdentifier = [TLJsonWebToken identifierWithVersion:version twincodeId:serviceTwincodeId];
    if (!deviceIdentifier || !serviceIdentifier) {
        return nil;
    }

    TLPublicKeyData *publicKeyData = [cryptoService getRawPublicKeyWithTwincode:deviceTwincode];
    NSData *publicKey = publicKeyData ? [publicKeyData publicKey] : nil;
    if (!publicKey) {
        return nil;
    }

    NSString *keyId = [NSString stringWithFormat:@"%@#%d", deviceIdentifier, JSON_WEB_TOKEN_KEY_INDEX];

    NSMutableDictionary<NSString *, id> *header = [[NSMutableDictionary alloc] init];
    header[@"alg"] = JSON_WEB_TOKEN_ALGORITHM;
    header[@"typ"] = JSON_WEB_TOKEN_TOKEN_TYPE;
    header[@"kid"] = keyId;

    NSMutableDictionary<NSString *, id> *jwk = [[NSMutableDictionary alloc] init];
    jwk[@"kty"] = @"OKP";
    jwk[@"crv"] = @"Ed25519";
    jwk[@"kid"] = keyId;
    jwk[@"x"] = [TLJsonWebToken encodeBase64URLWithData:publicKey];

    NSMutableDictionary<NSString *, id> *confirmation = [[NSMutableDictionary alloc] init];
    confirmation[@"jwk"] = jwk;

    NSMutableDictionary<NSString *, id> *payload = [[NSMutableDictionary alloc] init];
    payload[@"iss"] = deviceIdentifier;
    payload[@"sub"] = deviceIdentifier;
    payload[@"aud"] = serviceIdentifier;
    payload[@"iat"] = [NSNumber numberWithLongLong:now];
    payload[@"nbf"] = [NSNumber numberWithLongLong:now];
    payload[@"exp"] = [NSNumber numberWithLongLong:now + JSON_WEB_TOKEN_DEFAULT_VALIDITY];
    payload[@"jti"] = [TLJsonWebToken stringWithUUID:[NSUUID UUID]];
    payload[@"nonce"] = nonce;
    payload[@"twinlife:challenge"] = challenge;
    payload[@"twinlife:challenge_sig"] = challengeSignature;
    payload[@"twinlife:challenge_alg"] = JSON_WEB_TOKEN_CHALLENGE_ALGORITHM;
    if (version == JSON_WEB_TOKEN_VERSION_HASHED) {
        payload[@"twinlife:id_alg"] = JSON_WEB_TOKEN_ID_ALGORITHM;
    }
    payload[@"twinlife:approved"] = [NSNumber numberWithBool:approved];
    payload[@"cnf"] = confirmation;

    NSString *encodedHeader = [TLJsonWebToken encodeWithObject:header];
    NSString *encodedPayload = [TLJsonWebToken encodeWithObject:payload];
    if (!encodedHeader || !encodedPayload) {
        DDLogError(@"%@ createWithCryptoService: cannot canonicalize the token", LOG_TAG);
        return nil;
    }

    NSString *signingInput = [NSString stringWithFormat:@"%@.%@", encodedHeader, encodedPayload];
    NSData *signingData = [signingInput dataUsingEncoding:NSASCIIStringEncoding];
    if (!signingData) {
        return nil;
    }
    NSData *signature = [cryptoService signRawWithTwincode:deviceTwincode content:signingData];
    if (!signature) {
        return nil;
    }
    return [NSString stringWithFormat:@"%@.%@", signingInput, [TLJsonWebToken encodeBase64URLWithData:signature]];
}

+ (nullable NSString *)canonicalizeWithValue:(nullable id)value {
    DDLogVerbose(@"%@ canonicalizeWithValue: %@", LOG_TAG, value);

    NSMutableString *builder = [[NSMutableString alloc] init];
    if (![TLJsonWebToken canonicalizeWithValue:value builder:builder]) {
        return nil;
    }
    return builder;
}

+ (nonnull NSString *)encodeBase64URLWithData:(nonnull NSData *)data {
    DDLogVerbose(@"%@ encodeBase64URLWithData: %@", LOG_TAG, data);

    NSString *string = [data base64EncodedStringWithOptions:0];
    string = [string stringByReplacingOccurrencesOfString:@"+" withString:@"-"];
    string = [string stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
    string = [string stringByReplacingOccurrencesOfString:@"=" withString:@""];
    return string;
}

+ (nullable NSData *)decodeBase64URLWithString:(nonnull NSString *)string {
    DDLogVerbose(@"%@ decodeBase64URLWithString: %@", LOG_TAG, string);

    // iOS does not have a Base64 URL decoding, change - into + and _ into / and restore the padding.
    NSMutableString *value = [[NSMutableString alloc] initWithString:string];
    [value replaceOccurrencesOfString:@"-" withString:@"+" options:NSLiteralSearch range:NSMakeRange(0, value.length)];
    [value replaceOccurrencesOfString:@"_" withString:@"/" options:NSLiteralSearch range:NSMakeRange(0, value.length)];
    NSUInteger padding = (4 - (value.length % 4)) % 4;
    for (NSUInteger i = 0; i < padding; i++) {
        [value appendString:@"="];
    }
    return [[NSData alloc] initWithBase64EncodedString:value options:0];
}

#pragma mark - Private methods

+ (nullable NSString *)encodeWithObject:(nonnull NSDictionary<NSString *, id> *)object {
    DDLogVerbose(@"%@ encodeWithObject: %@", LOG_TAG, object);

    NSString *canonical = [TLJsonWebToken canonicalizeWithValue:object];
    if (!canonical) {
        return nil;
    }
    NSData *data = [canonical dataUsingEncoding:NSUTF8StringEncoding];
    return data ? [TLJsonWebToken encodeBase64URLWithData:data] : nil;
}

+ (BOOL)canonicalizeWithValue:(nullable id)value builder:(nonnull NSMutableString *)builder {

    if (!value || value == [NSNull null]) {
        [builder appendString:@"null"];
        return YES;
    }

    if ([value isKindOfClass:[NSDictionary class]]) {
        NSDictionary<NSString *, id> *object = (NSDictionary<NSString *, id> *)value;

        // RFC 8785 orders the keys on their UTF-16 code units.
        NSArray<NSString *> *keys = [object.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *key1, NSString *key2) {
            return [key1 compare:key2 options:NSLiteralSearch];
        }];

        [builder appendString:@"{"];
        BOOL first = YES;
        for (NSString *key in keys) {
            if (![key isKindOfClass:[NSString class]]) {
                return NO;
            }
            if (!first) {
                [builder appendString:@","];
            }
            first = NO;
            [TLJsonWebToken quoteWithString:key builder:builder];
            [builder appendString:@":"];
            if (![TLJsonWebToken canonicalizeWithValue:object[key] builder:builder]) {
                return NO;
            }
        }
        [builder appendString:@"}"];
        return YES;
    }

    if ([value isKindOfClass:[NSArray class]]) {
        NSArray *array = (NSArray *)value;
        [builder appendString:@"["];
        BOOL first = YES;
        for (id item in array) {
            if (!first) {
                [builder appendString:@","];
            }
            first = NO;
            if (![TLJsonWebToken canonicalizeWithValue:item builder:builder]) {
                return NO;
            }
        }
        [builder appendString:@"]"];
        return YES;
    }

    if ([value isKindOfClass:[NSString class]]) {
        [TLJsonWebToken quoteWithString:(NSString *)value builder:builder];
        return YES;
    }

    if ([value isKindOfClass:[NSNumber class]]) {
        NSNumber *number = (NSNumber *)value;

        // A boolean is a CFBoolean instance: it must not be written as a number.
        if (CFGetTypeID((__bridge CFTypeRef)number) == CFBooleanGetTypeID()) {
            [builder appendString:number.boolValue ? @"true" : @"false"];
            return YES;
        }

        const char *type = number.objCType;
        if (strcmp(type, @encode(double)) == 0 || strcmp(type, @encode(float)) == 0) {
            double doubleValue = number.doubleValue;
            if (isnan(doubleValue) || isinf(doubleValue) || doubleValue != rint(doubleValue)) {
                DDLogError(@"%@ unsupported number for canonical JSON: %@", LOG_TAG, number);
                return NO;
            }
            [builder appendFormat:@"%lld", (long long)doubleValue];
            return YES;
        }
        [builder appendFormat:@"%lld", number.longLongValue];
        return YES;
    }

    DDLogError(@"%@ unsupported value for canonical JSON: %@", LOG_TAG, [value class]);
    return NO;
}

+ (void)quoteWithString:(nonnull NSString *)value builder:(nonnull NSMutableString *)builder {

    static const char hexDigits[] = "0123456789abcdef";

    [builder appendString:@"\""];
    NSUInteger length = value.length;
    for (NSUInteger i = 0; i < length; i++) {
        unichar c = [value characterAtIndex:i];
        switch (c) {
            case '"':
                [builder appendString:@"\\\""];
                break;

            case '\\':
                [builder appendString:@"\\\\"];
                break;

            case '\b':
                [builder appendString:@"\\b"];
                break;

            case '\f':
                [builder appendString:@"\\f"];
                break;

            case '\n':
                [builder appendString:@"\\n"];
                break;

            case '\r':
                [builder appendString:@"\\r"];
                break;

            case '\t':
                [builder appendString:@"\\t"];
                break;

            default:
                if (c < 0x20) {
                    [builder appendFormat:@"\\u00%c%c", hexDigits[(c >> 4) & 0xf], hexDigits[c & 0xf]];
                } else {
                    [builder appendFormat:@"%C", c];
                }
                break;
        }
    }
    [builder appendString:@"\""];
}

@end
