/*
 *  Copyright (c) 2024-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import "TLAbstractTwinmeExecutor.h"

//
// Interface: TLBindAccountMigrationExecutor
//

@class TLTwinmeContext;
@class TLAccountMigration;
@class TLPairInviteInvocation;

@interface TLBindAccountMigrationExecutor : TLAbstractConnectedTwinmeExecutor

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext invocation:(nonnull TLPairInviteInvocation *)invocation accountMigration:(nonnull TLAccountMigration *)accountMigration;


- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext accountMigration:(nonnull TLAccountMigration *)accountMigration peerTwincodeOutbound:(nonnull TLTwincodeOutbound *)peerTwincodeOutbound consumer:(nonnull void (^)(TLBaseServiceErrorCode errorCode, TLAccountMigration * _Nullable accountMigration))consumer;
@end
