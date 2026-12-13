#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import "SHImagePolicy.h"
#import "SHImageLoader.h"
#import "SHStore.h"

static NSUInteger checks=0;
static void Check(BOOL condition,NSString *message) { checks++; if (!condition) { NSLog(@"FAIL: %@",message); exit(1); } }
static void Until(BOOL (^done)(void)) {
    NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:5];
    while (!done() && deadline.timeIntervalSinceNow>0) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    Check(done(),@"image request completes within bounded time");
}
static NSData *Image(CFStringRef type) {
    CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB(); CGContextRef context=CGBitmapContextCreate(NULL,32,48,8,0,space,kCGImageAlphaPremultipliedLast); CGColorSpaceRelease(space);
    CGContextSetRGBFillColor(context,0.2,0.5,0.7,1); CGContextFillRect(context,CGRectMake(0,0,32,48)); CGImageRef image=CGBitmapContextCreateImage(context);
    NSMutableData *bytes=[NSMutableData data]; CGImageDestinationRef destination=CGImageDestinationCreateWithData((__bridge CFMutableDataRef)bytes,type,1,NULL);
    CGImageDestinationAddImage(destination,image,NULL); CGImageDestinationFinalize(destination); CFRelease(destination); CGImageRelease(image); CGContextRelease(context); return bytes;
}

