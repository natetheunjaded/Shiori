#import <Foundation/Foundation.h>
#import "SHShelfRefresher.h"
#import "SHStore.h"

static NSUInteger checks=0;
static void Check(BOOL condition,NSString *message) { checks++; if (!condition) { NSLog(@"FAIL: %@",message); exit(1); } }

@interface RefreshFixtureClient : NSObject <SHShelfRefreshClient>
@property (nonatomic,strong) NSMutableArray *loaded;
@property (nonatomic,strong) NSMutableArray *covers;
@property (nonatomic,assign) NSUInteger active;
@property (nonatomic,assign) NSUInteger maximum;
@end
@implementation RefreshFixtureClient
- (instancetype)init { if ((self=[super init])) { self.loaded=[NSMutableArray array]; self.covers=[NSMutableArray array]; } return self; }
- (void)loadBook:(SHBook *)book refresh:(BOOL)refresh completion:(void (^)(SHBook *,NSError *))completion {
    Check(refresh,@"bulk refresh forces fresh detail requests"); [self.loaded addObject:book.bookID]; self.active++; self.maximum=MAX(self.maximum,self.active);
    dispatch_async(dispatch_get_main_queue(),^{
        self.active--;
        if ([book.bookID isEqual:@"12"]) { completion(nil,SHError(403,@"模拟网络失败")); return; }
        SHBook *updated=[SHBook fromDictionary:@{@"id":book.bookID,@"title":[@"作品 " stringByAppendingString:book.bookID],@"author":@"作者",@"cover":@"https://example.test/cover.jpg",@"metadataComplete":@YES,@"chapters":@[@{@"id":@"chapter",@"title":@"第一章"}]}]; completion(updated,nil);
    });
}
- (void)refreshCover:(SHBook *)book completion:(void (^)(NSError *))completion { [self.covers addObject:book.bookID]; dispatch_async(dispatch_get_main_queue(),^{ completion([book.bookID isEqual:@"13"] ? SHError(43,@"模拟封面失败") : nil); }); }
@end

int main(int argc,const char *argv[]) {
    @autoreleasepool {
        Check(argc==2,@"external test storage"); SHStore *store=[[SHStore alloc] initWithRootPath:[NSString stringWithUTF8String:argv[1]]];
        for (NSString *bid in @[@"sample-demo",@"11",@"12",@"13",@"14",@"local-demo"]) [store addToShelf:[SHBook fromDictionary:@{@"id":bid,@"title":@"目录"}]];
        [store setGroup:@"在读" forBooks:@[@"11"]]; NSDictionary *progress=@{@"chapterID":@"chapter",@"ratio":@0.5}; [store saveProgress:progress book:[store book:@"11"]];
        RefreshFixtureClient *client=[[RefreshFixtureClient alloc] init]; SHShelfRefresher *refresher=[[SHShelfRefresher alloc] initWithStore:store client:client];
        __block BOOL finished=NO; __block NSUInteger lastCompleted=0,totalSeen=0,updatedCount=0,skippedCount=0; __block NSArray *failures;
        [refresher refreshBookIDs:@[@"sample-demo",@"11",@"12",@"13",@"14",@"local-demo",@"11"] progress:^(NSUInteger completed,NSUInteger total) {
            Check(completed>=lastCompleted,@"progress never moves backwards"); lastCompleted=completed; totalSeen=total;
            if (completed==1) [store removeFromShelf:@[@"14"]];
        } completion:^(NSUInteger updated,NSUInteger skipped,NSArray *errors) { updatedCount=updated; skippedCount=skipped; failures=errors; finished=YES; }];
        Check(refresher.running,@"refresh reports busy until work finishes");
        [refresher refreshBookIDs:@[@"11"] progress:nil completion:^(NSUInteger updated,NSUInteger skipped,NSArray *errors) { Check(NO,@"duplicate tap must not start a second refresh"); }];
        NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:5]; while (!finished && deadline.timeIntervalSinceNow>0) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        Check(finished && !refresher.running,@"refresh finishes despite individual errors");
        Check(totalSeen==6 && lastCompleted==6,@"deduplication and skipped entries are reflected in final progress");
        Check([client.loaded isEqual:@[@"11",@"12",@"13"]] && client.maximum==1,@"sequential refresh skips local books and removed membership");
        Check([client.covers isEqual:@[@"11",@"13"]],@"cover refresh only follows successful metadata requests");
        Check(updatedCount==2 && skippedCount==3 && failures.count==2,@"partial metadata and cover failures are summarized separately from skipped entries");
        Check([failures[0][@"id"] isEqual:@"12"] && [failures[1][@"id"] isEqual:@"13"],@"failure report identifies retryable books");
        Check([[store book:@"11"].title isEqual:@"作品 11"] && [[store book:@"13"].title isEqual:@"作品 13"] && [[store book:@"12"].title isEqual:@"目录"],@"successful updates persist while failed book data is retained");
        Check(![store onShelf:@"14"] && [[store groupForBook:@"11"] isEqual:@"在读"] && [[store progress:@"11"] isEqual:progress],@"refresh cannot re-add removed books or reset grouping and reading progress");
        __block BOOL emptyFinished=NO; [refresher refreshBookIDs:@[] progress:nil completion:^(NSUInteger updated,NSUInteger skipped,NSArray *errors) { emptyFinished=updated==0 && skipped==0 && errors.count==0; }];
        Check(emptyFinished && !refresher.running,@"empty refresh finishes and a completed coordinator can be reused");
        printf("PASS: %lu shelf refresh checks\n",(unsigned long)checks);
    }
    return 0;
}
