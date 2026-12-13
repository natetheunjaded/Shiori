#import "SHBiliNovelParser.h"
#import "SHHTMLParser.h"

@implementation SHBiliNovelParser

+ (BOOL)isBiliBookID:(NSString *)bookID {
    return [bookID isKindOfClass:[NSString class]] && [bookID hasPrefix:@"bili-"];
}

+ (NSString *)rawNumericID:(NSString *)bookID {
    if ([self isBiliBookID:bookID]) {
        return [bookID substringFromIndex:5];
    }
    return bookID ?: @"";
}

+ (NSString *)prefixedBookID:(NSString *)numericID {
    NSString *clean = SHTrim(numericID);
    if ([clean hasPrefix:@"bili-"]) return clean;
    return [@"bili-" stringByAppendingString:clean];
}

+ (NSString *)metaProperty:(NSString *)prop inHTML:(NSString *)html {
    if (!html.length || !prop.length) return @"";
    NSString *pattern = [NSString stringWithFormat:@"property=\"%@\"[^>]*content=\"([^\"]*)\"", [NSRegularExpression escapedPatternForString:prop]];
    NSRegularExpression *rx = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:NULL];
    NSTextCheckingResult *m = [rx firstMatchInString:html options:0 range:NSMakeRange(0, html.length)];
    if (!m || m.numberOfRanges < 2) return @"";
    NSString *val = [html substringWithRange:[m rangeAtIndex:1]];
    return SHTrim([SHHTMLParser plainText:val]);
}

+ (NSString *)resolveURL:(NSString *)href baseURL:(NSURL *)baseURL {
    NSString *clean = SHTrim(href);
    if (!clean.length) return @"";
    if ([clean hasPrefix:@"//"]) return [@"https:" stringByAppendingString:clean];
    NSURL *u = [NSURL URLWithString:clean relativeToURL:baseURL];
    return u.absoluteString ?: clean;
}

+ (SHBook *)bookDetailFromHTML:(NSString *)html numericID:(NSString *)numericID baseURL:(NSURL *)baseURL {
    if (!html.length || !numericID.length) return nil;
    NSString *title = [self metaProperty:@"og:title" inHTML:html];
    if (!title.length) {
        NSRegularExpression *trx = [NSRegularExpression regularExpressionWithPattern:@"<title>(.*?)</title>" options:NSRegularExpressionDotMatchesLineSeparators | NSRegularExpressionCaseInsensitive error:NULL];
        NSTextCheckingResult *tm = [trx firstMatchInString:html options:0 range:NSMakeRange(0, html.length)];
        if (tm && tm.numberOfRanges >= 2) {
            title = SHTrim([SHHTMLParser plainText:[html substringWithRange:[tm rangeAtIndex:1]]]);
            NSRange under = [title rangeOfString:@"_"];
            if (under.location != NSNotFound) title = [title substringToIndex:under.location];
        }
    }
    if (!title.length) return nil;

    SHBook *book = [[SHBook alloc] init];
    book.bookID = [self prefixedBookID:numericID];
    book.title = title;
    book.author = [self metaProperty:@"og:novel:author" inHTML:html];
    book.summary = [self metaProperty:@"og:description" inHTML:html];
    book.status = [self metaProperty:@"og:novel:status" inHTML:html];
    NSString *cover = [self metaProperty:@"og:image" inHTML:html];
    book.coverURL = [self resolveURL:cover baseURL:baseURL];
    NSString *cat = [self metaProperty:@"og:novel:category" inHTML:html];
    book.tags = cat.length ? @[@"哔哩轻小说", cat] : @[@"哔哩轻小说"];
    book.metadataComplete = YES;
    return book;
}

