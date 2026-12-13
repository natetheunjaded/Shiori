#import "SHHTMLParser.h"
#import <libxml/HTMLparser.h>
#import <libxml/xpath.h>
#import <CoreFoundation/CoreFoundation.h>
#import "SHImagePolicy.h"

static NSString *SHXMLString(const xmlChar *s) { return s ? [NSString stringWithUTF8String:(const char *)s] ?: @"" : @""; }
static NSString *SHNodeText(xmlNodePtr node) {
    xmlChar *s = xmlNodeGetContent(node); NSString *text = SHXMLString(s); xmlFree(s); return SHTrim(text);
}
static NSString *SHAttribute(xmlNodePtr node, const char *name) {
    xmlChar *s = xmlGetProp(node, (const xmlChar *)name); NSString *text = SHXMLString(s); xmlFree(s); return text;
}
static NSArray *SHXPath(xmlDocPtr doc, xmlNodePtr node, NSString *path) {
    xmlXPathContextPtr context = xmlXPathNewContext(doc);
    if (!context) return @[];
    context->node = node ?: xmlDocGetRootElement(doc);
    xmlXPathObjectPtr result = xmlXPathEvalExpression((const xmlChar *)path.UTF8String, context);
    NSMutableArray *nodes = [NSMutableArray array];
    if (result && result->nodesetval) for (int i = 0; i < result->nodesetval->nodeNr; i++)
        [nodes addObject:[NSValue valueWithPointer:result->nodesetval->nodeTab[i]]];
    if (result) xmlXPathFreeObject(result);
    xmlXPathFreeContext(context); return nodes;
}
static xmlNodePtr SHFirst(xmlDocPtr doc, xmlNodePtr node, NSString *path) { return [[SHXPath(doc, node, path) firstObject] pointerValue]; }
static xmlDocPtr SHDocument(NSString *html) {
    NSData *data = [SHString(html) dataUsingEncoding:NSUTF8StringEncoding];
    return htmlReadMemory(data.bytes, (int)data.length, NULL, "UTF-8", HTML_PARSE_RECOVER | HTML_PARSE_NONET | HTML_PARSE_NOERROR | HTML_PARSE_NOWARNING);
}
static NSString *SHMatch(NSString *text, NSString *pattern, NSUInteger group) {
    NSRegularExpression *r = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:NULL];
    NSTextCheckingResult *m = [r firstMatchInString:text ?: @"" options:0 range:NSMakeRange(0, text.length)];
    return m && group < m.numberOfRanges && [m rangeAtIndex:group].location != NSNotFound ? [text substringWithRange:[m rangeAtIndex:group]] : @"";
}
static NSString *SHBookID(NSString *url) {
    NSString *value = SHMatch(url, @"/book/(\\d+)\\.htm", 1);
    return value.length ? value : SHMatch(url, @"[?&](?:id|aid)=(\\d+)", 1);
}
static NSString *SHAbsoluteURL(NSString *url, NSURL *baseURL) {
    if (!SHTrim(url).length || [SHTrim(url) isEqual:@"#"]) return @"";
    NSURL *u = [NSURL URLWithString:url relativeToURL:baseURL].absoluteURL;
    return [@[@"https", @"http"] containsObject:u.scheme.lowercaseString] ? u.absoluteString : @"";
}

// Generate a small, inert HTML vocabulary. Remote scripts, event handlers and styles never enter the reader.
static void SHExtract(xmlNodePtr node, NSURL *baseURL, NSMutableString *html, NSMutableString *text, NSMutableArray *images) {
    for (xmlNodePtr child = node ? node->children : NULL; child; child = child->next) {
        if (child->type == XML_TEXT_NODE || child->type == XML_CDATA_SECTION_NODE) {
            NSString *value = [SHXMLString(child->content) stringByReplacingOccurrencesOfString:@"\u00a0" withString:@" "];
            [html appendString:SHHTMLEscape(value)]; [text appendString:value]; continue;
        }
        if (child->type != XML_ELEMENT_NODE) continue;
        NSString *tag = SHXMLString(child->name).lowercaseString;
        if ([@[@"script", @"style", @"iframe", @"object", @"form", @"ul", @"noscript", @"svg"] containsObject:tag]) continue;
        if ([tag isEqualToString:@"br"]) { [html appendString:@"<br>"]; [text appendString:@"\n"]; continue; }
        if ([tag isEqualToString:@"img"]) {
            NSString *raw=SHAttribute(child,"data-original"); if (!raw.length) raw=SHAttribute(child,"data-src"); if (!raw.length) raw=SHAttribute(child,"src");
            NSString *src = [SHImagePolicy URLForSource:raw baseURL:baseURL].absoluteString;
            if (src.length) {
                if (![images containsObject:src]) [images addObject:src];
                [html appendFormat:@"<img src=\"%@\" alt=\"插图\">", SHHTMLEscape(src)];
                [text appendString:@"\n〔插图〕\n"];
            }
            continue;
        }
        BOOL block = [@[@"p", @"div", @"section", @"h1", @"h2", @"h3", @"blockquote"] containsObject:tag];
        BOOL inlineTag = [@[@"ruby", @"rt", @"rp", @"em", @"strong", @"b", @"i"] containsObject:tag];
        NSString *output = block ? ([tag isEqual:@"blockquote"] ? tag : @"p") : (inlineTag ? tag : nil);
        if (output) [html appendFormat:@"<%@>", output];
        SHExtract(child, baseURL, html, text, images);
        if (output) [html appendFormat:@"</%@>", output];
        if (block) [text appendString:@"\n\n"];
    }
}

