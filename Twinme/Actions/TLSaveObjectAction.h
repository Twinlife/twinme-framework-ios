/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLTwinmeAction.h"

@protocol TLRepositoryObject;

/**
 * Interface: TLSaveTwincodeAction
 *
 * A Twinme action to save the repository object attributes in the database.
 */

@interface TLSaveObjectAction : TLTwinmeAction

@property (nonatomic, readonly, nonnull) id<TLRepositoryObject> object;

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext object:(nonnull id<TLRepositoryObject>)object withBlock:(nullable void (^)(TLBaseServiceErrorCode errorCode, id<TLRepositoryObject> _Nullable object))block;

@end
