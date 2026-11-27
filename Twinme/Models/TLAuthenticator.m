/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import <CocoaLumberjack.h>

#import <Twinlife/TLRepositoryService.h>
#import <Twinlife/TLTwincodeOutboundService.h>
#import <Twinlife/TLTwincodeInboundService.h>
#import <Twinlife/TLAttributeNameValue.h>

#import "TLAuthenticator.h"
#import "TLInvitation.h"
#import "TLSpace.h"
#import "TLSettings+Private.h"
#import "TLJsonWebToken.h"

#import "TLTwinmeContext.h"

#define TL_AUTHENTICATOR_SCHEMA_ID [[NSUUID alloc] initWithUUIDString:@"670c51a1-a68e-4d21-b108-e5c832b47c75"]
#define TL_AUTHENTICATOR_SCHEMA_VERSION 1

/// Property holding the identifier format version of the relation (see TLJsonWebToken), chosen by
/// the service with the `auth::invite` invocation and used for every later challenge and token.
/// Authenticators created before the property existed use format 1.
#define TL_AUTHENTICATOR_PROPERTY_AUTH_VERSION @"authVersion"

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

//
// Interface: TLAuthenticatorFactory ()
//

@interface TLAuthenticatorFactory : TLTwinmeObjectFactory <TLRepositoryObjectFactory>

@end

#undef LOG_TAG
#define LOG_TAG @"TLAuthenticator"

//
// Interface: TLAuthenticator ()
//

@interface TLAuthenticator ()

@property (nullable) TLCapabilities *peerCapabilities; // What the service accepts.

- (nonnull instancetype)initWithIdentifier:(nonnull TLDatabaseIdentifier*)identifier uuid:(nonnull NSUUID *)uuid creationDate:(int64_t)creationDate name:(nullable NSString *)name description:(nullable NSString *)description attributes:(nullable NSArray<TLAttributeNameValue *> *)attributes modificationDate:(int64_t)modificationDate;

- (void)updateWithName:(nullable NSString *)name description:(nullable NSString *)description attributes:(nullable NSArray<TLAttributeNameValue *> *)attributes modificationDate:(int64_t)modificationDate;

@end

//
// Implementation: TLAuthenticator
//

@implementation TLAuthenticator

static TLAuthenticatorFactory *factory;

+ (NSUUID *)SCHEMA_ID {

    return TL_AUTHENTICATOR_SCHEMA_ID;
}

+ (nonnull id<TLRepositoryObjectFactory>)FACTORY {

    if (!factory) {
        factory = [[TLAuthenticatorFactory alloc] initWithSchemaId:TL_AUTHENTICATOR_SCHEMA_ID schemaVersion:TL_AUTHENTICATOR_SCHEMA_VERSION ownerFactory:[TLSpace FACTORY] twincodeUsage:TL_REPOSITORY_OBJECT_FACTORY_USE_ALL];
    }
    return factory;
}

- (instancetype)initWithIdentifier:(nonnull TLDatabaseIdentifier*)identifier uuid:(nonnull NSUUID *)uuid creationDate:(int64_t)creationDate name:(nullable NSString *)name description:(nullable NSString *)description attributes:(nullable NSArray<TLAttributeNameValue *> *)attributes modificationDate:(int64_t)modificationDate {
    DDLogVerbose(@"%@ initWithIdentifier: %@ uuid: %@ creationDate: %lld name: %@ description: %@ attributes: %@ modificationDate: %lld", LOG_TAG, identifier, uuid, creationDate, name, description, attributes, modificationDate);

    self = [super initWithIdentifier:identifier uuid:uuid creationDate:creationDate modificationDate:modificationDate];
    if (self) {
        [self updateWithName:name description:description attributes:attributes modificationDate:modificationDate];
    }
    return self;
}

- (void)updateWithName:(nullable NSString *)name description:(nullable NSString *)description attributes:(nullable NSArray<TLAttributeNameValue *> *)attributes modificationDate:(int64_t)modificationDate {
    DDLogVerbose(@"%@ updateWithName: %@ description: %@ attributes: %@ modificationDate: %lld", LOG_TAG, name, description, attributes, modificationDate);

    @synchronized (self) {
        self.name = name ? name : @"";
        self.objectDescription = description ? description : @"";
        self.modificationDate = modificationDate;
        if (attributes) {
            for (TLAttributeNameValue *attribute in attributes) {
                if ([attribute.name isEqualToString:@"properties"] && [attribute isKindOfClass:[TLAttributeNameListValue class]]) {
                    [self updateWithAttributes:(NSArray<TLAttributeNameValue *> *) attribute.value];
                }
            }
        }
    }
}

