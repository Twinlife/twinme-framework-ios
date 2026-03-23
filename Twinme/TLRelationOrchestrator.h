/*
 *  Copyright (c) 2016-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import <Twinlife/TLTwinlifeContext.h>

//
// Interface: TLRelationOrchestrator
//

@class TLTwinmeContext;

@interface TLRelationOrchestrator : NSObject

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext;

- (void)onTwinlifeReady;

@end
