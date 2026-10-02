/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import <CocoaLumberjack.h>

#import <Twinlife/TLTwinlife.h>
#import <Twinlife/TLTwinlifeContext.h>
#import <Twinlife/TLTwinlifeContext+Protected.h>
#import <Twinlife/TLConversationService.h>

#import "TLTwinmeContextImpl.h"
#import "TLTwinmeAttributes.h"
#import "TLConversationOrchestrator.h"
#import "TLReportStatsExecutor.h"
#import "TLNotificationCenter.h"
#import "TLTwinmeApplication.h"

#import "TLContact.h"
#import "TLGroup.h"
#import "TLGroupMember.h"


#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

//
// Interface: TLConversationOrchestrator ()
//

@interface TLConversationOrchestrator ()<TLConversationServiceDelegate>

@property (readonly, nonnull) TLTwinmeContext *twinmeContext;
@property (weak, nullable) TLTwinlife *twinlife;
@property (readonly, nonnull) TLRepositoryService *repositoryService;

@end

//
// Implementation: TLConversationOrchestrator
//

#undef LOG_TAG
#define LOG_TAG @"TLConversationOrchestrator"

@implementation TLConversationOrchestrator

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext {
    
    self = [super init];
    if (self) {
        _twinmeContext = twinmeContext;
    }
    return self;
}

- (nonnull TLRepositoryService *)repositoryService {
    return self.twinmeContext.getRepositoryService;
}

- (void)onTwinlifeReady {
    DDLogVerbose(@"%@ onTwinlifeReady", LOG_TAG);

    self.twinlife = self.twinmeContext.twinlife;
    [[self.twinlife getConversationService] addDelegate:self];
}

- (void)onPushDescriptorRequestId:(int64_t)requestId conversation:(nonnull id <TLConversation>)conversation descriptor:(nonnull TLDescriptor *)descriptor {
    DDLogVerbose(@"%@ onPushDescriptorWithRequestId: %lld conversation: %@ descriptor: %@", LOG_TAG, requestId, conversation, descriptor);
    
    switch ([descriptor getType]) {
        case TLDescriptorTypeObjectDescriptor:
            [self.repositoryService incrementStatWithObject:conversation.subject statType:TLRepositoryServiceStatTypeNbMessageSent];
            break;
            
        case TLDescriptorTypeFileDescriptor:
        case TLDescriptorTypeNamedFileDescriptor:
            [self.repositoryService incrementStatWithObject:conversation.subject statType:TLRepositoryServiceStatTypeNbFileSent];
            break;
            
        case TLDescriptorTypeAudioDescriptor:
            [self.repositoryService incrementStatWithObject:conversation.subject statType:TLRepositoryServiceStatTypeNbAudioSent];
            break;
            
        case TLDescriptorTypeImageDescriptor:
            [self.repositoryService incrementStatWithObject:conversation.subject statType:TLRepositoryServiceStatTypeNbImageSent];
            break;
            
        case TLDescriptorTypeVideoDescriptor:
            [self.repositoryService incrementStatWithObject:conversation.subject statType:TLRepositoryServiceStatTypeNbVideoSent];
            break;
            
        case TLDescriptorTypeGeolocationDescriptor:
            [self.repositoryService incrementStatWithObject:conversation.subject statType:TLRepositoryServiceStatTypeNbGeolocationSent];
            if (TLTwinmeContext.ENABLE_REPORT_LOCATION) {
                [TLLocationReport recordGeolocationWithDescriptor:(TLGeolocationDescriptor *)descriptor];
            }
            break;
            
        case TLDescriptorTypeTwincodeDescriptor:
            [self.repositoryService incrementStatWithObject:conversation.subject statType:TLRepositoryServiceStatTypeNbTwincodeSent];
            break;

        case TLDescriptorTypePollDescriptor:
            [self.repositoryService incrementStatWithObject:conversation.subject statType:TLRepositoryServiceStatTypeNbPollSent];
            break;

        case TLDescriptorTypeContactShareDescriptor:
            [self.repositoryService incrementStatWithObject:conversation.subject statType:TLRepositoryServiceStatTypeNbContactShareSent];
            break;
            
        case TLDescriptorTypeCallDescriptor: {
            TLCallDescriptor *callDescriptor = (TLCallDescriptor *)descriptor;
            
            [self.repositoryService incrementStatWithObject:conversation.subject statType:[callDescriptor isVideo] ? TLRepositoryServiceStatTypeNbVideoCallSent : TLRepositoryServiceStatTypeNbAudioCallSent];
            break;
        }
            
        default:
            break;
    }
}