- (nonnull NSArray<TLAttributeNameValue *> *)attributesWithAll:(BOOL)exportAll {
    DDLogVerbose(@"%@ attributesWithAll: %d", LOG_TAG, exportAll);

    NSString *name, *description;
    TLTwincodeInbound *twincodeInbound;
    TLTwincodeOutbound *twincodeOutbound;
    TLTwincodeOutbound *peerTwincodeOutbound;
    TLSpace *space;
    NSUUID *twincodeFactoryId;
    TLAttributeNameListValue *settings;
    @synchronized (self) {
        name = self.name;
        description = self.objectDescription;
        space = self.space;
        twincodeInbound = self.twincodeInbound;
        twincodeOutbound = self.twincodeOutbound;
        peerTwincodeOutbound = self.peerTwincodeOutbound;
        twincodeFactoryId = self.twincodeFactoryId;
        settings = [self exportProperties];
    }
    NSMutableArray *attributes = [NSMutableArray array];
    if (exportAll) {
        [self exportAttributes:attributes name:name description:description twincodeInbound:twincodeInbound twincodeOutbound:twincodeOutbound twincodeFactoryId:twincodeFactoryId space:space];

        if (peerTwincodeOutbound) {
            [attributes addObject:[[TLAttributeNameStringValue alloc] initWithName:@"privatePeerTwincodeOutboundId" stringValue:peerTwincodeOutbound.uuid.UUIDString]];
        }
    }
    if (settings) {
        [attributes addObject:settings];
    }
    return attributes;
}

- (BOOL)isValid {
    DDLogVerbose(@"%@ isValid", LOG_TAG);

    // The authenticator is valid if we have an identity twincode (inbound and outbound) and it has an associated space.
    // The authenticator will be deleted when this becomes invalid.
    return self.twincodeInbound && self.twincodeOutbound && self.space;
}

- (BOOL)canCreateP2P {
    DDLogVerbose(@"%@ canCreateP2P", LOG_TAG);

    return NO;
}

- (void)setOwner:(nullable id<TLRepositoryObject>)owner {
    DDLogVerbose(@"%@ setOwner: %@", LOG_TAG, owner);

    // Called when an object is loaded from the database and linked to its owner.
    if ([(NSObject *) owner isKindOfClass:[TLSpace class]]) {
        self.space = (TLSpace *) owner;
    }
}

- (nullable id<TLRepositoryObject>)owner {

    // The authenticator owner is the Space instance!
    return self.space;
}

- (void)setPeerTwincodeOutbound:(nullable TLTwincodeOutbound *)peerTwincodeOutbound {
    DDLogVerbose(@"%@ setPeerTwincodeOutbound: %@", LOG_TAG, peerTwincodeOutbound);

    @synchronized(self) {
        [super setPeerTwincodeOutbound:peerTwincodeOutbound];
        if (peerTwincodeOutbound) {
            NSString *capabilities = [peerTwincodeOutbound capabilities];
            if (capabilities) {
                self.peerCapabilities = [[TLCapabilities alloc] initWithCapabilities:capabilities];
            } else {
                self.peerCapabilities = nil;
            }
        } else {
            self.peerCapabilities = nil;
        }
    }
}

- (nullable TLImageId *)avatarId {

    @synchronized (self) {
        return self.peerTwincodeOutbound ? self.peerTwincodeOutbound.avatarId : nil;
    }
}

- (nonnull TLCapabilities *)capabilities {

    @synchronized (self) {
        return self.peerCapabilities != nil ? self.peerCapabilities : [[TLCapabilities alloc] init];
    }
}

- (nullable NSUUID *)spaceId {

    @synchronized (self) {
        return self.space ? self.space.uuid : nil;
    }
}

- (void)setIdentityWithInvitation:(nonnull TLInvitation *)invitation {
    DDLogVerbose(@"%@ setIdentityWithInvitation: %@", LOG_TAG, invitation);

    @synchronized (self) {
        self.twincodeInbound = invitation.twincodeInbound;
        self.twincodeOutbound = invitation.twincodeOutbound;
        self.twincodeFactoryId = invitation.twincodeFactoryId;
    }
}

- (int)authVersion {
    DDLogVerbose(@"%@ authVersion", LOG_TAG);

    @synchronized (self) {
        return (int)[self getNumberWithName:TL_AUTHENTICATOR_PROPERTY_AUTH_VERSION defaultValue:[TLJsonWebToken VERSION_CLEAR]];
    }
}

- (void)setAuthVersion:(int)version {
    DDLogVerbose(@"%@ setAuthVersion: %d", LOG_TAG, version);

    @synchronized (self) {
        if (!self.properties) {
            self.properties = [[NSMutableDictionary alloc] init];
        }
        self.properties[TL_AUTHENTICATOR_PROPERTY_AUTH_VERSION] = [NSString stringWithFormat:@"%d", version];
    }
}

