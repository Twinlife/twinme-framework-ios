/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

//
// Interface: TLConferenceProtocol
//

#define CONFERENCE_PROTOCOL_PARAM_DATE       @"date"
#define CONFERENCE_PROTOCOL_PARAM_START_DATE @"startDate"

@class TLTwincode;

@interface TLConferenceProtocol : NSObject

+ (nonnull NSString *)ACTION_JOIN;

+ (nonnull NSString *)ACTION_START;

+ (nonnull NSString *)ACTION_STOP;

@end
