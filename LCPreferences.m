#import "LCPreferences.h"

NSString * const LCPrefsIdentifier = @"com.fabiswdevbeg.legacycam";
NSString * const LCPrefsCameraEnabledKey = @"CameraEnabled";
NSString * const LCPrefsChangedNotification = @"com.fabiswdevbeg.legacycam/preferenceschanged";

@implementation LCPreferences

+ (NSDictionary *)preferences {
    NSString *path = [NSString stringWithFormat:
        @"/var/mobile/Library/Preferences/%@.plist",
        LCPrefsIdentifier];
    return [NSDictionary dictionaryWithContentsOfFile:path];
}

+ (BOOL)isCameraEnabled {
    id value = [self preferences][LCPrefsCameraEnabledKey];

    if (!value) {
        return YES;
    }

    return [value boolValue];
}

+ (NSString *)accessToken {
    id value = [self preferences][@"AccessToken"];
    if (![value isKindOfClass:[NSString class]] || [value length] < 16 || [value length] > 128) {
        return nil;
    }
    NSCharacterSet *valid = [NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._~-"];
    return [value rangeOfCharacterFromSet:[valid invertedSet]].location == NSNotFound ? value : nil;
}

@end
