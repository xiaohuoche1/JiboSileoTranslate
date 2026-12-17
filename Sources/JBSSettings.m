#import "JBSSettings.h"
CFStringRef const JBSSettingsDarwinNotification=CFSTR("com.jiboteng.sileotranslate.settings.changed");
static BOOL JBSSettingsCached=YES;
static BOOL JBSSettingsLoaded=NO;
static NSString *JBSSettingsToken=@"";
static NSString *JBSSettingsPath(void) {
#ifdef JBS_SETTINGS_TESTING
    return [NSProcessInfo.processInfo.environment[@"JBS_SETTINGS_TEST_PATH"] stringByStandardizingPath];
#else
    // Separate from Sileo's consent defaults. Resolve mobile's real home on both
    // rootless and RootHide instead of embedding a randomized jailbreak root.
    NSString *home=NSHomeDirectoryForUser(@"mobile");
    return home.length ? [home stringByAppendingPathComponent:@"Library/Preferences/com.jiboteng.sileotranslate.controls.plist"] : nil;
#endif
}
static NSDictionary *JBSSettingsRead(BOOL *valid) {
    NSString *path=JBSSettingsPath();
    if (!path.length) { *valid=NO; return nil; }
    NSError *error=nil;
    NSData *data=[NSData dataWithContentsOfFile:path options:0 error:&error];
    if (!data) {
        *valid=[error.domain isEqualToString:NSCocoaErrorDomain] && error.code==NSFileReadNoSuchFileError;
        return *valid ? @{} : nil;
    }
    id value=[NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
    *valid=[value isKindOfClass:NSDictionary.class];
    return *valid ? value : nil;
}
static BOOL JBSSettingsDecode(NSDictionary *dict,BOOL valid) {
    if (!valid) return NO; // Unreadable/corrupt preferences fail closed.
    id value=dict[@"Enabled"];
    return !value ? YES : ([value isKindOfClass:NSNumber.class] && [value boolValue]);
}
void JBSSettingsReload(void) {
    BOOL valid=NO; NSDictionary *dict=JBSSettingsRead(&valid);
    JBSSettingsCached=JBSSettingsDecode(dict,valid); JBSSettingsLoaded=YES;
    id token=dict[@"DisableToken"];
    JBSSettingsToken=valid && (!token || [token isKindOfClass:NSString.class]) ? [token copy] ?: @"" : @"invalid";
    if (token && ![token isKindOfClass:NSString.class]) JBSSettingsCached=NO;
}
BOOL JBSSettingsEnabled(void) {
    if (!JBSSettingsLoaded) JBSSettingsReload();
    return JBSSettingsCached;
}
NSString *JBSSettingsDisableToken(void) {
    if (!JBSSettingsLoaded) JBSSettingsReload();
    return JBSSettingsToken;
}
BOOL JBSSettingsSetEnabled(BOOL enabled) {
    BOOL valid=NO; NSDictionary *dict=JBSSettingsRead(&valid);
    NSString *path=JBSSettingsPath();
    if (!valid || !path.length) { JBSSettingsReload(); return NO; }
    NSMutableDictionary *next=[dict mutableCopy]; next[@"Enabled"]=@(enabled);
    if (!enabled) next[@"DisableToken"]=NSUUID.UUID.UUIDString;
    NSData *data=[NSPropertyListSerialization dataWithPropertyList:next format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    if (!data || ![data writeToFile:path options:NSDataWritingAtomic error:NULL]) { JBSSettingsReload(); return NO; }
    JBSSettingsReload();
    if (JBSSettingsCached!=enabled) return NO;
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),JBSSettingsDarwinNotification,NULL,NULL,YES);
    return YES;
}