int main(int argc,const char *argv[]) {
    @autoreleasepool {
        Check(argc==2,@"external regression test store supplied"); SHStore *store=[[SHStore alloc] initWithRootPath:[NSString stringWithUTF8String:argv[1]]];
        NSData *png=Image(CFSTR("public.png")),*jpeg=Image(CFSTR("public.jpeg"));
        NSURL *url=[NSURL URLWithString:@"http://img.wenku8.com/image/0/1/1s.jpg"];
        Check(![SHImagePolicy displayValidationError:png URL:url] && ![SHImagePolicy validationError:png URL:url] && ![SHImagePolicy validationError:jpeg URL:url],@"complete native PNG and JPEG pass display and offline checks");
        CGImageRef preview=[SHImagePolicy createImageFromData:jpeg maximumPixelSize:16]; Check(preview && CGImageGetWidth(preview)<=16 && CGImageGetHeight(preview)<=16,@"shared native decoder returns a bounded preview"); if (preview) CGImageRelease(preview);
        NSData *previewOnly=[jpeg subdataWithRange:NSMakeRange(0,jpeg.length-2)];
        Check(![SHImagePolicy displayValidationError:previewOnly URL:url] && [SHImagePolicy validationError:previewOnly URL:url].code==44,@"decodable image with no final marker remains visible without counting as a complete offline file");
        NSString *http=url.absoluteString,*https=@"https://img.wenku8.com/image/0/1/1s.jpg";
        [store saveImage:png URL:http]; __block NSUInteger requests=0; __block BOOL done=NO;
        SHImageLoader *cached=[[SHImageLoader alloc] initWithStore:store transport:^(NSURL *candidate,SHImageCompletion completion) { requests++; completion(nil,SHError(500,@"unexpected network request")); }];
        [cached loadURL:http force:NO offline:NO completion:^(NSData *data,NSError *error) { Check([NSThread isMainThread] && [data isEqual:png] && !error,@"valid HTTP image cache is delivered on main while offline"); done=YES; }]; Until(^BOOL { return done; });
        Check(requests==0,@"existing image cache does not require a working HTTPS connection");
        [store saveImage:previewOnly URL:http]; done=NO;
        [cached loadURL:http force:NO offline:NO completion:^(NSData *data,NSError *error) { Check([data isEqual:previewOnly] && !error,@"previously displayable cached JPEG survives stricter download checks"); done=YES; }]; Until(^BOOL { return done; });
        Check(requests==0,@"display-only validation does not discard decodable image cache");
        NSString *alias=@"http://img.wenku8.com/image/0/2/2s.jpg",*aliasHTTPS=@"https://img.wenku8.com/image/0/2/2s.jpg"; [store saveImage:png URL:aliasHTTPS]; done=NO;
        [cached loadURL:alias force:NO offline:NO completion:^(NSData *data,NSError *error) { Check([data isEqual:png] && !error,@"cache lookup recovers the HTTPS alias of an original HTTP cover"); done=YES; }]; Until(^BOOL { return done; });
        Check([[NSData dataWithContentsOfFile:[store imagePath:alias]] isEqual:png] && requests==0,@"alias cache is copied to the original cache key without network");
        NSMutableArray *routes=[NSMutableArray array];
        SHImageLoader *loader=[[SHImageLoader alloc] initWithStore:store transport:^(NSURL *candidate,SHImageCompletion completion) { requests++; [routes addObject:candidate.absoluteString]; completion(jpeg,nil); }];
        done=NO; [loader loadURL:http force:NO offline:YES completion:^(NSData *data,NSError *error) { Check([data isEqual:jpeg] && !error,@"offline download repairs a preview-only cached file"); done=YES; }]; Until(^BOOL { return done; });
        Check([routes isEqual:@[http]] && [[NSData dataWithContentsOfFile:[store imagePath:http]] isEqual:jpeg],@"original HTTP transport is tried first and repaired bytes replace its cache");
        [routes removeAllObjects]; done=NO;
        [loader loadURL:http force:YES offline:NO completion:^(NSData *data,NSError *error) { done=data.length>0 && !error; }]; Until(^BOOL { return done; }); Check(routes.count==1,@"force-refresh bypasses valid image cache");
        NSString *missing=@"http://img.wenku8.com/image/0/3/3s.jpg"; __block NSUInteger concurrentCallbacks=0,concurrentRequests=0;
        SHImageLoader *concurrent=[[SHImageLoader alloc] initWithStore:store transport:^(NSURL *candidate,SHImageCompletion completion) { concurrentRequests++; dispatch_async(dispatch_get_main_queue(),^{ completion(png,nil); }); }];
        for (NSUInteger i=0;i<25;i++) [concurrent loadURL:missing force:NO offline:NO completion:^(NSData *data,NSError *error) { Check([NSThread isMainThread] && [data isEqual:png] && !error,@"coalesced image callback receives its bytes"); concurrentCallbacks++; }];
        Until(^BOOL { return concurrentCallbacks==25; }); Check(concurrentRequests==1,@"twenty-five reused cover cells produce one request and all receive a result");
        __block BOOL backgroundDone=NO;
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT,0),^{ [concurrent loadURL:missing force:NO offline:NO completion:^(NSData *data,NSError *error) { Check([NSThread isMainThread] && data.length && !error,@"background caller is normalized to main callback"); backgroundDone=YES; }]; }); Until(^BOOL { return backgroundDone; });
        NSString *legacy=@"http://pic.wenku8.com/pictures/0/1/24315/209296.jpg"; done=NO; [routes removeAllObjects];
        [loader loadURL:legacy force:NO offline:NO completion:^(NSData *data,NSError *error) { done=[data isEqual:jpeg] && !error; }]; Until(^BOOL { return done; });
        Check([[routes firstObject] isEqual:@"https://pic.777743.xyz/0/1/24315/209296.jpg"] && [[NSData dataWithContentsOfFile:[store imagePath:legacy]] isEqual:jpeg],@"old illustration CDN migration still writes the URL used by native reader cache");
        NSString *broken=@"http://img.wenku8.com/image/0/4/4s.jpg"; [store saveImage:[@"<html>denied</html>" dataUsingEncoding:NSUTF8StringEncoding] URL:broken]; __block NSUInteger failures=0;
        SHImageLoader *failed=[[SHImageLoader alloc] initWithStore:store transport:^(NSURL *candidate,SHImageCompletion completion) { failures++; completion([@"<html>denied</html>" dataUsingEncoding:NSUTF8StringEncoding],nil); }];
        done=NO; [failed loadURL:broken force:NO offline:NO completion:^(NSData *data,NSError *error) { Check(!data && error && [error.localizedDescription rangeOfString:@"网页"].location!=NSNotFound,@"HTML cache and HTTP response cannot masquerade as an image"); done=YES; }]; Until(^BOOL { return done; }); Check(failures==2,@"failed original HTTP candidate advances to HTTPS exactly once");
        SHImageLoader *recovered=[[SHImageLoader alloc] initWithStore:store transport:^(NSURL *candidate,SHImageCompletion completion) { completion(png,nil); }]; done=NO;
        [recovered loadURL:broken force:NO offline:NO completion:^(NSData *data,NSError *error) { done=[data isEqual:png] && !error; }]; Until(^BOOL { return done; });
        Check([[NSData dataWithContentsOfFile:[store imagePath:broken]] isEqual:png],@"bad cached web page is replaced once a valid image arrives");
        done=NO; [failed loadURL:https force:YES offline:NO completion:^(NSData *data,NSError *error) { Check(error!=nil,@"explicit HTTPS failure is returned"); done=YES; }]; Until(^BOOL { return done; });
        printf("PASS: %lu image cache, transport and callback regression checks\n",(unsigned long)checks);
    }
    return 0;
}