@implementation SHHTMLParser
+ (NSString *)decodeData:(NSData *)data {
    NSString *s = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!s) s = [[NSString alloc] initWithData:data encoding:CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000)];
    return s;
}
+ (NSString *)GBKQuery:(NSString *)value {
    NSData *data = [SHString(value) dataUsingEncoding:CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000) allowLossyConversion:NO];
    if (!data) return nil;
    NSMutableString *s = [NSMutableString string]; const unsigned char *bytes = data.bytes;
    for (NSUInteger i = 0; i < data.length; i++) {
        unsigned char c = bytes[i];
        if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.' || c == '~') [s appendFormat:@"%c", c];
        else [s appendFormat:@"%%%02X", c];
    }
    return s;
}
+ (NSString *)plainText:(NSString *)html {
    xmlDocPtr doc = SHDocument(html); if (!doc) return @"";
    NSString *s = SHNodeText(xmlDocGetRootElement(doc)); xmlFreeDoc(doc); return s;
}
+ (NSURL *)loginAction:(NSString *)html baseURL:(NSURL *)baseURL {
    xmlDocPtr doc=SHDocument(html); if (!doc) return nil;
    xmlNodePtr form=SHFirst(doc,NULL,@"//form[.//input[@name='password'] and .//input[@name='username']]");
    NSString *action=SHAttribute(form,"action"); NSURL *url=action.length ? [NSURL URLWithString:action relativeToURL:baseURL].absoluteURL : nil; xmlFreeDoc(doc);
    if (![url.host.lowercaseString isEqual:baseURL.host.lowercaseString] || ![url.scheme isEqual:baseURL.scheme]) return nil;
    return url;
}
+ (NSString *)accountName:(NSString *)html {
    xmlDocPtr doc=SHDocument(html); if (!doc) return nil; NSString *name;
    for (NSValue *v in SHXPath(doc,NULL,@"//tr")) {
        NSArray *cells=SHXPath(doc,v.pointerValue,@"./td"); if (cells.count<2) continue;
        NSString *label=SHNodeText([cells[0] pointerValue]);
        if ([label hasPrefix:@"用户名"] || [label hasPrefix:@"用戶名"]) { name=SHNodeText([cells[1] pointerValue]); break; }
    }
    xmlFreeDoc(doc); return name.length ? name : nil;
}
+ (NSError *)signError:(NSString *)message {
    message=SHTrim(message);
    if ([message isEqual:@"0"]) return SHError(54,@"签到服务器拒绝了旧接口请求（返回 0），并未签到成功。这是接口限制，重新安装证书不能解决。可配置可用的签到服务地址。");
    if ([message isEqual:@"4"]) return SHError(47,@"签到接口未识别登录会话。网页登录与旧移动接口的会话不互通，请使用网站支持的签到方式。");
    if ([message rangeOfString:@"失败"].location!=NSNotFound || [message rangeOfString:@"错误"].location!=NSNotFound || [message rangeOfString:@"未登录"].location!=NSNotFound) return SHError(49,message);
    if (message.length && ([message rangeOfString:@"成功"].location!=NSNotFound || [message rangeOfString:@"已经签到"].location!=NSNotFound || [message rangeOfString:@"已签到"].location!=NSNotFound)) return nil;
    return SHError(49,message.length ? [@"签到接口未确认成功：" stringByAppendingString:message] : @"签到接口未返回结果。");
}
+ (SHPage *)bookList:(NSString *)html page:(NSInteger)page baseURL:(NSURL *)baseURL {
    SHPage *result = [[SHPage alloc] init]; result.page = page; result.pages = page; result.books = @[];
    xmlDocPtr doc = SHDocument(html); if (!doc) return result;
    NSMutableArray *books = [NSMutableArray array]; NSMutableSet *seen = [NSMutableSet set];
    xmlNodePtr scope=SHFirst(doc,NULL,@"//*[@id='content']");
    NSArray *links=SHXPath(doc,scope,@".//table[contains(concat(' ',normalize-space(@class),' '),' grid ')]//a[@href]");
    if (!links.count) links=SHXPath(doc,scope,@".//a[@href]");
    for (NSValue *value in links) {
        xmlNodePtr a = value.pointerValue; NSString *href = SHAttribute(a, "href");
        if ([href rangeOfString:@"/book/"].location == NSNotFound && [href rangeOfString:@"articleinfo.php"].location == NSNotFound) continue;
        NSString *bookID = SHBookID(href); if (!bookID.length || [seen containsObject:bookID]) continue;
        NSString *title = SHTrim(SHAttribute(a, "title")); if (!title.length) title = SHNodeText(a);
        xmlNodePtr img = SHFirst(doc, a, @".//img");
        if (!title.length && img) title = SHTrim(SHAttribute(img, "alt"));
        if (!title.length) continue;
        SHBook *book = [SHBook fromDictionary:@{@"id": bookID, @"title": title}];
        book.coverURL = SHAbsoluteURL(SHAttribute(img, "src"), baseURL);
        if (!book.coverURL.length) book.coverURL = [NSString stringWithFormat:@"https://img.wenku8.com/image/%ld/%@/%@s.jpg", (long)(bookID.integerValue / 1000), bookID, bookID];
        NSString *context = SHNodeText(a->parent);
        book.author = SHTrim(SHMatch(context, @"作者[：:]\\s*([^/\\n]+?)(?:/|分类|更新|$)", 1));
        book.animated = [context rangeOfString:@"已动画化"].location != NSNotFound;
        book.status = [context rangeOfString:@"已完结"].location != NSNotFound ? @"已完结" : @"";
        [seen addObject:bookID]; [books addObject:book];
    }
    NSString *stats = SHNodeText(SHFirst(doc, NULL, @"//*[@id='pagestats']"));
    NSArray *parts = [stats componentsSeparatedByString:@"/"];
    if (parts.count == 2) { result.page = MAX(1, [parts[0] integerValue]); result.pages = MAX(result.page, [parts[1] integerValue]); }
    result.books = books; xmlFreeDoc(doc); return result;
}
+ (SHBook *)bookDetail:(NSString *)html bookID:(NSString *)bookID baseURL:(NSURL *)baseURL {
    xmlDocPtr doc = SHDocument(html); if (!doc) return nil;
    xmlNodePtr root = SHFirst(doc, NULL, @"//*[@id='content']");
    NSString *title = SHNodeText(SHFirst(doc, root, @".//span/b"));
    if (!title.length) title = SHNodeText(SHFirst(doc, NULL, @"//*[@id='title'] | //h1"));
    if (!title.length) { xmlFreeDoc(doc); return nil; }
    SHBook *b = [SHBook fromDictionary:@{@"id": bookID, @"title": title}]; b.metadataComplete=YES; NSString *text = SHNodeText(root);
    // Current pages use the second table for the synopsis; table ordinals vary with nested title tables.
    xmlNodePtr intro=SHFirst(doc,root,@".//span[contains(text(),'内容简介')]/following-sibling::span[1]");
    b.summary=SHNodeText(intro);
    b.author = SHTrim(SHMatch(text, @"(?:小说作者|作者)[：:]\\s*([^\\s]+)", 1));
    b.status = SHTrim(SHMatch(text, @"(?:小说状态|写作进程|文章状态)[：:]\\s*([^\\s]+)", 1));
    b.updated = SHMatch(text, @"(?:最后更新|更新时间)[：:]\\s*([0-9-]+)", 1);
    b.animated = [text rangeOfString:@"已动画化"].location != NSNotFound;
    b.coverURL = SHAbsoluteURL(SHAttribute(SHFirst(doc, root, @".//img[contains(@src,'image/') or contains(@src,'.jpg')]"), "src"), baseURL);
    NSString *tagString = SHTrim(SHMatch(text, @"作品Tags[：:]\\s*([^\\n]+)", 1));
    NSMutableArray *tags = [NSMutableArray array];
    for (NSString *tag in [tagString componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]) if (tag.length) [tags addObject:tag];
    b.tags = tags;
    NSArray *spans = SHXPath(doc, root, @".//table[3]//td[2]//span");
    for (NSValue *v in spans) {
        NSString *s = SHNodeText(v.pointerValue);
        if (!intro && s.length > b.summary.length && [s rangeOfString:@"作品Tags"].location == NSNotFound && [s rangeOfString:@"最新章节"].location == NSNotFound) b.summary = s;
    }
    if (!b.summary.length) b.summary = @"暂无简介。可打开目录开始阅读。";
    xmlFreeDoc(doc); return b;
}
+ (NSArray *)catalogue:(NSString *)html {
    xmlDocPtr doc = SHDocument(html); if (!doc) return @[];
    NSMutableArray *chapters = [NSMutableArray array]; NSMutableSet *seen = [NSMutableSet set];
    NSString *volume = @"正文", *volumeID = @"1"; NSInteger vi = 0, ci = 0;
    for (NSValue *v in SHXPath(doc, NULL, @"//td[contains(concat(' ',normalize-space(@class),' '),' vcss ') or contains(concat(' ',normalize-space(@class),' '),' ccss ')]")) {
        xmlNodePtr td = v.pointerValue;
        if ([SHAttribute(td, "class") rangeOfString:@"vcss"].location != NSNotFound) {
            volume = SHNodeText(td); volumeID = SHAttribute(td, "vid"); vi++; ci = 0; continue;
        }
        xmlNodePtr a = SHFirst(doc, td, @".//a[@href]"); NSString *href = SHAttribute(a, "href");
        NSString *cid = SHMatch(href, @"[?&]cid=(\\d+)", 1);
        if (!cid.length) cid = SHMatch(href, @"(?:^|/)(\\d+)\\.htm", 1);
        if (!cid.length || [seen containsObject:cid]) continue;
        SHChapter *c = [SHChapter fromDictionary:@{@"id": cid, @"title": SHNodeText(a), @"volumeTitle": volume ?: @"正文", @"volumeID": volumeID ?: @"", @"volumeIndex": @(MAX(1, vi)), @"chapterIndex": @(++ci)}];
        [seen addObject:cid]; [chapters addObject:c];
    }
    xmlFreeDoc(doc); return chapters;
}
+ (SHContent *)chapterContent:(NSString *)html baseURL:(NSURL *)baseURL {
    xmlDocPtr doc = SHDocument(html); if (!doc) return nil;
    xmlNodePtr content = SHFirst(doc, NULL, @"//*[@id='content']");
    if (!content) { xmlFreeDoc(doc); return nil; }
    if (SHFirst(doc,content,@".//input[translate(@type,'PASSWORD','password')='password']")) { xmlFreeDoc(doc); return nil; }
    NSMutableString *safeHTML = [NSMutableString string], *text = [NSMutableString string]; NSMutableArray *images = [NSMutableArray array];
    SHExtract(content, baseURL, safeHTML, text, images); xmlFreeDoc(doc);
    if (!SHTrim(text).length && !images.count) return nil;
    return [SHContent fromDictionary:@{@"text": SHTrim(text), @"html": safeHTML, @"images": images, @"offlineComplete": @(images.count == 0)}];
}
+ (NSArray *)tags:(NSString *)html {
    xmlDocPtr doc = SHDocument(html); if (!doc) return @[];
    NSMutableArray *tags = [NSMutableArray array];
    for (NSValue *v in SHXPath(doc, NULL, @"//a[contains(@href,'tags.php?t=')]")) {
        NSString *tag = SHNodeText(v.pointerValue); if (tag.length && ![tags containsObject:tag]) [tags addObject:tag];
    }
    xmlFreeDoc(doc); return tags;
}
+ (NSArray *)cloudShelf:(NSString *)html {
    xmlDocPtr doc = SHDocument(html); if (!doc) return @[];
    NSMutableArray *books = [NSMutableArray array]; NSMutableDictionary *byID=[NSMutableDictionary dictionary];
    NSString *rows=@"//tr[not(.//tr) and (.//a[contains(@href,'readbookcase.php')] or (.//input[@type='checkbox'] and .//a[contains(@href,'/book/') or contains(@href,'articleinfo.php')]))]";
    for (NSValue *v in SHXPath(doc,NULL,rows)) {
        xmlNodePtr row=v.pointerValue; NSString *bid=nil,*title=nil;
        for (NSValue *link in SHXPath(doc,row,@".//a[@href]")) {
            xmlNodePtr a=link.pointerValue; NSString *href=SHAttribute(a,"href");
            if ([href rangeOfString:@"readbookcase.php"].location==NSNotFound && [href rangeOfString:@"/book/"].location==NSNotFound && [href rangeOfString:@"articleinfo.php"].location==NSNotFound) continue;
            NSString *candidate=SHBookID(href); if (!candidate.length) continue;
            if (!bid) bid=candidate;
            // The same row also links to the last-read chapter and catalogue. Those labels are not book titles.
            if (SHMatch(href,@"[?&]cid=",0).length) continue;
            NSString *name=SHTrim(SHAttribute(a,"title")); if (!name.length) name=SHNodeText(a);
            if (!name.length || [@[@"目录",@"小说目录",@"阅读",@"继续阅读",@"最新章节",@"查看目录"] containsObject:name]) continue;
            bid=candidate; title=name; break;
        }
        if (!bid.length) continue;
        SHBook *book=byID[bid];
        if (!book) { book=[SHBook fromDictionary:@{@"id":bid,@"title":title ?: [@"作品 " stringByAppendingString:bid]}]; byID[bid]=book; [books addObject:book]; }
        else if (title.length && [book.title isEqual:[@"作品 " stringByAppendingString:bid]]) book.title=title;
        NSString *author=SHNodeText(SHFirst(doc,row,@".//a[contains(@href,'searchtype=author') or contains(@href,'authorarticle.php')]"));
        if (author.length) book.author=author;
    }
    xmlFreeDoc(doc); return books;
}
+ (SHBook *)APIIndex:(NSDictionary *)json bookID:(NSString *)bookID {
    NSDictionary *index = json[@"index"]; if (![index isKindOfClass:[NSDictionary class]] || !SHString(index[@"title"]).length) return nil;
    SHBook *b = [SHBook fromDictionary:@{@"id": bookID, @"title": SHString(index[@"title"]), @"author": SHString(index[@"author"]), @"cover": SHString(index[@"cover"])}];
    NSMutableArray *chapters = [NSMutableArray array]; NSInteger vi = 0;
    if (![index[@"volumeList"] isKindOfClass:[NSArray class]]) return nil;
    for (NSDictionary *volume in index[@"volumeList"]) {
        if (![volume isKindOfClass:[NSDictionary class]] || ![volume[@"chapterList"] isKindOfClass:[NSArray class]]) continue;
        vi++; NSInteger ci = 0;
        for (NSDictionary *chapter in volume[@"chapterList"]) {
            if (![chapter isKindOfClass:[NSDictionary class]]) continue;
            NSString *cid = SHString(chapter[@"cid"]); if (!cid.length) continue;
            [chapters addObject:[SHChapter fromDictionary:@{@"id": cid, @"title": SHString(chapter[@"title"]), @"volumeTitle": SHString(volume[@"title"]), @"volumeID": SHString(volume[@"vid"]), @"volumeIndex": @(vi), @"chapterIndex": @(++ci)}]];
        }
    }
    b.chapters = chapters; b.metadataComplete=YES; return chapters.count ? b : nil;
}
+ (SHContent *)APIContent:(NSDictionary *)json baseURL:(NSURL *)baseURL {
    NSDictionary *chapter = json[@"chapter"]; if (![chapter isKindOfClass:[NSDictionary class]]) return nil;
    NSString *text = SHString(chapter[@"content"]); NSArray *urls = [chapter[@"urls"] isKindOfClass:[NSArray class]] ? chapter[@"urls"] : @[];
    if (!text.length && !urls.count) return nil;
    NSMutableString *html = [NSMutableString stringWithString:[SHHTMLEscape(text) stringByReplacingOccurrencesOfString:@"\n" withString:@"<br>"]];
    for (id url in urls) {
        NSString *src = SHAbsoluteURL(SHString(url), baseURL);
        if (src.length) [html appendFormat:@"<p><img src=\"%@\" alt=\"插图\"></p>", SHHTMLEscape(src)];
    }
    return [self chapterContent:[NSString stringWithFormat:@"<div id='content'>%@</div>", html] baseURL:baseURL];
}
@end
