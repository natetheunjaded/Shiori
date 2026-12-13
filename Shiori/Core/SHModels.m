#import "SHModels.h"
#import <CommonCrypto/CommonDigest.h>

NSString * const SHLibraryDidChangeNotification = @"SHLibraryDidChange";
NSString * const SHDownloadsDidChangeNotification = @"SHDownloadsDidChange";
NSString * const SHReaderSettingsDidChangeNotification = @"SHReaderSettingsDidChange";
NSString * const SHStorageErrorNotification = @"SHStorageError";

NSString *SHString(id value) { return [value isKindOfClass:[NSString class]] ? value : ([value isKindOfClass:[NSNumber class]] ? [value stringValue] : @""); }
NSString *SHTrim(NSString *value) { return [SHString(value) stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]; }
NSString *SHHTMLEscape(NSString *value) {
    NSString *s = [SHString(value) stringByReplacingOccurrencesOfString:@"&" withString:@"&amp;"];
    s = [s stringByReplacingOccurrencesOfString:@"<" withString:@"&lt;"];
    s = [s stringByReplacingOccurrencesOfString:@">" withString:@"&gt;"];
    s = [s stringByReplacingOccurrencesOfString:@"\"" withString:@"&quot;"];
    return [s stringByReplacingOccurrencesOfString:@"'" withString:@"&#39;"];
}
NSString *SHDiskKey(NSString *value) {
    NSData *data = [SHString(value) dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *key = [NSMutableString string];
    for (NSUInteger i = 0; i < sizeof(digest); i++) [key appendFormat:@"%02x", digest[i]];
    return key;
}
NSError *SHError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"Shiori" code:code userInfo:@{NSLocalizedDescriptionKey: message ?: @"发生未知错误"}];
}

@implementation SHChapter
+ (instancetype)fromDictionary:(NSDictionary *)d {
    SHChapter *c = [[self alloc] init];
    c.chapterID = SHString(d[@"id"]); c.title = SHString(d[@"title"]);
    c.volumeID = SHString(d[@"volumeID"]); c.volumeTitle = SHString(d[@"volumeTitle"]);
    c.volumeIndex = [d[@"volumeIndex"] integerValue]; c.chapterIndex = [d[@"chapterIndex"] integerValue];
    return c;
}
- (NSDictionary *)dictionary {
    return @{@"id": self.chapterID ?: @"", @"title": self.title ?: @"", @"volumeID": self.volumeID ?: @"",
             @"volumeTitle": self.volumeTitle ?: @"", @"volumeIndex": @(self.volumeIndex), @"chapterIndex": @(self.chapterIndex)};
}
@end

@implementation SHBook
+ (instancetype)fromDictionary:(NSDictionary *)d {
    SHBook *b = [[self alloc] init];
    b.bookID = SHString(d[@"id"]); b.title = SHString(d[@"title"]); b.author = SHString(d[@"author"]);
    b.summary = SHString(d[@"summary"]); b.coverURL = SHString(d[@"cover"]); b.status = SHString(d[@"status"]);
    b.updated = SHString(d[@"updated"]); b.tags = [d[@"tags"] isKindOfClass:[NSArray class]] ? d[@"tags"] : @[];
    b.animated = [d[@"animated"] boolValue];
    NSMutableArray *chapters = [NSMutableArray array];
    if ([d[@"chapters"] isKindOfClass:[NSArray class]]) for (id item in d[@"chapters"]) {
        if ([item isKindOfClass:[NSDictionary class]]) [chapters addObject:[SHChapter fromDictionary:item]];
    }
    b.chapters = chapters;
    b.metadataComplete = d[@"metadataComplete"] ? [d[@"metadataComplete"] boolValue] : (chapters.count>0 && (b.author.length || b.summary.length));
    return b;
}
- (BOOL)sample { return [self.bookID hasPrefix:@"sample-"]; }
- (NSDictionary *)dictionary {
    NSMutableArray *chapters = [NSMutableArray array];
    for (SHChapter *chapter in self.chapters) [chapters addObject:chapter.dictionary];
    return @{@"id": self.bookID ?: @"", @"title": self.title ?: @"", @"author": self.author ?: @"", @"summary": self.summary ?: @"",
             @"cover": self.coverURL ?: @"", @"status": self.status ?: @"", @"updated": self.updated ?: @"", @"tags": self.tags ?: @[],
             @"animated": @(self.animated), @"chapters": chapters, @"metadataComplete": @(self.metadataComplete)};
}
@end

@implementation SHContent
+ (instancetype)fromDictionary:(NSDictionary *)d {
    SHContent *c = [[self alloc] init]; c.text = SHString(d[@"text"]); c.html = SHString(d[@"html"]);
    c.imageURLs = [d[@"images"] isKindOfClass:[NSArray class]] ? d[@"images"] : @[];
    c.offlineComplete = [d[@"offlineComplete"] boolValue]; return c;
}
- (NSDictionary *)dictionary { return @{@"text": self.text ?: @"", @"html": self.html ?: @"", @"images": self.imageURLs ?: @[], @"offlineComplete": @(self.offlineComplete)}; }
@end
@implementation SHPage
@end
