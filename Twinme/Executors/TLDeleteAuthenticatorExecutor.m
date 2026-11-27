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

#import "TLDeleteAuthenticatorExecutor.h"
#import "TLTwinmeContextImpl.h"
#import "TLAuthenticatorProtocol.h"
#import "TLAuthenticator.h"

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

//
// Executor and delegates are running in the twinlife serial queue provided by the twinlife library
// Executor and delegates are retained between start() and stop() calls
//
// User foreground operation: must be connected with a timeout if connection does not work.
//

static const int INVOKE_TWINCODE_OUTBOUND = 1 << (TL_DELETE_OBJECT_LAST_STATE_BIT + 1);
static const int INVOKE_TWINCODE_OUTBOUND_DONE = 1 << (TL_DELETE_OBJECT_LAST_STATE_BIT + 2);

//
// Interface(): TLDeleteAuthenticatorExecutor
//

@interface TLDeleteAuthenticatorExecutor ()

@property (nonatomic, readonly, nullable) TLTwincodeOutbound *peerTwincodeOutbound;

- (void)onTwinlifeOnline;

- (void)onOperation;

- (void)onInvokeTwincode:(nullable NSUUID *)invocationId errorCode:(TLBaseServiceErrorCode)errorCode;

- (void)onErrorWithOperationId:(int)operationId errorCode:(TLBaseServiceErrorCode)errorCode errorParameter:(nullable NSString *)errorParameter;

@end

//
// Implementation: TLDeleteAuthenticatorExecutor
//

#undef LOG_TAG
#define LOG_TAG @"TLDeleteAuthenticatorExecutor"

@implementation TLDeleteAuthenticatorExecutor

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext requestId:(int64_t)requestId authenticator:(nonnull TLAuthenticator *)authenticator timeout:(NSTimeInterval)timeout {
    DDLogVerbose(@"%@ initWithTwinmeContext: %@ requestId: %lld authenticator: %@", LOG_TAG, twinmeContext, requestId, authenticator);

    self = [super initWithTwinmeContext:twinmeContext requestId:requestId object:authenticator invocationId:nil timeout:timeout];

    if (self) {
        _peerTwincodeOutbound = authenticator.peerTwincodeOutbound;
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
    // Step 1: invoke peer to unbind the authenticator on its side.
    //
    if (self.peerTwincodeOutbound) {

        if ((self.state & INVOKE_TWINCODE_OUTBOUND) == 0) {
            self.state |= INVOKE_TWINCODE_OUTBOUND;

            DDLogVerbose(@"%@ invokeTwincodeWithTwincode: %@", LOG_TAG, self.peerTwincodeOutbound);
            [[self.twinmeContext getTwincodeOutboundService] invokeTwincodeWithTwincode:self.peerTwincodeOutbound options:TLInvokeTwincodeWakeup action:[TLAuthenticatorProtocol ACTION_AUTH_UNBIND] attributes:nil withBlock:^(TLBaseServiceErrorCode errorCode, NSUUID *invocationId) {
                [self onInvokeTwincode:invocationId errorCode:errorCode];
            }];
            return;
        }
        if ((self.state & INVOKE_TWINCODE_OUTBOUND_DONE) == 0) {
            return;
        }
    }

    //
    // Step 2: unbind the inbound twincode, delete the twincode, the identity image and the object.
    //
    [super onOperation];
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

- (void)onFinishDeleteWithObject:(nonnull TLTwinmeObject *)object {
    DDLogVerbose(@"%@ onFinishDeleteWithObject: %@", LOG_TAG, object);

    //
    // Last Step
    //
    [self.twinmeContext onDeleteAuthenticatorWithRequestId:self.requestId authenticatorId:object.uuid];
}

- (void)onErrorWithOperationId:(int)operationId errorCode:(TLBaseServiceErrorCode)errorCode errorParameter:(nullable NSString *)errorParameter {
    DDLogVerbose(@"%@ onErrorWithOperationId: %d errorCode: %d errorParameter: %@", LOG_TAG, operationId, errorCode, errorParameter);

    // The delete operation succeeds if we get an item not found error.
    if (errorCode == TLBaseServiceErrorCodeItemNotFound || errorCode == TLBaseServiceErrorCodeExpired) {
        switch (operationId) {

            case INVOKE_TWINCODE_OUTBOUND:
                self.state |= INVOKE_TWINCODE_OUTBOUND_DONE;
                [self onOperation];
                return;

            default:
                break;
        }
    }

    [super onErrorWithOperationId:operationId errorCode:errorCode errorParameter:errorParameter];
}

@end
