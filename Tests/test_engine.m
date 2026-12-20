#import <Foundation/Foundation.h>
#import <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#import "../Engine/JBSTranslator.h"
#import "../Sources/JBSSettings.h"
static NSUInteger checks;
#define CHECK(x) do { checks++; if (!(x)) { fprintf(stderr,"FAILED line %d: %s\n",__LINE__,#x); exit(1); } } while(0)
static NSData *JSON(id x) { return [NSJSONSerialization dataWithJSONObject:x options:0 error:NULL]; }
/// Fixed fallback order: Baidu, OpenAI-compatible, MyMemory.
static NSArray *allHosts;
static NSMutableArray *trace;
static _Atomic(NSInteger) successIndex;
static NSString *const JBSBingHost=@"cn.bing.com";
static _Atomic(BOOL) bingSuccess;
static _Atomic(BOOL) stalled;
@interface JBSTranslator (TestConfig)
- (NSURLSessionConfiguration *)sessionConfiguration;
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completionHandler;
@end
@interface JBSOfflineProtocol : NSURLProtocol
- (void)deliver;
@end
static JBSOfflineProtocol *held;
@implementation JBSOfflineProtocol
// Catch every HTTP(S) request, not just known providers. Never use live network.
+ (BOOL)canInitWithRequest:(NSURLRequest *)r { return [@[@"http",@"https"] containsObject:r.URL.scheme.lowercaseString]; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)r { return r; }
- (void)startLoading {
    @synchronized(JBSOfflineProtocol.class) { [trace addObject:self.request.URL.host ?: @"UNKNOWN"]; if (stalled) { held=self; return; } }
    [self deliver];
}
- (void)deliver {
    if ([self.request.URL.host isEqualToString:JBSBingHost]) {
        BOOL okB=bingSuccess;
        NSData *payload; NSString *ctype=@"application/json";
        if ([self.request.URL.path isEqualToString:@"/translator"]) {
            NSString *html=@"<html><script>IG:\"129659C8E61D4EBC9142AC270302DC1F\";var params_AbusePreventionHelper = [1797754680492,\"FI_AMbFTQam639sWpb4RgBbJpEJYyjFX\",3600000];</script></html>";
            payload=[html dataUsingEncoding:NSUTF8StringEncoding]; ctype=@"text/html";
        } else payload=okB ? JSON(@[@{@"translations":@[@{@"text":@"译文"}],@"detectedLanguage":@{@"language":@"en"}}]) : JSON(@[@{@"statusCode":@400}]);
        NSHTTPURLResponse *r=[[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Content-Type":ctype}];
        [self.client URLProtocol:self didReceiveResponse:r cacheStoragePolicy:NSURLCacheStorageNotAllowed];
        [self.client URLProtocol:self didLoadData:payload]; [self.client URLProtocolDidFinishLoading:self]; return;
    }
    NSUInteger i=[allHosts indexOfObject:self.request.URL.host];
    BOOL ok=i!=NSNotFound && (NSInteger)i==successIndex;
    id body=nil;
    if (ok) {
        if (i==0) body=@{@"from":@"en",@"to":@"zh",@"trans_result":@[@{@"src":@"hello",@"dst":@"译文"}]};
        else if (i==1) body=@{@"choices":@[@{@"message":@{@"role":@"assistant",@"content":@"译文"}}]};
        else body=@{@"responseStatus":@200,@"quotaFinished":@NO,@"responseData":@{@"translatedText":@"译文"}};
    } else {
        if (i==0) body=@{@"error_code":@"54003",@"error_msg":@"Invalid Access Limit"};
        else if (i==1) body=@{@"error":@{@"message":@"offline failure"}};
        else body=@{@"error":@"offline failure",@"responseStatus":@429};
    }
    NSHTTPURLResponse *r=[[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:ok?200:429 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Content-Type":@"application/json"}];
    [self.client URLProtocol:self didReceiveResponse:r cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocol:self didLoadData:JSON(body)]; [self.client URLProtocolDidFinishLoading:self];
}
- (void)stopLoading {}
@end
@interface JBSSpyTranslator : JBSTranslator @end
@implementation JBSSpyTranslator
- (NSURLSessionConfiguration *)sessionConfiguration { NSURLSessionConfiguration *c=NSURLSessionConfiguration.ephemeralSessionConfiguration; c.protocolClasses=@[JBSOfflineProtocol.class]; return c; }
@end
static NSArray *Trace(void) { @synchronized(JBSOfflineProtocol.class) { return [trace copy]; } }
static void Reset(void) { @synchronized(JBSOfflineProtocol.class) { trace=[NSMutableArray new]; held=nil; } stalled=NO; successIndex=-1; bingSuccess=NO; }
static void Pump(void) { NSDate *until=[NSDate dateWithTimeIntervalSinceNow:.05]; while(until.timeIntervalSinceNow>0) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.002]]; }
static void Wait(BOOL (^p)(void)) { NSDate *end=[NSDate dateWithTimeIntervalSinceNow:5]; while(!p() && end.timeIntervalSinceNow>0) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.002]]; CHECK(p()); }
static void Mask(NSUInteger mask) { for(NSUInteger i=0;i<4;i++) CHECK(JBSSettingsSetTranslationProviderEnabled(1UL<<i,(mask&(1UL<<i))!=0)); }
static BOOL Cancelled(NSError *e) { return [e.domain isEqualToString:NSURLErrorDomain] && e.code==NSURLErrorCancelled; }
int main(void) { @autoreleasepool {
    allHosts=@[@"fanyi-api.baidu.com",@"api.deepseek.com",@"api.mymemory.translated.net"];
    NSString *path=[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"jbs-%@.plist",NSUUID.UUID.UUIDString]];
    setenv("JBS_SETTINGS_TEST_PATH",path.UTF8String,1); JBSSettingsReload();
    // Keyed providers are only "usable" once credentials exist.
    CHECK(!(JBSSettingsTranslationProviders() & JBSTranslationProviderBaidu));
    CHECK(!(JBSSettingsTranslationProviders() & JBSTranslationProviderOpenAICompatible));
    CHECK(JBSSettingsSetString(@"BaiduAppID",@"20240101000000001"));
    CHECK(JBSSettingsSetString(@"BaiduKey",@"secret"));
    CHECK(JBSSettingsSetString(@"OpenAIKey",@"sk-test"));
    JBSSettingsReload();
    CHECK((JBSSettingsTranslationProviders() & JBSTranslationProviderBaidu)!=0);
    CHECK((JBSSettingsTranslationProviders() & JBSTranslationProviderOpenAICompatible)!=0);
    CHECK([JBSSettingsOpenAIBaseURL() isEqualToString:@"https://api.deepseek.com/v1"]);
    CHECK([JBSSettingsOpenAIModel() isEqualToString:@"deepseek-chat"]);
    CHECK(!JBSChunks(@"")); CHECK(!JBSChunks([@"a" stringByPaddingToLength:10001 withString:@"a" startingAtIndex:0]));
    for(NSUInteger n=1;n<=100;n++) { NSString *unit=@"Hello 中文 👨‍👩‍👧‍👦 é\n"; NSMutableString *s=[NSMutableString new]; for(NSUInteger j=0;j<n;j++) [s appendString:unit]; NSArray *chunks=JBSChunks(s); CHECK(chunks.count>0); CHECK([[chunks componentsJoinedByString:@""] isEqualToString:s]); for(NSString *c in chunks) CHECK([c lengthOfBytesUsingEncoding:NSUTF8StringEncoding]<=450); }
    NSError *e=nil;
    CHECK([JBSParseResponse(JSON(@{@"responseStatus":@200,@"quotaFinished":@NO,@"responseData":@{@"translatedText":@"你好 &amp; 世界"}}),200,&e) isEqualToString:@"你好 & 世界"]);
    CHECK(!JBSParseResponse(JSON(@{@"responseStatus":@200,@"quotaFinished":@YES,@"responseData":@{@"translatedText":@"WARNING"}}),200,&e));
    CHECK(!JBSParseResponse(JSON(@{@"responseStatus":@200,@"responseData":@{@"translatedText":@"MYMEMORY WARNING: YOU USED ALL AVAILABLE FREE TRANSLATIONS"}}),200,&e));
    CHECK(!JBSParseResponse(JSON(@{@"responseStatus":@429}),429,&e));
    CHECK([JBSParseBaiduSign(@"20240101000000001",@"hello",@"123456",@"secret") isEqualToString:@"7b2f08f401bb3df483d52392d49d0798"]);
    CHECK(!JBSParseBaiduSign(@"",@"hello",@"123456",@"secret"));
    CHECK([JBSParseBaiduResponse(JSON(@{@"trans_result":@[@{@"src":@"a",@"dst":@"甲"},@{@"src":@"b",@"dst":@"乙"}]}),200,&e) isEqualToString:@"甲\n乙"]);
    CHECK(!JBSParseBaiduResponse(JSON(@{@"error_code":@"54001",@"error_msg":@"Invalid Sign"}),200,&e));
    CHECK([e.localizedDescription rangeOfString:@"签名"].location!=NSNotFound);
    CHECK(!JBSParseBaiduResponse(JSON(@{@"error_code":@"52003"}),200,&e));
    CHECK([JBSParseOpenAIResponse(JSON(@{@"choices":@[@{@"message":@{@"content":@" 译文\n"}}]}),200,&e) isEqualToString:@"译文"]);
    NSString *bingHTML=@"<script>IG:\"129659C8E61D4EBC9142AC270302DC1F\";var params_AbusePreventionHelper = [1797754680492,\"FI_AMbFTQam639sWpb4RgBbJpEJYyjFX\",3600000];</script>";
    NSString *ig=nil,*bk=nil,*bt=nil;
    CHECK(JBSParseBingPage(bingHTML,&ig,&bk,&bt));
    CHECK([ig isEqualToString:@"129659C8E61D4EBC9142AC270302DC1F"]);
    CHECK([bk isEqualToString:@"1797754680492"]);
    CHECK([bt isEqualToString:@"FI_AMbFTQam639sWpb4RgBbJpEJYyjFX"]);
    CHECK(!JBSParseBingPage(@"<html><body>no token</body></html>",&ig,&bk,&bt));
    CHECK(!JBSParseBingPage(nil,&ig,&bk,&bt));
    CHECK([JBSParseBingResponse(JSON(@[@{@"translations":@[@{@"text":@"你好 &amp; 世界"}]}]),200,&e) isEqualToString:@"你好 & 世界"]);
    CHECK(!JBSParseBingResponse(JSON(@[@{@"statusCode":@205}]),200,&e) && e.code==205);
    CHECK(!JBSParseBingResponse(JSON(@[@{@"statusCode":@400}]),200,&e));
    CHECK(!JBSParseBingResponse(JSON(@{}),200,&e));
    CHECK(!JBSParseOpenAIResponse(JSON(@{@"error":@{@"message":@"invalid api key"}}),401,&e));
    CHECK([e.localizedDescription rangeOfString:@"密钥"].location!=NSNotFound);
    for(NSUInteger mask=0;mask<8;mask++) {
        Mask(mask); Reset(); JBSSpyTranslator *t=[JBSSpyTranslator new]; __block NSUInteger done=0;
        [t translateText:@"all fail" completion:^(NSString *text,NSError *error){ CHECK(!text && error); done++; }];
        Wait(^BOOL{return done==1;}); Pump(); CHECK(done==1);
        // Bit 0 = MyMemory, bit 1 = Baidu, bit 2 = OpenAI-compatible; keep the
        // expectation in the engine's fixed Baidu -> OpenAI -> MyMemory order.
        NSArray *bitHosts=@[@"api.mymemory.translated.net",@"fanyi-api.baidu.com",@"api.deepseek.com"];
        NSMutableArray *expected=[NSMutableArray new];
        for (NSString *host in allHosts) if ((mask & (1UL<<[bitHosts indexOfObject:host]))!=0) [expected addObject:host];
        if (![Trace() isEqualToArray:expected]) fprintf(stderr,"mask=%lu trace=%s expected=%s\n",(unsigned long)mask,[[Trace() description] UTF8String],[[expected description] UTF8String]);
        CHECK([Trace() isEqualToArray:expected]);
    }
    // Bing: one page fetch for the token, then the translation POST.
    Mask(0); CHECK(JBSSettingsSetTranslationProviderEnabled(JBSTranslationProviderBing,YES)); CHECK(JBSSettingsSetEnabled(YES));
    CHECK((JBSSettingsTranslationProviders() & JBSTranslationProviderBing)!=0);
    Reset(); bingSuccess=YES;
    { JBSSpyTranslator *t=[JBSSpyTranslator new]; __block NSUInteger done=0;
      [t translateText:@"hello" completion:^(NSString *text,NSError *error){ CHECK(text && !error); CHECK([text isEqualToString:@"译文"]); done++; }];
      Wait(^BOOL{return done==1;}); Pump();
      NSArray *hops=Trace(); CHECK(hops.count==2); CHECK([hops[0] isEqualToString:JBSBingHost] && [hops[1] isEqualToString:JBSBingHost]); }
    Reset(); bingSuccess=NO;
    { JBSSpyTranslator *t=[JBSSpyTranslator new]; __block NSUInteger done=0;
      [t translateText:@"hello" completion:^(NSString *text,NSError *error){ CHECK(!text && error); done++; }];
      Wait(^BOOL{return done==1;}); }
    Mask(0); Reset();

    Mask(7);
    for(NSInteger target=0;target<3;target++) {
        Reset(); successIndex=target; JBSSpyTranslator *t=[JBSSpyTranslator new]; __block NSUInteger done=0;
        [t translateText:@"fallback" completion:^(NSString *text,NSError *error){ CHECK(!error && [text isEqualToString:@"译文"]); done++; }];
        Wait(^BOOL{return done==1;}); CHECK([Trace() isEqualToArray:[allHosts subarrayWithRange:NSMakeRange(0,(NSUInteger)target+1)]]);
        NSUInteger count=Trace().count; done=0;
        [t translateText:@"fallback" completion:^(NSString *text,NSError *error){ CHECK(!error && [text isEqualToString:@"译文"]); done++; }];
        Wait(^BOOL{return done==1;}); CHECK(Trace().count==count+(NSUInteger)target);
    }
    for(NSUInteger mode=0;mode<4;mode++) {
        Mask(7); CHECK(JBSSettingsSetEnabled(YES)); Reset(); stalled=YES;
        JBSSpyTranslator *t=[JBSSpyTranslator new]; __block NSUInteger done=0;
        [t translateText:@"policy race" completion:^(NSString *text,NSError *error){ CHECK(!text && Cancelled(error)); done++; }];
        Wait(^BOOL{return Trace().count==1;}); JBSOfflineProtocol *pending=nil; @synchronized(JBSOfflineProtocol.class) { pending=held; }
        CHECK(pending!=nil); NSString *token=[JBSSettingsDisableToken() copy];
        if(mode==0) [t cancel];
        else if(mode==1) { CHECK(JBSSettingsSetTranslationProviderEnabled(JBSTranslationProviderBaidu,NO)); }
        else if(mode==2) { CHECK(JBSSettingsSetTranslationProviderEnabled(JBSTranslationProviderBaidu,NO)); CHECK(JBSSettingsSetTranslationProviderEnabled(JBSTranslationProviderBaidu,YES)); CHECK(![token isEqualToString:JBSSettingsDisableToken()]); }
        else { CHECK(JBSSettingsSetEnabled(NO)); CHECK(JBSSettingsSetEnabled(YES)); CHECK(![token isEqualToString:JBSSettingsDisableToken()]); }
        stalled=NO; [pending deliver]; Wait(^BOOL{return done==1;}); Pump(); CHECK(done==1); CHECK(Trace().count==1);
    }
    Mask(7); Reset(); stalled=YES;
    JBSSpyTranslator *t=[JBSSpyTranslator new]; __block NSUInteger done=0;
    [t translateText:@"redirect" completion:^(NSString *text,NSError *error){ CHECK(!text && Cancelled(error)); done++; }];
    Wait(^BOOL{return Trace().count==1;});
    NSURLSession *session=[t valueForKey:@"session"]; NSURLSessionTask *task=[t valueForKey:@"task"];
    for(NSString *url in @[@"https://fanyi-api.baidu.com/same",@"https://api.deepseek.com/blocked",@"http://fanyi-api.baidu.com/plain",@"https://fanyi-api.baidu.com:444/wrong",@"https://user:password@fanyi-api.baidu.com/credentials"]) {
        __block BOOL called=NO,allowed=NO; NSURLRequest *r=[NSURLRequest requestWithURL:[NSURL URLWithString:url]];
        [t URLSession:session task:task willPerformHTTPRedirection:nil newRequest:r completionHandler:^(NSURLRequest *value){ called=YES; allowed=value!=nil; }];
        CHECK(called); CHECK(allowed==[url hasSuffix:@"/same"]);
    }
    CHECK(JBSSettingsSetTranslationProviderEnabled(JBSTranslationProviderMyMemory,NO));
    __block BOOL redirectDenied=NO;
    [t URLSession:session task:task willPerformHTTPRedirection:nil newRequest:task.originalRequest completionHandler:^(NSURLRequest *value){ redirectDenied=value==nil; }];
    CHECK(redirectDenied); Wait(^BOOL{return done==1;});
    // Explicit authorization cannot expand when a new provider is enabled.
    Mask(4); NSString *boundToken=[JBSSettingsDisableToken() copy]; Mask(5); Reset(); done=0;
    [t translateText:@"consent" authorizedProviders:4 controlToken:boundToken completion:^(NSString *text,NSError *error){ CHECK(!text && Cancelled(error)); done++; }];
    Wait(^BOOL{return done==1;}); CHECK(Trace().count==0);
    CHECK(JBSSettingsSetEnabled(NO)); Reset(); done=0;
    [t translateText:@"disabled" completion:^(NSString *text,NSError *error){ CHECK(!text && Cancelled(error)); done++; }];
    Wait(^BOOL{return done==1;}); CHECK(Trace().count==0);
    // A provider without credentials is skipped rather than attempted.
    CHECK(JBSSettingsSetString(@"OpenAIKey",@""));
    CHECK(JBSSettingsSetEnabled(YES));
    Mask(7); Reset(); successIndex=-1; done=0;
    [t translateText:@"no credentials" completion:^(NSString *text,NSError *error){ CHECK(!text && error); done++; }];
    Wait(^BOOL{return done==1;}); CHECK(([Trace() isEqualToArray:@[@"fanyi-api.baidu.com",@"api.mymemory.translated.net"]]));
    [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
    printf("{\"foundation_checks\":%lu,\"provider_masks\":8,\"network\":\"offline all HTTP(S) intercepted\",\"redirect_delegate_tested\":true,\"device_tested\":false,\"success\":true}\n",(unsigned long)checks);
} return 0; }
