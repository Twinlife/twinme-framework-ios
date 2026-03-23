/*
 *  Copyright (c) 2014-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Shiyi Gu (Shiyi.Gu@twinlife-systems.com)
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Leiqiang Zhong (Leiqiang.Zhong@twinlife-systems.com)
 *   Julien Poumarat (Julien.Poumarat@twinlife-systems.com)
 *   Chedi Baccari (Chedi.Baccari@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import <CocoaLumberjack.h>

#import <Twinlife/TLTwinlife.h>
#import <Twinlife/TLTwinlifeContext.h>
#import <Twinlife/TLTwinlifeContext+Protected.h>
#import <Twinlife/TLTwincodeOutboundService.h>
#import <Twinlife/TLTwincodeInboundService.h>
#import <Twinlife/TLAccountMigrationService.h>
#import <Twinlife/TLFilter.h>
#import <Twinlife/TLAttributeNameValue.h>
#import <Twinlife/TLRepositoryService.h>
#import <Twinlife/TLImageService.h>
#import <Twinlife/TLQueue.h>
#import <Twinlife/TLFilter.h>
#import <Twinlife/TLConfigIdentifier.h>

#import "TLTwinmeContextImpl.h"
#import "TLTwinmeAttributes.h"
#import "TLRelationOrchestrator.h"

#import "TLPairProtocol.h"
#import "TLPairInviteInvocation.h"
#import "TLPairBindInvocation.h"
#import "TLPairUnbindInvocation.h"
#import "TLPairRefreshInvocation.h"

#import "TLCreateContactPhase2Executor.h"
#import "TLBindContactExecutor.h"
#import "TLBindAccountMigrationExecutor.h"
#import "TLProcessInvocationExecutor.h"
#import "TLRefreshObjectExecutor.h"
#import "TLGroupRegisteredExecutor.h"   // Legacy engines
#import "TLGroupRegisteredInvocation.h" // Legacy engines

#import "TLProfile.h"
#import "TLSpace.h"
#import "TLSpaceSettings.h"
#import "TLContact.h"
#import "TLGroup.h"
#import "TLOriginator.h"
#import "TLGroupMember.h"
#import "TLInvitation.h"
#import "TLInvocation.h"
#import "TLInvitation.h"
#import "TLCallReceiver.h"
#import "TLAccountMigration.h"

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

//
// Interface: TLRelationOrchestrator ()
//

@interface TLRelationOrchestrator ()<TLTwincodeOutboundServiceDelegate, TLRepositoryServiceDelegate>

@property (readonly, nonnull) TLTwinmeContext *twinmeContext;
@property (weak, nullable) TLTwinlife *twinlife;

- (void)onProcessInvocation:(nonnull TLInvocation *)invocation;

- (TLBaseServiceErrorCode)onInvokeTwincodeWithInvocation:(nonnull TLTwincodeInvocation *)invocation;

- (void)onRefreshTwincodeWithTwincode:(nonnull TLTwincodeOutbound *)twincodeOutbound updatedAttributes:(nonnull NSArray<TLAttributeNameValue *> *)updatedAttributes;

@end

//
// Implementation: TLRelationOrchestrator
//

#undef LOG_TAG
#define LOG_TAG @"TLRelationOrchestrator"

@implementation TLRelationOrchestrator

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext {
    
    self = [super init];
    if (self) {
        _twinmeContext = twinmeContext;
    }
    return self;
}

- (void)onTwinlifeReady {
    DDLogVerbose(@"%@ onTwinlifeReady", LOG_TAG);

    self.twinlife = self.twinmeContext.twinlife;
    [[self.twinlife getTwincodeOutboundService] addDelegate:self];

    TLTwincodeInvocationListener invocationListener = ^TLBaseServiceErrorCode(TLTwincodeInvocation *invocation) {
        return [self onInvokeTwincodeWithInvocation:invocation];
    };
    TLTwincodeInboundService *twincodeInboundService = [self.twinlife getTwincodeInboundService];
    [twincodeInboundService addListenerWithAction:[TLPairProtocol ACTION_PAIR_INVITE] listener:invocationListener];
    [twincodeInboundService addListenerWithAction:[TLPairProtocol ACTION_PAIR_BIND] listener:invocationListener];
    [twincodeInboundService addListenerWithAction:[TLPairProtocol ACTION_PAIR_UNBIND] listener:invocationListener];
    [twincodeInboundService addListenerWithAction:[TLPairProtocol ACTION_PAIR_REFRESH] listener:invocationListener];

    TLRepositoryService* repositoryService = [self.twinlife getRepositoryService];
    [repositoryService addDelegate:self];
}

- (void)createContactPhase2WithInvocation:(nonnull TLPairInviteInvocation *)invocation profile:(nonnull TLProfile *)profile {
    DDLogVerbose(@"%@ createContactPhase2WithInvocation: %@ profile: %@", LOG_TAG, invocation, profile);
    
    TLCreateContactPhase2Executor *createContactPhase2Executor = [[TLCreateContactPhase2Executor alloc] initWithTwinmeContext:self.twinmeContext invocation:invocation space:profile.space profile:profile];
    dispatch_async([self.twinlife twinlifeQueue], ^{
        [createContactPhase2Executor start];
    });
}

- (void)createContactPhase2WithInvocation:(nonnull TLPairInviteInvocation *)invocation invitation:(nonnull TLInvitation *)invitation {
    DDLogVerbose(@"%@ createContactPhase2WithInvocation: %@ invitation: %@", LOG_TAG, invocation, invitation);
    
    TLCreateContactPhase2Executor *createContactPhase2Executor = [[TLCreateContactPhase2Executor alloc] initWithTwinmeContext:self.twinmeContext invocation:invocation invitation:invitation];
    dispatch_async([self.twinlife twinlifeQueue], ^{
        [createContactPhase2Executor start];
    });
}

- (void)bindContactWithInvocation:(nonnull TLPairBindInvocation *)invocation contact:(TLContact *)contact {
    DDLogVerbose(@"%@ bindContactWithInvocation: %@ contact: %@", LOG_TAG, invocation, contact);
    
    TLBindContactExecutor *bindContactExecutor = [[TLBindContactExecutor alloc] initWithTwinmeContext:self.twinmeContext invocation:invocation contact:contact];
    dispatch_async([self.twinlife twinlifeQueue], ^{
        [bindContactExecutor start];
    });
}

- (void)bindAccountMigrationWithRequestId:(int64_t)requestId invocationId:(nonnull NSUUID *)invocationId accountMigration:(nonnull TLAccountMigration *)accountMigration peerTwincodeOutboundId:(nonnull NSUUID *)peerTwincodeOutboundId {
    DDLogVerbose(@"%@ bindAccountMigrationWithRequestId: %lld invocationId: %@ accountMigration: %@ peerTwincodeOutboundId: %@", LOG_TAG, requestId, invocationId.UUIDString, accountMigration, peerTwincodeOutboundId.UUIDString);
    
    TLBindAccountMigrationExecutor *executor = [[TLBindAccountMigrationExecutor alloc] initWithTwinmeContext:self.twinmeContext requestId:requestId invocationId:invocationId accountMigration:accountMigration peerTwincodeOutboundId:peerTwincodeOutboundId];
    
    dispatch_async(self.twinlife.twinlifeQueue, ^{
        [executor start];
    });
}

- (void)refreshObjectWithInvocation:(nonnull TLPairRefreshInvocation *)invocation subject:(nonnull id<TLOriginator>)subject {
    DDLogVerbose(@"%@ refreshObjectWithInvocation: %@ subject: %@", LOG_TAG, invocation, subject);
    
    TLRefreshObjectExecutor *refreshObjectExecutor = [[TLRefreshObjectExecutor alloc] initWithTwinmeContext:self.twinmeContext invocation:invocation subject:subject];
    dispatch_async([self.twinlife twinlifeQueue], ^{
        [refreshObjectExecutor start];
    });
}

- (void)onInvalidObjectWithObject:(nonnull id<TLRepositoryObject>)object {
    DDLogVerbose(@"%@ onInvalidObjectWithObject: %@", LOG_TAG, object);
    
    if ([object isKindOfClass:[TLContact class]]) {
        [self.twinmeContext deleteContactWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] contact:(TLContact *)object];

    } else if ([object isKindOfClass:[TLGroup class]]) {
        [self.twinmeContext deleteGroupWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] group:(TLGroup *)object];

    } else if ([object isKindOfClass:[TLCallReceiver class]]) {
        [self.twinmeContext deleteCallReceiverWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] callReceiver:(TLCallReceiver *)object];

    } else if ([object isKindOfClass:[TLInvitation class]]) {
        [self.twinmeContext deleteInvitationWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] invitation:(TLInvitation *)object];

    } else if ([object isKindOfClass:[TLSpace class]]) {
        [self.twinmeContext deleteSpaceWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] space:(TLSpace *)object];

    } else if ([object isKindOfClass:[TLProfile class]]) {
        [self.twinmeContext deleteProfileWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] profile:(TLProfile *)object];

    } else {
        TLRepositoryService *repositoryService = [self.twinmeContext getRepositoryService];
        [repositoryService deleteObjectWithObject:object withBlock:^(TLBaseServiceErrorCode errorCode, NSUUID *objectId) {
            
        }];
    }
}

- (TLBaseServiceErrorCode)onInvokeTwincodeWithInvocation:(nonnull TLTwincodeInvocation *)invocation {
    DDLogVerbose(@"%@ onInvokeTwincodeWithInvocation: %@", LOG_TAG, invocation);
    
    // Invocations can be disabled for the NotificationServiceExtension, ignore them if we get one.
    // (it could happen if an invocation is made while the extension is connected to the server).
    //if (!self.enableInvocations) {
    //    DDLogInfo(@"%@ ignore invocation: %@", LOG_TAG, invocation);
    //    return TLBaseServiceErrorCodeQueued;
    //}

    TLProcessInvocationExecutor *processInvocationExecutor = [[TLProcessInvocationExecutor alloc] initWithTwinmeContext:self.twinmeContext invocation:invocation withBlock:^(TLBaseServiceErrorCode errorCode, TLInvocation *newInvocation) {
        if (errorCode != TLBaseServiceErrorCodeSuccess || !newInvocation) {
            [self.twinmeContext acknowledgeInvocationWithInvocationId:invocation.invocationId errorCode:errorCode];
        } else {
            [self onProcessInvocation:newInvocation];
        }
    }];
    dispatch_async([self.twinlife twinlifeQueue], ^{
        [processInvocationExecutor start];
    });
    return TLBaseServiceErrorCodeQueued;
}

- (void)onProcessInvocation:(nonnull TLInvocation *)invocation {
    DDLogVerbose(@"%@ onProcessInvocation: %@", LOG_TAG, invocation);

    id<TLRepositoryObject> receiver = invocation.receiver;
    if (invocation.background) {
        if ([receiver class] == [TLProfile class]) {
            if ([invocation class] == [TLPairInviteInvocation class]) {
                [self createContactPhase2WithInvocation:(TLPairInviteInvocation *)invocation profile:(TLProfile *)receiver];
            } else {
                [self.twinmeContext assertionWithAssertPoint:[TLTwinmeAssertPoint PROCESS_INVOCATION], [TLAssertValue initWithSubject:receiver], [TLAssertValue initWithInvocationId:invocation.uuid], nil];
                
                [self.twinmeContext acknowledgeInvocationWithInvocationId:invocation.uuid errorCode:TLBaseServiceErrorCodeBadRequest];
            }
        } else if ([receiver class] == [TLInvitation class]) {
            if ([invocation class] == [TLPairInviteInvocation class]) {
                [self createContactPhase2WithInvocation:(TLPairInviteInvocation *)invocation invitation:(TLInvitation *)receiver];
            } else {
                [self.twinmeContext assertionWithAssertPoint:[TLTwinmeAssertPoint PROCESS_INVOCATION], [TLAssertValue initWithSubject:receiver], [TLAssertValue initWithInvocationId:invocation.uuid], nil];

                [self.twinmeContext acknowledgeInvocationWithInvocationId:invocation.uuid errorCode:TLBaseServiceErrorCodeBadRequest];
            }
        } else if ([receiver class] == [TLContact class]) {
            TLContact *contact = (TLContact *)receiver;
            if ([invocation class] == [TLPairBindInvocation class]) {
                [self bindContactWithInvocation:(TLPairBindInvocation *)invocation contact:contact];
            } else if ([invocation class] == [TLPairUnbindInvocation class]) {
                TLPairUnbindInvocation *pairUnbindInvocation = (TLPairUnbindInvocation *)invocation;
                [self.twinmeContext unbindContactWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] invocationId:pairUnbindInvocation.uuid contact:contact];
            } else if ([invocation class] == [TLPairRefreshInvocation class]) {
                [self refreshObjectWithInvocation:(TLPairRefreshInvocation *)invocation subject:contact];
            } else {
                [self.twinmeContext assertionWithAssertPoint:[TLTwinmeAssertPoint PROCESS_INVOCATION], [TLAssertValue initWithSubject:receiver], [TLAssertValue initWithInvocationId:invocation.uuid], nil];
                
                [self.twinmeContext acknowledgeInvocationWithInvocationId:invocation.uuid errorCode:TLBaseServiceErrorCodeBadRequest];
            }
        } else if ([receiver class] == [TLGroup class]) {
            TLGroup *group = (TLGroup *)receiver;
            if ([invocation class] == [TLGroupRegisteredInvocation class]) {
                TLGroupRegisteredInvocation *groupRegisteredInvocation = (TLGroupRegisteredInvocation *)invocation;
                TLGroupRegisteredExecutor *groupRegisteredExecutor = [[TLGroupRegisteredExecutor alloc] initWithTwinmeContext:self.twinmeContext requestId:[TLBaseService DEFAULT_REQUEST_ID] groupRegisteredInvocation:groupRegisteredInvocation group:group];
                dispatch_async([self.twinlife twinlifeQueue], ^{
                    [groupRegisteredExecutor start];
                });
            } else if ([invocation class] == [TLPairRefreshInvocation class]) {
                [self refreshObjectWithInvocation:(TLPairRefreshInvocation *)invocation subject:group];

            } else {
                [self.twinmeContext assertionWithAssertPoint:[TLTwinmeAssertPoint PROCESS_INVOCATION], [TLAssertValue initWithSubject:receiver], [TLAssertValue initWithInvocationId:invocation.uuid], nil];
                
                [self.twinmeContext acknowledgeInvocationWithInvocationId:invocation.uuid errorCode:TLBaseServiceErrorCodeBadRequest];
            }
        } else if ([receiver class] == [TLAccountMigration class]) {
            TLAccountMigration *accountMigration = (TLAccountMigration *)receiver;
            
            if ([invocation class] == [TLPairInviteInvocation class]) {
                TLPairInviteInvocation *pairBindInvocation = (TLPairInviteInvocation *)invocation;
                [self bindAccountMigrationWithRequestId:TLBaseService.DEFAULT_REQUEST_ID invocationId:pairBindInvocation.uuid accountMigration:accountMigration peerTwincodeOutboundId:pairBindInvocation.twincodeOutbound.uuid];
            } else if ([invocation class] == [TLPairUnbindInvocation class]) {
                [self.twinmeContext deleteAccountMigrationWithAccountMigration:accountMigration withBlock:^(TLBaseServiceErrorCode errorCode, NSUUID * _Nullable uuid) {
                    [self.twinmeContext acknowledgeInvocationWithInvocationId:invocation.uuid errorCode:TLBaseServiceErrorCodeSuccess];
                }];
            } else {
                [self.twinmeContext assertionWithAssertPoint:[TLTwinmeAssertPoint PROCESS_INVOCATION], [TLAssertValue initWithSubject:receiver], [TLAssertValue initWithInvocationId:invocation.uuid], nil];

                [self.twinmeContext acknowledgeInvocationWithInvocationId:invocation.uuid errorCode:TLBaseServiceErrorCodeBadRequest];
            }
        } else {
            [self.twinmeContext assertionWithAssertPoint:[TLTwinmeAssertPoint PROCESS_INVOCATION], [TLAssertValue initWithSubject:receiver], [TLAssertValue initWithInvocationId:invocation.uuid], nil];

            [self.twinmeContext acknowledgeInvocationWithInvocationId:invocation.uuid errorCode:TLBaseServiceErrorCodeBadRequest];
        }
    } else {
        if ([receiver class] == [TLProfile class]) {
            
            [self.twinmeContext onUpdateProfileWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] profile:(TLProfile *)receiver];
        } else if ([receiver class] == [TLContact class]) {
            
            [self.twinmeContext onUpdateContactWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] contact:(TLContact *)receiver];
        } else {
            [self.twinmeContext assertionWithAssertPoint:[TLTwinmeAssertPoint PROCESS_INVOCATION], [TLAssertValue initWithSubject:receiver], [TLAssertValue initWithInvocationId:invocation.uuid], nil];
            
            [self.twinmeContext acknowledgeInvocationWithInvocationId:invocation.uuid errorCode:TLBaseServiceErrorCodeBadRequest];
        }
    }
}

- (void)onRefreshTwincodeWithTwincode:(nonnull TLTwincodeOutbound *)twincodeOutbound updatedAttributes:(nonnull NSArray<TLAttributeNameValue *> *)updatedAttributes {
    DDLogVerbose(@"%@ onRefreshTwincodeWithTwincode: %@ updatedAttributes: %@", LOG_TAG, twincodeOutbound, updatedAttributes);
    
    TLImageId *oldAvatarId;
    TLImageId *newAvatarId;
    
    TLAttributeNameValue *attr = [TLAttributeNameValue getAttributeWithName:TL_TWINCODE_AVATAR_ID list:updatedAttributes];
    if (attr) {
        oldAvatarId = (TLImageId *)attr.value;
    }
    
    TLFilter *filter = [[TLFilter alloc] init];
    filter.twincodeOutbound = twincodeOutbound;
    [self.twinmeContext findContactsWithFilter:filter withBlock:^(NSMutableArray<TLContact *> *list) {
        for (TLContact *contact in list) {
            [self.twinmeContext onUpdateContactWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] contact:contact];
        }
    }];
    [self.twinmeContext findGroupsWithFilter:filter withBlock:^(NSMutableArray<TLGroup *> *list) {
        for (TLGroup *group in list) {
            [self.twinmeContext onUpdateGroupWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] group:group];
        }
    }];
    
    // Detect a change of the avatar to cleanup our database and get the new image.
    if ((!oldAvatarId && newAvatarId) || (oldAvatarId && ![oldAvatarId isEqual:newAvatarId])) {
        TLImageService *imageService = [self.twinlife getImageService];
        if (oldAvatarId) {
            [imageService evictImageWithImageId:oldAvatarId];
        }
        if (newAvatarId) {
            [imageService getImageWithImageId:newAvatarId kind:TLImageServiceKindThumbnail withBlock:^(TLBaseServiceErrorCode status, UIImage *image) {
            }];
        }
    }
}

@end
