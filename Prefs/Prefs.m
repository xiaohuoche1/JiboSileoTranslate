#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "PSListController.h"
#import "../Sources/JBSSettings.h"

// A static Objective-C class is discoverable through NSPrincipalClass/detail.
// Its superclass is provided by /System/Library/PrivateFrameworks/Preferences.
@interface JBSTPrefsController : PSListController
- (id)getEnabled:(PSSpecifier *)specifier;
- (void)setEnabled:(id)value specifier:(PSSpecifier *)specifier;
- (id)getMyMemory:(PSSpecifier *)specifier;
- (void)setMyMemory:(id)value specifier:(PSSpecifier *)specifier;
- (id)getBaidu:(PSSpecifier *)specifier;
- (void)setBaidu:(id)value specifier:(PSSpecifier *)specifier;
- (id)getBing:(PSSpecifier *)specifier;
- (void)setBing:(id)value specifier:(PSSpecifier *)specifier;
- (id)getOpenAI:(PSSpecifier *)specifier;
- (void)setOpenAI:(id)value specifier:(PSSpecifier *)specifier;
- (void)editBaiduAppID:(PSSpecifier *)specifier;
- (void)editBaiduKey:(PSSpecifier *)specifier;
- (void)editOpenAIBase:(PSSpecifier *)specifier;
- (void)editOpenAIKey:(PSSpecifier *)specifier;
- (void)editOpenAIModel:(PSSpecifier *)specifier;
@end

static UISwitch *JBSTFindSwitch(UIView *view) {
    if ([view isKindOfClass:UISwitch.class]) return (UISwitch *)view;
    for (UIView *child in view.subviews) {
        UISwitch *control = JBSTFindSwitch(child);
        if (control) return control;
    }
    return nil;
}

@implementation JBSTPrefsController

- (NSBundle *)bundle {
    return [NSBundle bundleForClass:JBSTPrefsController.class];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // Settings may have stayed resident while another process changed the file.
    JBSSettingsReload();
    [self refreshCredentialLabels];
    if ([self respondsToSelector:@selector(reloadSpecifiers)]) {
        [self reloadSpecifiers];
    }
}

- (NSArray *)specifiers {
    // Use the real inherited cache, which Preferences clears during reloads.
    // Do not redeclare a guessed ivar layout or keep an independent cache.
    Ivar cache = class_getInstanceVariable(PSListController.class, "_specifiers");
    NSArray *rows = cache ? object_getIvar(self, cache) : nil;
    if (!rows) {
        rows = [self loadSpecifiersFromPlistName:@"Root" target:self];
        if (rows && cache) object_setIvarWithStrongDefault(self, cache, rows);
    }
    // If a future OS removes that ivar, return the loaded rows uncached.
    return rows;
}

- (id)getEnabled:(PSSpecifier *)specifier {
    // This selector receives the PSSpecifier instance, not a defaults key.
    // JBSSettingsEnabled supplies YES before any setting has been saved.
    (void)specifier;
    JBSSettingsReload();
    return @(JBSSettingsEnabled());
}

- (UITableViewCell *)visibleCellForSpecifier:(PSSpecifier *)specifier {
    if (!specifier) return nil;
    // Prefer the exact cell associated with this specifier. Do not change every
    // UISwitch in the page or interpret the specifier itself as a key string.
    id cachedCell = [specifier propertyForKey:@"cellObject"];
    if ([cachedCell isKindOfClass:UITableViewCell.class]) return cachedCell;
    if ([self respondsToSelector:@selector(indexPathForSpecifier:)] &&
        [self respondsToSelector:@selector(table)]) {
        NSIndexPath *path = [self indexPathForSpecifier:specifier];
        if (path) return [[self table] cellForRowAtIndexPath:path];
    }
    return nil;
}

- (void)refreshEnabledSpecifier:(PSSpecifier *)specifier enabled:(BOOL)enabled {
    // Restore the live control first: a failed write must not leave an "on"
    // switch claiming a change that was never durably saved (or vice versa).
    UITableViewCell *cell = [self visibleCellForSpecifier:specifier];
    UISwitch *control = JBSTFindSwitch(cell.accessoryView);
    if (!control) control = JBSTFindSwitch(cell);
    [control setOn:enabled animated:YES];
    // Also make Preferences discard/re-read the row through getEnabled:.
    if (specifier && [self respondsToSelector:@selector(reloadSpecifier:animated:)]) {
        [self reloadSpecifier:specifier animated:NO];
    }
}

