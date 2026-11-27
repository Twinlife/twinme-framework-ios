/*
 *  Copyright (c) 2015-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import <Twinlife/TLConversationService.h>
#import <Twinlife/TLPeerConnectionService.h>

typedef NS_OPTIONS(NSInteger, TLConferenceEvent) {
    /// A first participant is waiting for the conference to start.
    TLConferenceEventJoin,
    /// The conference has started (at least 2 participants joined).
    TLConferenceEventStart,
    /// The conference is finished (every participant left the conference).
    TLConferenceEventStop
};

@class TLTwinmeContext;
@class TLContact;
@class TLCallReceiver;
@class TLAttributeNameValue;
@class TLAccountMigration;
@class TLAuthenticatorRequest;
@protocol TLOriginator;

@protocol TLNotificationCenter <NSObject>

- (void)onIncomingCallWithContact:(nonnull id<TLOriginator>)contact peerConnectionId:(nonnull NSUUID *)peerConnectionId offer:(nonnull TLOffer *)offer;

- (void)onIncomingMigrationWithAccountMigration:(nonnull TLAccountMigration *)accountMigration peerConnectionId:(nonnull NSUUID *)peerConnectionId;

- (void)onPopDescriptorWithContact:(nonnull id<TLOriginator>)contact conversationId:(nonnull NSUUID *)conversationId descriptor:(nonnull TLDescriptor *)descriptor;

- (void)onJoinGroupWithGroup:(nonnull id<TLOriginator>)group conversationId:(nonnull NSUUID *)conversationId;

- (void)onUpdateDescriptorWithContact:(nonnull id<TLOriginator>)contact conversationId:(nonnull NSUUID *)conversationId descriptor:(nonnull TLDescriptor *)descriptor updateType:(TLConversationServiceUpdateType)updateType;

- (void)onUpdateAnnotationsWithContact:(nonnull id<TLOriginator>)contact conversationId:(nonnull NSUUID *)conversationId descriptor:(nonnull TLDescriptor *)descriptor annotatingUser:(nonnull TLTwincodeOutbound *)annotatingUser annotations:(nonnull NSSet<TLDescriptorAnnotation *> *)annotations;

- (void)onSetActiveConversationWithConversationId:(nonnull NSUUID *)conversationId;

- (void)onNewContactWithContact:(nonnull id<TLOriginator>)contact;

- (void)onUnbindContactWithContact:(nonnull id<TLOriginator>)contact;

- (void)onUpdateContactWithContact:(nonnull id<TLOriginator>)contact updatedAttributes:(nonnull NSArray<TLAttributeNameValue *> *)updatedAttributes;

- (void)updateApplicationBadgeNumber:(NSInteger)applicationBadgeNumber;

- (void)cancelWithNotificationId:(nonnull NSUUID *)notificationId;

@optional

- (void)onConferenceEventWithConference:(nonnull TLCallReceiver *)conference event:(TLConferenceEvent)event date:(int64_t)date;

/// A bind or authenticate request was received from a service: post a notification so that the user can
/// enter the challenge code shared with the service and accept or decline the request.  The challenge
/// code is never passed through the signaling server.
- (void)onAuthenticateRequestWithRequest:(nonnull TLAuthenticatorRequest *)request;

@end
