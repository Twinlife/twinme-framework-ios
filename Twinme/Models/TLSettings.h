/*
 *  Copyright (c) 2020-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

@class TLAttributeNameValue;

/**
 * Twinme Base Settings (readonly access to a list of properties).
 *
 * This class provides only readonly access to the properties to make sure we don't change a property on an
 * object by mistake, but we use specific method that also takes care of saving the object in the database.
 */

//
// Interface: TLBaseSpaceSettings
//
@interface TLBaseSettings : NSObject

/// The optional description.
@property (nullable) NSString *objectDescription;

- (nullable instancetype)init;

- (nullable instancetype)initWithSettings:(nonnull TLBaseSettings *)settings;

/// Get the boolean value associated with the name or return the default value.
- (BOOL)getBooleanWithName:(nonnull NSString *)name defaultValue:(BOOL)defaultValue;

/// Get the string value associated with the name or return the default value.
- (nonnull NSString *)getStringWithName:(nonnull NSString *)name defaultValue:(nonnull NSString *)defaultValue;

/// Get the color value associated with the name or return the default color.
- (nonnull UIColor *)getColorWithName:(nonnull NSString *)name defaultValue:(nonnull UIColor *)defaultValue;

/// Get the UUID value associated with the name or return nil if there is none.
- (nullable NSUUID *)getUUIDWithName:(nonnull NSString *)name;

/// Get a number (do not store a NSNumber to make sure we only store an integer and not a floating point).
- (int64_t)getNumberWithName:(nonnull NSString *)name defaultValue:(int64_t)defaultValue;

@end

//
// Interface: TLSpaceSettings
//

@interface TLSettings : TLBaseSettings

/// Important note: the types and format of values as stored in the settings must be compatible between iOS, Android, Desktop.

/// Set the boolean value for the given name.
- (void)setBooleanWithName:(nonnull NSString *)name value:(BOOL)value;

/// Set the string value for the given name.
- (void)setStringWithName:(nonnull NSString *)name value:(nullable NSString *)value;

/// Set the color value for the given name.
- (void)setColorWithName:(nonnull NSString *)name value:(nonnull UIColor *)value;

/// Set the UUID value for the given name.
- (void)setUUIDWithName:(nonnull NSString *)name value:(nonnull NSUUID *)value;

/// Set a number (do not store a NSNumber to make sure we only store an integer and not a floating point).
- (void)setNumberWithName:(nonnull NSString *)name value:(int64_t)value;

/// Remove the property with the given name.
- (void)removeWithName:(nonnull NSString *)name;

@end
