/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import <CocoaLumberjack.h>

#import <Twinlife/TLTwinlife.h>
#import <Twinlife/TLRepositoryService.h>
#import <Twinlife/TLTwincodeInboundService.h>
#import <Twinlife/TLTwincodeOutboundService.h>
#import <Twinlife/TLCryptoService.h>
#import <Twinlife/TLImageService.h>

#import "TLAnswerContactShareExecutor.h"
#import "TLTwinmeContextImpl.h"
#import "TLPairProtocol.h"
#import "TLPairBindInvocation.h"
#import "TLInvitation.h"
#import "TLNotificationCenter.h"
#import "TLTwinmeAttributes.h"
#import "TLSpace.h"

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

//
// Executor and delegates are running in the twinlife serial queue provided by the twinlife library
// Executor and delegates are retained between start() and stop() calls
//
// version: 1.1
//

static const int GET_PROFILE = 1 << 0;
static const int GET_PROFILE_DONE = 1 << 1;
static const int CREATE_INVITATION = 1 << 2;
static const int CREATE_INVITATION_DONE = 1 << 3;
static const int ANSWER_CONTACT_SHARE = 1 << 4;
static const int ANSWER_CONTACT_SHARE_DONE = 1 << 5;

//
// Interface: TLAnswerContactShareExecutor ()
//

@interface TLAnswerContactShareExecutor ()

@property (nonatomic, readonly, nonnull) id<TLConversation> conversation;
@property (nonatomic, readonly, nonnull) TLContactShareDescriptor *contactShareDescriptor;
@property (nonatomic, readonly) TLInvitationDescriptorStatusType answer;
@property (nonatomic, readonly) BOOL autoAnswer;
@property (nonatomic, readonly, nonnull) TLSpace *space;

@property (nonatomic, nullable) TLInvitation *invitation;
@property (nonatomic, nullable) NSString *invitationTwincodePublicKey;

- (void)onOperation;

- (void)onCreateInvitationWithRequestId:(int64_t)requestId invitation:(nonnull TLInvitation *)invitation;

- (void)onAnswerContactShareWithErrorCode:(TLBaseServiceErrorCode)errorCode contactShareDescriptor:(nullable TLContactShareDescriptor *)contactShareDescriptor;

@end

//
// Implementation: TLAnswerContactShareExecutor
//

#undef LOG_TAG
#define LOG_TAG @"TLAnswerContactShareExecutor"

@implementation TLAnswerContactShareExecutor

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext conversation:(nonnull id<TLConversation>)conversation contactShareDescriptor:(nonnull TLContactShareDescriptor *)contactShareDescriptor space:(nonnull TLSpace *)space answer:(TLInvitationDescriptorStatusType)answer autoAnswer:(BOOL)autoAnswer {
    DDLogVerbose(@"%@ initWithTwinmeContext: %@ conversation: %@ contactShareDescriptor: %@ ", LOG_TAG, twinmeContext, conversation, contactShareDescriptor);
    
    self = [super initWithTwinmeContext:twinmeContext requestId:[TLBaseService DEFAULT_REQUEST_ID]];
    
    if (self) {
        _conversation = conversation;
        _contactShareDescriptor = contactShareDescriptor;
        _answer = answer;
        _autoAnswer = autoAnswer;
        _space = space;
    }
    return self;
}

#pragma mark - Private methods

- (void)onOperation {
    DDLogVerbose(@"%@ onOperation", LOG_TAG);
    
    if (self.stopped) {
        return;
    }

    
    //
    // Step 1: createInvitation if needed
    //
    if (self.answer == TLInvitationDescriptorStatusTypeAccepted) {
        // Special case for the NSE: the TLSpace is loaded indirectly and we don't know the TLProfile instance.
        // We only know the profile ID.  If it is not known, try to load it from the database.
        if ((self.state & GET_PROFILE) == 0) {
            self.state |= GET_PROFILE;
            
            if (!self.space.profile) {
                [[self.twinmeContext getRepositoryService] getObjectWithFactory:[TLProfile FACTORY] objectId:self.space.profileId withBlock:^(TLBaseServiceErrorCode errorCode, id<TLRepositoryObject> object) {
                    if (errorCode == TLBaseServiceErrorCodeSuccess && object) {
                        self.space.profile = (TLProfile *)object;
                    }
                    self.state |= GET_PROFILE_DONE;
                    [self onOperation];
                }];
                return;
            }
            self.state |= GET_PROFILE_DONE;
        }
        
        if ((self.state & GET_PROFILE_DONE) == 0) {
            return;
        }

        if ((self.state & CREATE_INVITATION) == 0) {
            self.state |= CREATE_INVITATION;

            int64_t requestId = [self newOperation:CREATE_INVITATION];
            [self.twinmeContext createInvitationWithRequestId:requestId space:self.space contactShareDescriptorId:self.contactShareDescriptor.descriptorId];
            return;
        }
        
        if ((self.state & CREATE_INVITATION_DONE) == 0) {
            return;
        }
    }
    
    //
    // Step 2: update descriptor and send IQ
    //
    
    if ((self.state & ANSWER_CONTACT_SHARE) == 0) {
        self.state |= ANSWER_CONTACT_SHARE;
        
        NSUUID *twincodeOutboundId = self.invitation && self.invitation.twincodeOutbound ? self.invitation.twincodeOutbound.uuid : nil;
        
        [self.twinmeContext.getConversationService answerContactShareWithConversation:self.conversation contactShareDescriptor:self.contactShareDescriptor status:self.answer autoAnswer:self.autoAnswer invitationTwincodeOutboundId:twincodeOutboundId invitationPublicKey:self.invitationTwincodePublicKey block:^(TLBaseServiceErrorCode errorCode, TLContactShareDescriptor *descriptor) {
            [self onAnswerContactShareWithErrorCode:errorCode contactShareDescriptor:descriptor];
        }];
    }
    
    if ((self.state & ANSWER_CONTACT_SHARE_DONE) == 0) {
        return;
    }
    
    //
    // Last Step
    //

    // No delegate call, ConversationService.answerContactShareWithConversation will call onUpdateDescriptor.

    [self stop];
}

- (void)onCreateInvitationWithRequestId:(int64_t)requestId invitation:(nonnull TLInvitation *)invitation {
    DDLogVerbose(@"%@ onCreateInvitationWithRequestId:%lld invitation:%@", LOG_TAG, requestId, invitation);
    
    if ([self getOperationWithRequestId:requestId] > 0) {
        self.state |= CREATE_INVITATION_DONE;
        self.invitation = invitation;
        
        if (self.invitation.twincodeOutbound) {
            self.invitationTwincodePublicKey = [self.twinmeContext.twinlife.getCryptoService getPublicKeyWithTwincode:self.invitation.twincodeOutbound];
        }
        
        [self onOperation];
    }
}

- (void)onAnswerContactShareWithErrorCode:(TLBaseServiceErrorCode)errorCode contactShareDescriptor:(nullable TLContactShareDescriptor *)contactShareDescriptor {
    DDLogVerbose(@"%@ onAnswerContactShareWithErrorCode:%d contactShareDescriptor:%@", LOG_TAG, errorCode, contactShareDescriptor);
    
    self.state |= ANSWER_CONTACT_SHARE_DONE;
    
    if (errorCode != TLBaseServiceErrorCodeSuccess) {
        [self onErrorWithOperationId:ANSWER_CONTACT_SHARE errorCode:errorCode errorParameter:nil];
    }
    
    [self onOperation];
}

@end
