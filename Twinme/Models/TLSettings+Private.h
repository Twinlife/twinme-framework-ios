/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

@class TLAttributeNameValue;
@class TLAttributeNameListValue;

//
// Interface: TLBaseSpaceSettings
//
@interface TLBaseSettings ()

/// An optional set of configuration properties (internal for TLSettings and TLSpaceSettings.
@property (nullable) NSMutableDictionary<NSString *, NSString *> *properties;

- (nullable TLAttributeNameListValue *)exportProperties;

- (void)updateWithAttributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes;

@end
