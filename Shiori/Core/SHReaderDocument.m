#import "SHReaderDocument.h"
#import <libxml/HTMLparser.h>

@implementation SHReaderBlock
@end

static NSString *SHDocText(const xmlChar *s) { return s ? [NSString stringWithUTF8String:(const char *)s] ?: @"" : @""; }
static NSString *SHDocAttribute(xmlNodePtr node,const char *name) { xmlChar *s=xmlGetProp(node,(const xmlChar *)name); NSString *value=SHDocText(s); xmlFree(s); return value; }
static BOOL SHDocIgnored(NSString *tag) { return [@[@"script",@"style",@"iframe",@"object",@"form",@"ul",@"noscript",@"svg",@"head",@"rt",@"rp"] containsObject:tag]; }

@interface SHDocumentBuilder : NSObject
@property (nonatomic,strong) NSMutableArray *blocks;
@property (nonatomic,strong) NSMutableArray *runs;
@property (nonatomic,strong) NSMutableArray *images;
@property (nonatomic,copy) NSString *kind;
@property (nonatomic,assign) NSUInteger paragraph;
- (void)walk:(xmlNodePtr)node bold:(BOOL)bold italic:(BOOL)italic;
- (void)flush;
@end
@implementation SHDocumentBuilder
- (instancetype)init { if ((self=[super init])) { self.blocks=[NSMutableArray array]; self.runs=[NSMutableArray array]; self.images=[NSMutableArray array]; self.kind=@"paragraph"; } return self; }
- (void)append:(NSString *)text bold:(BOOL)bold italic:(BOOL)italic ruby:(NSString *)ruby {
    if (!text.length) return;
    [self.runs addObject:@{@"text":[text stringByReplacingOccurrencesOfString:@"\u00a0" withString:@" "],@"bold":@(bold),@"italic":@(italic),@"ruby":ruby ?: @""}];
}
- (void)flush {
    NSMutableString *text=[NSMutableString string]; for (NSDictionary *run in self.runs) [text appendString:run[@"text"]];
    if (SHTrim(text).length) {
        NSUInteger leading=0; if ([self.kind isEqual:@"paragraph"]) while (leading<text.length && [[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember:[text characterAtIndex:leading]]) leading++;
        NSMutableArray *runs=[NSMutableArray array]; NSUInteger remaining=leading;
        for (NSDictionary *run in self.runs) { NSString *value=run[@"text"]; NSUInteger skip=MIN(remaining,value.length); remaining-=skip; if (skip==value.length) continue; NSMutableDictionary *clean=[run mutableCopy]; clean[@"text"]=[value substringFromIndex:skip]; [runs addObject:clean]; }
        SHReaderBlock *block=[[SHReaderBlock alloc] init]; block.kind=self.kind; block.text=[text substringFromIndex:leading]; block.leadingWhitespace=leading; block.runs=runs; block.legacyParagraph=self.paragraph; block.plainRange=NSMakeRange(NSNotFound,0); [self.blocks addObject:block];
    }
    [self.runs removeAllObjects];
}
- (void)walk:(xmlNodePtr)node bold:(BOOL)bold italic:(BOOL)italic {
    for (xmlNodePtr child=node ? node->children : NULL;child;child=child->next) {
        if (child->type==XML_TEXT_NODE || child->type==XML_CDATA_SECTION_NODE) { [self append:SHDocText(child->content) bold:bold italic:italic ruby:nil]; continue; }
        if (child->type!=XML_ELEMENT_NODE) continue;
        NSString *tag=SHDocText(child->name).lowercaseString; if (SHDocIgnored(tag)) continue;
        if ([tag isEqual:@"br"]) { if (self.runs.count) { [self flush]; self.paragraph++; } continue; }
        if ([tag isEqual:@"img"]) {
            [self flush]; NSString *src=SHDocAttribute(child,"src"); NSURL *url=[NSURL URLWithString:src];
            if ([@[@"https",@"http"] containsObject:url.scheme.lowercaseString] && url.host.length) {
                SHReaderBlock *block=[[SHReaderBlock alloc] init]; block.kind=@"image"; block.text=@"插图"; block.imageURL=url.absoluteString; block.runs=@[]; block.legacyParagraph=self.paragraph; block.plainRange=NSMakeRange(NSNotFound,0); [self.blocks addObject:block];
                if (![self.images containsObject:block.imageURL]) [self.images addObject:block.imageURL];
            }
            continue;
        }
        if ([tag isEqual:@"ruby"]) {
            NSMutableString *base=[NSMutableString string],*annotation=[NSMutableString string];
            for (xmlNodePtr part=child->children;part;part=part->next) {
                NSString *name=part->type==XML_ELEMENT_NODE ? SHDocText(part->name) : @"";
                xmlChar *value=xmlNodeGetContent(part); NSString *s=SHDocText(value); xmlFree(value);
                if ([name isEqual:@"rt"]) [annotation appendString:s]; else if (![name isEqual:@"rp"]) [base appendString:s];
            }
            [self append:base bold:bold italic:italic ruby:annotation]; continue;
        }
        BOOL block=[@[@"p",@"div",@"section",@"h1",@"h2",@"h3",@"blockquote"] containsObject:tag];
        NSString *previous=self.kind;
        if (block) { if (self.runs.count) { [self flush]; self.paragraph++; } self.kind=[tag isEqual:@"blockquote"] ? @"quote" : ([tag hasPrefix:@"h"] ? @"heading" : @"paragraph"); }
        [self walk:child bold:bold || [@[@"b",@"strong"] containsObject:tag] italic:italic || [@[@"em",@"i"] containsObject:tag]];
        if (block) { [self flush]; self.paragraph++; self.kind=previous; }
    }
}
@end

@implementation SHReaderDocument
+ (instancetype)documentWithContent:(SHContent *)content title:(NSString *)title {
    SHReaderDocument *document=[[self alloc] init]; document.title=title ?: @"";
    SHDocumentBuilder *builder=[[SHDocumentBuilder alloc] init];
    if (content.html.length) {
        NSData *data=[content.html dataUsingEncoding:NSUTF8StringEncoding];
        xmlDocPtr doc=htmlReadMemory(data.bytes,(int)data.length,NULL,"UTF-8",HTML_PARSE_RECOVER|HTML_PARSE_NONET|HTML_PARSE_NOERROR|HTML_PARSE_NOWARNING);
        if (doc) { [builder walk:xmlDocGetRootElement(doc) bold:NO italic:NO]; [builder flush]; xmlFreeDoc(doc); }
    }
    if (!builder.blocks.count && content.text.length) {
        NSString *text=[[content.text stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"] stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
        for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
            if (!SHTrim(line).length) continue;
            [builder append:line bold:NO italic:NO ruby:nil]; [builder flush]; builder.paragraph++;
        }
    }
    // Old pure-text bookmarks stored a UTF-16 offset in content.text.
    NSUInteger cursor=0;
    for (SHReaderBlock *block in builder.blocks) {
        if ([block.kind isEqual:@"image"]) continue;
        NSRange range=[content.text rangeOfString:block.text options:0 range:NSMakeRange(cursor,content.text.length-cursor)];
        if (range.location!=NSNotFound) { block.plainRange=range; cursor=NSMaxRange(range); }
    }
    document.blocks=builder.blocks; document.imageURLs=builder.images; return document;
}
@end
