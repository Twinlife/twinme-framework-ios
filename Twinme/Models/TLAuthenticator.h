/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLCapabilities.h"
#import "TLTwinmeRepositoryObject.h"

//
// Interface: TLAuthenticator
//

@class TLSpace;
@class TLInvitation;
@class TLTwincodeOutbound;

/**
 * Authenticator: lets an external service authenticate a person through their device.
 *
 * For example, accessing the Kreds administration interface requires authenticating
 * with the Skred application. An Authenticator is close to a Contact: it is created on
 * the device once a pairing with the service has been completed, and it keeps the twincode
 * received in the invitation, because the public/private key pair exchanged and validated
 * with the service is bound to that twincode.
 *
 * Pairing: the user gives a Mini-Code to the service, the service obtains the device twincode
 * and public key from the signaling server, builds a challenge signed with its private key and
 * sends it through an `auth::invite` twincode invocation. The user enters the challenge
 * shown by the service on the device, the device verifies it, creates the Authenticator and
 * answers with an `auth::bind` invocation carrying the challenge signed with its private key.
 * The service finally gets a signed JWT token that it verifies with the device public key.
 *
 * Authentication: the service displays a challenge and sends an `auth::request` invocation
 * to the authentication twincode. The user is notified, types the challenge in the application,
 * the device signs it and returns the signature in an `auth::response` invocation.
 * A variant allows signing a content sent encrypted to the device in order to produce a proof.
 */
@interface TLAuthenticator : TLTwinmeObject

/// The space that owns this authenticator.
@property (nullable) TLSpace *space;

+ (nonnull NSUUID *)SCHEMA_ID;

+ (nonnull id<TLRepositoryObjectFactory>)FACTORY;

/// Get the service capabilities describing the operations it accepts.
- (nonnull TLCapabilities *)capabilities;

- (nullable NSUUID *)spaceId;

/// Use the invitation identity twincodes for the authenticator: the service already knows them.
- (void)setIdentityWithInvitation:(nonnull TLInvitation *)invitation;

/// Get the identifier format version of the relation recorded at bind time (see TLJsonWebToken).
/// Authenticators created before the property existed use format 1.
- (int)authVersion;

/// Record the identifier format version of the relation.  The object is not saved: this is
/// called while the authenticator is created, before it is stored in the database.
- (void)setAuthVersion:(int)version;

@end
