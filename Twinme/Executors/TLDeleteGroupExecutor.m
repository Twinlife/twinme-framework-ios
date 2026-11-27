/*
 *  Copyright (c) 2018-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import <CocoaLumberjack.h>

#import <Twinlife/TLTwinlife.h>
#import <Twinlife/TLRepositoryService.h>
#import <Twinlife/TLTwincodeOutboundService.h>
#import <Twinlife/TLTwincodeInboundService.h>
#import <Twinlife/TLTwincodeFactoryService.h>
#import <Twinlife/TLImageService.h>
#import <Twinlife/TLNotificationService.h>
#import <Twinlife/TLSecureRosterService.h>

#import "TLAbstractTwinmeExecutor.h"
#import "TLDeleteGroupExecutor.h"
#import "TLGroup.h"
#import "TLTwinmeContextImpl.h"
#import "TLPairProtocol.h"

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

//
// Executor and delegates are running in the twinlife serial queue provided by the twinlife library
// Executor and delegates are retained between start() and stop() calls
//
// version: 1.8
//

static const int DELETE_GROUP_TWINCODE = 1 << (TL_DELETE_OBJECT_LAST_STATE_BIT + 1);
static const int DELETE_GROUP_TWINCODE_DONE = 1 << (TL_DELETE_OBJECT_LAST_STATE_BIT + 2);
static const int DELETE_GROUP_ROSTER = (1 << (TL_DELETE_OBJECT_LAST_STATE_BIT + 3));
static const int DELETE_GROUP_ROSTER_DONE = (1 << (TL_DELETE_OBJECT_LAST_STATE_BIT + 4));
static const int DELETE_GROUP_IMAGE = (1 << (TL_DELETE_OBJECT_LAST_STATE_BIT + 5));
static const int DELETE_GROUP_IMAGE_DONE = (1 << (TL_DELETE_OBJECT_LAST_STATE_BIT + 6));

//
// Interface(): TLDeleteGroupExecutor
//

@interface TLDeleteGroupExecutor()

@property (nonatomic, readonly, nullable) NSUUID *groupTwincodeFactoryId;
@property (nonatomic, readonly, nullable) TLRosterId *rosterId;
@property (nonatomic, readonly, nullable) TLImageId *groupAvatarId;

- (void)onTwinlifeOnline;

- (void)onOperation;

- (void)onDeleteSecureRoster:(TLBaseServiceErrorCode)errorCode;

- (void)onDeleteGroupTwincode:(nullable NSUUID *)twincodeFactoryId errorCode:(TLBaseServiceErrorCode)errorCode;

- (void)onErrorWithOperationId:(int)operationId errorCode:(TLBaseServiceErrorCode)errorCode errorParameter:(nullable NSString *)errorParameter;

@end

//
// Implementation: TLDeleteGroupExecutor
//

#undef LOG_TAG
#define LOG_TAG @"TLDeleteGroupExecutor"

@implementation TLDeleteGroupExecutor

- (instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext requestId:(int64_t)requestId group:(nonnull TLGroup *)group timeout:(NSTimeInterval)timeout {
    DDLogVerbose(@"%@ initWithTwinmeContext: %@ requestId: %lld group: %@", LOG_TAG, twinmeContext, requestId, group);
    
    self = [super initWithTwinmeContext:twinmeContext requestId:requestId object:group invocationId:nil timeout:timeout];
    if (self) {
        _groupTwincodeFactoryId = group.groupTwincodeFactoryId;

        // The group roster and the group avatar are owned by the group creator: delete them only when we are the owner.
        _rosterId = _groupTwincodeFactoryId ? [group secureRosterId] : nil;
        _groupAvatarId = _groupTwincodeFactoryId ? group.groupAvatarId : nil;
    }
    return self;
}

#pragma mark - Private methods

- (void)onTwinlifeOnline {
    DDLogVerbose(@"%@ onTwinlifeOnline", LOG_TAG);
    
    if (self.restarted) {
        if ((self.state & DELETE_GROUP_ROSTER) != 0 && (self.state & DELETE_GROUP_ROSTER_DONE) == 0) {
            self.state &= ~DELETE_GROUP_ROSTER;
        }
        if ((self.state & DELETE_GROUP_TWINCODE) != 0 && (self.state & DELETE_GROUP_TWINCODE_DONE) == 0) {
            self.state &= ~DELETE_GROUP_TWINCODE;
        }
        if ((self.state & DELETE_GROUP_IMAGE) != 0 && (self.state & DELETE_GROUP_IMAGE_DONE) == 0) {
            self.state &= ~DELETE_GROUP_IMAGE;
        }
    }
    [super onTwinlifeOnline];
}

- (void)onFinishDeleteWithObject:(nonnull TLTwinmeObject *)object {
    DDLogVerbose(@"%@ onFinishDeleteWithObject: %@", LOG_TAG, object);

    if ([object isKindOfClass:[TLGroup class]]) {
        ((TLGroup *)object).isDeleted = YES;
    }
    [self.twinmeContext onDeleteGroupWithRequestId:self.requestId groupId:object.uuid];
}

- (void)onOperation {
    DDLogVerbose(@"%@ onOperation", LOG_TAG);
    
    if (self.stopped) {
        return;
    }
    
    //
    // Step 1: delete the group secure roster if we are the owner.
    //
    if (self.rosterId) {
        if ((self.state & DELETE_GROUP_ROSTER) == 0) {
            self.state |= DELETE_GROUP_ROSTER;
            [[self.twinmeContext getSecureRosterService] deleteRosterWithRosterId:self.rosterId complete:^(TLBaseServiceErrorCode errorCode) {
                [self onDeleteSecureRoster:errorCode];
            }];
            return;
        }
        if ((self.state & DELETE_GROUP_ROSTER_DONE) == 0) {
            return;
        }
    }

    //
    // Step 2: delete the group twincode if we are the owner.
    //
    if (self.groupTwincodeFactoryId) {
        if ((self.state & DELETE_GROUP_TWINCODE) == 0) {
            self.state |= DELETE_GROUP_TWINCODE;
            
            TL_ASSERT_NOT_NULL(self.twinmeContext, self.groupTwincodeFactoryId, [TLExecutorAssertPoint PARAMETER], [TLAssertValue initWithNumber:1], nil);

            DDLogVerbose(@"%@ deleteTwincodeWithFactoryId: %@", LOG_TAG, self.groupTwincodeFactoryId);
            [[self.twinmeContext getTwincodeFactoryService] deleteTwincodeWithFactoryId:self.groupTwincodeFactoryId withBlock:^(TLBaseServiceErrorCode errorCode, NSUUID *factoryId) {
                [self onDeleteGroupTwincode:factoryId errorCode:errorCode];
            }];
            return;
        }
        if ((self.state & DELETE_GROUP_TWINCODE_DONE) == 0) {
            return;
        }
    }

    //
    // Step 3: delete the group avatar image if we are the owner (the base executor deletes our member identity avatar).
    //
    if (self.groupAvatarId) {
        if ((self.state & DELETE_GROUP_IMAGE) == 0) {
            self.state |= DELETE_GROUP_IMAGE;

            DDLogVerbose(@"%@ deleteImageWithImageId: %@", LOG_TAG, self.groupAvatarId);
            TLImageService *imageService = [self.twinmeContext getImageService];
            [imageService deleteImageWithImageId:self.groupAvatarId withBlock:^(TLBaseServiceErrorCode errorCode, TLImageId *imageId) {
                self.state |= DELETE_GROUP_IMAGE_DONE;
                [self onOperation];
            }];
            return;
        }
        if ((self.state & DELETE_GROUP_IMAGE_DONE) == 0) {
            return;
        }
    }

    //
    // Step 4: unbind the member inbound twincode, delete the member twincode, the identity image and the object.
    //
    [super onOperation];
}

- (void)onDeleteSecureRoster:(TLBaseServiceErrorCode)errorCode {
    DDLogVerbose(@"%@ onDeleteSecureRoster: %d", LOG_TAG, errorCode);

    // Wait for reconnection and retry the roster deletion (see onTwinlifeOnline).
    if (errorCode == TLBaseServiceErrorCodeTwinlifeOffline) {
        [self onErrorWithOperationId:DELETE_GROUP_ROSTER errorCode:errorCode errorParameter:nil];
        return;
    }

    // The roster deletion must not prevent the group deletion: the roster is already gone (ITEM_NOT_FOUND, EXPIRED),
    // we are not allowed to delete it (NO_PERMISSION).
    // In every case continue with the group deletion.
    if (errorCode != TLBaseServiceErrorCodeSuccess) {
        DDLogWarn(@"%@ deleteRoster %@ failed: %d, ignoring", LOG_TAG, self.rosterId, errorCode);
    }

    self.state |= DELETE_GROUP_ROSTER_DONE;
    [self onOperation];
}

- (void)onDeleteGroupTwincode:(nullable NSUUID *)twincodeFactoryId errorCode:(TLBaseServiceErrorCode)errorCode {
    DDLogVerbose(@"%@ onDeleteGroupTwincode: %@", LOG_TAG, twincodeFactoryId);
    
    if (errorCode != TLBaseServiceErrorCodeSuccess || twincodeFactoryId == nil) {
        
        [self onErrorWithOperationId:DELETE_GROUP_TWINCODE errorCode:errorCode errorParameter:nil];
        return;
    }

    TL_ASSERT_EQUAL(self.twinmeContext, twincodeFactoryId, self.groupTwincodeFactoryId, [TLExecutorAssertPoint INVALID_TWINCODE], TLAssertionParameterFactoryId, [TLAssertValue initWithNumber:23], nil);

    self.state |= DELETE_GROUP_TWINCODE_DONE;
    [self onOperation];
}

- (void)onErrorWithOperationId:(int)operationId errorCode:(TLBaseServiceErrorCode)errorCode errorParameter:(nullable NSString *)errorParameter {
    DDLogVerbose(@"%@ onErrorWithOperationId: %d errorCode: %d errorParameter: %@", LOG_TAG, operationId, errorCode, errorParameter);

    // The delete operation succeeds if we get an item not found error.
    if (errorCode == TLBaseServiceErrorCodeItemNotFound || errorCode == TLBaseServiceErrorCodeExpired) {
        switch (operationId) {

            case DELETE_GROUP_TWINCODE:
                self.state |= DELETE_GROUP_TWINCODE_DONE;
                [self onOperation];
                return;

            default:
                break;
        }
    }

    [super onErrorWithOperationId:operationId errorCode:errorCode errorParameter:errorParameter];
}

@end

