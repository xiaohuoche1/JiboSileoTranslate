#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>

typedef NS_OPTIONS(NSUInteger, JBSTranslationProviderMask) {
    JBSTranslationProviderMyMemory = 1u << 0,
    JBSTranslationProviderGoogle = 1u << 1,
    JBSTranslationProviderLibreTranslateAstian = 1u << 2,
    JBSTranslationProviderLibreTranslateDE = 1u << 3
};

FOUNDATION_EXPORT CFStringRef const JBSSettingsDarwinNotification;
FOUNDATION_EXPORT BOOL JBSSettingsEnabled(void);
FOUNDATION_EXPORT NSString *JBSSettingsDisableToken(void);
FOUNDATION_EXPORT JBSTranslationProviderMask JBSSettingsTranslationProviders(void);
FOUNDATION_EXPORT void JBSSettingsReload(void);
FOUNDATION_EXPORT BOOL JBSSettingsSetEnabled(BOOL enabled);
FOUNDATION_EXPORT BOOL JBSSettingsSetTranslationProviderEnabled(JBSTranslationProviderMask provider, BOOL enabled);