- (void)showWriteFailure:(NSString *)text {
    if (self.presentedViewController) {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, text);
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"设置未保存"
                                                                   message:text
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showSettingsWriteFailure {
    [self showWriteFailure:@"无法保存“启用翻译”设置，开关已恢复为当前已保存的状态。请检查偏好设置文件的写入权限后重试；现有隐私同意未被清除。"];
}

- (void)showProviderWriteFailure:(NSString *)label {
    [self showWriteFailure:[NSString stringWithFormat:@"无法保存“%@”设置，开关已恢复为当前已保存状态。请检查偏好设置文件写入权限后重试。", label]];
}

- (void)setProvider:(JBSTranslationProviderMask)provider value:(id)value specifier:(PSSpecifier *)specifier label:(NSString *)label {
    if (![value respondsToSelector:@selector(boolValue)]) { JBSSettingsReload(); [self refreshEnabledSpecifier:specifier enabled:JBSSettingsProviderToggled(provider)]; [self showProviderWriteFailure:label]; return; }
    BOOL requested=[value boolValue];
    BOOL saved=JBSSettingsSetTranslationProviderEnabled(provider,requested);
    JBSSettingsReload();
    BOOL actual=JBSSettingsProviderToggled(provider);
    [self refreshEnabledSpecifier:specifier enabled:actual];
    if (!saved || actual!=requested) [self showProviderWriteFailure:label];
}

- (id)getMyMemory:(PSSpecifier *)specifier { (void)specifier; return @(JBSSettingsProviderToggled(JBSTranslationProviderMyMemory)); }
- (void)setMyMemory:(id)value specifier:(PSSpecifier *)specifier { [self setProvider:JBSTranslationProviderMyMemory value:value specifier:specifier label:@"MyMemory"]; }
- (id)getBaidu:(PSSpecifier *)specifier { (void)specifier; return @(JBSSettingsProviderToggled(JBSTranslationProviderBaidu)); }
- (void)setBaidu:(id)value specifier:(PSSpecifier *)specifier { [self setProvider:JBSTranslationProviderBaidu value:value specifier:specifier label:@"百度翻译"]; }
- (id)getBing:(PSSpecifier *)specifier { (void)specifier; return @(JBSSettingsProviderToggled(JBSTranslationProviderBing)); }
- (void)setBing:(id)value specifier:(PSSpecifier *)specifier { [self setProvider:JBSTranslationProviderBing value:value specifier:specifier label:@"必应翻译"]; }
- (id)getOpenAI:(PSSpecifier *)specifier { (void)specifier; return @(JBSSettingsProviderToggled(JBSTranslationProviderOpenAICompatible)); }
- (void)setOpenAI:(id)value specifier:(PSSpecifier *)specifier { [self setProvider:JBSTranslationProviderOpenAICompatible value:value specifier:specifier label:@"OpenAI 兼容接口"]; }

- (void)setEnabled:(id)value specifier:(PSSpecifier *)specifier {
    // No -[super setPreferenceValue:specifier:], defaults domain, or independent
    // preference writer here. Both the tweak and this bundle use JBSSettings.
    // The shared writer owns persistence and any Darwin change notification.
    if (![value respondsToSelector:@selector(boolValue)]) {
        JBSSettingsReload();
        [self refreshEnabledSpecifier:specifier enabled:JBSSettingsEnabled()];
        [self showSettingsWriteFailure];
        return;
    }
    BOOL requested = [value boolValue];
    BOOL saved = JBSSettingsSetEnabled(requested);
    // Re-read the persisted value even when the shared writer reports failure.
    JBSSettingsReload();
    BOOL actual = JBSSettingsEnabled();
    [self refreshEnabledSpecifier:specifier enabled:actual];
    if (!saved || actual != requested) [self showSettingsWriteFailure];
}

#pragma mark - Credentials

- (PSSpecifier *)specifierWithIdentifier:(NSString *)identifier {
    for (PSSpecifier *row in self.specifiers) {
        if ([[row propertyForKey:@"id"] isEqual:identifier]) return row;
    }
    return nil;
}

- (NSString *)maskedValue:(NSString *)value keep:(NSUInteger)keep {
    if (!value.length) return @"未填写";
    if (keep==0) return [NSString stringWithFormat:@"已填写（%lu 位）",(unsigned long)value.length];
    if (value.length<=keep) return [NSString stringWithFormat:@"已填写（%lu 位）",(unsigned long)value.length];
    return [NSString stringWithFormat:@"%@…（%lu 位）",[value substringToIndex:keep],(unsigned long)value.length];
}

- (void)refreshCredentialLabels {
    JBSSettingsReload();
    NSDictionary *labels=@{
        @"btnBaiduAppID":[NSString stringWithFormat:@"百度 AppID：%@",JBSSettingsBaiduAppID().length?JBSSettingsBaiduAppID():@"未填写"],
        @"btnBaiduKey":[NSString stringWithFormat:@"百度密钥：%@",[self maskedValue:JBSSettingsBaiduKey() keep:0]],
        @"btnOpenAIBase":[NSString stringWithFormat:@"接口地址：%@",JBSSettingsOpenAIBaseURL()],
        @"btnOpenAIKey":[NSString stringWithFormat:@"接口密钥：%@",[self maskedValue:JBSSettingsOpenAIKey() keep:0]],
        @"btnOpenAIModel":[NSString stringWithFormat:@"模型：%@",JBSSettingsOpenAIModel()]
    };
    for (NSString *identifier in labels) {
        PSSpecifier *row=[self specifierWithIdentifier:identifier];
        if (!row) continue;
        NSString *text=labels[identifier];
        if (text.length>60) text=[[text substringToIndex:59] stringByAppendingString:@"…"];
        [row setProperty:text forKey:@"label"];
        if ([self respondsToSelector:@selector(reloadSpecifier:animated:)]) [self reloadSpecifier:row animated:NO];
    }
}

- (void)autoEnableProviderAfterCredentialChange {
    JBSSettingsReload();
    if (JBSSettingsBaiduConfigured() && !JBSSettingsProviderToggled(JBSTranslationProviderBaidu)) JBSSettingsSetTranslationProviderEnabled(JBSTranslationProviderBaidu,YES);
    if (JBSSettingsOpenAIConfigured() && !JBSSettingsProviderToggled(JBSTranslationProviderOpenAICompatible)) JBSSettingsSetTranslationProviderEnabled(JBSTranslationProviderOpenAICompatible,YES);
    JBSSettingsReload();
    [self refreshCredentialLabels];
}

- (void)promptForTitle:(NSString *)title key:(NSString *)key secure:(BOOL)secure clearable:(BOOL)clearable {
    JBSSettingsReload();
    NSString *current=JBSSettingsString(key);
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:title
                                                                 message:secure&&current.length?@"当前已填写。留空保存可清除，输入新值则覆盖。":nil
                                                          preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text=secure?@"":current;
        field.secureTextEntry=secure;
        field.autocapitalizationType=UITextAutocapitalizationTypeNone;
        field.autocorrectionType=UITextAutocorrectionTypeNo;
        field.clearButtonMode=UITextFieldViewModeWhileEditing;
        field.keyboardType=UIKeyboardTypeASCIICapable;
    }];
    __weak typeof(self) weakSelf=self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    if (clearable && current.length) {
        [alert addAction:[UIAlertAction actionWithTitle:@"清除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            (void)action;
            if (!JBSSettingsSetString(key,@"")) [weakSelf showWriteFailure:@"无法保存设置，请检查偏好设置文件写入权限后重试。"];
            [weakSelf refreshCredentialLabels];
        }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        (void)action;
        UITextField *field=alert.textFields.firstObject;
        NSString *text=field.text?:@"";
        if (!JBSSettingsSetString(key,text)) { [weakSelf showWriteFailure:@"无法保存设置，请检查偏好设置文件写入权限后重试。"]; return; }
        [weakSelf autoEnableProviderAfterCredentialChange];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)editBaiduAppID:(PSSpecifier *)specifier { (void)specifier; [self promptForTitle:@"百度翻译 AppID" key:@"BaiduAppID" secure:NO clearable:YES]; }
- (void)editBaiduKey:(PSSpecifier *)specifier { (void)specifier; [self promptForTitle:@"百度翻译密钥" key:@"BaiduKey" secure:YES clearable:YES]; }
- (void)editOpenAIBase:(PSSpecifier *)specifier { (void)specifier; [self promptForTitle:@"接口地址（…/v1）" key:@"OpenAIBaseURL" secure:NO clearable:NO]; }
- (void)editOpenAIKey:(PSSpecifier *)specifier { (void)specifier; [self promptForTitle:@"接口密钥" key:@"OpenAIKey" secure:YES clearable:YES]; }
- (void)editOpenAIModel:(PSSpecifier *)specifier { (void)specifier; [self promptForTitle:@"模型名" key:@"OpenAIModel" secure:NO clearable:NO]; }

@end
