#import "SHNativeLayout.h"

@interface SHLayoutScheduler : NSObject
@property (atomic,assign,readonly) NSUInteger requestedCount;
@property (atomic,assign,readonly) NSUInteger builtCount;
@property (atomic,assign,readonly) NSUInteger deliveredCount;
- (void)requestDocument:(SHReaderDocument *)document width:(CGFloat)width settings:(NSDictionary *)settings imageSizes:(NSDictionary *)sizes previous:(SHNativeLayout *)previous completion:(void (^)(SHNativeLayout *layout))completion;
- (void)cancel;
@end
