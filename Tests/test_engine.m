#import <Foundation/Foundation.h>
#import <stdatomic.h>
#import "../Engine/JBSTranslator.h"
static NSUInteger checks;
#define CHECK(x) do { checks++; if (!(x)) { fprintf(stderr,"FAILED line %d: %s\n",__LINE__,#x); exit(1); } } while (0)
static NSData *JSON(id object) { return [NSJSONSerialization dataWithJSONObject:object options:0 error:nil]; }
@interface JBSTranslator (TestConfig)
- (NSURLSessionConfiguration *)sessionConfiguration;
@end
@interface JBSOfflineProtocol : NSURLProtocol
@end
static _Atomic(NSUInteger) requests;
static _Atomic(BOOL) stalled;
@implementation JBSOfflineProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return [request.URL.host isEqualToString:@"api.mymemory.translated.net"]; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    @synchronized(JBSOfflineProtocol.class) { requests++; }
    if (stalled) return;
    NSData *data=JSON(@{@"responseStatus":@200,@"quotaFinished":@NO,@"responseData":@{@"translatedText":@"测试译文"}});
    NSHTTPURLResponse *response=[[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Content-Type":@"application/json"}];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocol:self didLoadData:data];
    [self.client URLProtocolDidFinishLoading:self];
}
- (void)stopLoading {}
@end
@interface JBSSpyTranslator : JBSTranslator
@end
@implementation JBSSpyTranslator
- (NSURLSessionConfiguration *)sessionConfiguration {
    NSURLSessionConfiguration *config=NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.protocolClasses=@[JBSOfflineProtocol.class]; return config;
}
@end
static void Wait(BOOL (^predicate)(void)) {
    NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:5];
    while (!predicate() && deadline.timeIntervalSinceNow>0) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    CHECK(predicate());
}
int main(void) { @autoreleasepool {
    CHECK(!JBSChunks(@""));
    CHECK(!JBSChunks([@"a" stringByPaddingToLength:10001 withString:@"a" startingAtIndex:0]));
    unichar invalid=0xD800; CHECK(!JBSChunks([NSString stringWithCharacters:&invalid length:1]));
    NSMutableString *mixed=[NSMutableString string];
    for (NSUInteger i=0;i<200;i++) [mixed appendString:@"ab 中文 👩🏽‍💻\n"];
    NSArray *fixtures=@[@"Hello, world!",@"第一行\n\nEnglish para.\n",@"👨‍👩‍👧‍👦 é 🇨🇳",[@"a" stringByPaddingToLength:10000 withString:@"a" startingAtIndex:0],mixed];
    for (NSString *text in fixtures) {
        NSArray *chunks=JBSChunks(text); CHECK(chunks.count>0);
        CHECK([[chunks componentsJoinedByString:@""] isEqualToString:text]);
        for (NSString *chunk in chunks) { CHECK(chunk.length>0); CHECK([chunk lengthOfBytesUsingEncoding:NSUTF8StringEncoding]<=450); CHECK([chunk dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO]!=nil); }
    }
    for (NSUInteger n=1;n<=10000;n+=17) {
        NSString *s=[@"" stringByPaddingToLength:n withString:@"abcdef ghij\n" startingAtIndex:0];
        NSArray *a=JBSChunks(s); CHECK([[a componentsJoinedByString:@""] isEqualToString:s]);
        for (NSString *c in a) CHECK([c lengthOfBytesUsingEncoding:NSUTF8StringEncoding]<=450);
    }
    NSError *e=nil;
    CHECK([JBSParseResponse(JSON(@{@"responseStatus":@200,@"quotaFinished":@NO,@"responseData":@{@"translatedText":@"你好 &amp; 世界"}}),200,&e) isEqualToString:@"你好 & 世界"]);
    CHECK(!e);
    NSArray *bad=@[@{},@[],@{@"responseStatus":@429},@{@"quotaFinished":@YES,@"responseStatus":@200,@"responseData":@{@"translatedText":@"not success"}},@{@"responseStatus":@200,@"responseData":@{@"translatedText":@23}},@{@"responseStatus":@200,@"responseData":@[@"wrong"]},@{@"responseStatus":@200,@"responseData":@{@"translatedText":@""}}];
    for (id obj in bad) { e=nil; CHECK(!JBSParseResponse(JSON(obj),200,&e)); CHECK(e!=nil); }
    CHECK(!JBSParseResponse([@"{broken" dataUsingEncoding:NSUTF8StringEncoding],200,&e));
    CHECK(!JBSParseResponse(JSON(@{}),429,&e));
    CHECK(!JBSParseResponse(JSON(@{}),500,&e));
    __block NSUInteger count=0; __block NSString *result=nil;
    JBSSpyTranslator *translator=[JBSSpyTranslator new];
    [translator translateText:@"hello" completion:^(NSString *text,NSError *error) { CHECK(NSThread.isMainThread); CHECK(!error); result=text; count++; }];
    Wait(^BOOL { return count==1; }); CHECK([result isEqualToString:@"测试译文"]); CHECK(requests==1);
    [translator translateText:@"hello" completion:^(NSString *text,NSError *error) { CHECK(!error); CHECK(text.length>0); count++; }];
    Wait(^BOOL { return count==2; }); CHECK(requests==1);
    stalled=YES; __block NSUInteger cancels=0;
    [translator translateText:@"cancel me" completion:^(NSString *text,NSError *error) { CHECK(!text); CHECK(error.code==NSURLErrorCancelled); CHECK(NSThread.isMainThread); cancels++; }];
    [translator cancel]; [translator cancel]; Wait(^BOOL { return cancels==1; });
    __block NSUInteger first=0,second=0;
    [translator translateText:@"old" completion:^(NSString *text,NSError *error) { CHECK(!text && error.code==NSURLErrorCancelled); first++; }];
    stalled=NO;
    [translator translateText:@"new" completion:^(NSString *text,NSError *error) { CHECK(text.length>0 && !error); second++; }];
    Wait(^BOOL { return first==1 && second==1; });
    NSDate *pause=[NSDate dateWithTimeIntervalSinceNow:.1]; while (pause.timeIntervalSinceNow>0) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
    CHECK(cancels==1 && first==1 && second==1);
    [translator cancel];
    printf("{\"foundation_checks\":%lu,\"network\":\"offline NSURLProtocol only\",\"success\":true}\n",(unsigned long)checks);
} return 0; }
