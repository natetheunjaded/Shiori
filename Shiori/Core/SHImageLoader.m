#import "SHImageLoader.h"
#import "SHImagePolicy.h"
#import "SHStore.h"

@interface SHImageLoader ()
@property (nonatomic,strong) SHStore *store;
@property (nonatomic,copy) SHImageTransport transport;
@property (nonatomic,strong) NSOperationQueue *validationQueue;
@property (nonatomic,strong) NSMutableDictionary *waiters;
@end
@implementation SHImageLoader
- (instancetype)initWithStore:(SHStore *)store transport:(SHImageTransport)transport {
    if ((self=[super init])) { self.store=store; self.transport=transport; self.waiters=[NSMutableDictionary dictionary]; self.validationQueue=[[NSOperationQueue alloc] init]; self.validationQueue.name=@"org.shiori.reader.images"; self.validationQueue.maxConcurrentOperationCount=2; }
    return self;
}
- (void)loadURL:(NSString *)source force:(BOOL)force offline:(BOOL)offline completion:(SHImageCompletion)completion {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(),^{ [self loadURL:source force:force offline:offline completion:completion]; }); return; }
    NSArray *candidates=[SHImagePolicy candidatesForURL:source]; if (!candidates.count) { completion(nil,SHError(43,@"图片地址为空或不是有效的 HTTP(S) 地址。")); return; }
    NSString *key=[NSString stringWithFormat:@"%@/%d/%d",source,force,offline];
    if (self.waiters[key]) { [self.waiters[key] addObject:[completion copy]]; return; }
    self.waiters[key]=[NSMutableArray arrayWithObject:[completion copy]];
    [self.validationQueue addOperationWithBlock:^{
        NSData *cached=nil;
        if (!force) {
            NSMutableArray *cacheKeys=[NSMutableArray arrayWithObject:source]; for (NSURL *url in candidates) if (![cacheKeys containsObject:url.absoluteString]) [cacheKeys addObject:url.absoluteString];
            for (NSString *cacheKey in cacheKeys) {
                NSData *bytes=[NSData dataWithContentsOfFile:[self.store imagePath:cacheKey]]; if (!bytes.length) continue;
                NSError *invalid=offline ? [SHImagePolicy validationError:bytes URL:[NSURL URLWithString:cacheKey]] : [SHImagePolicy displayValidationError:bytes URL:[NSURL URLWithString:cacheKey]];
                if (!invalid) { cached=bytes; if (![cacheKey isEqual:source]) [self.store saveImage:bytes URL:source]; break; }
            }
        }
        dispatch_async(dispatch_get_main_queue(),^{ if (cached) [self finish:key data:cached error:nil]; else [self requestSource:source key:key candidates:candidates index:0 offline:offline retry:YES lastError:nil]; });
    }];
}
- (void)requestSource:(NSString *)source key:(NSString *)key candidates:(NSArray *)candidates index:(NSUInteger)index offline:(BOOL)offline retry:(BOOL)retry lastError:(NSError *)lastError {
    if (index>=candidates.count) { [self finish:key data:nil error:lastError ?: SHError(43,@"没有可用的图片地址。")]; return; }
    NSURL *url=candidates[index];
    self.transport(url,^(NSData *data,NSError *error) {
        dispatch_async(dispatch_get_main_queue(),^{
            if (error) {
                if (retry && [error.domain isEqual:NSURLErrorDomain] && (error.code==NSURLErrorTimedOut || error.code==NSURLErrorNetworkConnectionLost)) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{ [self requestSource:source key:key candidates:candidates index:index offline:offline retry:NO lastError:error]; }); return;
                }
                [self requestSource:source key:key candidates:candidates index:index+1 offline:offline retry:YES lastError:error]; return;
            }
            [self.validationQueue addOperationWithBlock:^{
                NSError *invalid=offline ? [SHImagePolicy validationError:data URL:url] : [SHImagePolicy displayValidationError:data URL:url];
                if (!invalid && ![self.store saveImage:data URL:source]) invalid=SHError(51,@"图片未能写入本地存储。");
                dispatch_async(dispatch_get_main_queue(),^{ if (invalid) [self requestSource:source key:key candidates:candidates index:index+1 offline:offline retry:YES lastError:invalid]; else [self finish:key data:data error:nil]; });
            }];
        });
    });
}
- (void)finish:(NSString *)key data:(NSData *)data error:(NSError *)error {
    NSArray *callbacks=[self.waiters[key] copy]; [self.waiters removeObjectForKey:key]; for (SHImageCompletion callback in callbacks) callback(data,error);
}
@end
