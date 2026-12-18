#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
/// Exact, lossless chunks; each chunk <=450 UTF-8 bytes, nil on invalid/oversize input.
FOUNDATION_EXPORT NSArray<NSString *> * _Nullable JBSChunks(NSString *text);
FOUNDATION_EXPORT NSString * _Nullable JBSParseResponse(NSData *data, NSInteger httpStatus, NSError **error);
FOUNDATION_EXPORT NSString * _Nullable JBSParseGoogleResponse(NSData *data, NSInteger httpStatus, NSError **error);
FOUNDATION_EXPORT NSString * _Nullable JBSParseLibreResponse(NSData *data, NSInteger httpStatus, NSError **error);
@interface JBSTranslator : NSObject
- (void)translateText:(NSString *)text completion:(void (^)(NSString * _Nullable, NSError * _Nullable))completion;
/// UI callers pass the exact consent-bound mask and durable control token.
- (void)translateText:(NSString *)text authorizedProviders:(NSUInteger)providers controlToken:(NSString *)token completion:(void (^)(NSString * _Nullable, NSError * _Nullable))completion;
- (void)cancel;
@end
NS_ASSUME_NONNULL_END
