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

#import "TLSaveObjectAction.h"
#import "TLTwinmeContextImpl.h"

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

static const int SAVE_OBJECT = 1 << 0;
static const int SAVE_OBJECT_DONE = 1 << 1;

//
// Executor and delegates are running in the twinlife serial queue provided by the twinlife library
// Executor and delegates are retained between start() and stop() calls
//
// version: 1.1
//

//
// Interface(): TLSaveObjectAction
//

@interface TLSaveObjectAction ()

@property (nonatomic) int state;
@property (nonatomic, nullable) void (^onSaveObjectAction) (TLBaseServiceErrorCode errorCode, id<TLRepositoryObject> object);

- (void)onTwinlifeReady;

- (void)fireErrorWithErrorCode:(TLBaseServiceErrorCode)errorCode;

- (void)onSaveObjectWithErrorCode:(TLBaseServiceErrorCode)errorCode object:(nullable id<TLRepositoryObject>)object;

@end

//
// Implementation: TLSaveObjectAction
//

#undef LOG_TAG
#define LOG_TAG @"TLSaveObjectAction"

@implementation TLSaveObjectAction

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext object:(nonnull id<TLRepositoryObject>)object withBlock:(nullable void (^)(TLBaseServiceErrorCode errorCode, id<TLRepositoryObject> _Nullable object))block {
    DDLogVerbose(@"%@ initWithTwinmeContext: %@ object: %@", LOG_TAG, twinmeContext, object);
    
    self = [super initWithTwinmeContext:twinmeContext timeLimit:10.0];
    
    if (self) {
        _object = object;
        _onSaveObjectAction = block;
    }
    return self;
}

- (void)onTwinlifeReady {
    DDLogVerbose(@"%@ onTwinlifeReady", LOG_TAG);

    [self onOperation];
}

- (void)onOperation {
    DDLogVerbose(@"%@ onOperation", LOG_TAG);
    
    // Save the object attributes.
    if ((self.state & SAVE_OBJECT) == 0) {
        self.state |= SAVE_OBJECT;

        TLBaseServiceErrorCode errorCode = [[self.twinmeContext getRepositoryService] saveAttributesWithObject:self.object];

        self.state |= SAVE_OBJECT_DONE;
        [self onSaveObjectWithErrorCode:errorCode object:self.object];
        [self onFinish];
        return;
    }
    if ((self.state & SAVE_OBJECT_DONE) == 0) {
        return;
    }

    [self onFinish];
}

- (void)fireErrorWithErrorCode:(TLBaseServiceErrorCode)errorCode {
    DDLogVerbose(@"%@ fireErrorWithErrorCode %d", LOG_TAG, errorCode);

    [self onSaveObjectWithErrorCode:errorCode object:nil];
    [self onFinish];
}

- (void)onSaveObjectWithErrorCode:(TLBaseServiceErrorCode)errorCode object:(nullable id<TLRepositoryObject>)object {
    DDLogVerbose(@"%@ onSaveObjectWithErrorCode: %d object: %@", LOG_TAG, errorCode, object);

    if (self.onSaveObjectAction) {
        self.onSaveObjectAction(errorCode, object);
        self.onSaveObjectAction = nil;
    }
}

@end
