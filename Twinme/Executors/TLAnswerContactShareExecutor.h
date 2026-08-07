/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import "TLAbstractTwinmeExecutor.h"
#import <Twinlife/TLConversationService.h>

//
// Interface: TLAnswerContactShareExecutor
//

@class TLTwinmeContext;

@interface TLAnswerContactShareExecutor : TLAbstractConnectedTwinmeExecutor

- (nonnull instancetype)initWithTwinmeContext:(nonnull TLTwinmeContext *)twinmeContext conversation:(nonnull id<TLConversation>)conversation contactShareDescriptor:(nonnull TLContactShareDescriptor *)contactShareDescriptor space:(nonnull TLSpace *)space answer:(TLInvitationDescriptorStatusType)answer autoAnswer:(BOOL)autoAnswer;

@end
