#import "JBSTranslator.h"
#import "../Sources/JBSSettings.h"

static NSError *JBSError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"com.jiboteng.sileotranslate" code:code userInfo:@{NSLocalizedDescriptionKey:message}];
}

NSArray<NSString *> *JBSChunks(NSString *text) {
    if (![text isKindOfClass:NSString.class] || !text.length) return nil;
    NSData *utf8=[text dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    if (!utf8 || utf8.length>10000) return nil;
    NSMutableArray *chunks=[NSMutableArray array];
    NSUInteger start=0, end=0, bytes=0;
    while (end<text.length) {
        NSRange range=[text rangeOfComposedCharacterSequenceAtIndex:end];
        NSUInteger size=[[text substringWithRange:range] lengthOfBytesUsingEncoding:NSUTF8StringEncoding;
        if (size>450) return nil;
        if (bytes+size>450) {
            [chunks addObject:[text substringWithRange:NSMakeRange(start,end-start)]];
            start=end; bytes=0;
        }
        end=NSMaxRange(range); bytes+=size;
        if (bytes>=320 && [[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember:[text characterAtIndex:range.location]]) {
            [chunks addObject:[text substringWithRange:NSMakeRange(start,end-start)]];
            start=end; bytes=0;
        }
    }
    if (end>start) [chunks addObject:[text substringFromIndex:start]];
    return chunks;
}

static NSString *JBSDecodeEntities(NSString *text) {
    for (NSArray *pair in @[@[@"&quot;",@"\""],@[@"&#39;",@"'"],@[@"&lt;",@"<"],@[@"&gt;",@">"],@[@"&amp;",@"&"]]) text=[text stringByReplacingOccurrencesOfString:pair[0] withString:pair[1]];
    return text;
}

NSString *JBSParseResponse(NSData *data, NSInteger status, NSError **error) {
    NSString *message= status==429 ? @"免费翻译额度已用尽，请稍后重试。" : @"MyMemory 暂时无法翻译，请稍后重试。";
    if (status==200 && data.length>0 && data.length<=262144) {
        id json=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if ([json isKindOfClass:NSDictionary.class]) {
            NSDictionary *obj=json;
            id quota=obj[@"quotaFinished"], rawStatus=obj[@"responseStatus"];
            BOOL exhausted=[quota respondsToSelector:@selector(boolValue)] && [quota boolValue];
            NSInteger resultStatus=[rawStatus respondsToSelector:@selector(integerValue)] ? [rawStatus integerValue] : -1;
            id result=obj[@"responseData"];
            NSString *text=[result isKindOfClass:NSDictionary.class] ? result[@"translatedText"] : nil;
            if (exhausted || resultStatus==429) message=@"免费翻译额度已用尽，请稍后重试。";
            else if (resultStatus==200 && [text isKindOfClass:NSString.class] && text.length && text.length<=16000) return JBSDecodeEntities(text);
        }
    }
    if (error) *error=JBSError(status,message);
    return nil;
}

NSString *JBSParseGoogleResponse(NSData *data, NSInteger status, NSError **error) {
    NSString *message=status==429 ? @"Google Translate 公共接口暂时限流，请稍后重试。" : @"Google Translate 公共接口暂时不可用，请稍后重试。";
    if (status==200 && data.length>0 && data.length<=262144) {
        id json=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if ([json isKindOfClass:NSArray.class]) {
            NSMutableString *result=[NSMutableString string];
            for (id group in (NSArray *)json) {
                if (![group isKindOfClass:NSArray.class]) continue;
                for (id segment in (NSArray *)group) {
                    if ([segment isKindOfClass:NSArray.class] && [(NSArray *)segment count]>0 && [segment[0] isKindOfClass:NSString.class]) [result appendString:segment[0]];
                }
            }
            if (result.length && result.length<=16000) return JBSDecodeEntities(result);
        }
    }
    if (error) *error=JBSError(status,message);
    return nil;
}

NSString *JBSParseLibreResponse(NSData *data, NSInteger status, NSError **error) {
    NSString *message=status==429 ? @"LibreTranslate 公共实例暂时限流，请稍后重试。" : @"LibreTranslate 公共实例暂时不可用，请稍后重试。";
    if (status==200 && data.length>0 && data.length<=262144) {
        id json=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSString *text=[json isKindOfClass:NSDictionary.class] ? json[@"translatedText"] : nil;
        if ([text isKindOfClass:NSString.class] && text.length && text.length<=16000) return JBSDecodeEntities(text);
        if ([json isKindOfClass:NSDictionary.class] && [json[@"error"] isKindOfClass:NSString.class]) message=json[@"error"];
    }
    if (error) *error=JBSError(status,message);
    return nil;
}

static NSString *JBSProviderName(JBSTranslationProviderMask provider) {
    switch (provider) {
        case JBSTranslationProviderMyMemory: return @"MyMemory";
        case JBSTranslationProviderGoogle: return @"Google Translate";
        case JBSTranslationProviderLibreTranslateAstian: return @"LibreTranslate（astian）";
        case JBSTranslationProviderLibreTranslateDE: return @"LibreTranslate（德国实例）";
        default: return @"翻译服务";
    }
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
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSUInteger index;
@property(nonatomic) NSUInteger providerIndex;
@end

@implementation JBSTranslator
- (instancetype)init {
    if ((self=[super init])) { _cache=[NSCache new]; _cache.countLimit=128; _cache.totalCostLimit=524288; }
    return self;
}
- (void)finish:(NSString *)text error:(NSError *)error {
    NSAssert(NSThread.isMainThread,@"main queue required");
    void (^done)(NSString *,NSError *)=self.completion; self.completion=nil;
    self.task=nil; [self.session invalidateAndCancel]; self.session=nil;
    self.chunks=nil; self.results=nil; self.providers=nil; self.lastError=nil; self.failedProviders=0;
    if (done) dispatch_async(dispatch_get_main_queue(),^{ done(text,error); });
}
- (void)cancel {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ [self cancel]; }); return; }
    self.generation++;
    [self finish:nil error:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]];
}
- (NSURLSessionConfiguration *)sessionConfiguration {
    return NSURLSessionConfiguration.ephemeralSessionConfiguration;
}
- (NSArray<NSNumber *> *)enabledProviders {
    JBSTranslationProviderMask mask=JBSSettingsTranslationProviders() & ~self.failedProviders;
    NSMutableArray *items=[NSMutableArray array];
    for (NSNumber *number in @[@(JBSTranslationProviderMyMemory),@(JBSTranslationProviderGoogle),@(JBSTranslationProviderLibreTranslateAstian),@(JBSTranslationProviderLibreTranslateDE)]) if (mask & number.unsignedIntegerValue) [items addObject:number];
    return items;
}
- (NSURLRequest *)requestForProvider:(JBSTranslationProviderMask)provider chunk:(NSString *)chunk {
    NSURL *url=nil; NSMutableURLRequest *request=nil;
    if (provider==JBSTranslationProviderMyMemory || provider==JBSTranslationProviderGoogle) {
        NSString *endpoint=provider==JBSTranslationProviderMyMemory ? @"https://api.mymemory.translated.net/get" : @"https://translate.googleapis.com/translate_a/single";
        NSURLComponents *components=[NSURLComponents componentsWithString:endpoint];
        components.queryItems=provider==JBSTranslationProviderMyMemory ? @[[NSURLQueryItem queryItemWithName:@"q" value:chunk],[NSURLQueryItem queryItemWithName:@"langpair" value:@"en|zh-CN"]] : @[[NSURLQueryItem queryItemWithName:@"client" value:@"gtx"],[NSURLQueryItem queryItemWithName:@"sl" value:@"en"],[NSURLQueryItem queryItemWithName:@"tl" value:@"zh-CN"],[NSURLQueryItem queryItemWithName:@"dt" value:@"t"],[NSURLQueryItem queryItemWithName:@"q" value:chunk]];
        url=components.URL; request=[NSMutableURLRequest requestWithURL:url];
    } else {
        NSString *endpoint=provider==JBSTranslationProviderLibreTranslateAstian ? @"https://translate.astian.org/translate" : @"https://de.libretranslate.com/translate";
        url=[NSURL URLWithString:endpoint]; request=[NSMutableURLRequest requestWithURL:url];
        NSDictionary *body=@{@"q":chunk,@"source":@"en",@"target":@"zh",@"format":@"text"};
        request.HTTPMethod=@"POST";
        request.HTTPBody=[NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    return request;
}
- (NSString *)cacheKeyForProvider:(JBSTranslationProviderMask)provider chunk:(NSString *)chunk {
    return [NSString stringWithFormat:@"%lu|%@",(unsigned long)provider,chunk];
}
- (void)finishAllProviders {
    NSError *error=self.lastError ?: JBSError(-2,@"没有可用的翻译服务。");
    if (self.providers.count>1 && self.lastError) error=JBSError(error.code,[NSString stringWithFormat:@"已尝试所有启用的翻译服务，仍无法翻译。最后原因：%@",error.localizedDescription]);
    [self finish:nil error:error];
}
- (void)requestCurrentChunk {
    if (!self.completion) return;
    while (self.providerIndex<self.providers.count && (self.failedProviders & self.providers[self.providerIndex].unsignedIntegerValue)) self.providerIndex++;
    if (self.providerIndex>=self.providers.count) { [self finishAllProviders]; return; }
    JBSTranslationProviderMask provider=self.providers[self.providerIndex].unsignedIntegerValue;
    NSString *chunk=self.chunks[self.index];
    NSString *cached=[self.cache objectForKey:[self cacheKeyForProvider:provider chunk:chunk]];
    if (cached) {
        [self.results addObject:cached]; self.index++; self.providerIndex=0; self.lastError=nil; [self next]; return;
    }
    NSURLRequest *request=[self requestForProvider:provider chunk:chunk];
    if (!request) { self.providerIndex++; [self requestCurrentChunk]; return; }
    NSUInteger generation=self.generation, providerIndex=self.providerIndex;
    __weak typeof(self) weakSelf=self;
    self.task=[self.session dataTaskWithRequest:request completionHandler:^(NSData *data,NSURLResponse *response,NSError *error) {
        dispatch_async(dispatch_get_main_queue(),^{
            JBSTranslator *strongSelf=weakSelf;
            if (!strongSelf || !strongSelf.completion || generation!=strongSelf.generation || providerIndex!=strongSelf.providerIndex) return;
            strongSelf.task=nil;
            if (error) {
                strongSelf.failedProviders|=provider;
                strongSelf.lastError=JBSError(error.code,[NSString stringWithFormat:@"%@：网络请求失败，请检查网络后重试。",JBSProviderName(provider)]);
                strongSelf.providerIndex++; [strongSelf requestCurrentChunk]; return;
            }
            NSInteger status=[response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)response statusCode] : 0;
            NSError *parseError=nil; NSString *translated=nil;
            if (provider==JBSTranslationProviderMyMemory) translated=JBSParseResponse(data,status,&parseError);
            else if (provider==JBSTranslationProviderGoogle) translated=JBSParseGoogleResponse(data,status,&parseError);
            else translated=JBSParseLibreResponse(data,status,&parseError);
            if (!translated) {
                strongSelf.failedProviders|=provider;
                strongSelf.lastError=parseError ?: JBSError(status,[NSString stringWithFormat:@"%@ 暂时不可用。",JBSProviderName(provider)]);
                strongSelf.providerIndex++; [strongSelf requestCurrentChunk]; return;
            }
            NSCharacterSet *ws=NSCharacterSet.whitespaceAndNewlineCharacterSet;
            NSUInteger left=0,right=chunk.length;
            while (left<right && [ws characterIsMember:[chunk characterAtIndex:left]]) left++;
            while (right>left && [ws characterIsMember:[chunk characterAtIndex:right-1]]) right--;
            translated=[NSString stringWithFormat:@"%@%@%@",[chunk substringToIndex:left],[translated stringByTrimmingCharactersInSet:ws],[chunk substringFromIndex:right]];
            [strongSelf.cache setObject:translated forKey:[strongSelf cacheKeyForProvider:provider chunk:chunk] cost:[translated lengthOfBytesUsingEncoding:NSUTF8StringEncoding]];
            [strongSelf.results addObject:translated]; strongSelf.index++; strongSelf.providerIndex=0; strongSelf.lastError=nil; [strongSelf next];
        });
    }];
    [self.task resume];
}
- (void)next {
    if (!self.completion) return;
    if (self.index>=self.chunks.count) { [self finish:[self.results componentsJoinedByString:@""] error:nil]; return; }
    NSString *chunk=self.chunks[self.index];
    NSCharacterSet *letters=[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"];
    if ([chunk rangeOfCharacterFromSet:letters].location==NSNotFound) { [self.results addObject:chunk]; self.index++; self.providerIndex=0; [self next]; return; }
    [self requestCurrentChunk];
}
- (void)translateText:(NSString *)text completion:(void (^)(NSString *,NSError *))completion {
    if (!NSThread.isMainThread) { NSString *copy=[text copy]; dispatch_async(dispatch_get_main_queue(),^{ [self translateText:copy completion:completion]; }); return; }
    [self cancel];
    self.completion=[completion copy]; self.chunks=JBSChunks(text); self.providers=[self enabledProviders];
    if (!self.chunks.count) { [self finish:nil error:JBSError(1,@"未找到可翻译文字，或正文超过 10000 字节。请翻译较短的详情页。")]; return; }
    if (!self.providers.count) { [self finish:nil error:JBSError(2,@"请在设置中至少开启一个翻译服务。")]; return; }
    NSURLSessionConfiguration *config=[self sessionConfiguration];
    config.HTTPCookieStorage=nil; config.HTTPCookieAcceptPolicy=NSHTTPCookieAcceptPolicyNever;
    config.HTTPShouldSetCookies=NO; config.URLCache=nil; config.requestCachePolicy=NSURLRequestReloadIgnoringLocalCacheData;
    config.timeoutIntervalForRequest=12; config.timeoutIntervalForResource=18;
    self.session=[NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:NSOperationQueue.mainQueue];
    self.results=[NSMutableArray array]; self.index=0; self.providerIndex=0; self.lastError=nil; self.failedProviders=0; [self next];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completionHandler {
    (void)session; (void)task; (void)response;
    NSSet *hosts=[NSSet setWithObjects:@"api.mymemory.translated.net",@"translate.googleapis.com",@"translate.astian.org",@"de.libretranslate.com",nil];
    NSString *host=request.URL.host.lowercaseString;
    BOOL allowed=[request.URL.scheme.lowercaseString isEqualToString:@"https"] && [hosts containsObject:host] && (!request.URL.port || request.URL.port.integerValue==443);
    completionHandler(allowed ? request : nil);
}
@end