+ (NSArray *)catalogueFromHTML:(NSString *)html numericID:(NSString *)numericID {
    if (!html.length || !numericID.length) return @[];
    NSMutableArray *chapters = [NSMutableArray array];
    NSString *pattern = @"<h2[^>]*class=\"v-line\"[^>]*>(.*?)</h2>|<a[^>]*href=\"/novel/[0-9]+/([0-9]+)\\.html\"[^>]*>(.*?)</a>";
    NSRegularExpression *rx = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionDotMatchesLineSeparators | NSRegularExpressionCaseInsensitive error:NULL];
    NSArray *matches = [rx matchesInString:html options:0 range:NSMakeRange(0, html.length)];

    NSString *currentVolume = @"正文";
    NSInteger volumeIdx = 0;
    NSInteger chapterIdx = 0;
    NSMutableSet *seen = [NSMutableSet set];

    for (NSTextCheckingResult *m in matches) {
        NSRange volRange = [m rangeAtIndex:1];
        NSRange cidRange = [m rangeAtIndex:2];
        NSRange titleRange = [m rangeAtIndex:3];
        if (volRange.location != NSNotFound) {
            NSString *vt = SHTrim([SHHTMLParser plainText:[html substringWithRange:volRange]]);
            if (vt.length) {
                currentVolume = vt;
                volumeIdx++;
                chapterIdx = 0;
            }
        } else if (cidRange.location != NSNotFound && titleRange.location != NSNotFound) {
            NSString *cid = [html substringWithRange:cidRange];
            NSString *ct = SHTrim([SHHTMLParser plainText:[html substringWithRange:titleRange]]);
            if (!cid.length || !ct.length || [seen containsObject:cid]) continue;
            [seen addObject:cid];
            if (volumeIdx == 0) volumeIdx = 1;
            chapterIdx++;

            SHChapter *ch = [[SHChapter alloc] init];
            ch.chapterID = cid;
            ch.title = ct;
            ch.volumeTitle = currentVolume;
            ch.volumeID = [NSString stringWithFormat:@"v%ld", (long)volumeIdx];
            ch.volumeIndex = volumeIdx;
            ch.chapterIndex = chapterIdx;
            [chapters addObject:ch];
        }
    }
    return chapters;
}

