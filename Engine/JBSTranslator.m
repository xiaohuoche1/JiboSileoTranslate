#import "JBSTranslator.h"
#import "../Sources/JBSSettings.h"
#import <CommonCrypto/CommonDigest.h>
#import <stdlib.h>

static NSError *JBSError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"com.jiboteng.sileotranslate" code:code userInfo:@{NSLocalizedDescriptionKey: message}];
}
/// RFC 3986 form encoding: everything except unreserved characters is escaped,
/// so "&", "=", "+" and newlines inside the text cannot break the body.
static NSString *JBSFormEncode(NSString *value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    NSMutableCharacterSet *allowed=[NSMutableCharacterSet alphanumericCharacterSet];
    [allowed addCharactersInString:@"-._~"];
    return [value stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: @"";
}
NSArray<NSString *> *JBSChunks(NSString *text) {
    if (![text isKindOfClass:NSString.class] || !text.length) return nil;
    NSData *data=[text dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    if (!data || data.length>10000) return nil;
    NSMutableArray *out=[NSMutableArray array]; NSUInteger start=0,end=0,bytes=0;
    while (end<text.length) {
        NSRange range=[text rangeOfComposedCharacterSequenceAtIndex:end];
        NSUInteger size=[[text substringWithRange:range] lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        if (size>450) return nil;
        if (bytes+size>450) { [out addObject:[text substringWithRange:NSMakeRange(start,end-start)]]; start=end; bytes=0; }
        end=NSMaxRange(range); bytes+=size;
        if (bytes>=320 && [[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember:[text characterAtIndex:range.location]]) { [out addObject:[text substringWithRange:NSMakeRange(start,end-start)]]; start=end; bytes=0; }
    }
    if (end>start) [out addObject:[text substringFromIndex:start]];
    return out;
}
static NSString *JBSDecode(NSString *text) {
    for (NSArray *pair in @[@[@"&quot;", @"\""], @[@"&#39;", @"'"], @[@"&lt;", @"<"], @[@"&gt;", @">"], @[@"&amp;", @"&"]]) text=[text stringByReplacingOccurrencesOfString:pair[0] withString:pair[1]];
    return text;
}
NSString *JBSParseResponse(NSData *data, NSInteger status, NSError **error) {
    NSString *message=status==429 ? @"MyMemory 免费额度已用尽（按 IP 每日限额，次日恢复）。" : @"MyMemory 暂时无法翻译，请稍后重试。";
    if (status==200 && data.length && data.length<=262144) {
        id json=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if ([json isKindOfClass:NSDictionary.class]) {
            id quota=json[@"quotaFinished"], responseStatus=json[@"responseStatus"], response=json[@"responseData"];
            if ([quota respondsToSelector:@selector(boolValue)] && [quota boolValue]) message=@"MyMemory 免费额度已用尽（按 IP 每日限额，次日恢复）。";
            NSString *text=[response isKindOfClass:NSDictionary.class] ? response[@"translatedText"] : nil;
            // MyMemory answers quota exhaustion with HTTP 200 plus a warning in
            // translatedText; never surface that warning as a translation.
            if ([text rangeOfString:@"MYMEMORY WARNING"].location!=NSNotFound) {
                if (error) *error=JBSError(status,@"MyMemory 免费额度已用尽（按 IP 每日限额，次日恢复）。");
                return nil;
            }
            if ([responseStatus respondsToSelector:@selector(integerValue)] && [responseStatus integerValue]==200 && !([quota respondsToSelector:@selector(boolValue)] && [quota boolValue]) && [text isKindOfClass:NSString.class] && text.length && text.length<=16000) return JBSDecode(text);
        }
    }
    if (error) *error=JBSError(status,message); return nil;
}
NSString *JBSParseBaiduSign(NSString *appID, NSString *text, NSString *salt, NSString *key) {
    if (!appID.length || !text.length || !salt.length || !key.length) return nil;
    NSString *raw=[NSString stringWithFormat:@"%@%@%@%@",appID,text,salt,key];
    NSData *bytes=[raw dataUsingEncoding:NSUTF8StringEncoding];
    if (!bytes.length) return nil;
    unsigned char digest[CC_MD5_DIGEST_LENGTH]={0};
    // MD5 here is a protocol signature (Baidu requires it), not a security
    // boundary; silence the SDK deprecation without weakening any check.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    if (!CC_MD5(bytes.bytes,(CC_LONG)bytes.length,digest)) return nil;
#pragma clang diagnostic pop
    NSMutableString *hex=[NSMutableString stringWithCapacity:CC_MD5_DIGEST_LENGTH*2];
    for (int i=0;i<CC_MD5_DIGEST_LENGTH;i++) [hex appendFormat:@"%02x",digest[i]];
    return hex;
}
static NSString *JBSBaiduErrorText(id code) {
    NSString *value=[code isKindOfClass:NSString.class] ? code : ([code respondsToSelector:@selector(stringValue)] ? [code stringValue] : @"");
    NSDictionary *map=@{
        @"52001":@"百度接口请求超时，请重试",
        @"52002":@"百度接口系统错误，请重试",
        @"52003":@"百度 AppID 或密钥无效（未授权用户）",
        @"54000":@"百度接口必填参数为空",
        @"54001":@"百度接口签名错误，请核对 AppID 与密钥",
        @"54003":@"百度接口访问频率受限，请稍后重试",
        @"54004":@"百度账户余额不足",
        @"54005":@"百度长文本请求过于频繁，请稍后重试",
        @"58000":@"百度接口拒绝了本机 IP（请检查开放平台配置）",
        @"58001":@"百度接口不支持该语言方向",
        @"58002":@"百度翻译服务当前已关闭",
        @"90107":@"百度账号未通过认证或认证未生效"
    };
    NSString *text=map[value];
    return text.length ? text : [NSString stringWithFormat:@"百度翻译接口错误（%@）",value.length?value:@"未知"];
}
NSString *JBSParseBaiduResponse(NSData *data, NSInteger status, NSError **error) {
    NSString *message=status==429 ? @"百度接口访问频率受限，请稍后重试。" : @"百度翻译接口暂时不可用，请稍后重试。";
    if (status==200 && data.length && data.length<=262144) {
        id json=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if ([json isKindOfClass:NSDictionary.class]) {
            id code=json[@"error_code"];
            if (code && ![code isKindOfClass:NSNull.class]) {
                message=JBSBaiduErrorText(code);
            } else {
                NSMutableArray *lines=[NSMutableArray array];
                for (id row in json[@"trans_result"]) if ([row isKindOfClass:NSDictionary.class] && [row[@"dst"] isKindOfClass:NSString.class]) [lines addObject:row[@"dst"]];
                NSString *text=[lines componentsJoinedByString:@"\n"];
                if (text.length && text.length<=16000) return JBSDecode(text);
                message=@"百度接口返回了空译文";
            }
        }
    }
    if (error) *error=JBSError(status,message); return nil;
}
NSString *JBSParseOpenAIResponse(NSData *data, NSInteger status, NSError **error) {
    NSString *message=@"接口暂时不可用，请稍后重试。";
    if (status==401) message=@"接口密钥无效或已过期（请核对密钥）";
    else if (status==403) message=@"接口拒绝访问（密钥权限或地区限制）";
    else if (status==404) message=@"接口地址错误（请核对接口地址，应指向 …/v1）";
    else if (status==429) message=@"接口额度用尽或请求过于频繁";
    else if (status>=500) message=@"接口服务端异常，请稍后重试";
    if (status==200 && data.length && data.length<=262144) {
        id json=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if ([json isKindOfClass:NSDictionary.class]) {
            NSArray *choices=json[@"choices"];
            id first=[choices isKindOfClass:NSArray.class] && choices.count ? choices[0] : nil;
            id messageObject=[first isKindOfClass:NSDictionary.class] ? first[@"message"] : nil;
            NSString *text=[messageObject isKindOfClass:NSDictionary.class] ? messageObject[@"content"] : nil;
            if ([text isKindOfClass:NSString.class]) {
                text=[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if (text.length && text.length<=16000) return JBSDecode(text);
            }
            id errorObject=json[@"error"];
            NSString *detail=[errorObject isKindOfClass:NSDictionary.class] && [errorObject[@"message"] isKindOfClass:NSString.class] ? errorObject[@"message"] : nil;
            if (detail.length && detail.length<=200) message=detail;
        }
    }
    if (error) *error=JBSError(status,message); return nil;
}
static NSString *JBSProviderName(JBSTranslationProviderMask provider) {
    switch (provider) {
        case JBSTranslationProviderMyMemory: return @"MyMemory";
        case JBSTranslationProviderBaidu: return @"百度翻译";
        case JBSTranslationProviderOpenAICompatible: return @"OpenAI 兼容接口";
        default: return @"翻译服务";
    }
}
/// Only https, no credentials in the URL, no fragment: the key travels in the
/// Authorization header, never in a query string.
static NSURL *JBSOpenAIEndpoint(NSString *base) {
    NSString *text=[base isKindOfClass:NSString.class] ? [base stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
    while (text.length>1 && [text hasSuffix:@"/"]) text=[text substringToIndex:text.length-1];
    if (!text.length || ![text.lowercaseString hasPrefix:@"https://"]) return nil;
    if ([text rangeOfString:@"/chat/completions"].location==NSNotFound) text=[text stringByAppendingString:@"/chat/completions"];
    NSURLComponents *components=[NSURLComponents componentsWithString:text];
    if (!components || !components.host.length || components.user.length || components.password.length || components.fragment.length) return nil;
    return components.URL;
}
@interface JBSTranslator () <NSURLSessionTaskDelegate>
@property(nonatomic,strong) NSURLSession *session;
@property(nonatomic,strong) NSURLSessionDataTask *task;
@property(nonatomic,strong) NSCache<NSString *,NSString *> *cache;
@property(nonatomic,copy) void (^completion)(NSString *,NSError *);
@property(nonatomic,copy) NSArray<NSString *> *chunks;
@property(nonatomic,strong) NSMutableArray<NSString *> *results;
@property(nonatomic,copy) NSArray<NSNumber *> *providers;
@property(nonatomic,strong) NSError *lastError;
@property(nonatomic) JBSTranslationProviderMask failedProviders;
@property(nonatomic) BOOL noKeyedProvider;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSUInteger index;
@property(nonatomic) NSUInteger providerIndex;
@property(nonatomic) JBSTranslationProviderMask policyProviders;
@property(nonatomic,copy) NSString *policyToken;
@end
@implementation JBSTranslator
// Re-read durable policy at every asynchronous boundary; do not depend on
// Darwin delivery order or a provider array captured before Settings changed.
- (BOOL)policyStillValid {
    JBSSettingsReload();
    return JBSSettingsEnabled() && self.policyProviders==JBSSettingsTranslationProviders() && [self.policyToken isEqualToString:JBSSettingsDisableToken()];
}
- (instancetype)init { if ((self=[super init])) { _cache=[NSCache new]; _cache.countLimit=128; _cache.totalCostLimit=524288; } return self; }
- (void)finish:(NSString *)text error:(NSError *)error {
    NSAssert(NSThread.isMainThread,@"main queue required"); void (^done)(NSString *,NSError *)=self.completion; self.completion=nil;
    self.task=nil; [self.session invalidateAndCancel]; self.session=nil; self.chunks=nil; self.results=nil; self.providers=nil; self.lastError=nil; self.failedProviders=0;
    if (done) dispatch_async(dispatch_get_main_queue(),^{ done(text,error); });
}
- (void)cancel { if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ [self cancel]; }); return; } self.generation++; [self finish:nil error:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]]; }
- (NSURLSessionConfiguration *)sessionConfiguration { return NSURLSessionConfiguration.ephemeralSessionConfiguration; }
/// Fixed, documented fallback order: a keyed domestic API first, then the
/// user's own OpenAI-compatible endpoint, then the free public service.
- (NSArray<NSNumber *> *)enabledProviders {
    JBSTranslationProviderMask mask=JBSSettingsTranslationProviders() & ~self.failedProviders;
    NSArray *all=@[@(JBSTranslationProviderBaidu),@(JBSTranslationProviderOpenAICompatible),@(JBSTranslationProviderMyMemory)];
    NSMutableArray *out=[NSMutableArray array]; for (NSNumber *item in all) if (mask & item.unsignedIntegerValue) [out addObject:item]; return out;
}
- (NSMutableURLRequest *)baiduRequestForChunk:(NSString *)chunk error:(NSError **)error {
    NSString *appID=JBSSettingsBaiduAppID(), *key=JBSSettingsBaiduKey();
    if (!appID.length || !key.length) { if (error) *error=JBSError(3,@"百度翻译未填写 AppID 或密钥，请在设置中补全。"); return nil; }
    NSString *salt=[NSString stringWithFormat:@"%u",arc4random_uniform(900000000u)+100000000u];
    NSString *sign=JBSParseBaiduSign(appID,chunk,salt,key);
    if (!sign.length) { if (error) *error=JBSError(4,@"无法生成百度接口签名。"); return nil; }
    NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://fanyi-api.baidu.com/api/trans/vip/translate"]];
    request.HTTPMethod=@"POST";
    NSMutableArray *fields=[NSMutableArray array];
    for (NSArray *pair in @[@[@"q",chunk],@[@"from",@"en"],@[@"to",@"zh"],@[@"appid",appID],@[@"salt",salt],@[@"sign",sign]])
        [fields addObject:[NSString stringWithFormat:@"%@=%@",pair[0],JBSFormEncode(pair[1])]];
    [fields addObject:@"domain=common"];
    request.HTTPBody=[[fields componentsJoinedByString:@"&"] dataUsingEncoding:NSUTF8StringEncoding];
    [request setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
    return request;
}
- (NSURLRequest *)requestForProvider:(JBSTranslationProviderMask)provider chunk:(NSString *)chunk error:(NSError **)error {
    NSMutableURLRequest *request=nil;
    if (provider==JBSTranslationProviderMyMemory) {
        NSURLComponents *components=[NSURLComponents componentsWithString:@"https://api.mymemory.translated.net/get"];
        components.queryItems=@[[NSURLQueryItem queryItemWithName:@"q" value:chunk],[NSURLQueryItem queryItemWithName:@"langpair" value:@"en|zh-CN"]];
        request=[NSMutableURLRequest requestWithURL:components.URL];
    } else if (provider==JBSTranslationProviderBaidu) {
        request=[self baiduRequestForChunk:chunk error:error];
        if (!request) return nil;
    } else {
        NSURL *endpoint=JBSOpenAIEndpoint(JBSSettingsOpenAIBaseURL());
        NSString *key=JBSSettingsOpenAIKey();
        if (!endpoint) { if (error) *error=JBSError(5,@"接口地址无效：需以 https:// 开头并指向 …/v1 这样的地址。"); return nil; }
        if (!key.length) { if (error) *error=JBSError(6,@"未填写接口密钥，请在设置中补全。"); return nil; }
        request=[NSMutableURLRequest requestWithURL:endpoint]; request.HTTPMethod=@"POST";
        NSDictionary *body=@{@"model":JBSSettingsOpenAIModel(),@"temperature":@0,@"stream":@NO,@"messages":@[
            @{@"role":@"system",@"content":@"Translate the user's English text into Simplified Chinese. Preserve line breaks, punctuation, URLs and code. Reply with the translation only, no explanations."},
            @{@"role":@"user",@"content":chunk}]};
        request.HTTPBody=[NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        [request setValue:[NSString stringWithFormat:@"Bearer %@",key] forHTTPHeaderField:@"Authorization"];
    }
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    return request;
}
- (NSString *)cacheKey:(JBSTranslationProviderMask)provider chunk:(NSString *)chunk { return [NSString stringWithFormat:@"%lu|%@",(unsigned long)provider,chunk]; }
- (void)nextRequest {
    if (!self.completion) return;
    if (![self policyStillValid]) { [self cancel]; return; }
    while (self.providerIndex<self.providers.count && (self.failedProviders & self.providers[self.providerIndex].unsignedIntegerValue)) self.providerIndex++;
    if (self.providerIndex>=self.providers.count) {
        NSError *error=self.lastError ?: JBSError(-2,@"没有可用的翻译服务。");
        if (self.providers.count>1 && self.lastError) error=JBSError(error.code,[NSString stringWithFormat:@"已尝试 %lu 个可用翻译服务，仍未成功。最后原因：%@",(unsigned long)self.providers.count,error.localizedDescription]);
        if (self.noKeyedProvider) error=JBSError(error.code,[NSString stringWithFormat:@"%@\n\n当前只启用了公共免费接口。可在设置里填写「百度翻译开放平台」的 AppID/密钥，或「OpenAI 兼容接口」的密钥，国内网络下更稳定。",error.localizedDescription]);
        [self finish:nil error:error]; return;
    }
    JBSTranslationProviderMask provider=self.providers[self.providerIndex].unsignedIntegerValue; NSString *chunk=self.chunks[self.index]; NSString *cached=[self.cache objectForKey:[self cacheKey:provider chunk:chunk]];
    if (cached) { [self.results addObject:cached]; self.index++; self.providerIndex=0; self.lastError=nil; [self next]; return; }
    NSError *buildError=nil; NSURLRequest *request=[self requestForProvider:provider chunk:chunk error:&buildError];
    if (!request) { self.failedProviders|=provider; self.lastError=buildError; self.providerIndex++; [self nextRequest]; return; }
    NSUInteger generation=self.generation, providerIndex=self.providerIndex; __weak typeof(self) weakSelf=self;
    self.task=[self.session dataTaskWithRequest:request completionHandler:^(NSData *data,NSURLResponse *response,NSError *error) {
        dispatch_async(dispatch_get_main_queue(),^{ JBSTranslator *s=weakSelf; if (!s || !s.completion || generation!=s.generation || providerIndex!=s.providerIndex) return; if (![s policyStillValid]) { [s cancel]; return; } s.task=nil; NSString *translated=nil; NSError *parseError=nil;
            if (!error) { NSInteger status=[response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)response statusCode] : 0; if (provider==JBSTranslationProviderMyMemory) translated=JBSParseResponse(data,status,&parseError); else if (provider==JBSTranslationProviderBaidu) translated=JBSParseBaiduResponse(data,status,&parseError); else translated=JBSParseOpenAIResponse(data,status,&parseError); }
            if (!translated) { s.failedProviders|=provider; s.lastError=error ? JBSError(error.code,[NSString stringWithFormat:@"%@：网络请求失败（%@），请检查网络后重试。",JBSProviderName(provider),error.localizedDescription]) : parseError; s.providerIndex++; [s nextRequest]; return; }
            NSCharacterSet *ws=NSCharacterSet.whitespaceAndNewlineCharacterSet; NSUInteger left=0,right=chunk.length; while (left<right && [ws characterIsMember:[chunk characterAtIndex:left]]) left++; while (right>left && [ws characterIsMember:[chunk characterAtIndex:right-1]]) right--; translated=[NSString stringWithFormat:@"%@%@%@",[chunk substringToIndex:left],[translated stringByTrimmingCharactersInSet:ws],[chunk substringFromIndex:right]];
            [s.cache setObject:translated forKey:[s cacheKey:provider chunk:chunk] cost:[translated lengthOfBytesUsingEncoding:NSUTF8StringEncoding]]; [s.results addObject:translated]; s.index++; s.providerIndex=0; s.lastError=nil; [s next];
        });
    }]; [self.task resume];
}
- (void)next { if (!self.completion) return; if (![self policyStillValid]) { [self cancel]; return; } if (self.index>=self.chunks.count) { [self finish:[self.results componentsJoinedByString:@""] error:nil]; return; } NSString *chunk=self.chunks[self.index]; NSCharacterSet *letters=[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"]; if ([chunk rangeOfCharacterFromSet:letters].location==NSNotFound) { [self.results addObject:chunk]; self.index++; self.providerIndex=0; [self next]; return; } [self nextRequest]; }
- (void)translateText:(NSString *)text completion:(void (^)(NSString *,NSError *))completion {
    if (!NSThread.isMainThread) { NSString *copy=[text copy]; dispatch_async(dispatch_get_main_queue(),^{ [self translateText:copy completion:completion]; }); return; }
    JBSSettingsReload();
    [self translateText:text authorizedProviders:JBSSettingsTranslationProviders() controlToken:JBSSettingsDisableToken() completion:completion];
}
- (void)translateText:(NSString *)text authorizedProviders:(NSUInteger)providers controlToken:(NSString *)token completion:(void (^)(NSString *,NSError *))completion {
    if (!NSThread.isMainThread) { NSString *copy=[text copy], *boundToken=[token copy]; dispatch_async(dispatch_get_main_queue(),^{ [self translateText:copy authorizedProviders:providers controlToken:boundToken completion:completion]; }); return; }
    [self cancel]; JBSSettingsReload(); self.completion=[completion copy]; self.policyProviders=providers; self.policyToken=[token copy]; self.chunks=JBSChunks(text); self.providers=[self enabledProviders];
    self.noKeyedProvider=!JBSSettingsBaiduConfigured() && !JBSSettingsOpenAIConfigured();
    if (![self policyStillValid]) { [self cancel]; return; }
    if (!self.chunks.count) { [self finish:nil error:JBSError(1,@"未找到可翻译文字，或正文超过 10000 字节。请翻译较短的详情页。")]; return; }
    if (!self.providers.count) {
        NSString *message=JBSSettingsBaiduConfigured()||JBSSettingsOpenAIConfigured() ? @"已开启的翻译服务不可用，请检查设置。" : @"尚未配置可用的翻译服务：请先在设置中填写「百度翻译开放平台」或「OpenAI 兼容接口」的密钥（也可保留 MyMemory 但会受每日额度限制）。";
        [self finish:nil error:JBSError(2,message)]; return;
    }
    NSURLSessionConfiguration *config=[self sessionConfiguration]; config.HTTPCookieStorage=nil; config.HTTPCookieAcceptPolicy=NSHTTPCookieAcceptPolicyNever; config.HTTPShouldSetCookies=NO; config.URLCache=nil; config.requestCachePolicy=NSURLRequestReloadIgnoringLocalCacheData; config.timeoutIntervalForRequest=20; config.timeoutIntervalForResource=60;
    self.session=[NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:NSOperationQueue.mainQueue]; self.results=[NSMutableArray array]; self.index=0; self.providerIndex=0; self.lastError=nil; self.failedProviders=0; [self next];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completionHandler {
    (void)response;
    BOOL current=session==self.session && task==self.task && self.completion!=nil;
    BOOL policy=current && [self policyStillValid];
    NSURL *origin=task.originalRequest.URL, *target=request.URL;
    BOOL allowed=policy && [origin.scheme.lowercaseString isEqualToString:@"https"] && [target.scheme.lowercaseString isEqualToString:@"https"] && [target.host.lowercaseString isEqualToString:origin.host.lowercaseString] && (!target.port || target.port.integerValue==443) && !target.user.length && !target.password.length;
    completionHandler(allowed ? request : nil);
    if (current && !policy) [self cancel];
}
@end
