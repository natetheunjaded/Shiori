#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#import <CoreGraphics/CoreGraphics.h>
#import "SHCatalogue.h"
#import "SHReaderStatus.h"
#import "SHImagePolicy.h"
#import "SHHTMLParser.h"
#import "SHReaderSettings.h"

static NSUInteger checks=0;
static void Check(BOOL value,NSString *message) { checks++; if (!value) { NSLog(@"FAIL: %@",message); exit(1); } }
static NSData *PNG(void) {
    CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB(); CGContextRef context=CGBitmapContextCreate(NULL,4,4,8,0,space,kCGImageAlphaPremultipliedLast); CGColorSpaceRelease(space); CGContextSetRGBFillColor(context,1,0,0,1); CGContextFillRect(context,CGRectMake(0,0,4,4)); CGImageRef image=CGBitmapContextCreateImage(context);
    NSMutableData *data=[NSMutableData data]; CGImageDestinationRef destination=CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data,CFSTR("public.png"),1,NULL); CGImageDestinationAddImage(destination,image,NULL); CGImageDestinationFinalize(destination); CFRelease(destination); CGImageRelease(image); CGContextRelease(context); return data;
}
int main(void) {
    @autoreleasepool {
        NSMutableArray *chapters=[NSMutableArray array]; for (NSUInteger i=0;i<500;i++) [chapters addObject:@{@"id":[NSString stringWithFormat:@"%lu",(unsigned long)i],@"title":[NSString stringWithFormat:@"章节%lu",(unsigned long)i],@"volumeTitle":@"正文",@"volumeID":i<250 ? @"v1" : @"v2",@"volumeIndex":@(i<250 ? 1 : 2)}];
        SHBook *book=[SHBook fromDictionary:@{@"id":@"book",@"title":@"作品",@"chapters":chapters}];
        Check([[SHCatalogue currentChapterForBook:book explicitChapter:nil progress:@{@"chapterID":@"420"}] isEqual:@"420"],@"shelf catalogue resolves the saved reading chapter");
        Check([[SHCatalogue currentChapterForBook:book explicitChapter:@"400" progress:@{@"chapterID":@"420"}] isEqual:@"400"],@"reader's current chapter overrides saved progress");
        Check([[SHCatalogue currentChapterForBook:book explicitChapter:@"missing" progress:@{@"chapterID":@"420"}] isEqual:@"420"],@"stale explicit chapter falls back to current saved ID");
        Check([SHCatalogue currentChapterForBook:book explicitChapter:nil progress:@{@"chapterID":@"missing"}]==nil,@"unread or stale progress does not check a false chapter");
        NSArray *sections=[SHCatalogue sectionsForBook:book query:nil]; NSIndexPath *path=[SHCatalogue indexPathForChapter:@"420" sections:sections];
        Check(sections.count==2 && [path indexAtPosition:0]==1 && [path indexAtPosition:1]==170,@"late reading chapter resolves to the correct volume and row for default scrolling");
        NSArray *filtered=[SHCatalogue sectionsForBook:book query:@"章节420"]; path=[SHCatalogue indexPathForChapter:@"420" sections:filtered];
        Check(filtered.count==1 && [path indexAtPosition:0]==0 && [path indexAtPosition:1]==0,@"filtered catalogue retains current chapter marking");
        Check([SHCatalogue indexPathForChapter:@"420" sections:[SHCatalogue sectionsForBook:book query:@"不存在"]]==nil,@"filter hiding current chapter does not create an invalid scroll path");
        Check([[SHReaderStatus batteryText:-1 charging:NO] isEqual:@"电量 --"] && [[SHReaderStatus batteryText:0.51 charging:YES] isEqual:@"充电 51%"],@"unknown battery and charging state formatted safely");
        Check([[SHReaderStatus chapterPosition:499 total:500] isEqual:@"500 / 500 章"] && [[SHReaderStatus chapterPosition:0 total:0] isEqual:@"暂无章节"],@"chapter status handles the last and empty chapters");
        Check(fabs([SHReaderStatus bookProgress:4 total:10 chapterProgress:0.5]-0.45)<0.00001 && [SHReaderStatus bookProgress:20 total:10 chapterProgress:2]==1,@"whole-book progress estimate is clamped to valid chapter bounds");
        Check([[SHReaderStatus pageTextForHeight:1000 viewport:300 offset:700] isEqual:@"4 / 4 屏"] && [[SHReaderStatus pageTextForHeight:100 viewport:300 offset:0] isEqual:@"1 / 1 屏"],@"screen count reflects the end and a short chapter");
        Check([[SHReaderStatus progressText:0.5 bookRatio:0.25 showChapter:YES showBook:NO] isEqual:@"本章 50%"] && ![SHReaderStatus progressText:0.5 bookRatio:0.25 showChapter:NO showBook:NO].length,@"status fields can be disabled independently");
        NSURL *base=[NSURL URLWithString:@"https://www.wenku8.cc/novel/0/1/2.htm"];
        Check([SHImagePolicy URLForSource:@"" baseURL:base]==nil && [SHImagePolicy URLForSource:@"#" baseURL:base]==nil,@"empty image source never becomes a chapter HTML URL");
        Check([SHImagePolicy URLForSource:@"javascript:bad()" baseURL:base]==nil && [[[SHImagePolicy URLForSource:@"//pic.777743.xyz/a.jpg" baseURL:base] absoluteString] isEqual:@"https://pic.777743.xyz/a.jpg"],@"image URLs accept relative HTTPS and reject scripts");
        SHContent *content=[SHHTMLParser chapterContent:@"<div id='content'><p>文字</p><img src=''><img src='#'><img src='/lazy.gif' data-src='https://pic.777743.xyz/0/1/2/3.jpg'></div>" baseURL:base];
        Check([content.imageURLs isEqual:@[@"https://pic.777743.xyz/0/1/2/3.jpg"]],@"chapter parser ignores blank sources and selects lazy illustration URL");
        NSArray *candidates=[SHImagePolicy candidatesForURL:@"http://pic.wenku8.com/pictures/0/1/24315/209296.jpg"];
        Check([[(NSURL *)candidates[0] absoluteString] isEqual:@"https://pic.777743.xyz/0/1/24315/209296.jpg"] && [candidates count]==3,@"known old CDN numeric path migrates while retaining the original public image route");
        candidates=[SHImagePolicy candidatesForURL:@"http://img.wenku8.com/image/0/1/1s.jpg"];
        Check([[(NSURL *)candidates[0] absoluteString] isEqual:@"http://img.wenku8.com/image/0/1/1s.jpg"] && [[(NSURL *)candidates[1] absoluteString] hasPrefix:@"https://"],@"HTTP cover source is not silently replaced with HTTPS");
        candidates=[SHImagePolicy candidatesForURL:@"https://img.wenku8.com/image/0/1/1s.jpg"];
        Check(candidates.count==1 && [[(NSURL *)candidates[0] absoluteString] hasPrefix:@"https://"],@"explicit HTTPS picture is never downgraded");
        Check([SHImagePolicy candidatesForURL:@"https://pic.wenku8.com.evil.test/pictures/0/1/2/3.jpg"].count==1 && [SHImagePolicy candidatesForURL:@"https://pic.wenku8.com/non-numeric.jpg"].count==1,@"CDN migration does not rewrite arbitrary domains or paths");
        NSData *png=PNG(); Check(![SHImagePolicy validationError:png URL:base],@"valid complete PNG passes decode and integrity validation");
        Check([SHImagePolicy validationError:[@"<html>login</html>" dataUsingEncoding:NSUTF8StringEncoding] URL:base]!=nil && [[SHImagePolicy validationError:[@"<html>login</html>" dataUsingEncoding:NSUTF8StringEncoding] URL:base].localizedDescription rangeOfString:@"网页"].location!=NSNotFound,@"HTML mislabeled as image is diagnosed");
        Check([[SHImagePolicy validationError:[NSData data] URL:base].localizedDescription rangeOfString:@"空内容"].location!=NSNotFound,@"empty response is diagnosed");
        NSData *truncated=[png subdataWithRange:NSMakeRange(0,MIN((NSUInteger)40,png.length))]; Check([SHImagePolicy validationError:truncated URL:base]!=nil,@"truncated image cannot become completed offline cache");
        Check([[SHImagePolicy validationError:[@"RIFF1234WEBPdata" dataUsingEncoding:NSASCIIStringEncoding] URL:base].localizedDescription rangeOfString:@"WebP"].location!=NSNotFound,@"unsupported WebP response identified for old iOS");
        printf("PASS: %lu catalogue, status and image policy checks\n",(unsigned long)checks);
    }
    return 0;
}
