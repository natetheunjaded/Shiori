#import "SHStore.h"
#import "SHHTMLParser.h"

@interface SHStore ()
@property (nonatomic, readwrite, copy) NSString *rootPath;
@property (nonatomic, strong) NSMutableDictionary *state;
@end

@implementation SHStore
+ (instancetype)shared { static SHStore *s; static dispatch_once_t once; dispatch_once(&once, ^{ s = [[self alloc] init]; }); return s; }
- (instancetype)init {
    NSString *support = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES) firstObject];
    return [self initWithRootPath:[support stringByAppendingPathComponent:@"Shiori"]];
}
- (instancetype)initWithRootPath:(NSString *)rootPath {
    if ((self = [super init])) {
        self.rootPath = rootPath;
        for (NSString *folder in @[@"", @"Content", @"Images"]) {
            NSError *error; [[NSFileManager defaultManager] createDirectoryAtPath:[self.rootPath stringByAppendingPathComponent:folder] withIntermediateDirectories:YES attributes:nil error:&error];
            if (error) [self reportError:error];
        }
        NSData *data = [NSData dataWithContentsOfFile:[self.rootPath stringByAppendingPathComponent:@"library.json"]];
        id state = data ? [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:NULL] : nil;
        self.state = [state isKindOfClass:[NSDictionary class]] ? [state mutableCopy] : [NSMutableDictionary dictionary];
        for (NSString *key in @[@"books", @"progress", @"bookmarks", @"bookGroups"]) if (![self.state[key] isKindOfClass:[NSDictionary class]]) self.state[key] = [NSMutableDictionary dictionary];
        for (NSString *key in @[@"shelf", @"history", @"searches", @"browsing", @"downloads"]) if (![self.state[key] isKindOfClass:[NSArray class]]) self.state[key] = [NSMutableArray array];
        if (![self.state[@"groups"] isKindOfClass:[NSArray class]]) self.state[@"groups"] = [@[@"未分组", @"在读", @"想读", @"已读"] mutableCopy];
        if (!self.state[@"initialized"]) [self installSamples];
    }
    return self;
}
- (void)reportError:(NSError *)error {
    dispatch_async(dispatch_get_main_queue(), ^{ [[NSNotificationCenter defaultCenter] postNotificationName:SHStorageErrorNotification object:error]; });
}
- (void)persist {
    NSError *error; NSData *data = [NSJSONSerialization dataWithJSONObject:self.state options:0 error:&error];
    if (data && ![data writeToFile:[self.rootPath stringByAppendingPathComponent:@"library.json"] options:NSDataWritingAtomic error:&error]) [self reportError:error];
    if (!data) [self reportError:error];
}
- (void)changed { [self persist]; [[NSNotificationCenter defaultCenter] postNotificationName:SHLibraryDidChangeNotification object:self]; }
- (NSArray *)shelf { @synchronized(self) { return [self.state[@"shelf"] copy]; } }
- (NSArray *)history { @synchronized(self) { return [self.state[@"history"] copy]; } }
- (NSArray *)groups { @synchronized(self) { return [self.state[@"groups"] copy]; } }
- (NSArray *)searchHistory { @synchronized(self) { return [self.state[@"searches"] copy]; } }
- (NSArray *)browseHistory { @synchronized(self) { return [self.state[@"browsing"] copy]; } }
- (NSArray *)downloadJobs { @synchronized(self) { return [self.state[@"downloads"] copy]; } }
- (SHBook *)book:(NSString *)bookID { @synchronized(self) { NSDictionary *d = self.state[@"books"][bookID ?: @""]; return d ? [SHBook fromDictionary:d] : nil; } }
- (void)saveBook:(SHBook *)book {
    if (!book.bookID.length) return;
    @synchronized(self) {
        NSDictionary *existing = self.state[@"books"][book.bookID];
        NSMutableDictionary *merged = [existing mutableCopy] ?: [NSMutableDictionary dictionary];
        BOOL complete = existing && [SHBook fromDictionary:existing].metadataComplete;
        NSDictionary *incoming = book.dictionary;
        for (NSString *key in incoming) {
            id value = incoming[key];
            // Search and cloud shelf rows may contain chapter captions. Only detail responses replace verified metadata.
            if (complete && !book.metadataComplete && [@[@"title",@"author",@"summary",@"cover",@"status",@"updated",@"tags",@"animated",@"metadataComplete",@"chapters"] containsObject:key]) continue;
            if (([value respondsToSelector:@selector(length)] && [value length] == 0) || ([value isKindOfClass:[NSArray class]] && ![value count])) continue;
            if ([key isEqualToString:@"animated"] && !book.metadataComplete && !book.animated && [merged[key] boolValue]) continue;
            merged[key] = value;
        }
        if ([merged isEqualToDictionary:existing]) return;
        self.state[@"books"][book.bookID] = merged; [self persist];
        if ([self.state[@"shelf"] containsObject:book.bookID] || [self.state[@"history"] containsObject:book.bookID]) dispatch_async(dispatch_get_main_queue(), ^{ [[NSNotificationCenter defaultCenter] postNotificationName:SHLibraryDidChangeNotification object:self]; });
    }
}
- (BOOL)onShelf:(NSString *)bookID { return [self.shelf containsObject:bookID]; }
- (void)addToShelf:(SHBook *)book { @synchronized(self) { [self saveBook:book]; if (![self onShelf:book.bookID]) [self.state[@"shelf"] insertObject:book.bookID atIndex:0]; [self changed]; } }
- (void)removeFromShelf:(NSArray *)bookIDs { @synchronized(self) { [self.state[@"shelf"] removeObjectsInArray:bookIDs]; [self changed]; } }
- (NSString *)groupForBook:(NSString *)bookID { @synchronized(self) { return self.state[@"bookGroups"][bookID] ?: @"未分组"; } }
- (void)addGroup:(NSString *)group { group = SHTrim(group); if (!group.length) return; @synchronized(self) { if (![self.groups containsObject:group]) [self.state[@"groups"] addObject:group]; [self changed]; } }
- (void)setGroup:(NSString *)group forBooks:(NSArray *)bookIDs { @synchronized(self) { [self addGroup:group]; for (NSString *bid in bookIDs) self.state[@"bookGroups"][bid] = group; [self changed]; } }
- (NSDictionary *)progress:(NSString *)bookID { @synchronized(self) { return [self.state[@"progress"][bookID] copy]; } }
- (void)saveProgress:(NSDictionary *)progress book:(SHBook *)book {
    @synchronized(self) {
        if (!self.state[@"books"][book.bookID]) [self saveBook:book]; self.state[@"progress"][book.bookID] = progress;
        NSMutableArray *history = self.state[@"history"]; [history removeObject:book.bookID]; [history insertObject:book.bookID atIndex:0];
        while (history.count > 200) [history removeLastObject]; [self persist];
    }
}
- (NSArray *)bookmarks:(NSString *)bookID { @synchronized(self) { return [self.state[@"bookmarks"][bookID] copy] ?: @[]; } }
- (void)addBookmark:(NSDictionary *)bookmark book:(SHBook *)book {
    @synchronized(self) {
        NSMutableArray *marks = [[self bookmarks:book.bookID] mutableCopy]; [marks insertObject:bookmark atIndex:0];
        self.state[@"bookmarks"][book.bookID] = marks; [self changed];
    }
}
- (void)removeBookmark:(NSUInteger)index bookID:(NSString *)bookID { @synchronized(self) { NSMutableArray *marks = [[self bookmarks:bookID] mutableCopy]; if (index < marks.count) [marks removeObjectAtIndex:index]; self.state[@"bookmarks"][bookID] = marks; [self changed]; } }
- (void)rememberSearch:(NSString *)query { query = SHTrim(query); if (!query.length) return; @synchronized(self) { NSMutableArray *a = self.state[@"searches"]; [a removeObject:query]; [a insertObject:query atIndex:0]; while (a.count > 30) [a removeLastObject]; [self persist]; } }
- (void)clearSearchHistory { @synchronized(self) { self.state[@"searches"] = [NSMutableArray array]; [self changed]; } }
- (void)rememberBrowse:(NSDictionary *)entry { @synchronized(self) { NSMutableArray *a = self.state[@"browsing"]; [a removeObject:entry]; [a insertObject:entry atIndex:0]; while (a.count > 30) [a removeLastObject]; [self persist]; } }
- (NSString *)contentPath:(NSString *)bookID chapter:(NSString *)chapterID { return [[self.rootPath stringByAppendingPathComponent:@"Content"] stringByAppendingPathComponent:[SHDiskKey([NSString stringWithFormat:@"%@/%@", bookID, chapterID]) stringByAppendingString:@".json"]]; }
- (SHContent *)contentForBook:(NSString *)bookID chapter:(NSString *)chapterID {
    NSData *data = [NSData dataWithContentsOfFile:[self contentPath:bookID chapter:chapterID]];
    id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
    return [json isKindOfClass:[NSDictionary class]] ? [SHContent fromDictionary:json] : nil;
}
- (BOOL)saveContent:(SHContent *)content book:(NSString *)bookID chapter:(NSString *)chapterID {
    NSError *error; NSData *data = [NSJSONSerialization dataWithJSONObject:content.dictionary options:0 error:&error];
    BOOL ok = data && [data writeToFile:[self contentPath:bookID chapter:chapterID] options:NSDataWritingAtomic error:&error];
    if (!ok) [self reportError:error]; return ok;
}
- (NSString *)imagePath:(NSString *)url { return [[self.rootPath stringByAppendingPathComponent:@"Images"] stringByAppendingPathComponent:[SHDiskKey(url) stringByAppendingString:@".img"]]; }
- (BOOL)saveImage:(NSData *)data URL:(NSString *)url { NSError *error; BOOL ok = [data writeToFile:[self imagePath:url] options:NSDataWritingAtomic error:&error]; if (!ok) [self reportError:error]; return ok; }
- (void)saveDownloadJobs:(NSArray *)jobs { @synchronized(self) { self.state[@"downloads"] = [jobs mutableCopy]; [self persist]; } }
- (NSURL *)exportBackup:(NSError **)error {
    NSString *documents = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    NSURL *url = [NSURL fileURLWithPath:[documents stringByAppendingPathComponent:@"Shiori-backup.json"]];
    return [self exportBackupToURL:url error:error] ? url : nil;
}
- (BOOL)exportBackupToURL:(NSURL *)url error:(NSError **)error {
    @synchronized(self) {
        NSMutableDictionary *backup = [self.state mutableCopy]; [backup removeObjectForKey:@"downloads"];
        backup[@"format"] = @"shiori-library-v1";
        NSData *data = [NSJSONSerialization dataWithJSONObject:backup options:NSJSONWritingPrettyPrinted error:error];
        return data && [data writeToURL:url options:NSDataWritingAtomic error:error];
    }
}
- (BOOL)importBackup:(NSURL *)url error:(NSError **)error {
    NSData *data = [NSData dataWithContentsOfURL:url options:0 error:error]; if (!data) return NO;
    NSDictionary *backup = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:error];
    if (![backup isKindOfClass:[NSDictionary class]] || ![backup[@"format"] isEqual:@"shiori-library-v1"]) { if (error) *error = SHError(20, @"不是栞的书架备份文件。"); return NO; }
    for (NSString *key in @[@"books", @"progress", @"bookmarks", @"bookGroups"]) if (![backup[key] isKindOfClass:[NSDictionary class]]) { if (error) *error = SHError(21, @"备份格式不完整。"); return NO; }
    // Validate before changing state: a damaged backup must not replace good progress or crash the library later.
    BOOL valid=YES;
    for (id bid in backup[@"books"]) {
        id book=backup[@"books"][bid];
        if (![bid isKindOfClass:[NSString class]] || ![book isKindOfClass:[NSDictionary class]] || ![SHString(book[@"id"]) isEqual:bid] || !SHString(book[@"title"]).length || (book[@"chapters"] && ![book[@"chapters"] isKindOfClass:[NSArray class]])) { valid=NO; break; }
        for (id chapter in book[@"chapters"]) if (![chapter isKindOfClass:[NSDictionary class]] || !SHString(chapter[@"id"]).length) { valid=NO; break; }
    }
    for (id bid in backup[@"progress"]) {
        id progress=backup[@"progress"][bid];
        if (![progress isKindOfClass:[NSDictionary class]] || !SHString(progress[@"chapterID"]).length || (progress[@"anchor"] && ![progress[@"anchor"] isKindOfClass:[NSDictionary class]])) valid=NO;
    }
    for (id bid in backup[@"bookmarks"]) {
        id bookmarks=backup[@"bookmarks"][bid]; if (![bookmarks isKindOfClass:[NSArray class]]) { valid=NO; break; }
        for (id bookmark in bookmarks) if (![bookmark isKindOfClass:[NSDictionary class]] || !SHString(bookmark[@"chapterID"]).length || (bookmark[@"anchor"] && ![bookmark[@"anchor"] isKindOfClass:[NSDictionary class]])) valid=NO;
    }
    for (id bid in backup[@"bookGroups"]) if (![backup[@"bookGroups"][bid] isKindOfClass:[NSString class]]) valid=NO;
    for (NSString *key in @[@"shelf",@"history",@"groups"]) {
        id values=backup[key]; if (![values isKindOfClass:[NSArray class]]) { valid=NO; continue; }
        for (id value in values) if (![value isKindOfClass:[NSString class]]) valid=NO;
    }
    if (!valid) { if (error) *error=SHError(21,@"备份内的数据格式损坏，未导入任何内容。"); return NO; }
    @synchronized(self) {
        for (NSString *key in @[@"books", @"progress", @"bookmarks", @"bookGroups"]) [self.state[key] addEntriesFromDictionary:backup[key]];
        for (NSString *key in @[@"shelf", @"history", @"groups"]) if ([backup[key] isKindOfClass:[NSArray class]]) for (id value in backup[key]) if ([value isKindOfClass:[NSString class]] && ![self.state[key] containsObject:value]) [self.state[key] addObject:value];
        [self changed];
    }
    return YES;
}
- (SHBook *)importText:(NSURL *)url error:(NSError **)error {
    NSData *data = [NSData dataWithContentsOfURL:url options:0 error:error]; if (!data) return nil;
    if (data.length > 20 * 1024 * 1024) { if (error) *error = SHError(22, @"单个 TXT 请控制在 20 MB 内，以便旧设备流畅阅读。"); return nil; }
    NSString *text = [SHHTMLParser decodeData:data];
    if (!text.length) { if (error) *error = SHError(23, @"无法识别文本编码，请使用 UTF-8 或 GB18030。"); return nil; }
    NSString *bid = [@"local-" stringByAppendingString:SHDiskKey(text)];
    SHBook *book = [SHBook fromDictionary:@{@"id": bid, @"title": url.lastPathComponent.stringByDeletingPathExtension, @"author": @"本地导入", @"summary": @"通过文件共享导入的本地文本。", @"status": @"本地"}];
    // Chunk on paragraph boundaries so large TXT files remain usable on 512 MB devices.
    NSMutableArray *chapters = [NSMutableArray array]; NSUInteger start = 0, index = 0;
    while (start < text.length) {
        NSUInteger end = MIN(start + 12000, text.length);
        if (end < text.length) {
            NSRange boundary = [text rangeOfString:@"\n" options:NSBackwardsSearch range:NSMakeRange(start, end - start)];
            if (boundary.location != NSNotFound && boundary.location > start) end = NSMaxRange(boundary);
        }
        end = NSMaxRange([text rangeOfComposedCharacterSequencesForRange:NSMakeRange(start, end - start)]);
        NSString *body = [text substringWithRange:NSMakeRange(start, end - start)]; NSString *cid = [NSString stringWithFormat:@"%lu", (unsigned long)++index];
        SHChapter *chapter = [SHChapter fromDictionary:@{@"id": cid, @"title": [NSString stringWithFormat:@"正文 · %lu", (unsigned long)index], @"volumeTitle": @"本地文本", @"volumeIndex": @1, @"chapterIndex": @(index)}];
        SHContent *content = [SHContent fromDictionary:@{@"text": body, @"html": [SHHTMLEscape(body) stringByReplacingOccurrencesOfString:@"\n" withString:@"<br>"], @"offlineComplete": @YES}];
        if (![self saveContent:content book:bid chapter:cid]) { if (error) *error = SHError(24, @"保存文本失败，请检查剩余空间。"); return nil; }
        [chapters addObject:chapter]; start = end;
    }
    book.chapters = chapters; [self addToShelf:book]; return book;
}
- (void)installSamples {
    NSString *path = [[NSBundle mainBundle] pathForResource:@"SampleLibrary" ofType:@"json"];
    NSArray *samples = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:path] ?: [NSData data] options:0 error:NULL];
    if (![samples isKindOfClass:[NSArray class]]) return;
    for (NSDictionary *item in samples) {
        SHBook *book = [SHBook fromDictionary:item]; [self saveBook:book]; [self.state[@"shelf"] addObject:book.bookID];
        for (NSDictionary *chapter in item[@"chapters"]) {
            NSString *text = SHString(chapter[@"text"]);
            SHContent *content = [SHContent fromDictionary:@{@"text": text, @"html": chapter[@"html"] ?: [SHHTMLEscape(text) stringByReplacingOccurrencesOfString:@"\n" withString:@"<br>"], @"offlineComplete": @YES}];
            [self saveContent:content book:book.bookID chapter:SHString(chapter[@"id"])];
        }
    }
    self.state[@"initialized"] = @YES; [self persist];
}
@end