- (NSString *)description {

    NSMutableString* string = [NSMutableString stringWithCapacity:1024];
    [string appendFormat:@"Authenticator[%@ %@", self.databaseId, self.uuid];
#if defined(DEBUG) && DEBUG == 1
    [string appendFormat:@" name=%@", self.name];
#endif
    [string appendFormat:@" peerTwincodeOutbound=%@", self.peerTwincodeOutbound];
    [string appendFormat:@" twincodeFactoryId=%@", self.twincodeFactoryId];
    [string appendFormat:@" twincodeInbound=%@", self.twincodeInbound];
    [string appendFormat:@" twincodeOutbound=%@", self.twincodeOutbound];
    [string appendFormat:@" authVersion=%d", [self authVersion]];
    [string appendFormat:@" capabilities=%@", self.peerCapabilities];
    [string appendFormat:@" space=%@]", self.space];
    return string;
}

@end

#undef LOG_TAG
#define LOG_TAG @"TLAuthenticatorFactory"

//
// Implementation: TLAuthenticatorFactory
//

@implementation TLAuthenticatorFactory

- (nonnull id<TLRepositoryObject>)createObjectWithId:(nonnull TLDatabaseIdentifier *)identifier uuid:(nonnull NSUUID *)uuid creationDate:(int64_t)creationDate name:(nullable NSString *)name description:(nullable NSString *)description attributes:(nullable NSArray<TLAttributeNameValue *> *)attributes modificationDate:(int64_t)modificationDate {

    return [[TLAuthenticator alloc] initWithIdentifier:identifier uuid:uuid creationDate:creationDate name:name description:description attributes:attributes modificationDate:modificationDate];
}

- (void)loadObjectWithObject:(nonnull id<TLRepositoryObject>)object name:(nullable NSString *)name description:(nullable NSString *)description attributes:(nullable NSArray<TLAttributeNameValue *> *)attributes modificationDate:(int64_t)modificationDate {

    if ([object isKindOfClass:[TLAuthenticator class]]) {
        [(TLAuthenticator *)object updateWithName:name description:description attributes:attributes modificationDate:modificationDate];
    }
}

- (nonnull id<TLRepositoryObject>)importObjectWithId:(nonnull TLDatabaseIdentifier *)identifier importService:(nonnull id<TLRepositoryImportService>)importService uuid:(nonnull NSUUID *)uuid key:(nullable NSUUID *)key creationDate:(int64_t)creationDate attributes:(nullable NSArray<TLAttributeNameValue *> *)attributes {

    NSString *objectName = nil, *objectDescription = nil;
    NSUUID *twincodeInboundId = key, *twincodeOutboundId = nil, *twincodeFactoryId = nil, *peerTwincodeOutboundId = nil, *spaceId = nil;
    for (TLAttributeNameValue *attribute in attributes) {
        NSString *name = attribute.name;
        if ([name isEqualToString:@"name"] && [attribute isKindOfClass:[TLAttributeNameStringValue class]]) {
            objectName = (NSString *) attribute.value;
        } else if ([name isEqualToString:@"description"] && [attribute isKindOfClass:[TLAttributeNameStringValue class]]) {
            objectDescription = (NSString *) attribute.value;
        } else if ([name isEqualToString:@"privatePeerTwincodeOutboundId"] && [attribute isKindOfClass:[TLAttributeNameStringValue class]]) {
            NSString *value = (NSString *) [(TLAttributeNameStringValue *)attribute value];
            peerTwincodeOutboundId = [[NSUUID alloc] initWithUUIDString:value];
        } else if ([name isEqualToString:@"spaceId"] && [attribute isKindOfClass:[TLAttributeNameStringValue class]]) {
            NSString *value = (NSString *) [(TLAttributeNameStringValue *)attribute value];
            spaceId = [[NSUUID alloc] initWithUUIDString:value];
        } else if ([name isEqualToString:@"twincodeInboundId"] && [attribute isKindOfClass:[TLAttributeNameStringValue class]]) {
            NSString *value = (NSString *) [(TLAttributeNameStringValue *)attribute value];
            twincodeInboundId = [[NSUUID alloc] initWithUUIDString:value];
        } else if ([name isEqualToString:@"twincodeOutboundId"] && [attribute isKindOfClass:[TLAttributeNameStringValue class]]) {
            NSString *value = (NSString *) [(TLAttributeNameStringValue *)attribute value];
            twincodeOutboundId = [[NSUUID alloc] initWithUUIDString:value];
        } else if ([name isEqualToString:@"twincodeFactoryId"] && [attribute isKindOfClass:[TLAttributeNameStringValue class]]) {
            NSString *value = (NSString *) [(TLAttributeNameStringValue *)attribute value];
            twincodeFactoryId = [[NSUUID alloc] initWithUUIDString:value];
        }
    }

    // 7 attributes: name, description, twincodeInboundId, twincodeFactoryId, twincodeOutboundId, privatePeerTwincodeOutboundId
    // spaceId are mapped to repository columns and they are dropped.
    TLAuthenticator *authenticator = [[TLAuthenticator alloc] initWithIdentifier:identifier uuid:uuid creationDate:creationDate name:objectName description:objectDescription attributes:attributes modificationDate:creationDate];
    [importService importWithObject:authenticator twincodeFactoryId:twincodeFactoryId twincodeInboundId:twincodeInboundId twincodeOutboundId:twincodeOutboundId peerTwincodeOutboundId:peerTwincodeOutboundId ownerId:spaceId];
    return authenticator;
}

