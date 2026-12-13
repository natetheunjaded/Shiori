#import <UIKit/UIKit.h>
#import "SHNativeLayout.h"

@interface SHNativeReaderView : UIScrollView
@property (nonatomic,strong,readonly) SHNativeLayout *nativeLayout;
@property (nonatomic,copy) void (^tapHandler)(CGFloat x);
@property (nonatomic,copy) void (^imageHandler)(UIImage *image);
@property (nonatomic,copy) void (^layoutHandler)(void);
- (void)displayDocument:(SHReaderDocument *)document settings:(NSDictionary *)settings anchor:(NSDictionary *)anchor;
- (void)applySettings:(NSDictionary *)settings;
- (void)cancelPendingLayout;
- (NSDictionary *)location;
- (void)restoreAnchor:(NSDictionary *)anchor;
@end
