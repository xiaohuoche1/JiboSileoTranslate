#import "JBSTranslator.h"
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
        NSUInteger size=[[text substringWithRange:range] lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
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
NSString *JBSParseResponse(NSData *data, NSInteger status, NSError **error) {
    NSString *message=@"翻译服务暂不可用，请稍后重试。";
    if (status==429) message=@"免费翻译额度已用尽，请稍后重试。";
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
            else if (resultStatus==200 && [text isKindOfClass:NSString.class] && text.length && text.length<=16000) {
                // Decode only common inert entities. Never render remote HTML or scripts.
                for (NSArray *pair in @[@[@"&quot;",@"\""],@[@"&#39;",@"'"],@[@"&lt;",@"<"],@[@"&gt;",@">"],@[@"&amp;",@"&"]]) text=[text stringByReplacingOccurrencesOfString:pair[0] withString:pair[1]];
                return text;
            }
        }
    }
    if (error) *error=JBSError(status,message);
    return nil;
}
@interface JBSTranslator () <NSURLSessionTaskDelegate>
@property(nonatomic,strong) NSURLSession *session;
@property(nonatomic,strong) NSURLSessionDataTask *task;
@property(nonatomic,strong) NSCache<NSString *,NSString *> *cache;
@property(nonatomic,copy) void (^completion)(NSString *,NSError *);
@property(nonatomic,copy) NSArray<NSString *> *chunks;
@property(nonatomic,strong) NSMutableArray<NSString *> *results;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSUInteger index;
@end
@implementation JBSTranslator
- (instancetype)init {
    if ((self=[super init])) { _cache=[NSCache new]; _cache.countLimit=64; _cache.totalCostLimit=262144; }
    return self;
}
- (void)finish:(NSString *)text error:(NSError *)error {
    NSAssert(NSThread.isMainThread,@"main queue required");
    void (^done)(NSString *,NSError *)=self.completion; self.completion=nil;
    self.task=nil; [self.session invalidateAndCancel]; self.session=nil;
    self.chunks=nil; self.results=nil;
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
- (void)translateText:(NSString *)text completion:(void (^)(NSString *,NSError *))completion {
    if (!NSThread.isMainThread) { NSString *copy=[text copy]; dispatch_async(dispatch_get_main_queue(),^{ [self translateText:copy completion:completion]; }); return; }
    [self cancel];
    self.completion=[completion copy]; self.chunks=JBSChunks(text);
    if (!self.chunks.count) { [self finish:nil error:JBSError(1,@"未找到可翻译文字，或正文超过 10000 字节。请翻译较短的详情页。")]; return; }
    NSURLSessionConfiguration *config=[self sessionConfiguration];
    config.HTTPCookieStorage=nil; config.HTTPCookieAcceptPolicy=NSHTTPCookieAcceptPolicyNever;
    config.HTTPShouldSetCookies=NO; config.URLCache=nil;
    config.requestCachePolicy=NSURLRequestReloadIgnoringLocalCacheData;
    config.timeoutIntervalForRequest=25; config.timeoutIntervalForResource=35;
    self.session=[NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:NSOperationQueue.mainQueue];
    self.results=[NSMutableArray array]; self.index=0; [self next];
}
- (void)next {
    if (!self.completion) return;
    if (self.index>=self.chunks.count) { [self finish:[self.results componentsJoinedByString:@""] error:nil]; return; }
    NSString *chunk=self.chunks[self.index];
    NSCharacterSet *letters=[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"];
    if ([chunk rangeOfCharacterFromSet:letters].location==NSNotFound) { [self.results addObject:chunk]; self.index++; [self next]; return; }
    NSString *cached=[self.cache objectForKey:chunk];
    if (cached) { [self.results addObject:cached]; self.index++; [self next]; return; }
    NSURLComponents *url=[NSURLComponents componentsWithString:@"https://api.mymemory.translated.net/get"];
    url.queryItems=@[[NSURLQueryItem queryItemWithName:@"q" value:chunk],[NSURLQueryItem queryItemWithName:@"langpair" value:@"en|zh-CN"]];
    NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:url.URL];
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    NSUInteger generation=self.generation;
    __weak typeof(self) weakSelf=self;
    self.task=[self.session dataTaskWithRequest:request completionHandler:^(NSData *data,NSURLResponse *response,NSError *error) {
        dispatch_async(dispatch_get_main_queue(),^{
            JBSTranslator *strongSelf=weakSelf;
            if (!strongSelf || !strongSelf.completion || generation!=strongSelf.generation) return;
            if (error) { [strongSelf finish:nil error:JBSError(error.code,@"网络请求失败。请检查网络后重试；原页面未改变。")]; return; }
            NSInteger status=[response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)response statusCode] : 0;
            NSError *parseError=nil; NSString *translated=JBSParseResponse(data,status,&parseError);
            if (!translated) { [strongSelf finish:nil error:parseError]; return; }
            // Keep whitespace across chunk boundaries (services may strip leading/trailing whitespace).
            NSCharacterSet *ws=NSCharacterSet.whitespaceAndNewlineCharacterSet;
            NSUInteger left=0,right=chunk.length;
            while (left<right && [ws characterIsMember:[chunk characterAtIndex:left]]) left++;
            while (right>left && [ws characterIsMember:[chunk characterAtIndex:right-1]]) right--;
            translated=[NSString stringWithFormat:@"%@%@%@",[chunk substringToIndex:left],[translated stringByTrimmingCharactersInSet:ws],[chunk substringFromIndex:right]];
            [strongSelf.cache setObject:translated forKey:chunk cost:[translated lengthOfBytesUsingEncoding:NSUTF8StringEncoding]];
            [strongSelf.results addObject:translated]; strongSelf.index++; [strongSelf next];
        });
    }];
    [self.task resume];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completionHandler {
    (void)session; (void)task; (void)response;
    BOOL allowed=[request.URL.scheme.lowercaseString isEqualToString:@"https"] && [request.URL.host.lowercaseString isEqualToString:@"api.mymemory.translated.net"] && (!request.URL.port || request.URL.port.integerValue==443);
    completionHandler(allowed ? request : nil);
}
@end
