#import <UIKit/UIKit.h>
@interface JBSReaderController : UIViewController
- (instancetype)initWithText:(NSString *)text;
- (void)disableTranslation;
- (void)cancelForProviderChange;
@end
