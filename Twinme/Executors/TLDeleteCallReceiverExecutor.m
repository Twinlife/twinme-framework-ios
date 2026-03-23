/*
 *  Copyright (c) 2023-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import <CocoaLumberjack.h>

#import <Twinlife/TLTwinlife.h>
#import <Twinlife/TLRepositoryService.h>
#import <Twinlife/TLTwincodeOutboundService.h>
#import <Twinlife/TLTwincodeFactoryService.h>
#import <Twinlife/TLImageService.h>


#import "TLDeleteCallReceiverExecutor.h"
#import "TLTwinmeContextImpl.h"
#import "TLCallReceiver.h"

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

static const int DELETE_IMAGE = 1 << (TL_DELETE_OBJECT_LAST_STATE_BIT + 1);
static const int DELETE_IMAGE_DONE = 1 << (TL_DELETE_OBJECT_LAST_STATE_BIT + 2);

//
// Interface(): TLDeleteCallReceiverExecutor
//

@interface TLDeleteCallReceiverExecutor ()

@property (nonatomic, readonly, nullable) TLImageId *avatarId;

- (void)onTwinlifeOnline;

- (void)onOperation;

- (void)onFinishDeleteWithObject:(nonnull TLTwinmeObject *)object;

@end

//
// Implementation: TLDeleteCallReceiverExecutor
//

#undef LOG_TAG
#define LOG_TAG @"TLDeleteCallReceiverExecutor"


@implementation TLDeleteCallReceiverExecutor
- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext requestId:(int64_t)requestId callReceiver:(nonnull TLCallReceiver *)callReceiver timeout:(NSTimeInterval)timeout {
    DDLogVerbose(@"%@ initWithTwinmeContext: %@ requestId: %lld callReceiver: %@", LOG_TAG, twinmeContext, requestId, callReceiver);

    self = [super initWithTwinmeContext:twinmeContext requestId:requestId object:callReceiver invocationId:nil timeout:timeout];
    if (self) {
        // Important note: the TLDeleteOriginator will delete the callReceiver.identityAvatarId which corresponds
        // to the organizer avatar.  We have to delete ourselves the avatar created for the link.
        _avatarId = callReceiver.avatarId;
    }
    return self;
}

#pragma mark - Private methods

- (void)onTwinlifeOnline {
    DDLogVerbose(@"%@ onTwinlifeOnline", LOG_TAG);
    
    if (self.restarted) {
        if ((self.state & DELETE_IMAGE) != 0 && (self.state & DELETE_IMAGE_DONE) == 0) {
            self.state &= ~DELETE_IMAGE;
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
    // Step 1: invoke peer to unbind the contact on its side.
    //
    if (self.avatarId) {

        if ((self.state & DELETE_IMAGE) == 0) {
            self.state |= DELETE_IMAGE;
            
            TLImageService *imageService = [self.twinmeContext getImageService];
            [imageService deleteImageWithImageId:self.avatarId withBlock:^(TLBaseServiceErrorCode errorCode, TLImageId *imageId) {
                self.state |= DELETE_IMAGE_DONE;
                [self onOperation];
            }];
            return;
        }
        if ((self.state & DELETE_IMAGE_DONE) == 0) {
            return;
        }
    }

    [super onOperation];
}

- (void)onFinishDeleteWithObject:(nonnull TLTwinmeObject *)object {
    DDLogVerbose(@"%@ onFinishDeleteWithObject: %@", LOG_TAG, object);

    [self.twinmeContext onDeleteCallReceiverWithRequestId:self.requestId callReceiverId:object.uuid];
}

@end
