#import <Foundation/Foundation.h>
#import <stdatomic.h>
#include <unistd.h>
#import "../Engine/JBSTranslator.h"
static NSUInteger checks;
#define CHECK(x) do { checks++; if (!(x)) { fprintf(stderr,"FAILED line %d: %s\n",__LINE__,#x); exit(1); } } while (0)
static NSData *JSON(id object) { return [NSJSONSerialization dataWithJSONObject:object options:0 error:NULL]; }
@interface JBSTranslator (TestConfig)
- (NSURLSessionConfiguration *)sessionConfiguration;
@end
static _Atomic(NSUInteger) requests;
static _Atomic(BOOL) stalled;
static _Atomic(BOOL) failMyMemory;
@interface JBSOfflineProtocol : NSURLProtocol @end
@implementation JBSOfflineProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return [@[@"api.mymemory.translated.net", @"translate.googleapis.com"] containsObject:request.URL.host]; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    requests++;
    if (stalled) return;
    BOOL google=[self.request.URL.host isEqualToString:@"translate.googleapis.com"];
    NSInteger status=200;
    NSData *data=google ? JSON(@[@[@[@"Google译文",@"x"]]]) : (failMyMemory ? JSON(@{@"responseStatus":@429}) : JSON(@{@"responseStatus":@200,@"quotaFinished":@NO,@"responseData":@{@"translatedText":@"测试译文"}}));
    if (!google && failMyMemory) status=429;
    NSHTTPURLResponse *response=[[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:status HTTPVersion:@"HTTP/1.1" headerFields:@{@"Content-Type":@"application/json"}];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocol:self didLoadData:data]; [self.client URLProtocolDidFinishLoading:self];
}
- (void)stopLoading {}
@end
@interface JBSSpyTranslator : JBSTranslator @end
@implementation JBSSpyTranslator
- (NSURLSessionConfiguration *)sessionConfiguration { NSURLSessionConfiguration *c=NSURLSessionConfiguration.ephemeralSessionConfiguration; c.protocolClasses=@[JBSOfflineProtocol.class]; return c; }
@end
static void Wait(BOOL (^predicate)(void)) { NSDate *end=[NSDate dateWithTimeIntervalSinceNow:5]; while (!predicate() && end.timeIntervalSinceNow>0) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.005]]; CHECK(predicate()); }
int main(void) { @autoreleasepool {
    setenv("JBS_SETTINGS_TEST_PATH","/tmp/jbs-translator-settings.plist",1); unlink("/tmp/jbs-translator-settings.plist");
    CHECK(!JBSChunks(@"")); CHECK(JBSChunks(@"Hello 中文").count==1);
    NSError *error=nil;
    CHECK([JBSParseResponse(JSON(@{@"responseStatus":@200,@"quotaFinished":@NO,@"responseData":@{@"translatedText":@"你好 &amp; 世界"}}),200,&error) isEqualToString:@"你好 & 世界"]);
    CHECK([JBSParseGoogleResponse(JSON(@[@[@[@"一",@"one"],@[@"译文",@"text"]]]),200,&error) isEqualToString:@"一译文"]);
    CHECK([JBSParseLibreResponse(JSON(@{@"translatedText":@"自由译文"}),200,&error) isEqualToString:@"自由译文"]);
    JBSSpyTranslator *translator=[JBSSpyTranslator new]; __block NSUInteger count=0; __block NSString *result=nil;
    [translator translateText:@"hello" completion:^(NSString *text,NSError *e){ CHECK(!e); result=text; count++; }];
    Wait(^BOOL{return count==1;}); CHECK([result isEqualToString:@"测试译文"]); CHECK(requests==1);
    failMyMemory=YES; NSUInteger before=requests; count=0; result=nil;
    [translator translateText:@"fallback" completion:^(NSString *text,NSError *e){ CHECK(!e); result=text; count++; }];
    Wait(^BOOL{return count==1;}); CHECK([result isEqualToString:@"Google译文"]); CHECK(requests==before+2); failMyMemory=NO;
    stalled=YES; count=0; [translator translateText:@"cancel" completion:^(NSString *text,NSError *e){ CHECK(!text && e.code==NSURLErrorCancelled); count++; }]; [translator cancel]; Wait(^BOOL{return count==1;});
    printf("{\"foundation_checks\":%lu,\"network\":\"offline NSURLProtocol only\",\"success\":true}\n",(unsigned long)checks);
} return 0; }
