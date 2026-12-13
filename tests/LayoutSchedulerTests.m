#import <Foundation/Foundation.h>
#import "SHLayoutScheduler.h"

static NSUInteger checks=0;
static void Check(BOOL value,NSString *message) { checks++; if (!value) { NSLog(@"FAIL: %@",message); exit(1); } }
static void Pump(NSTimeInterval seconds) { NSDate *until=[NSDate dateWithTimeIntervalSinceNow:seconds]; while (until.timeIntervalSinceNow>0) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:MIN(0.01,until.timeIntervalSinceNow)]]; }

int main(int argc,const char *argv[]) {
    @autoreleasepool {
        Check(argc==2,@"external performance artifact directory");
        NSMutableString *html=[NSMutableString string]; for (NSUInteger i=0;i<300;i++) [html appendFormat:@"<p>第%lu段。这是原生排版调度测试，连续调整字号与行距时，应只应用最后一次设置。文字布局任务在后台运行，界面保持可响应。</p>",(unsigned long)i];
        SHReaderDocument *document=[SHReaderDocument documentWithContent:[SHContent fromDictionary:@{@"html":html}] title:@"后台排版"];
        NSDictionary *settings=@{@"fontSize":@20,@"lineHeight":@1.85,@"letterSpacing":@0.5,@"paragraphSpacing":@14,@"leftMargin":@22,@"rightMargin":@22,@"indent":@YES,@"indentCharacters":@2};
        SHLayoutScheduler *scheduler=[[SHLayoutScheduler alloc] init]; __block BOOL complete=NO; __block SHNativeLayout *latest; __block NSUInteger deliveries=0;
        for (NSUInteger i=0;i<80;i++) {
            NSMutableDictionary *s=[settings mutableCopy]; s[@"fontSize"]=@(12+(i%29));
            [scheduler requestDocument:document width:320 settings:s imageSizes:@{} previous:nil completion:^(SHNativeLayout *layout) { Check([NSThread isMainThread],@"layout completion returns to main thread"); latest=layout; deliveries++; complete=YES; }];
        }
        Check(!complete && scheduler.builtCount==0,@"scheduling an adjustment burst never builds text synchronously on main");
        NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:10]; while (!complete && deadline.timeIntervalSinceNow>0) Pump(0.01);
        Check(complete && deliveries==1 && scheduler.requestedCount==80 && scheduler.builtCount==1,@"eighty rapid changes coalesce into a single delivered layout");
        CTFontRef font=(__bridge CTFontRef)[((SHNativeLayoutItem *)latest.items[1]).attributedText attribute:(__bridge NSString *)kCTFontAttributeName atIndex:0 effectiveRange:NULL]; Check(CTFontGetSize(font)==33,@"the last requested numeric value wins");
        __block BOOL stale=NO,current=NO;
        [scheduler requestDocument:document width:568 settings:settings imageSizes:@{} previous:latest completion:^(SHNativeLayout *layout) { stale=YES; }]; [scheduler cancel];
        [scheduler requestDocument:document width:375 settings:settings imageSizes:@{} previous:latest completion:^(SHNativeLayout *layout) { current=layout.width==375; latest=layout; }];
        deadline=[NSDate dateWithTimeIntervalSinceNow:10]; while (!current && deadline.timeIntervalSinceNow>0) Pump(0.01);
        Check(current && !stale,@"cancellation prevents an old chapter or width result from being applied");
        __block BOOL cached=NO; NSMutableDictionary *spaced=[settings mutableCopy]; spaced[@"paragraphSpacing"]=@4;
        [scheduler requestDocument:document width:375 settings:spaced imageSizes:@{} previous:latest completion:^(SHNativeLayout *layout) { cached=layout.builtTextFrameCount==0 && layout.reusedTextFrameCount>250; }];
        deadline=[NSDate dateWithTimeIntervalSinceNow:10]; while (!cached && deadline.timeIntervalSinceNow>0) Pump(0.01); Check(cached,@"background spacing adjustments retain the frame reuse path");
        __block BOOL cancelledDelivery=NO; [scheduler requestDocument:document width:320 settings:settings imageSizes:@{} previous:nil completion:^(SHNativeLayout *layout) { cancelledDelivery=YES; }]; [scheduler cancel]; Pump(0.1); Check(!cancelledDelivery,@"cancelled pending work never invokes completion");
        CFAbsoluteTime fullStart=CFAbsoluteTimeGetCurrent(); SHNativeLayout *full=[[SHNativeLayout alloc] initWithDocument:document width:320 settings:settings imageSizes:@{}]; double fullTime=CFAbsoluteTimeGetCurrent()-fullStart;
        NSMutableDictionary *margin=[settings mutableCopy]; margin[@"topMargin"]=@50; margin[@"paragraphSpacing"]=@2;
        CFAbsoluteTime reuseStart=CFAbsoluteTimeGetCurrent(); SHNativeLayout *reuse=[[SHNativeLayout alloc] initWithDocument:document width:320 settings:margin imageSizes:@{} reusingLayout:full cancelled:nil]; double reuseTime=CFAbsoluteTimeGetCurrent()-reuseStart;
        Check(reuse.builtTextFrameCount==0 && reuse.reusedTextFrameCount==full.builtTextFrameCount,@"performance comparison confirms typesetter work is eliminated on spacing-only changes");
        NSDictionary *report=@{@"paragraphs":@(document.blocks.count),@"fullSeconds":@(fullTime),@"reusedSeconds":@(reuseTime),@"fullTextFrames":@(full.builtTextFrameCount),@"reusedTextFrames":@(reuse.reusedTextFrameCount),@"burstRequests":@80,@"burstDeliveries":@(deliveries)};
        NSString *path=[[NSString stringWithUTF8String:argv[1]] stringByAppendingPathComponent:@"ReaderPerformance.json"]; [[NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted error:NULL] writeToFile:path atomically:YES];
        printf("PASS: %lu layout scheduler checks; full %.3f s, spacing reuse %.3f s\n",(unsigned long)checks,fullTime,reuseTime);
    }
    return 0;
}
