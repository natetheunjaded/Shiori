#import "SHImagePolicy.h"
#import "SHModels.h"
#import <ImageIO/ImageIO.h>

@implementation SHImagePolicy
+ (NSURL *)URLForSource:(NSString *)source baseURL:(NSURL *)base {
    source=SHTrim(source); if (!source.length || [source isEqual:@"#"]) return nil;
    NSURL *url=[NSURL URLWithString:source relativeToURL:base].absoluteURL;
    if (!url.host.length || ![@[@"https",@"http"] containsObject:url.scheme.lowercaseString]) return nil;
    if (base && [url.absoluteString isEqual:base.absoluteString]) return nil;
    return url;
}
+ (BOOL)isKnownImageHost:(NSString *)host { return [@[@"pic.wenku8.com",@"img.wenku8.com",@"pic.777743.xyz"] containsObject:host.lowercaseString]; }
+ (NSArray *)candidatesForURL:(NSString *)source {
    NSURL *url=[self URLForSource:source baseURL:nil]; if (!url) return @[];
    NSMutableArray *candidates=[NSMutableArray array]; NSString *host=url.host.lowercaseString;
    if ([host isEqual:@"pic.wenku8.com"]) {
        // Current chapter pages provide this CDN. Preserve the same numeric illustration path only.
        NSRegularExpression *pattern=[NSRegularExpression regularExpressionWithPattern:@"^/(?:pictures/)?([0-9]+/[0-9]+/[0-9]+/[0-9]+\\.(?:jpg|jpeg|png))$" options:NSRegularExpressionCaseInsensitive error:NULL];
        NSTextCheckingResult *match=[pattern firstMatchInString:url.path options:0 range:NSMakeRange(0,url.path.length)];
        if (match && !url.query.length) [candidates addObject:[NSURL URLWithString:[@"https://pic.777743.xyz/" stringByAppendingString:[url.path substringWithRange:[match rangeAtIndex:1]]]]];
    }
    // Preserve the source protocol. Older devices could already load these public HTTP images.
    // A supplied HTTPS URL is never downgraded; only an original HTTP URL has an HTTP candidate.
    [candidates addObject:url];
    if ([self isKnownImageHost:host] && [url.scheme.lowercaseString isEqual:@"http"]) {
        NSURLComponents *components=[NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:YES]; components.scheme=@"https"; if (components.URL) [candidates addObject:components.URL];
    }
    return [[NSOrderedSet orderedSetWithArray:candidates] array];
}
+ (CGImageRef)createImageFromData:(NSData *)data maximumPixelSize:(NSUInteger)maximum {
    if (!data.length) return NULL;
    CGImageSourceRef source=CGImageSourceCreateWithData((__bridge CFDataRef)data,NULL); if (!source) return NULL;
    CGImageRef image=NULL;
    if (CGImageSourceGetCount(source)>0) {
        NSDictionary *options=@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(id)kCGImageSourceCreateThumbnailWithTransform:@YES,(id)kCGImageSourceThumbnailMaxPixelSize:@(MAX(1,maximum)),(id)kCGImageSourceShouldCacheImmediately:@YES};
        image=CGImageSourceCreateThumbnailAtIndex(source,0,(__bridge CFDictionaryRef)options);
        if (!image) {
            // Some older ImageIO decoders accept the image but cannot create a thumbnail.
            NSDictionary *properties=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source,0,NULL));
            double width=[properties[(id)kCGImagePropertyPixelWidth] doubleValue],height=[properties[(id)kCGImagePropertyPixelHeight] doubleValue];
            if (width>0 && height>0 && width*height<=16000000) image=CGImageSourceCreateImageAtIndex(source,0,(__bridge CFDictionaryRef)@{(id)kCGImageSourceShouldCache:@YES,(id)kCGImageSourceShouldCacheImmediately:@YES});
        }
    }
    CFRelease(source); return image;
}
+ (NSError *)displayValidationError:(NSData *)data URL:(NSURL *)url {
    NSString *reason=nil;
    if (!data.length) reason=@"服务器返回空内容";
    else {
        const unsigned char *bytes=data.bytes;
        BOOL webp=data.length>=12 && memcmp(bytes,"RIFF",4)==0 && memcmp(bytes+8,"WEBP",4)==0;
        if (webp) reason=@"服务器返回 WebP，旧 iOS 无法解码此格式";
        else {
            CGImageRef image=[self createImageFromData:data maximumPixelSize:32];
            if (!image) {
                NSUInteger length=MIN((NSUInteger)512,data.length); NSData *prefix=[data subdataWithRange:NSMakeRange(0,length)]; NSString *text=[[[NSString alloc] initWithData:prefix encoding:NSUTF8StringEncoding] lowercaseString];
                reason=([text rangeOfString:@"<html"].location!=NSNotFound || [text rangeOfString:@"<!doctype"].location!=NSNotFound) && text.length ? @"服务器返回了网页，可能是登录页、防盗链或验证页面" : @"返回内容不是可识别的 JPEG、PNG 或 GIF 图片";
            }
            if (image) CGImageRelease(image);
        }
    }
    if (!reason) return nil;
    return [NSError errorWithDomain:@"Shiori.Image" code:43 userInfo:@{NSLocalizedDescriptionKey:[NSString stringWithFormat:@"图片下载失败：%@。\n%@",reason,url.absoluteString ?: @"地址无效"],@"URL":url.absoluteString ?: @"",@"bytes":@(data.length)}];
}
+ (NSError *)validationError:(NSData *)data URL:(NSURL *)url {
    NSError *invalid=[self displayValidationError:data URL:url]; if (invalid) return invalid;
    // ImageIO's pre-decode status differs by OS/version. Validate complete file boundaries instead
    // of requiring the lazy decoder to report kCGImageStatusComplete before it has decoded anything.
    const unsigned char *bytes=data.bytes; NSUInteger size=data.length; BOOL complete=YES;
    if (size>=2 && bytes[0]==0xff && bytes[1]==0xd8) {
        complete=NO; for (NSUInteger i=size>64 ? size-64 : 2;i+1<size;i++) if (bytes[i]==0xff && bytes[i+1]==0xd9) { complete=YES; break; }
    } else if (size>=8 && bytes[0]==0x89 && bytes[1]=='P' && bytes[2]=='N' && bytes[3]=='G' && bytes[4]==13 && bytes[5]==10 && bytes[6]==26 && bytes[7]==10) {
        complete=NO; NSUInteger offset=8;
        while (offset+12<=size) {
            uint32_t length=((uint32_t)bytes[offset]<<24)|((uint32_t)bytes[offset+1]<<16)|((uint32_t)bytes[offset+2]<<8)|bytes[offset+3];
            if ((NSUInteger)length>size-offset-12) break;
            if (memcmp(bytes+offset+4,"IEND",4)==0 && length==0) { complete=YES; break; }
            offset+=(NSUInteger)length+12;
        }
    } else if (size>=6 && bytes[0]=='G' && bytes[1]=='I' && bytes[2]=='F' && bytes[3]=='8' && (bytes[4]=='7' || bytes[4]=='9') && bytes[5]=='a') complete=bytes[size-1]==0x3b;
    if (complete) return nil;
    return [NSError errorWithDomain:@"Shiori.Image" code:44 userInfo:@{NSLocalizedDescriptionKey:[NSString stringWithFormat:@"图片可以预览，但文件不完整，暂未计入离线完成。\n%@",url.absoluteString ?: @""],@"URL":url.absoluteString ?: @"",@"bytes":@(size)}];
}
@end
