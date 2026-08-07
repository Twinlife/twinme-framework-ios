/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import <Twinlife/TLTwinlifeContext.h>

//
// Interface: TLConversationOrchestrator
//

@class TLTwinmeContext;

@interface TLConversationOrchestrator : NSObject

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext;

- (void)onTwinlifeReady;

@end
