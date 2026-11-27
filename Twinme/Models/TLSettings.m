/*
 *  Copyright (c) 2019-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

//
// Synchronization based on copy-on-write pattern
//
// version: 1.3
//

#import <Twinlife/TLAttributeNameValue.h>

#import "TLTwinmeAttributes.h"
#import "TLSettings.h"
#import "TLSettings+Private.h"

//
// Implementation: TLBaseSettings
//

@implementation TLBaseSettings

- (nullable instancetype)init {
    
    self = [super init];
    if (self) {
        _properties = nil;
    }
    
    return self;
}

- (nullable instancetype)initWithSettings:(nonnull TLBaseSettings *)settings {
    
    self = [super init];
    if (self) {
        if (settings.properties) {
            _properties = [[NSMutableDictionary alloc] initWithDictionary:settings.properties];
        }
    }
    return self;
}

- (nullable instancetype)initWithUUID:(nonnull NSUUID *)uuid settings:(nonnull TLSettings *)settings {
    
    self = [super init];
    if (self) {
        if (settings.properties) {
            _properties = [[NSMutableDictionary alloc] initWithDictionary:settings.properties];
        }
    }
    return self;
}

- (BOOL)getBooleanWithName:(nonnull NSString *)name defaultValue:(BOOL)defaultValue {
    
    if (!self.properties) {
        
        return defaultValue;
    }
    
    NSString *value = self.properties[name];
    if (!value) {
        
        return defaultValue;
    }
    
    return [value isEqualToString:@"1"];
}

- (nonnull NSString *)getStringWithName:(nonnull NSString *)name defaultValue:(nonnull NSString *)defaultValue {
    
    if (!self.properties) {
        
        return defaultValue;
    }
    
    NSString *value = self.properties[name];
    if (!value) {
        
        return defaultValue;
    }
    
    return value;
}

- (nonnull UIColor *)getColorWithName:(nonnull NSString *)name defaultValue:(nonnull UIColor *)defaultValue {
    
    if (!self.properties) {
        
        return defaultValue;
    }
    
    NSString *value = self.properties[name];
    if (!value) {
        
        return defaultValue;
    }
    
    unsigned rgbValue = 0;
    NSScanner *scanner = [NSScanner scannerWithString:value];
    if (![scanner scanHexInt:&rgbValue]) {
        
        return defaultValue;
    }
    
    if (value.length == 6) {
        return [UIColor colorWithRed:((rgbValue & 0xFF0000) >> 16) / 255. green:((rgbValue & 0xFF00) >> 8) / 255. blue:(rgbValue & 0xFF) / 255. alpha:1.0];
        
    } else if (value.length == 8) {
        return [UIColor colorWithRed:((rgbValue & 0xFF000000) >> 24) / 255. green:((rgbValue & 0xFF0000) >> 16) / 255. blue:((rgbValue & 0xFF00) >> 8) / 255. alpha:(rgbValue & 0x0FF) / 255.];
        
    } else {
        return defaultValue;
    }
}

- (nullable NSUUID *)getUUIDWithName:(nonnull NSString *)name {
    
    if (!self.properties) {
        
        return nil;
    }
    
    NSString *value = self.properties[name];
    if (!value) {
        
        return nil;
    }
    
    return [[NSUUID alloc] initWithUUIDString:value];
}

- (int64_t)getNumberWithName:(nonnull NSString *)name defaultValue:(int64_t)defaultValue {

    if (!self.properties) {
        return defaultValue;
    }
    
    NSString *value = self.properties[name];
    if (!value) {
        return defaultValue;
    }

    NSNumberFormatter *formatter = [[NSNumberFormatter alloc] init];
    formatter.numberStyle = NSNumberFormatterDecimalStyle;
    NSNumber *num = [formatter numberFromString:value];
    if (num == nil) {
        return defaultValue;
    }
    return num.longLongValue;
}

- (nullable TLAttributeNameListValue *)exportProperties {
    
    if (!self.properties || self.properties.count == 0) {
        return nil;
    }
    
    NSMutableArray<TLAttributeNameValue *> *attributes = [[NSMutableArray alloc] init];
    for (NSString *name in self.properties) {
        [attributes addObject:[[TLAttributeNameStringValue alloc] initWithName:name stringValue:self.properties[name]]];
    }
    return [[TLAttributeNameListValue alloc] initWithName:@"properties" listValue:attributes];
}

- (void)updateWithAttributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes {
    
    NSMutableDictionary<NSString *, NSString *> *properties = [[NSMutableDictionary alloc] init];
    for (TLAttributeNameValue *attribute in attributes) {
        if ([attribute isKindOfClass:[TLAttributeNameStringValue class]]) {
            [properties setObject:(NSString *)attribute.value forKey:attribute.name];
        }
    }
    self.properties = properties;
}

@end

@implementation TLSettings

- (void)setBooleanWithName:(nonnull NSString *)name value:(BOOL)value {
    
    if (!self.properties) {
        self.properties = [[NSMutableDictionary alloc] init];
    }

    [self.properties setObject:value ? @"1" : @"0" forKey:name];
}

- (void)setStringWithName:(nonnull NSString *)name value:(nullable NSString *)value {
    
    if (!self.properties) {
        if (!value) {
            return;
        }

        self.properties = [[NSMutableDictionary alloc] init];
    } else if (!value) {
        [self.properties removeObjectForKey:name];
        return;
    }

    [self.properties setObject:value forKey:name];
}

- (void)setColorWithName:(nonnull NSString *)name value:(nonnull UIColor *)value {
    
    if (!self.properties) {
        self.properties = [[NSMutableDictionary alloc] init];
    }

    CGFloat red, green, blue, alpha;
    [value getRed:&red green:&green blue:&blue alpha:&alpha];
    long alphaValue = lround(alpha * 255);

    if (alphaValue == 255) {
        [self.properties setObject:[NSString stringWithFormat:@"%02lX%02lX%02lX", lroundf(red * 255), lroundf(green * 255), lroundf(blue * 255)] forKey:name];
    } else {
        [self.properties setObject:[NSString stringWithFormat:@"%02lX%02lX%02lX%02lX", lroundf(red * 255), lroundf(green * 255), lroundf(blue * 255), alphaValue] forKey:name];
    }
}

- (void)setUUIDWithName:(nonnull NSString *)name value:(nonnull NSUUID *)value {
    
    if (!self.properties) {
        self.properties = [[NSMutableDictionary alloc] init];
    }

    [self.properties setObject:value.UUIDString forKey:name];
}

- (void)setNumberWithName:(nonnull NSString *)name value:(int64_t)value {

    if (!self.properties) {
        self.properties = [[NSMutableDictionary alloc] init];
    }

    [self.properties setObject:[NSString stringWithFormat:@"%lld", value] forKey:name];
}

- (void)removeWithName:(nonnull NSString *)name {
    
    if (self.properties) {
        [self.properties removeObjectForKey:name];
    }
}

@end
