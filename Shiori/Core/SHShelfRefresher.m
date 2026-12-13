#import "SHShelfRefresher.h"
#import "SHStore.h"

@interface SHShelfRefresher ()
@property (nonatomic,strong) SHStore *store;
@property (nonatomic,strong) id<SHShelfRefreshClient> client;
@property (nonatomic,assign,readwrite) BOOL running;
@property (nonatomic,copy) NSArray *bookIDs;
@property (nonatomic,assign) NSUInteger index;
@property (nonatomic,assign) NSUInteger updated;
@property (nonatomic,assign) NSUInteger skipped;
@property (nonatomic,strong) NSMutableArray *failures;
@property (nonatomic,copy) void (^progress)(NSUInteger,NSUInteger);
@property (nonatomic,copy) void (^completion)(NSUInteger,NSUInteger,NSArray *);
@end

@implementation SHShelfRefresher
- (instancetype)initWithStore:(SHStore *)store client:(id<SHShelfRefreshClient>)client { if ((self=[super init])) { self.store=store; self.client=client; } return self; }
- (void)refreshBookIDs:(NSArray *)bookIDs progress:(void (^)(NSUInteger,NSUInteger))progress completion:(void (^)(NSUInteger,NSUInteger,NSArray *))completion {
    if (self.running) return;
    self.running=YES; self.bookIDs=[[NSOrderedSet orderedSetWithArray:bookIDs] array]; self.index=0; self.updated=0; self.skipped=0; self.failures=[NSMutableArray array]; self.progress=progress; self.completion=completion;
    if (self.progress) self.progress(0,self.bookIDs.count);
    [self next];
}
- (void)next {
    if (self.index>=self.bookIDs.count) {
        self.running=NO; void (^finished)(NSUInteger,NSUInteger,NSArray *)=self.completion; self.completion=nil; self.progress=nil;
        if (finished) finished(self.updated,self.skipped,[self.failures copy]); return;
    }
    NSString *bookID=self.bookIDs[self.index]; SHBook *book=[self.store book:bookID];
    // The current membership may change while refresh is running; never re-add a removed book.
    if (!book || ![self.store onShelf:bookID] || book.sample || [bookID hasPrefix:@"local-"]) { self.skipped++; [self advance]; return; }
    [self.client loadBook:book refresh:YES completion:^(SHBook *updated,NSError *error) {
        if (updated) { [self.store saveBook:updated]; self.updated++; }
        if (error || !updated) {
            [self record:bookID title:[self.store book:bookID].title error:error ?: SHError(60,@"服务器未返回书籍信息。")]; [self advance]; return;
        }
        [self.client refreshCover:updated completion:^(NSError *coverError) {
            if (coverError) [self record:bookID title:updated.title error:SHError(61,[@"书籍信息已更新，封面刷新失败：" stringByAppendingString:coverError.localizedDescription])];
            [self advance];
        }];
    }];
}
- (void)record:(NSString *)bookID title:(NSString *)title error:(NSError *)error { [self.failures addObject:@{@"id":bookID,@"title":title.length ? title : bookID,@"message":error.localizedDescription ?: @"刷新失败"}]; }
- (void)advance {
    self.index++; if (self.progress) self.progress(self.index,self.bookIDs.count);
    // Serial requests avoid flooding the website and keep the old device responsive.
    dispatch_async(dispatch_get_main_queue(),^{ [self next]; });
}
@end