- (void)onPopDescriptorWithRequestId:(int64_t)requestId conversation:(nonnull id <TLConversation>)conversation descriptor:(nonnull TLDescriptor *)descriptor {
    DDLogVerbose(@"%@ onPopDescriptorWithRequestId: %lld conversation: %@ descriptor: %@", LOG_TAG, requestId, conversation, descriptor);
    
    switch ([descriptor getType]) {
        case TLDescriptorTypeObjectDescriptor:
            [self.repositoryService incrementStatWithObject:conversation.subject statType:TLRepositoryServiceStatTypeNbMessageReceived];
            break;
            
        case TLDescriptorTypeFileDescriptor:
        case TLDescriptorTypeNamedFileDescriptor:
            [self.repositoryService incrementStatWithObject:conversation.subject statType:TLRepositoryServiceStatTypeNbFileReceived];
            break;
            
        case TLDescriptorTypeAudioDescriptor:
            [self.repositoryService incrementStatWithObject:conversation.subject statType:TLRepositoryServiceStatTypeNbAudioReceived];
            break;
            
        case TLDescriptorTypeImageDescriptor:
            [self.repositoryService incrementStatWithObject:conversation.subject statType:TLRepositoryServiceStatTypeNbImageReceived];
            break;
            
        case TLDescriptorTypeVideoDescriptor:
            [self.repositoryService incrementStatWithObject:conversation.subject statType:TLRepositoryServiceStatTypeNbVideoReceived];
            break;
            
        case TLDescriptorTypeGeolocationDescriptor:
            [self.repositoryService incrementStatWithObject:conversation.subject statType:TLRepositoryServiceStatTypeNbGeolocationReceived];
            break;
            
        case TLDescriptorTypeTwincodeDescriptor:
            [self.repositoryService incrementStatWithObject:conversation.subject statType:TLRepositoryServiceStatTypeNbTwincodeReceived];
            break;
            
        case TLDescriptorTypePollDescriptor:
            [self.repositoryService incrementStatWithObject:conversation.subject statType:TLRepositoryServiceStatTypeNbPollReceived];
            break;
            
        case TLDescriptorTypeContactShareDescriptor:
            [self.repositoryService incrementStatWithObject:conversation.subject statType:TLRepositoryServiceStatTypeNbContactShareReceived];
            break;
            
        case TLDescriptorTypeCallDescriptor: {
            TLCallDescriptor *callDescriptor = (TLCallDescriptor *)descriptor;
            
            [self.repositoryService incrementStatWithObject:conversation.subject statType:[callDescriptor isVideo] ? TLRepositoryServiceStatTypeNbVideoCallReceived : TLRepositoryServiceStatTypeNbAudioCallReceived];
            
            // When an incoming audio/video call is received, we don't need to proceed since it is handled specifically.
            return;
        }
            
        default:
            break;
    }
    if (!self.twinmeContext.inBackground) {
        @synchronized(self) {
            if ([conversation isConversationWithUUID:self.twinmeContext.activeConversationId]) {
                return;
            }
        }
    }
    
    id<TLRepositoryObject> subject = conversation.subject;
    TLDescriptorId *descriptorId = descriptor.descriptorId;
    if ([conversation isGroup] || ![descriptorId.twincodeOutboundId isEqual:conversation.peerTwincodeOutboundId]) {
        [self.twinmeContext getGroupMemberWithOwner:(id<TLOriginator>)subject memberTwincodeId:descriptorId.twincodeOutboundId withBlock:^(TLBaseServiceErrorCode errorCode, TLGroupMember *groupMember) {
            [self onPopDescriptorWithConversation:conversation descriptor:descriptor errorCode:errorCode receiver:groupMember];
        }];
    } else {
        [self onPopDescriptorWithConversation:conversation descriptor:descriptor errorCode:TLBaseServiceErrorCodeSuccess receiver:subject];
    }
}

