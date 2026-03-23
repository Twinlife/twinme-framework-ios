/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import <Twinlife/TLTwincode.h>
#import <Twinlife/TLAttributeNameValue.h>

#import "TLConferenceProtocol.h"

//
// Implementation: TLConferenceProtocol
//

@implementation TLConferenceProtocol

+ (nonnull NSString *)ACTION_JOIN {
    
    return @"conference::join";
}

+ (nonnull NSString *)ACTION_START {

    return @"conference::start";
}

+ (nonnull NSString *)ACTION_STOP {
    
    return @"conference::stop";
}

@end
