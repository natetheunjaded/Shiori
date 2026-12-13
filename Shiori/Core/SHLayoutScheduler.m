#import "SHLayoutScheduler.h"

@interface SHLayoutScheduler ()
@property (nonatomic,strong) NSOperationQueue *queue;
@property (atomic,assign) NSUInteger revision;
@property (nonatomic,strong) NSTimer *timer;
@property (nonatomic,copy) void (^pending)(NSUInteger revision);
@property (atomic,assign,readwrite) NSUInteger requestedCount;
@property (atomic,assign,readwrite) NSUInteger builtCount;
@property (atomic,assign,readwrite) NSUInteger deliveredCount;
@end
@implementation SHLayoutScheduler
- (instancetype)init { if ((self=[super init])) { self.queue=[[NSOperationQueue alloc] init]; self.queue.maxConcurrentOperationCount=1; self.queue.name=@"org.shiori.reader.layout"; } return self; }
- (void)requestDocument:(SHReaderDocument *)document width:(CGFloat)width settings:(NSDictionary *)settings imageSizes:(NSDictionary *)sizes previous:(SHNativeLayout *)previous completion:(void (^)(SHNativeLayout *))completion {
    self.requestedCount++; self.revision++; [self.queue cancelAllOperations];
    NSDictionary *snapshot=[settings copy],*images=[sizes copy]; __weak SHLayoutScheduler *weakSelf=self;
    self.pending=^(NSUInteger token) {
        [weakSelf.queue addOperationWithBlock:^{
            SHLayoutScheduler *s=weakSelf; if (!s || s.revision!=token) return;
            @autoreleasepool {
                SHNativeLayout *layout=[[SHNativeLayout alloc] initWithDocument:document width:width settings:snapshot imageSizes:images reusingLayout:previous cancelled:^BOOL { return weakSelf.revision!=token; }];
                if (!layout) return; s.builtCount++;
                dispatch_async(dispatch_get_main_queue(),^{ SHLayoutScheduler *current=weakSelf; if (!current || current.revision!=token) return; current.deliveredCount++; if (completion) completion(layout); });
            }
        }];
    };
    // One timer per adjustment burst, active even while a UISlider is tracking.
    if (!self.timer) { self.timer=[NSTimer timerWithTimeInterval:0.05 target:self selector:@selector(deliverPending) userInfo:nil repeats:NO]; [[NSRunLoop mainRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes]; }
}
- (void)deliverPending { [self.timer invalidate]; self.timer=nil; void (^work)(NSUInteger)=self.pending; self.pending=nil; if (work) work(self.revision); }
- (void)cancel { self.revision++; [self.timer invalidate]; self.timer=nil; self.pending=nil; [self.queue cancelAllOperations]; }
- (void)dealloc { [self.timer invalidate]; [self.queue cancelAllOperations]; }
@end