- (void)onPopDescriptorWithConversation:(id <TLConversation>)conversation descriptor:(TLDescriptor *)descriptor errorCode:(TLBaseServiceErrorCode)errorCode receiver:(id)receiver {
    DDLogVerbose(@"%@ onPopDescriptorWithConversation: %@ descriptor: %@ errorCode: %d receiver: %@", LOG_TAG, conversation, descriptor, errorCode, receiver);
    
    if (errorCode != TLBaseServiceErrorCodeSuccess || !receiver) {
        
        return;
    }
    
    id<TLOriginator> originator;
    if ([receiver class] == [TLContact class]) {
        originator = (id<TLOriginator>)receiver;
        
    } else if ([receiver class] == [TLGroup class]) {
        originator = (id<TLOriginator>)receiver;
        
    } else if ([receiver class] == [TLGroupMember class]) {
        originator = (id<TLOriginator>)receiver;
        
    } else {
        [self.twinmeContext assertionWithAssertPoint:[TLTwinmeAssertPoint ON_POP_DESCRIPTOR], [TLAssertValue initWithSubject:receiver], nil];
        return;
    }
    
    BOOL skipNotification = NO;
    
    if (descriptor.getType == TLDescriptorTypeContactShareDescriptor) {
        if (self.twinmeContext.twinmeApplication.shareInvitationMode != ShareInvitationModeAsk) {
            TLInvitationDescriptorStatusType answer = self.twinmeContext.twinmeApplication.shareInvitationMode == ShareInvitationModeAutomatic ?
                TLInvitationDescriptorStatusTypeAccepted :
                TLInvitationDescriptorStatusTypeRefused;
            
            [self.twinmeContext answerContactShareWithConversation:conversation contactShareDescriptor:(TLContactShareDescriptor *)descriptor space:originator.space answer:answer autoAnswer:YES];
            
            if (answer == TLInvitationDescriptorStatusTypeRefused) {
                skipNotification = YES;
            }
        }
    }
    
    if (skipNotification) {
        return;
    }
    
    if ([self.twinmeContext isVisible:originator]) {
        [self.twinmeContext.notificationCenter onPopDescriptorWithContact:originator conversationId:[conversation uuid] descriptor:descriptor];
    } else {
        BOOL addNotification = NO;
        TLNotificationType notificationType = TLNotificationTypeNewTextMessage;
        switch ([descriptor getType]) {
            case TLDescriptorTypeObjectDescriptor:
                addNotification = YES;
                notificationType = TLNotificationTypeNewTextMessage;
                break;
                
            case TLDescriptorTypeImageDescriptor:
                addNotification = YES;
                notificationType = TLNotificationTypeNewImageMessage;
                break;
                
            case TLDescriptorTypeAudioDescriptor:
                addNotification = YES;
                notificationType = TLNotificationTypeNewAudioMessage;
                break;
                
            case TLDescriptorTypeVideoDescriptor:
                addNotification = YES;
                notificationType = TLNotificationTypeNewVideoMessage;
                break;
                
            case TLDescriptorTypeFileDescriptor:
            case TLDescriptorTypeNamedFileDescriptor:
                addNotification = YES;
                notificationType = TLNotificationTypeNewFileMessage;
                break;
                
            case TLDescriptorTypeInvitationDescriptor:
                addNotification = YES;
                notificationType = TLNotificationTypeNewGroupInvitation;
                break;
                
            case TLDescriptorTypeGeolocationDescriptor:
                addNotification = YES;
                notificationType = TLNotificationTypeNewGeolocation;
                break;
                
            case TLDescriptorTypeTwincodeDescriptor:
                addNotification = YES;
                notificationType = TLNotificationTypeNewContactInvitation;
                break;
                
            case TLDescriptorTypeContactShareDescriptor:
                addNotification = YES;
                notificationType = TLNotificationTypeNewContactShare;
                break;
                
            case TLDescriptorTypeClearDescriptor:
                addNotification = YES;
                notificationType = TLNotificationTypeResetConversation;
                break;
                
            default:
                break;
        }
        if (addNotification) {
            [self.twinmeContext createNotificationWithType:notificationType notificationId:[NSUUID alloc] subject:originator descriptorId:descriptor.descriptorId annotatingUser:nil annotation:nil];
        }
    }
}

