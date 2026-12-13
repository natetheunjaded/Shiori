#import "SHDownloadManager.h"
#import "SHStore.h"
#import "SHClient.h"

@interface SHDownloadManager ()
@property (nonatomic, strong) NSMutableArray *queue;
@property (nonatomic, assign) BOOL busy;
@property (nonatomic, assign) BOOL background;
@property (nonatomic,strong) SHStore *store;
@property (nonatomic,strong) id<SHDownloadClient> client;
@end

@implementation SHDownloadManager
+ (instancetype)shared { static id d; static dispatch_once_t once; dispatch_once(&once, ^{ d = [[self alloc] init]; }); return d; }
- (instancetype)init {
    return [self initWithStore:[SHStore shared] client:[SHClient shared]];
}
- (instancetype)initWithStore:(SHStore *)store client:(id<SHDownloadClient>)client {
    if ((self = [super init])) {
        self.store=store; self.client=client;
        self.queue = [NSMutableArray array];
        for (NSDictionary *saved in store.downloadJobs) {
            NSMutableDictionary *job = [saved mutableCopy];
            if ([job[@"state"] isEqual:@"running"]) job[@"state"] = @"paused";
            [self.queue addObject:job];
        }
    }
    return self;
}
- (NSArray *)jobs { return [self.queue copy]; }
- (void)publish { [self.store saveDownloadJobs:self.queue]; [[NSNotificationCenter defaultCenter] postNotificationName:SHDownloadsDidChangeNotification object:self]; }
- (void)enqueueBook:(SHBook *)book chapters:(NSArray *)chapters {
    if (!chapters.count) return;
    NSMutableArray *ids = [NSMutableArray array]; for (SHChapter *chapter in chapters) [ids addObject:chapter.chapterID];
    for (NSDictionary *job in self.queue) if ([job[@"bookID"] isEqual:book.bookID] && [job[@"chapters"] isEqual:ids] && ![job[@"state"] isEqual:@"done"]) return;
    [self.store addToShelf:book];
    [self.queue addObject:[@{@"id": [[NSUUID UUID] UUIDString], @"bookID": book.bookID, @"title": book.title, @"chapters": ids, @"index": @0, @"state": @"running", @"error": @""} mutableCopy]];
    [self publish]; [self pump];
}
- (void)toggleJob:(NSString *)jobID {
    for (NSMutableDictionary *job in self.queue) if ([job[@"id"] isEqual:jobID]) {
        if ([job[@"state"] isEqual:@"done"]) return;
        job[@"state"] = [job[@"state"] isEqual:@"running"] ? @"paused" : @"running"; job[@"error"] = @""; break;
    }
    [self publish]; [self pump];
}
- (void)removeJob:(NSString *)jobID { for (NSDictionary *job in [self.queue copy]) if ([job[@"id"] isEqual:jobID]) [self.queue removeObject:job]; [self publish]; }
- (void)resume { self.background = NO; [self pump]; }
- (void)pauseForBackground { self.background = YES; [self publish]; }
- (void)pump {
    if (self.busy || self.background) return;
    NSMutableDictionary *active;
    for (NSMutableDictionary *job in self.queue) if ([job[@"state"] isEqual:@"running"]) { active = job; break; }
    if (!active) return;
    NSUInteger index = [active[@"index"] unsignedIntegerValue]; NSArray *ids = active[@"chapters"];
    if (index >= ids.count) { active[@"state"] = @"done"; [self publish]; [self pump]; return; }
    SHBook *book = [self.store book:active[@"bookID"]]; SHChapter *chapter;
    for (SHChapter *c in book.chapters) if ([c.chapterID isEqual:ids[index]]) { chapter = c; break; }
    if (!chapter) { active[@"state"] = @"error"; active[@"error"] = @"目录中找不到该章节，请刷新目录后重新下载。"; [self publish]; [self pump]; return; }
    self.busy = YES;
    [self.client content:book chapter:chapter completion:^(SHContent *content, NSError *error) {
        if (error) { [self finish:active error:error]; return; }
        [self downloadImages:content book:book chapter:chapter job:active canRefresh:YES];
    }];
}
- (BOOL)jobActive:(NSDictionary *)job { return !self.background && [self.queue containsObject:job] && [job[@"state"] isEqual:@"running"]; }
- (void)downloadImages:(SHContent *)content book:(SHBook *)book chapter:(SHChapter *)chapter job:(NSMutableDictionary *)job canRefresh:(BOOL)canRefresh {
    [self images:content.imageURLs at:0 job:job completion:^(NSError *imageError) {
        BOOL transient=[imageError.domain isEqual:NSURLErrorDomain];
        if (imageError && !transient && canRefresh && !book.sample && ![book.bookID hasPrefix:@"local-"] && [self jobActive:job]) {
            // Old chapter caches can still contain expired CDN links or bogus empty-src URLs. Refresh once, then retry.
            [self.client refreshContent:book chapter:chapter completion:^(SHContent *fresh,NSError *error) {
                if (error || !fresh) [self finish:job error:error ?: imageError]; else [self downloadImages:fresh book:book chapter:chapter job:job canRefresh:NO];
            }]; return;
        }
        if (!imageError) { content.offlineComplete=YES; if (![self.store saveContent:content book:book.bookID chapter:chapter.chapterID]) imageError=SHError(50,@"章节未能写入磁盘。"); }
        if (imageError && imageError.code!=NSURLErrorCancelled) imageError=SHError(62,[NSString stringWithFormat:@"%@：%@",chapter.title,imageError.localizedDescription]);
        [self finish:job error:imageError];
    }];
}
- (void)images:(NSArray *)images at:(NSUInteger)index job:(NSDictionary *)job completion:(void (^)(NSError *))completion {
    if (![self jobActive:job]) { completion([NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]); return; }
    if (index >= images.count) { completion(nil); return; }
    void (^received)(NSData *,NSError *)=^(NSData *data,NSError *error) {
        if (error) completion(error); else [self images:images at:index + 1 job:job completion:completion];
    };
    if ([self.client respondsToSelector:@selector(offlineImage:completion:)]) [self.client offlineImage:images[index] completion:received]; else [self.client image:images[index] completion:received];
}
- (void)finish:(NSMutableDictionary *)job error:(NSError *)error {
    self.busy = NO;
    if ([self.queue containsObject:job]) {
        if (error && error.code==NSURLErrorCancelled) { /* pause, background and cancellation leave the current chapter resumable */ }
        else if (error) { job[@"state"] = @"error"; job[@"error"] = error.localizedDescription; }
        else {
            job[@"index"] = @([job[@"index"] unsignedIntegerValue] + 1);
            if ([job[@"index"] unsignedIntegerValue] >= [job[@"chapters"] count]) job[@"state"] = @"done";
        }
        [self publish];
    }
    // Serial requests leave the old device responsive and let pause/cancel take effect between chapters.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self pump]; });
}
@end
