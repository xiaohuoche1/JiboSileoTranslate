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
static NSArray *allHosts;
static NSMutableArray *trace;
static _Atomic(NSInteger) successIndex;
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
    NSUInteger i=[allHosts indexOfObject:self.request.URL.host];
    BOOL ok=i!=NSNotFound && (NSInteger)i==successIndex;
    id body=ok ? (i==0 ? (id)@{@"responseStatus":@200,@"quotaFinished":@NO,@"responseData":@{@"translatedText":@"译文"}} : i==1 ? (id)@[@[@[@"译文",@"source"]]] : (id)@{@"translatedText":@"译文"}) : (id)@{@"error":@"offline failure",@"responseStatus":@429};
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
static void Reset(void) { @synchronized(JBSOfflineProtocol.class) { trace=[NSMutableArray new]; held=nil; } stalled=NO; successIndex=-1; }
static void Pump(void) { NSDate *until=[NSDate dateWithTimeIntervalSinceNow:.05]; while(until.timeIntervalSinceNow>0) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.002]]; }
static void Wait(BOOL (^p)(void)) { NSDate *end=[NSDate dateWithTimeIntervalSinceNow:5]; while(!p() && end.timeIntervalSinceNow>0) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.002]]; CHECK(p()); }
static void Mask(NSUInteger mask) { for(NSUInteger i=0;i<4;i++) CHECK(JBSSettingsSetTranslationProviderEnabled(1UL<<i,(mask&(1UL<<i))!=0)); }
static BOOL Cancelled(NSError *e) { return [e.domain isEqualToString:NSURLErrorDomain] && e.code==NSURLErrorCancelled; }
int main(void) { @autoreleasepool {
    allHosts=@[@"api.mymemory.translated.net",@"translate.googleapis.com",@"translate.astian.org",@"de.libretranslate.com"];
    NSString *path=[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"jbs-%@.plist",NSUUID.UUID.UUIDString]];
    setenv("JBS_SETTINGS_TEST_PATH",path.UTF8String,1); JBSSettingsReload();
    CHECK(!JBSChunks(@"")); CHECK(!JBSChunks([@"a" stringByPaddingToLength:10001 withString:@"a" startingAtIndex:0]));
    for(NSUInteger n=1;n<=100;n++) { NSString *unit=@"Hello 中文 👨‍👩‍👧‍👦 é\n"; NSMutableString *s=[NSMutableString new]; for(NSUInteger j=0;j<n;j++) [s appendString:unit]; NSArray *chunks=JBSChunks(s); CHECK(chunks.count>0); CHECK([[chunks componentsJoinedByString:@""] isEqualToString:s]); for(NSString *c in chunks) CHECK([c lengthOfBytesUsingEncoding:NSUTF8StringEncoding]<=450); }
    NSError *e=nil;
    CHECK([JBSParseResponse(JSON(@{@"responseStatus":@200,@"quotaFinished":@NO,@"responseData":@{@"translatedText":@"你好 &amp; 世界"}}),200,&e) isEqualToString:@"你好 & 世界"]);
    CHECK(!JBSParseResponse(JSON(@{@"responseStatus":@200,@"quotaFinished":@YES,@"responseData":@{@"translatedText":@"WARNING"}}),200,&e));
    CHECK(!JBSParseResponse(JSON(@{@"responseStatus":@429}),429,&e));
    CHECK([JBSParseGoogleResponse(JSON(@[@[@[@"译文",@"original"]],@[@[@"NOT TEXT"]]]),200,&e) isEqualToString:@"译文"]);
    CHECK(!JBSParseGoogleResponse(JSON(@{}),200,&e)); CHECK(!JBSParseGoogleResponse(JSON(@[]),429,&e));
    CHECK([JBSParseLibreResponse(JSON(@{@"translatedText":@"自由译文"}),200,&e) isEqualToString:@"自由译文"]);
    CHECK(!JBSParseLibreResponse(JSON(@{@"error":@"offline"}),403,&e));
    for(NSUInteger mask=0;mask<16;mask++) {
        Mask(mask); Reset(); JBSSpyTranslator *t=[JBSSpyTranslator new]; __block NSUInteger done=0;
        [t translateText:@"all fail" completion:^(NSString *text,NSError *error){ CHECK(!text && error); done++; }];
        Wait(^BOOL{return done==1;}); Pump(); CHECK(done==1);
        NSMutableArray *expected=[NSMutableArray new]; for(NSUInteger i=0;i<4;i++) if(mask&(1UL<<i)) [expected addObject:allHosts[i]];
        CHECK([Trace() isEqualToArray:expected]);
    }
    Mask(15);
    for(NSInteger target=0;target<4;target++) {
        Reset(); successIndex=target; JBSSpyTranslator *t=[JBSSpyTranslator new]; __block NSUInteger done=0;
        [t translateText:@"fallback" completion:^(NSString *text,NSError *error){ CHECK(!error && [text isEqualToString:@"译文"]); done++; }];
        Wait(^BOOL{return done==1;}); CHECK([Trace() isEqualToArray:[allHosts subarrayWithRange:NSMakeRange(0,(NSUInteger)target+1)]]);
        NSUInteger count=Trace().count; done=0;
        [t translateText:@"fallback" completion:^(NSString *text,NSError *error){ CHECK(!error && [text isEqualToString:@"译文"]); done++; }];
        Wait(^BOOL{return done==1;}); CHECK(Trace().count==count+(NSUInteger)target);
    }
    for(NSUInteger mode=0;mode<4;mode++) {
        Mask(15); CHECK(JBSSettingsSetEnabled(YES)); Reset(); stalled=YES;
        JBSSpyTranslator *t=[JBSSpyTranslator new]; __block NSUInteger done=0;
        [t translateText:@"policy race" completion:^(NSString *text,NSError *error){ CHECK(!text && Cancelled(error)); done++; }];
        Wait(^BOOL{return Trace().count==1;}); JBSOfflineProtocol *pending=nil; @synchronized(JBSOfflineProtocol.class) { pending=held; }
        CHECK(pending!=nil); NSString *token=[JBSSettingsDisableToken() copy];
        if(mode==0) [t cancel];
        else if(mode==1) { CHECK(JBSSettingsSetTranslationProviderEnabled(JBSTranslationProviderGoogle,NO)); }
        else if(mode==2) { CHECK(JBSSettingsSetTranslationProviderEnabled(JBSTranslationProviderGoogle,NO)); CHECK(JBSSettingsSetTranslationProviderEnabled(JBSTranslationProviderGoogle,YES)); CHECK(![token isEqualToString:JBSSettingsDisableToken()]); }
        else { CHECK(JBSSettingsSetEnabled(NO)); CHECK(JBSSettingsSetEnabled(YES)); CHECK(![token isEqualToString:JBSSettingsDisableToken()]); }
        stalled=NO; [pending deliver]; Wait(^BOOL{return done==1;}); Pump(); CHECK(done==1); CHECK(Trace().count==1);
    }
    Mask(15); Reset(); stalled=YES;
    JBSSpyTranslator *t=[JBSSpyTranslator new]; __block NSUInteger done=0;
    [t translateText:@"redirect" completion:^(NSString *text,NSError *error){ CHECK(!text && Cancelled(error)); done++; }];
    Wait(^BOOL{return Trace().count==1;});
    NSURLSession *session=[t valueForKey:@"session"]; NSURLSessionTask *task=[t valueForKey:@"task"];
    for(NSString *url in @[@"https://api.mymemory.translated.net/same",@"https://translate.googleapis.com/blocked",@"http://api.mymemory.translated.net/plain",@"https://api.mymemory.translated.net:444/wrong",@"https://user:password@api.mymemory.translated.net/credentials"]) {
        __block BOOL called=NO,allowed=NO; NSURLRequest *r=[NSURLRequest requestWithURL:[NSURL URLWithString:url]];
        [t URLSession:session task:task willPerformHTTPRedirection:nil newRequest:r completionHandler:^(NSURLRequest *value){ called=YES; allowed=value!=nil; }];
        CHECK(called); CHECK(allowed==[url hasSuffix:@"/same"]);
    }
    CHECK(JBSSettingsSetTranslationProviderEnabled(JBSTranslationProviderGoogle,NO));
    __block BOOL redirectDenied=NO;
    [t URLSession:session task:task willPerformHTTPRedirection:nil newRequest:task.originalRequest completionHandler:^(NSURLRequest *value){ redirectDenied=value==nil; }];
    CHECK(redirectDenied); Wait(^BOOL{return done==1;});
    // Explicit authorization cannot expand when a new provider is enabled.
    Mask(1); NSString *boundToken=[JBSSettingsDisableToken() copy]; Mask(3); Reset(); done=0;
    [t translateText:@"consent" authorizedProviders:1 controlToken:boundToken completion:^(NSString *text,NSError *error){ CHECK(!text && Cancelled(error)); done++; }];
    Wait(^BOOL{return done==1;}); CHECK(Trace().count==0);
    CHECK(JBSSettingsSetEnabled(NO)); Reset(); done=0;
    [t translateText:@"disabled" completion:^(NSString *text,NSError *error){ CHECK(!text && Cancelled(error)); done++; }];
    Wait(^BOOL{return done==1;}); CHECK(Trace().count==0);
    [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
    printf("{\"foundation_checks\":%lu,\"provider_masks\":16,\"network\":\"offline all HTTP(S) intercepted\",\"redirect_delegate_tested\":true,\"device_tested\":false,\"success\":true}\n",(unsigned long)checks);
} return 0; }