- (void)onUpdateDescriptorWithRequestId:(int64_t)requestId conversation:(nonnull id <TLConversation>)conversation descriptor:(nonnull TLDescriptor *)descriptor updateType:(TLConversationServiceUpdateType)updateType {
    DDLogVerbose(@"%@ onUpdateDescriptorWithRequestId: %lld conversation: %@ descriptor: %@ updateType: %u", LOG_TAG, requestId, conversation, descriptor, updateType);
    
    switch ([descriptor getType]) {
        case TLDescriptorTypeContactShareDescriptor:
            [self handleContactShareDescriptorUpdateWithConversation:conversation descriptor:(TLContactShareDescriptor *)descriptor updateType:updateType];
            
            break;
            
        case TLDescriptorTypeCallDescriptor:
            if (updateType == TLConversationServiceUpdateTypeContent) {
                TLCallDescriptor *callDescriptor = (TLCallDescriptor *)descriptor;
                
                TLRepositoryServiceStatType kind;
                if ([callDescriptor isVideo]) {
                    kind = [callDescriptor isIncoming] ? TLRepositoryServiceStatTypeVideoCallReceivedDuration : TLRepositoryServiceStatTypeVideoCallSentDuration;
                } else {
                    kind = [callDescriptor isIncoming] ? TLRepositoryServiceStatTypeAudioCallReceivedDuration : TLRepositoryServiceStatTypeAudioCallSentDuration;
                }
                if ([callDescriptor duration] > 0) {
                    [self.repositoryService incrementStatWithObject:conversation.subject statType:kind value:[callDescriptor duration]];
                } else if ([callDescriptor isIncoming] && [callDescriptor terminateReason] == TLPeerConnectionServiceTerminateReasonTimeout) {
                    [self.repositoryService incrementStatWithObject:conversation.subject statType:[callDescriptor isVideo] ? TLRepositoryServiceStatTypeNbVideoCallMissed : TLRepositoryServiceStatTypeNbAudioCallMissed];
                }
            }
            
            // When an incoming audio/video call is updated or terminated, we don't need to proceed since it is handled specifically.
            return;
            
        default:
            break;
    }
    
    if (!self.twinmeContext.inBackground) {
        @synchronized(self) {
            if ([conversation isConversationWithUUID:self.twinmeContext.activeConversationId]) {
                return;
            }
        }
    }
    
    id<TLRepositoryObject> subject = conversation.subject;
    TLDescriptorId *descriptorId = descriptor.descriptorId;
    if ([conversation isGroup] || ![descriptorId.twincodeOutboundId isEqual:conversation.peerTwincodeOutboundId]) {
        [self.twinmeContext getGroupMemberWithOwner:(id<TLOriginator>)subject memberTwincodeId:descriptorId.twincodeOutboundId withBlock:^(TLBaseServiceErrorCode errorCode, TLGroupMember *groupMember) {
            [self onUpdateDescriptorWithConversation:conversation descriptor:descriptor updateType:updateType errorCode:errorCode receiver:groupMember];
        }];
    } else {
        [self onUpdateDescriptorWithConversation:conversation descriptor:descriptor updateType:updateType errorCode:TLBaseServiceErrorCodeSuccess receiver:subject];
    }
}

- (void)handleContactShareDescriptorUpdateWithConversation:(nonnull id<TLConversation>)conversation descriptor:(nonnull TLContactShareDescriptor *)descriptor updateType:(TLConversationServiceUpdateType)updateType{
    DDLogVerbose(@"%@ handleContactShareDescriptorUpdateWithConversation:%@ descriptor:%@ updateType:%d", LOG_TAG, conversation, descriptor, updateType);
    
    if (updateType == TLConversationServiceUpdateTypeContent && [descriptor.descriptorId.twincodeOutboundId isEqual:conversation.twincodeOutboundId]) {
        
        switch (descriptor.status) {
            case TLInvitationDescriptorStatusTypeAccepted:
            {
                [self.twinmeContext getContactWithContactId:descriptor.targetContactId withBlock:^(TLBaseServiceErrorCode errorCode, TLContact * _Nullable contact) {
                    if (errorCode != TLBaseServiceErrorCodeSuccess || !contact) {
                        DDLogError(@"%@ contact %@ not found", LOG_TAG, descriptor.targetContactId);
                        return;
                    }
                    
                    id<TLConversation> targetConversation = [self.twinmeContext.getConversationService getOrCreateConversationWithSubject:contact create:YES];
                    if (errorCode != TLBaseServiceErrorCodeSuccess || !contact) {
                        DDLogError(@"%@ conversation for contact %@ not found", LOG_TAG, descriptor.targetContactId);
                        return;
                    }
                    
                    [self.twinmeContext.getConversationService pushTwincodeWithRequestId:TLBaseService.DEFAULT_REQUEST_ID conversation:targetConversation sendTo:nil replyTo:nil twincodeId:descriptor.invitationTwincodeOutboundId schemaId:TLContactShareDescriptor.CONTACT_SHARE_SCHEMA_ID  publicKey:descriptor.invitationTwincodeOutboundPubkey copyAllowed:NO expireTimeout:0L];
                }];
                break;
            }
                
            case TLInvitationDescriptorStatusTypeJoined:
            {
                [self.twinmeContext getContactWithContactId:descriptor.targetContactId withBlock:^(TLBaseServiceErrorCode errorCode, TLContact * _Nullable contact) {
                    id<TLConversation> targetConversation = nil;
                    if (contact) {
                        targetConversation = [self.twinmeContext.getConversationService getConversationWithSubject:contact];
                    }
                    
                    [self.twinmeContext.getConversationService cleanupContactShareWithDescriptor:descriptor targetConversation:targetConversation];
                }];
                break;
            }
            default:
                break;
        }
        
        // We created the TLContactShareDescriptor which was just accepted => forward the invitation to the target contact
        
    }
}

