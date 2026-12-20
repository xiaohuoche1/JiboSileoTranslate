#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>

typedef NS_OPTIONS(NSUInteger, JBSTranslationProviderMask) {
    JBSTranslationProviderMyMemory = 1u << 0,
    JBSTranslationProviderBaidu = 1u << 1,
    JBSTranslationProviderOpenAICompatible = 1u << 2,
    JBSTranslationProviderBing = 1u << 3
};

FOUNDATION_EXPORT CFStringRef const JBSSettingsDarwinNotification;
FOUNDATION_EXPORT BOOL JBSSettingsEnabled(void);
FOUNDATION_EXPORT NSString *JBSSettingsDisableToken(void);
/// Toggles intersected with "usable": a keyed provider without credentials is
/// never attempted, so the UI never claims it was tried.
FOUNDATION_EXPORT JBSTranslationProviderMask JBSSettingsTranslationProviders(void);
FOUNDATION_EXPORT void JBSSettingsReload(void);
FOUNDATION_EXPORT BOOL JBSSettingsSetEnabled(BOOL enabled);
FOUNDATION_EXPORT BOOL JBSSettingsSetTranslationProviderEnabled(JBSTranslationProviderMask provider, BOOL enabled);
/// The stored switch value, independent of whether the provider has usable
/// credentials yet (that is what JBSSettingsTranslationProviders reports).
FOUNDATION_EXPORT BOOL JBSSettingsProviderToggled(JBSTranslationProviderMask provider);

/// Free-form credentials / endpoint values. Never logged and never sent
/// anywhere except the provider the user configured them for.
FOUNDATION_EXPORT NSString *JBSSettingsString(NSString *key);
FOUNDATION_EXPORT BOOL JBSSettingsSetString(NSString *key, NSString *value);

FOUNDATION_EXPORT NSString *JBSSettingsBaiduAppID(void);
FOUNDATION_EXPORT NSString *JBSSettingsBaiduKey(void);
FOUNDATION_EXPORT NSString *JBSSettingsOpenAIBaseURL(void);
FOUNDATION_EXPORT NSString *JBSSettingsOpenAIKey(void);
FOUNDATION_EXPORT NSString *JBSSettingsOpenAIModel(void);
FOUNDATION_EXPORT BOOL JBSSettingsBaiduConfigured(void);
FOUNDATION_EXPORT BOOL JBSSettingsOpenAIConfigured(void);