+ (SHContent *)chapterContentFromHTML:(NSString *)html baseURL:(NSURL *)baseURL error:(NSError **)error {
    if (!html.length) return nil;
    if ([html rangeOfString:@"Just a moment"].location != NSNotFound ||
        [html rangeOfString:@"__cf_chl_"].location != NSNotFound) {
        if (error) *error = SHError(60, @"哔哩轻小说触发 Cloudflare 浏览器验证，请在“更多 → 网络与接口”配置中转地址或稍后重试。");
        return nil;
    }

    NSString *bodyHTML = nil;
    for (NSString *pat in @[
        @"<div[^>]*id=\"acontent\"[^>]*>(.*?)</div>",
        @"<div[^>]*class=\"[^\"]*bcontent[^\"]*\"[^>]*>(.*?)</div>",
        @"<div[^>]*id=\"TextContent\"[^>]*>(.*?)</div>"
    ]) {
        NSRegularExpression *rx = [NSRegularExpression regularExpressionWithPattern:pat options:NSRegularExpressionDotMatchesLineSeparators | NSRegularExpressionCaseInsensitive error:NULL];
        NSTextCheckingResult *m = [rx firstMatchInString:html options:0 range:NSMakeRange(0, html.length)];
        if (m && m.numberOfRanges >= 2) {
            bodyHTML = [html substringWithRange:[m rangeAtIndex:1]];
            break;
        }
    }
    if (!bodyHTML.length) {
        if (error) *error = SHError(61, @"未能提取哔哩轻小说正文，建议配置中转服务以绕过反爬限制。");
        return nil;
    }

    NSMutableArray *paragraphs = [NSMutableArray array];
    NSMutableArray *images = [NSMutableArray array];
    NSMutableString *cleanHTML = [NSMutableString string];

    NSRegularExpression *nodeRx = [NSRegularExpression regularExpressionWithPattern:@"<p[^>]*>(.*?)</p>|<img[^>]+>" options:NSRegularExpressionDotMatchesLineSeparators | NSRegularExpressionCaseInsensitive error:NULL];
    NSRegularExpression *imgRx = [NSRegularExpression regularExpressionWithPattern:@"(?:data-src|data-original|src)=['\"]([^'\"]+)['\"]" options:NSRegularExpressionCaseInsensitive error:NULL];
    NSArray *nodes = [nodeRx matchesInString:bodyHTML options:0 range:NSMakeRange(0, bodyHTML.length)];

    for (NSTextCheckingResult *m in nodes) {
        NSRange pRange = [m rangeAtIndex:1];
        NSString *full = [bodyHTML substringWithRange:m.range];
        NSTextCheckingResult *im = [imgRx firstMatchInString:full options:0 range:NSMakeRange(0, full.length)];
        if (im && im.numberOfRanges >= 2) {
            NSString *src = [self resolveURL:[full substringWithRange:[im rangeAtIndex:1]] baseURL:baseURL];
            if (src.length && [src rangeOfString:@"book-cover-no"].location == NSNotFound) {
                [images addObject:src];
                [cleanHTML appendFormat:@"<p><img src=\"%@\"/></p>", SHHTMLEscape(src)];
            }
        }
        if (pRange.location != NSNotFound) {
            NSString *txt = SHTrim([SHHTMLParser plainText:[bodyHTML substringWithRange:pRange]]);
            if (txt.length) {
                [paragraphs addObject:txt];
                [cleanHTML appendFormat:@"<p>%@</p>", SHHTMLEscape(txt)];
            }
        }
    }

    if (!paragraphs.count && !images.count) {
        if (error) *error = SHError(61, @"章节正文为空，可能触发了反爬限制。");
        return nil;
    }

    SHContent *content = [[SHContent alloc] init];
    content.text = [paragraphs componentsJoinedByString:@"\n\n"];
    content.html = cleanHTML;
    content.imageURLs = images;
    content.offlineComplete = NO;
    return content;
}

+ (SHBook *)bookFromRelayJSON:(NSDictionary *)json numericID:(NSString *)numericID {
    if (![json isKindOfClass:[NSDictionary class]]) return nil;
    SHBook *book = [[SHBook alloc] init];
    book.bookID = [self prefixedBookID:numericID];
    book.title = SHString(json[@"title"]);
    if (!book.title.length) return nil;
    book.author = SHString(json[@"author"]);
    book.summary = SHString(json[@"summary"]);
    book.coverURL = SHString(json[@"coverURL"]);
    book.status = SHString(json[@"status"]);
    book.tags = [json[@"tags"] isKindOfClass:[NSArray class]] ? json[@"tags"] : @[@"哔哩轻小说"];
    book.metadataComplete = YES;

    NSMutableArray *chapters = [NSMutableArray array];
    NSArray *raw = [json[@"chapters"] isKindOfClass:[NSArray class]] ? json[@"chapters"] : @[];
    for (NSDictionary *item in raw) {
        if (![item isKindOfClass:[NSDictionary class]]) continue;
        SHChapter *ch = [SHChapter fromDictionary:item];
        if (ch.chapterID.length) [chapters addObject:ch];
    }
    book.chapters = chapters;
    return book;
}