- (void)onUpdateDescriptorWithConversation:(id <TLConversation>)conversation descriptor:(TLDescriptor *)descriptor updateType:(TLConversationServiceUpdateType)updateType errorCode:(TLBaseServiceErrorCode)errorCode receiver:(id)receiver {
    DDLogVerbose(@"%@ onUpdateDescriptorWithConversation: %@ descriptor: %@ updateType: %u errorCode: %d receiver: %@", LOG_TAG, conversation, descriptor, updateType, errorCode, receiver);
    
    if (errorCode != TLBaseServiceErrorCodeSuccess || !receiver) {
        return;
    }
    
    id<TLOriginator> originator;
    if ([receiver class] == [TLContact class]) {
        originator = (id<TLOriginator>)receiver;
        
    } else if ([receiver class] == [TLGroup class]) {
        originator = (id<TLOriginator>)receiver;
        
    } else if ([receiver class] == [TLGroupMember class]) {
        originator = (id<TLOriginator>)receiver;
        
    } else {
        [self.twinmeContext assertionWithAssertPoint:[TLTwinmeAssertPoint ON_UPDATE_DESCRIPTOR], [TLAssertValue initWithSubject:receiver], nil];
        return;
    }
    
    if ([self.twinmeContext isVisible:originator]) {
        [self.twinmeContext.notificationCenter onUpdateDescriptorWithContact:originator conversationId:[conversation uuid] descriptor:descriptor updateType:updateType];
    } else {
        BOOL addNotification = NO;
        TLNotificationType notificationType = TLNotificationTypeNewTextMessage;
        switch ([descriptor getType]) {
            case TLDescriptorTypeImageDescriptor:
                addNotification = YES;
                notificationType = TLNotificationTypeNewImageMessage;
                break;
                
            case TLDescriptorTypeAudioDescriptor:
                addNotification = YES;
                notificationType = TLNotificationTypeNewAudioMessage;
                break;
                
            case TLDescriptorTypeVideoDescriptor:
                addNotification = YES;
                notificationType = TLNotificationTypeNewVideoMessage;
                break;
                
            case TLDescriptorTypeFileDescriptor:
            case TLDescriptorTypeNamedFileDescriptor:
                addNotification = YES;
                notificationType = TLNotificationTypeNewFileMessage;
                break;
                
            default:
                break;
        }
        if (addNotification) {
            [self.twinmeContext createNotificationWithType:notificationType notificationId:[NSUUID alloc] subject:originator descriptorId:descriptor.descriptorId annotatingUser:nil annotation:nil];
        }
    }
}

- (void)onUpdateAnnotationWithConversation:(id <TLConversation>)conversation descriptor:(TLDescriptor *)descriptor annotatingUser:(nonnull TLTwincodeOutbound *)annotatingUser annotations:(nonnull NSSet<TLDescriptorAnnotation *> *)annotations {
    DDLogVerbose(@"%@ onUpdateAnnotationWithConversation: %@ descriptor: %@ annotatingUser: %@ annotations: %@", LOG_TAG, conversation, descriptor, annotatingUser, annotations);
    
    if (!self.twinmeContext.inBackground) {
        @synchronized(self) {
            if ([conversation isConversationWithUUID:self.twinmeContext.activeConversationId]) {
                return;
            }
        }
    }
    
    id<TLRepositoryObject> subject = conversation.subject;
    if ([conversation isGroup] || ![annotatingUser.uuid isEqual:conversation.peerTwincodeOutboundId]) {
        [self.twinmeContext getGroupMemberWithOwner:(id<TLOriginator>)subject memberTwincodeId:annotatingUser.uuid withBlock:^(TLBaseServiceErrorCode errorCode, TLGroupMember *groupMember) {
            [self onUpdateAnnotationWithConversation:conversation descriptor:descriptor annotatingUser:annotatingUser errorCode:errorCode receiver:groupMember annotations:annotations];
        }];
    } else {
        [self onUpdateAnnotationWithConversation:conversation descriptor:descriptor annotatingUser:annotatingUser errorCode:TLBaseServiceErrorCodeSuccess receiver:subject annotations:annotations];
    }
}

