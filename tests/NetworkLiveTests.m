#import <Foundation/Foundation.h>
#import "SHClient.h"
#import "SHNetworkPolicy.h"
#import "SHHTMLParser.h"
#import <ImageIO/ImageIO.h>
#import "SHImagePolicy.h"

// Exercise the app's production NSURLSession transport. All requests are anonymous and read-only.
@interface SHClient (NetworkLiveTests)
- (void)request:(NSURL *)url form:(NSString *)form completion:(void (^)(NSData *,NSError *))completion;
@end

int main(int argc,const char *argv[]) {
    @autoreleasepool {
        if (argc!=2) return 2;
        [[NSUserDefaults standardUserDefaults] setVolatileDomain:@{@"networkRoutesV2":@YES,@"siteURL":@"https://www.wenku8.cc"} forName:NSArgumentDomain];
        NSArray *paths=@[@"/book/1.htm",@"/modules/article/reader.php?aid=1",@"/novel/0/1/2.htm",@"/checkcode.php",@"/modules/article/toplist.php?sort=lastupdate&page=1"];
        NSMutableArray *rows=[NSMutableArray array]; __block BOOL allPassed=YES;
        for (NSString *path in paths) {
            __block BOOL done=NO;
            [[SHClient shared] request:[SHNetworkPolicy URLForSite:@"https://www.wenku8.cc" path:path] form:nil completion:^(NSData *data,NSError *error) {
                NSString *html=[SHHTMLParser decodeData:data]; BOOL valid=data.length>0 && !error; NSString *kind;
                if ([path hasPrefix:@"/book/"]) { SHBook *book=[SHHTMLParser bookDetail:html bookID:@"1" baseURL:[NSURL URLWithString:@"https://www.wenku8.cc"]]; valid=valid && book.title.length>0; kind=@"book metadata"; }
                else if ([path rangeOfString:@"reader.php"].location!=NSNotFound) { valid=valid && [SHHTMLParser catalogue:html].count>100; kind=@"catalogue"; }
                else if ([path hasPrefix:@"/novel/"]) { valid=valid && [SHHTMLParser chapterContent:html baseURL:[NSURL URLWithString:@"https://www.wenku8.cc"]].text.length>100; kind=@"chapter"; }
                else if ([path hasPrefix:@"/checkcode"]) { CGImageSourceRef source=data ? CGImageSourceCreateWithData((__bridge CFDataRef)data,NULL) : NULL; valid=valid && source && CGImageSourceGetCount(source)>0; if (source) CFRelease(source); kind=@"captcha"; }
                else { valid=valid && [SHNetworkPolicy isLoginPage:html URL:nil]; kind=@"rank requires login"; }
                allPassed=allPassed && valid;
                [rows addObject:@{@"path":path,@"kind":kind,@"valid":@(valid),@"bytes":@(data.length),@"error":error.localizedDescription ?: @""}]; done=YES;
            }];
            NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:30]; while (!done && deadline.timeIntervalSinceNow>0) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
            if (!done) { allPassed=NO; [rows addObject:@{@"path":path,@"error":@"Timed out"}]; }
        }
        NSArray *pictures=@[@"https://pic.777743.xyz/0/1/24315/209296.jpg",@"http://pic.wenku8.com/pictures/0/1/24315/209296.jpg",@"http://img.wenku8.com/image/0/1/1s.jpg",@"https://img.wenku8.com/image/0/1/1s.jpg"];
        for (NSString *source in pictures) {
            __block BOOL done=NO;
            [[SHClient shared] image:source completion:^(NSData *data,NSError *error) {
                BOOL valid=data.length>1000 && !error && ![SHImagePolicy validationError:data URL:[NSURL URLWithString:source]]; allPassed=allPassed && valid;
                [rows addObject:@{@"path":source,@"kind":@"illustration download and old-CDN migration",@"valid":@(valid),@"bytes":@(data.length),@"error":error.localizedDescription ?: @""}]; done=YES;
            }];
            NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:45]; while (!done && deadline.timeIntervalSinceNow>0) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
            if (!done) { allPassed=NO; [rows addObject:@{@"path":source,@"error":@"Image timed out"}]; }
        }
        NSData *json=[NSJSONSerialization dataWithJSONObject:rows options:NSJSONWritingPrettyPrinted error:NULL];
        [json writeToFile:[NSString stringWithUTF8String:argv[1]] atomically:YES];
        puts([[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding].UTF8String);
        printf("%s: 9 production NSURLSession online checks\n",allPassed ? "PASS" : "FAIL");
        return allPassed ? 0 : 1;
    }
}
