#import "JBSSettings.h"
CFStringRef const JBSSettingsDarwinNotification=CFSTR("com.jiboteng.sileotranslate.settings.changed");
static BOOL JBSSettingsCached=YES;
static JBSTranslationProviderMask JBSProvidersCached=0;
static BOOL JBSSettingsLoaded=NO;
static NSString *JBSSettingsToken=@"";
static NSDictionary *JBSStringsCached=nil;
static NSString *const JBSDefaultOpenAIBaseURL=@"https://api.deepseek.com/v1";
static NSString *const JBSDefaultOpenAIModel=@"deepseek-chat";
static NSString *JBSSettingsPath(void) {
#ifdef JBS_SETTINGS_TESTING
    return [NSProcessInfo.processInfo.environment[@"JBS_SETTINGS_TEST_PATH"] stringByStandardizingPath];
#else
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
static BOOL JBSSettingsDecode(NSDictionary *dict,NSString *key,BOOL defaultValue,BOOL *valid) {
    if (!valid || !*valid) return NO;
    id value=dict[key];
    if (!value) return defaultValue;
    if (![value isKindOfClass:NSNumber.class]) { *valid=NO; return NO; }
    return [value boolValue];
}
/// Trims surrounding whitespace/newlines; rejects non-strings, control
/// characters and unreasonable lengths so a malformed plist can never turn
/// into a half-valid URL or an oversized header value.
static NSString *JBSSettingsDecodeString(NSDictionary *dict,NSString *key,NSString *defaultValue,BOOL *valid) {
    if (!valid || !*valid) return defaultValue;
    id value=dict[key];
    if (!value) return defaultValue;
    if (![value isKindOfClass:NSString.class]) { *valid=NO; return defaultValue; }
    NSString *text=[(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (text.length>2048) { *valid=NO; return defaultValue; }
    NSCharacterSet *control=[NSCharacterSet controlCharacterSet];
    if (text.length && [text rangeOfCharacterFromSet:control].location!=NSNotFound) { *valid=NO; return defaultValue; }
    return text;
}
static BOOL JBSSettingsBaiduUsable(NSString *appID,NSString *key) { return appID.length>0 && key.length>0; }
static BOOL JBSSettingsOpenAIUsable(NSString *key) { return key.length>0; }
static JBSTranslationProviderMask JBSSettingsDecodeProviders(NSDictionary *dict,BOOL valid,NSString *baiduAppID,NSString *baiduKey,NSString *openAIKey) {
    if (!valid) return 0;
    BOOL ok=YES;
    BOOL myMemory=JBSSettingsDecode(dict,@"ProviderMyMemory",YES,&ok);
    BOOL baidu=JBSSettingsDecode(dict,@"ProviderBaidu",YES,&ok);
    BOOL openAI=JBSSettingsDecode(dict,@"ProviderOpenAICompatible",YES,&ok);
    BOOL bing=JBSSettingsDecode(dict,@"ProviderBing",YES,&ok);
    if (!ok) return 0;
    JBSTranslationProviderMask mask=0;
    if (myMemory) mask|=JBSTranslationProviderMyMemory;
    // A keyed provider that has no credentials is reported as unusable instead
    // of being attempted (and then blamed) on every translation.
    if (baidu && JBSSettingsBaiduUsable(baiduAppID,baiduKey)) mask|=JBSTranslationProviderBaidu;
    if (openAI && JBSSettingsOpenAIUsable(openAIKey)) mask|=JBSTranslationProviderOpenAICompatible;
    // Bing needs no credentials: one switch is all it takes.
    if (bing) mask|=JBSTranslationProviderBing;
    return mask;
}
void JBSSettingsReload(void) {
    BOOL valid=NO; NSDictionary *dict=JBSSettingsRead(&valid);
    BOOL boolValid=valid;
    JBSSettingsCached=JBSSettingsDecode(dict,@"Enabled",YES,&boolValid);
    NSString *baiduAppID=JBSSettingsDecodeString(dict,@"BaiduAppID",@"",&boolValid);
    NSString *baiduKey=JBSSettingsDecodeString(dict,@"BaiduKey",@"",&boolValid);
    NSString *openAIBase=JBSSettingsDecodeString(dict,@"OpenAIBaseURL",JBSDefaultOpenAIBaseURL,&boolValid);
    NSString *openAIKey=JBSSettingsDecodeString(dict,@"OpenAIKey",@"",&boolValid);
    NSString *openAIModel=JBSSettingsDecodeString(dict,@"OpenAIModel",JBSDefaultOpenAIModel,&boolValid);
    JBSProvidersCached=JBSSettingsDecodeProviders(dict,valid && boolValid,baiduAppID,baiduKey,openAIKey);
    JBSStringsCached=valid && boolValid ? @{@"BaiduAppID":baiduAppID,@"BaiduKey":baiduKey,@"OpenAIBaseURL":openAIBase,@"OpenAIKey":openAIKey,@"OpenAIModel":openAIModel} : @{};
    JBSSettingsLoaded=YES;
    id token=dict[@"DisableToken"];
    JBSSettingsToken=valid && (!token || [token isKindOfClass:NSString.class]) ? [token copy] ?: @"" : @"invalid";
    if (token && ![token isKindOfClass:NSString.class]) { JBSSettingsCached=NO; JBSProvidersCached=0; }
}
BOOL JBSSettingsEnabled(void) {
    if (!JBSSettingsLoaded) JBSSettingsReload();
    return JBSSettingsCached;
}
NSString *JBSSettingsDisableToken(void) {
    if (!JBSSettingsLoaded) JBSSettingsReload();
    return JBSSettingsToken;
}
JBSTranslationProviderMask JBSSettingsTranslationProviders(void) {
    if (!JBSSettingsLoaded) JBSSettingsReload();
    return JBSProvidersCached;
}
NSString *JBSSettingsString(NSString *key) {
    if (!JBSSettingsLoaded) JBSSettingsReload();
    id value=JBSStringsCached[key];
    return [value isKindOfClass:NSString.class] ? value : @"";
}
NSString *JBSSettingsBaiduAppID(void) { return JBSSettingsString(@"BaiduAppID"); }
NSString *JBSSettingsBaiduKey(void) { return JBSSettingsString(@"BaiduKey"); }
NSString *JBSSettingsOpenAIBaseURL(void) { NSString *value=JBSSettingsString(@"OpenAIBaseURL"); return value.length ? value : JBSDefaultOpenAIBaseURL; }
NSString *JBSSettingsOpenAIKey(void) { return JBSSettingsString(@"OpenAIKey"); }
NSString *JBSSettingsOpenAIModel(void) { NSString *value=JBSSettingsString(@"OpenAIModel"); return value.length ? value : JBSDefaultOpenAIModel; }
BOOL JBSSettingsBaiduConfigured(void) { return JBSSettingsBaiduUsable(JBSSettingsBaiduAppID(),JBSSettingsBaiduKey()); }
BOOL JBSSettingsOpenAIConfigured(void) { return JBSSettingsOpenAIUsable(JBSSettingsOpenAIKey()); }
static BOOL JBSSettingsWrite(NSDictionary *dict) {
    NSString *path=JBSSettingsPath();
    NSData *data=[NSPropertyListSerialization dataWithPropertyList:dict format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    return path.length && data && [data writeToFile:path options:NSDataWritingAtomic error:NULL];
}
static NSString *JBSProviderKey(JBSTranslationProviderMask provider) {
    switch (provider) {
        case JBSTranslationProviderMyMemory: return @"ProviderMyMemory";
        case JBSTranslationProviderBaidu: return @"ProviderBaidu";
        case JBSTranslationProviderOpenAICompatible: return @"ProviderOpenAICompatible";
        case JBSTranslationProviderBing: return @"ProviderBing";
        default: return nil;
    }
}
BOOL JBSSettingsSetEnabled(BOOL enabled) {
    BOOL valid=NO; NSDictionary *dict=JBSSettingsRead(&valid);
    if (!valid || !JBSSettingsPath().length) { JBSSettingsReload(); return NO; }
    NSMutableDictionary *next=[dict mutableCopy]; next[@"Enabled"]=@(enabled);
    if (!enabled) next[@"DisableToken"]=NSUUID.UUID.UUIDString;
    if (!JBSSettingsWrite(next)) { JBSSettingsReload(); return NO; }
    JBSSettingsReload();
    if (JBSSettingsCached!=enabled) return NO;
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),JBSSettingsDarwinNotification,NULL,NULL,YES);
    return YES;
}
BOOL JBSSettingsProviderToggled(JBSTranslationProviderMask provider) {
    NSString *key=JBSProviderKey(provider);
    if (!key) return NO;
    BOOL valid=NO; NSDictionary *dict=JBSSettingsRead(&valid);
    if (!valid) return NO;
    BOOL ok=YES;
    BOOL value=JBSSettingsDecode(dict,key,YES,&ok);
    return ok && value;
}
BOOL JBSSettingsSetTranslationProviderEnabled(JBSTranslationProviderMask provider,BOOL enabled) {
    NSString *key=JBSProviderKey(provider);
    if (!key) return NO;
    BOOL valid=NO; NSDictionary *dict=JBSSettingsRead(&valid);
    if (!valid || !JBSSettingsPath().length) { JBSSettingsReload(); return NO; }
    NSMutableDictionary *next=[dict mutableCopy]; next[key]=@(enabled);
    // Persist every real provider transition, including an OFF/ON pair while
    // Sileo is suspended and Darwin notifications are coalesced.
    BOOL previousValid=YES;
    BOOL previous=JBSSettingsDecode(dict,key,YES,&previousValid);
    if (!enabled && (!previousValid || previous)) next[@"DisableToken"]=NSUUID.UUID.UUIDString;
    if (!JBSSettingsWrite(next)) { JBSSettingsReload(); return NO; }
    JBSSettingsReload();
    // The stored toggle is what the switch shows. Whether the provider is
    // actually usable (credentials present) is a separate question answered by
    // JBSSettingsTranslationProviders().
    if (JBSSettingsProviderToggled(provider)!=enabled) return NO;
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),JBSSettingsDarwinNotification,NULL,NULL,YES);
    return YES;
}
BOOL JBSSettingsSetString(NSString *key,NSString *value) {
    if (![key isKindOfClass:NSString.class] || key.length==0 || key.length>64) return NO;
    BOOL valid=NO; NSDictionary *dict=JBSSettingsRead(&valid);
    if (!valid || !JBSSettingsPath().length) { JBSSettingsReload(); return NO; }
    NSMutableDictionary *next=[dict mutableCopy];
    NSString *text=[value isKindOfClass:NSString.class] ? [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
    if (text.length>2048) { JBSSettingsReload(); return NO; }
    if (text.length) next[key]=[text copy]; else [next removeObjectForKey:key];
    // Any credential edit invalidates consent-bound readers exactly like a
    // provider toggle does.
    next[@"DisableToken"]=NSUUID.UUID.UUIDString;
    if (!JBSSettingsWrite(next)) { JBSSettingsReload(); return NO; }
    JBSSettingsReload();
    if (![JBSSettingsString(key) isEqualToString:text]) return NO;
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),JBSSettingsDarwinNotification,NULL,NULL,YES);
    return YES;
}