- (void)onUpdateAnnotationWithConversation:(id <TLConversation>)conversation descriptor:(TLDescriptor *)descriptor annotatingUser:(nonnull TLTwincodeOutbound *)annotatingUser errorCode:(TLBaseServiceErrorCode)errorCode receiver:(id)receiver annotations:(nonnull NSSet<TLDescriptorAnnotation *> *)annotations {
    DDLogVerbose(@"%@ onUpdateAnnotationWithConversation: %@ descriptor: %@ annotatingUser: %@ errorCode: %d receiver: %@ annotations: %@", LOG_TAG, conversation, descriptor, annotatingUser, errorCode, receiver, annotations);
    
    if (errorCode != TLBaseServiceErrorCodeSuccess || !receiver) {
        return;
    }
    
    id<TLOriginator> originator;
    if ([receiver class] == [TLContact class]) {
        originator = (id<TLOriginator>)receiver;
        
    } else if ([receiver class] == [TLGroup class]) {
        originator = (id<TLOriginator>)receiver;
        
    } else if ([receiver class] == [TLGroupMember class]) {
        originator = (id<TLOriginator>)receiver;
        
    } else {
        [self.twinmeContext assertionWithAssertPoint:[TLTwinmeAssertPoint ON_UPDATE_ANNOTATION], [TLAssertValue initWithSubject:receiver], nil];
        return;
    }
    
    if ([self.twinmeContext isVisible:originator]) {
        [self.twinmeContext.notificationCenter onUpdateAnnotationsWithContact:originator conversationId:[conversation uuid] descriptor:descriptor annotatingUser:annotatingUser annotations:annotations];
    } else {
        for (TLDescriptorAnnotation *annotation in annotations) {
            [self.twinmeContext createNotificationWithType:TLNotificationTypeUpdatedAnnotation notificationId:[NSUUID alloc] subject:originator descriptorId:descriptor.descriptorId annotatingUser:annotatingUser annotation:annotation];
        }
    }
}

- (void)onLeaveGroupWithRequestId:(int64_t)requestId group:(id <TLGroupConversation>)group memberId:(NSUUID *)memberId {
    DDLogVerbose(@"%@ onLeaveGroupWithRequestId: %lld group: %@ memberId: %@", LOG_TAG, requestId, group, memberId);
    
    // Remove the member's twincode from our local database.
    [self.twinmeContext.getTwincodeOutboundService evictTwincode:memberId];
    
    // And make sure the group member cache is also cleared (in case we are re-invited in the same group).
    [self.twinmeContext evictGroupMemberWithId:memberId];
}

- (void)onRevokedWithConversation:(id<TLConversation>)conversation {
    DDLogVerbose(@"%@ onRevokedWithConversation: %@", LOG_TAG, conversation);
    
    id<TLRepositoryObject> subject = conversation.subject;
    if ([subject isKindOfClass:[TLContact class]]) {
        [self.twinmeContext unbindContactWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] invocationId:nil contact:(TLContact *)subject];
    }
}

- (void)onSignatureInfoWithConversation:(nonnull id<TLConversation>)conversation signedTwincode:(nonnull TLTwincodeOutbound *)signedTwincode {
    DDLogVerbose(@"%@ onSignatureInfoWithConversation: %@ signedTwincode: %@", LOG_TAG, conversation, signedTwincode);
    
    id<TLRepositoryObject> subject = conversation.subject;
    if ([subject isKindOfClass:[TLContact class]]) {
        TLContact *contact = (TLContact *)subject;
        
        if (![contact.peerTwincodeOutboundId isEqual:signedTwincode.uuid] || !signedTwincode.isSigned) {
            return;
        }
        
        TLCapabilities *caps = [[TLCapabilities alloc] initWithCapabilities:contact.identityCapabilities.attributeValue];
        
        [caps setTrustedWithValue:signedTwincode.uuid];
        
        [self.twinmeContext updateContactIdentityWithRequestId:[TLBaseService DEFAULT_REQUEST_ID] contact:contact identityName:contact.identityName identityAvatar:nil identityLargeAvatar:nil description:contact.objectDescription capabilities:caps];
    }
}


@end