+ (SHContent *)contentFromRelayJSON:(NSDictionary *)json baseURL:(NSURL *)baseURL {
    if (![json isKindOfClass:[NSDictionary class]]) return nil;
    NSMutableArray *paragraphs = [NSMutableArray array];
    NSMutableArray *images = [NSMutableArray array];
    NSMutableString *cleanHTML = [NSMutableString string];

    if ([json[@"paragraphs"] isKindOfClass:[NSArray class]]) {
        for (id p in json[@"paragraphs"]) {
            NSString *s = SHTrim(SHString(p));
            if (s.length) {
                [paragraphs addObject:s];
                [cleanHTML appendFormat:@"<p>%@</p>", SHHTMLEscape(s)];
            }
        }
    } else if ([json[@"text"] isKindOfClass:[NSString class]]) {
        for (NSString *line in [json[@"text"] componentsSeparatedByString:@"\n"]) {
            NSString *s = SHTrim(line);
            if (s.length) {
                [paragraphs addObject:s];
                [cleanHTML appendFormat:@"<p>%@</p>", SHHTMLEscape(s)];
            }
        }
    }

    if ([json[@"images"] isKindOfClass:[NSArray class]]) {
        for (id img in json[@"images"]) {
            NSString *u = [self resolveURL:SHString(img) baseURL:baseURL];
            if (u.length) {
                [images addObject:u];
                [cleanHTML appendFormat:@"<p><img src=\"%@\"/></p>", SHHTMLEscape(u)];
            }
        }
    }

    if (!paragraphs.count && !images.count) return nil;
    SHContent *c = [[SHContent alloc] init];
    c.text = [paragraphs componentsJoinedByString:@"\n\n"];
    c.html = [json[@"html"] isKindOfClass:[NSString class]] && [json[@"html"] length] ? json[@"html"] : cleanHTML;
    c.imageURLs = images;
    return c;
}

+ (SHPage *)bookListFromHTML:(NSString *)html page:(NSInteger)page baseURL:(NSURL *)baseURL {
    SHPage *res = [[SHPage alloc] init];
    res.page = MAX(1, page);
    res.pages = MAX(1, page);
    if (!html.length) { res.books = @[]; return res; }

    NSMutableArray *books = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    NSRegularExpression *rx = [NSRegularExpression regularExpressionWithPattern:@"href=\"/novel/([0-9]+)\\.html\"[^>]*>(.*?)</a>" options:NSRegularExpressionDotMatchesLineSeparators | NSRegularExpressionCaseInsensitive error:NULL];
    NSArray *matches = [rx matchesInString:html options:0 range:NSMakeRange(0, html.length)];
    for (NSTextCheckingResult *m in matches) {
        NSString *nid = [html substringWithRange:[m rangeAtIndex:1]];
        NSString *title = SHTrim([SHHTMLParser plainText:[html substringWithRange:[m rangeAtIndex:2]]]);
        if (!nid.length || !title.length || [seen containsObject:nid]) continue;
        if ([title isEqualToString:@"立即阅读"] || [title isEqualToString:@"目录"] || [title isEqualToString:@"详情"]) continue;
        [seen addObject:nid];
        SHBook *b = [[SHBook alloc] init];
        b.bookID = [self prefixedBookID:nid];
        b.title = title;
        b.coverURL = [NSString stringWithFormat:@"%@/files/article/image/%ld/%@/%@s.jpg", baseURL.scheme.length ? [NSString stringWithFormat:@"%@://%@", baseURL.scheme, baseURL.host] : @"https://www.linovelib.com", (long)(nid.integerValue / 1000), nid, nid];
        b.tags = @[@"哔哩轻小说"];
        [books addObject:b];
    }
    res.books = books;
    if (books.count >= 15) res.pages = res.page + 1;
    return res;
}

+ (SHPage *)bookListFromRelayJSON:(NSDictionary *)json page:(NSInteger)page {
    SHPage *res = [[SHPage alloc] init];
    res.page = MAX(1, page);
    res.pages = MAX(res.page, [json[@"pages"] integerValue]);
    NSMutableArray *books = [NSMutableArray array];
    NSArray *raw = [json[@"books"] isKindOfClass:[NSArray class]] ? json[@"books"] : @[];
    for (NSDictionary *item in raw) {
        if (![item isKindOfClass:[NSDictionary class]]) continue;
        SHBook *b = [SHBook fromDictionary:item];
        if (b.bookID.length && b.title.length) {
            b.bookID = [self prefixedBookID:b.bookID];
            [books addObject:b];
        }
    }
    res.books = books;
    return res;
}

@end
