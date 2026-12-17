#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
FOUNDATION_EXPORT CFStringRef const JBSSettingsDarwinNotification;
FOUNDATION_EXPORT BOOL JBSSettingsEnabled(void);
FOUNDATION_EXPORT void JBSSettingsReload(void);
FOUNDATION_EXPORT BOOL JBSSettingsSetEnabled(BOOL enabled);
