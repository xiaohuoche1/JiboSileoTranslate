#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
FOUNDATION_EXPORT CFStringRef const JBSSettingsDarwinNotification;
FOUNDATION_EXPORT BOOL JBSSettingsEnabled(void);
// Changes only on a successful OFF write; survives a rapid OFF/ON while suspended.
FOUNDATION_EXPORT NSString *JBSSettingsDisableToken(void);
FOUNDATION_EXPORT void JBSSettingsReload(void);
FOUNDATION_EXPORT BOOL JBSSettingsSetEnabled(BOOL enabled);
