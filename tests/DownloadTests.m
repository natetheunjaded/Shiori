#import <Foundation/Foundation.h>
#import "SHDownloadManager.h"
#import "SHStore.h"

static NSUInteger checks=0;
static void Check(BOOL value,NSString *message) { checks++; if (!value) { NSLog(@"FAIL: %@",message); exit(1); } }
static void Until(BOOL (^finished)(void)) { NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:4]; while (!finished() && deadline.timeIntervalSinceNow>0) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]]; }

@interface DownloadFixture : NSObject <SHDownloadClient>
@property (nonatomic,strong) SHStore *store;
@property (nonatomic,assign) NSUInteger refreshed;
@property (nonatomic,assign) NSUInteger images;
@property (nonatomic,assign) BOOL broken;
@end
@implementation DownloadFixture
- (void)content:(SHBook *)book chapter:(SHChapter *)chapter completion:(void (^)(SHContent *,NSError *))completion { SHContent *cached=[self.store contentForBook:book.bookID chapter:chapter.chapterID]; dispatch_async(dispatch_get_main_queue(),^{ completion(cached,nil); }); }
- (void)refreshContent:(SHBook *)book chapter:(SHChapter *)chapter completion:(void (^)(SHContent *,NSError *))completion {
    self.refreshed++; SHContent *content=[SHContent fromDictionary:@{@"text":@"正文",@"html":@"<img src='https://pic.777743.xyz/new.jpg'>",@"images":@[@"https://pic.777743.xyz/new.jpg"]}]; [self.store saveContent:content book:book.bookID chapter:chapter.chapterID]; dispatch_async(dispatch_get_main_queue(),^{ completion(content,nil); });
}
- (void)image:(NSString *)url completion:(void (^)(NSData *,NSError *))completion { self.images++; dispatch_async(dispatch_get_main_queue(),^{ BOOL valid=[url hasSuffix:@"new.jpg"] && !self.broken; completion(valid ? [NSData dataWithBytes:"image" length:5] : nil,valid ? nil : SHError(43,@"模拟图片响应无效")); }); }
@end

int main(int argc,const char *argv[]) {
    @autoreleasepool {
        Check(argc==2,@"external download test store"); SHStore *store=[[SHStore alloc] initWithRootPath:[NSString stringWithUTF8String:argv[1]]];
        SHBook *book=[SHBook fromDictionary:@{@"id":@"1",@"title":@"测试作品",@"chapters":@[@{@"id":@"c1",@"title":@"第一卷 插图"}]}];
        SHContent *old=[SHContent fromDictionary:@{@"text":@"正文",@"html":@"<img src='http://old.invalid/a.jpg'>",@"images":@[@"http://old.invalid/a.jpg"]}]; [store addToShelf:book]; [store saveContent:old book:@"1" chapter:@"c1"];
        NSDictionary *progress=@{@"chapterID":@"c1",@"ratio":@0.5}; [store saveProgress:progress book:book];
        DownloadFixture *client=[[DownloadFixture alloc] init]; client.store=store; SHDownloadManager *manager=[[SHDownloadManager alloc] initWithStore:store client:client];
        [manager enqueueBook:book chapters:book.chapters]; Until(^BOOL { return [manager.jobs.firstObject[@"state"] isEqual:@"done"]; });
        Check([manager.jobs.firstObject[@"state"] isEqual:@"done"] && client.refreshed==1,@"image failure triggers one fresh chapter request and resumes download");
        Check(client.images==2 && [store contentForBook:@"1" chapter:@"c1"].offlineComplete,@"only repaired images produce complete offline content");
        Check([[store progress:@"1"] isEqual:progress],@"download repair never resets reading progress");
        [store saveContent:old book:@"1" chapter:@"c1"]; client.broken=YES; client.refreshed=0; [manager enqueueBook:book chapters:book.chapters];
        Until(^BOOL { return [manager.jobs.lastObject[@"state"] isEqual:@"error"]; });
        Check([manager.jobs.lastObject[@"state"] isEqual:@"error"] && client.refreshed==1,@"persistent image failure is bounded to a single chapter refresh");
        Check(![store contentForBook:@"1" chapter:@"c1"].offlineComplete && [manager.jobs.lastObject[@"error"] rangeOfString:@"第一卷 插图"].location!=NSNotFound,@"failed images keep chapter incomplete and identify its title");
        client.broken=NO; NSString *jobID=manager.jobs.lastObject[@"id"]; [manager toggleJob:jobID]; Until(^BOOL { return [manager.jobs.lastObject[@"state"] isEqual:@"done"]; });
        Check([manager.jobs.lastObject[@"state"] isEqual:@"done"] && [store contentForBook:@"1" chapter:@"c1"].offlineComplete,@"retry reuses repaired chapter and completes cached download");
        SHDownloadManager *restored=[[SHDownloadManager alloc] initWithStore:store client:client]; Check([restored.jobs.lastObject[@"state"] isEqual:@"done"],@"completed repaired downloads survive relaunch");
        printf("PASS: %lu offline download repair checks\n",(unsigned long)checks);
    }
    return 0;
}