- (void)syncObjectWithTwinlifeContext:(nonnull TLTwinlifeContext *)twinlifeContext object:(nonnull id<TLRepositoryObject>)object withBlock:(nonnull void (^)(TLBaseServiceErrorCode status, _Nullable id<TLRepositoryObject>))block {
    DDLogVerbose(@"%@ syncObjectWithTwinlifeContext: %@ object: %@", LOG_TAG, twinlifeContext, object);

    if (![object isKindOfClass:[TLAuthenticator class]]) {
        DDLogError(@"%@ object is not a TLAuthenticator: %@", LOG_TAG, object);
        block(TLBaseServiceErrorCodeBadRequest, object);
        return;
    }

    TLAuthenticator *authenticator = (TLAuthenticator *)object;

    if (![twinlifeContext isKindOfClass:[TLTwinmeContext class]]) {
        DDLogError(@"%@ twinlifeContext is not a TLTwinmeContext: %@", LOG_TAG, twinlifeContext);
        block(TLBaseServiceErrorCodeLibraryError, object);
        return;
    }

    TLTwinmeContext *twinmeContext = (TLTwinmeContext *)twinlifeContext;

    if (!authenticator.twincodeOutbound) {
        DDLogError(@"%@ Authenticator has no twincode outbound: %@", LOG_TAG, authenticator);
        block(TLBaseServiceErrorCodeBadRequest, object);
        return;
    }

    if (!authenticator.peerTwincodeOutbound) {
        DDLogWarn(@"%@ Authenticator has no peer twincode outbound, the relation was revoked by the peer: %@", LOG_TAG, authenticator);
        // Return SUCCESS as this is most likely a false positive.
        block(TLBaseServiceErrorCodeSuccess, object);
        return;
    }

    [[twinmeContext getTwincodeOutboundService] updateTwincodeWithTwincode:authenticator.twincodeOutbound attributes:[authenticator.twincodeOutbound getAttributes] deleteAttributeNames:nil withBlock:^(TLBaseServiceErrorCode errorCode, TLTwincodeOutbound * _Nullable twincodeOutbound) {
        if (errorCode == TLBaseServiceErrorCodeItemNotFound || errorCode == TLBaseServiceErrorCodeExpired) {
            DDLogError(@"%@ Authenticator's Twincode not found, deleting from local database: %@", LOG_TAG, authenticator);
            [twinmeContext deleteAuthenticatorWithRequestId:-1L authenticator:authenticator];

            block(TLBaseServiceErrorCodeItemNotFound, object);
            return;
        } else if (errorCode != TLBaseServiceErrorCodeSuccess) {
            DDLogError(@"%@ Error updating twincode: %d for authenticator %@", LOG_TAG, errorCode, authenticator);
            block(errorCode, object);
            return;
        }

        block(TLBaseServiceErrorCodeSuccess, object);
    }];
}

- (void)deleteObjectWithTwinlifeContext:(nonnull TLTwinlifeContext *)twinlifeContext object:(nonnull id<TLRepositoryObject>)object withBlock:(nonnull void (^)(TLBaseServiceErrorCode status, _Nullable id<TLRepositoryObject>))block {
    DDLogVerbose(@"%@ deleteObjectWithTwinlifeContext: %@ object: %@", LOG_TAG, twinlifeContext, object);

    if (![object isKindOfClass:[TLAuthenticator class]]) {
        DDLogError(@"%@ object is not a TLAuthenticator: %@", LOG_TAG, object);
        block(TLBaseServiceErrorCodeBadRequest, object);
        return;
    }

    TLAuthenticator *authenticator = (TLAuthenticator *)object;

    if (![twinlifeContext isKindOfClass:[TLTwinmeContext class]]) {
        DDLogError(@"%@ twinlifeContext is not a TLTwinmeContext: %@", LOG_TAG, twinlifeContext);
        block(TLBaseServiceErrorCodeLibraryError, object);
        return;
    }

    TLTwinmeContext *twinmeContext = (TLTwinmeContext *)twinlifeContext;

    [twinmeContext deleteAuthenticatorWithRequestId:-1L authenticator:authenticator];

    block(TLBaseServiceErrorCodeSuccess, object);
}

@end
