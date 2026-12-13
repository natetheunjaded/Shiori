#import "SHNativeLayout.h"
#import <dlfcn.h>

@interface SHNativeLayoutItem ()
@property (nonatomic,copy,readwrite) NSArray *lineMetrics;
@property (nonatomic,assign,readwrite) CGRect inkBounds;
- (void)reuseFrameFromItem:(SHNativeLayoutItem *)item;
@end
@implementation SHNativeLayoutItem { CTFrameRef _textFrame; }
- (CTFrameRef)textFrame { return _textFrame; }
- (void)setFrameReference:(CTFrameRef)frame {
    if (_textFrame) CFRelease(_textFrame); _textFrame=frame ? CFRetain(frame) : NULL;
    if (!frame) { self.lineMetrics=@[]; self.inkBounds=CGRectZero; return; }
    CFArrayRef lines=CTFrameGetLines(frame); CFIndex count=CFArrayGetCount(lines); if (!count) { self.lineMetrics=@[]; self.inkBounds=CGRectZero; return; }
    CGPoint *origins=calloc((size_t)count,sizeof(CGPoint)); CTFrameGetLineOrigins(frame,CFRangeMake(0,0),origins); CGFloat height=CGPathGetBoundingBox(CTFrameGetPath(frame)).size.height,top=CGFLOAT_MAX,bottom=-CGFLOAT_MAX;
    NSMutableArray *metrics=[NSMutableArray arrayWithCapacity:count];
    for (CFIndex i=0;i<count;i++) { CTLineRef line=CFArrayGetValueAtIndex(lines,i); CGFloat a=0,d=0; CTLineGetTypographicBounds(line,&a,&d,NULL); CGFloat y=height-origins[i].y-a,next=i+1<count ? height-origins[i+1].y-a : height; [metrics addObject:@{@"top":@(y),@"height":@(MAX(1,next-y)),@"location":@(CTLineGetStringRange(line).location)}]; top=MIN(top,y); bottom=MAX(bottom,height-origins[i].y+d); }
    free(origins); self.lineMetrics=metrics; self.inkBounds=CGRectMake(0,top,self.rect.size.width,MAX(0,bottom-top));
}
- (void)dealloc { if (_textFrame) CFRelease(_textFrame); }
- (void)reuseFrameFromItem:(SHNativeLayoutItem *)item { if (_textFrame) CFRelease(_textFrame); _textFrame=item.textFrame ? CFRetain(item.textFrame) : NULL; self.lineMetrics=item.lineMetrics; self.inkBounds=item.inkBounds; }
@end

static double SHNativeNumber(NSDictionary *s,NSString *key,double fallback) { id v=s[key]; return [v respondsToSelector:@selector(doubleValue)] && isfinite([v doubleValue]) ? [v doubleValue] : fallback; }
static NSArray *SHLineBoxes(SHNativeLayoutItem *item) {
    return item.lineMetrics ?: @[];
}
static CGRect SHTextInkBounds(SHNativeLayoutItem *item) {
    return item.textFrame ? CGRectOffset(item.inkBounds,item.rect.origin.x,item.rect.origin.y) : item.rect;
}

@interface SHNativeLayout ()
@property (nonatomic,strong,readwrite) SHReaderDocument *document;
@property (nonatomic,copy,readwrite) NSArray *items;
@property (nonatomic,assign,readwrite) CGFloat height;
@property (nonatomic,assign,readwrite) CGFloat width;
@property (nonatomic,assign,readwrite) NSUInteger builtTextFrameCount;
@property (nonatomic,assign,readwrite) NSUInteger reusedTextFrameCount;
@property (nonatomic,copy) NSDictionary *textValues;
@property (nonatomic,strong) NSMutableDictionary *styleCache;
@end
@implementation SHNativeLayout
+ (NSArray *)textKeys { return @[@"fontSize",@"letterSpacing",@"lineHeight",@"font",@"indent",@"indentCharacters",@"justify",@"inlineRuby"]; }
+ (NSDictionary *)values:(NSDictionary *)settings keys:(NSArray *)keys { NSMutableDictionary *values=[NSMutableDictionary dictionary]; for (NSString *key in keys) if (settings[key]) values[key]=settings[key]; return values; }
+ (NSDictionary *)geometryValues:(NSDictionary *)settings { return [self values:settings keys:[[self textKeys] arrayByAddingObjectsFromArray:@[@"paragraphSpacing",@"leftMargin",@"rightMargin",@"topMargin",@"bottomMargin"]]]; }
- (NSAttributedString *)attributedBlock:(SHReaderBlock *)block settings:(NSDictionary *)s title:(BOOL)title {
    CGFloat size=MAX(12,MIN(40,SHNativeNumber(s,@"fontSize",20)))*(title ? 1.22 : 1);
    NSInteger font=MAX(0,MIN(2,(NSInteger)SHNativeNumber(s,@"font",0)));
    NSString *cacheKey=title ? @"title" : block.kind; NSDictionary *cached=self.styleCache[cacheKey];
    if (!cached) {
    CTFontRef created=CTFontCreateWithName((__bridge CFStringRef)@[@"HelveticaNeue",@"STSong",@"STHeitiSC-Light"][font],size,NULL);
    CTTextAlignment alignment=title ? kCTTextAlignmentLeft : ([s[@"justify"] boolValue] ? kCTTextAlignmentJustified : kCTTextAlignmentLeft);
    CGFloat indent=!title && [block.kind isEqual:@"paragraph"] && [s[@"indent"] boolValue] ? size*MAX(0,MIN(8,SHNativeNumber(s,@"indentCharacters",2))) : 0;
    CGFloat multiple=title ? 1.35 : MAX(1.1,MIN(3,SHNativeNumber(s,@"lineHeight",1.85)));
    CTParagraphStyleSetting values[]={{kCTParagraphStyleSpecifierAlignment,sizeof(alignment),&alignment},{kCTParagraphStyleSpecifierFirstLineHeadIndent,sizeof(indent),&indent},{kCTParagraphStyleSpecifierLineHeightMultiple,sizeof(multiple),&multiple}};
    CTParagraphStyleRef style=CTParagraphStyleCreate(values,sizeof(values)/sizeof(values[0]));
    cached=@{(__bridge NSString *)kCTFontAttributeName:(__bridge id)created,(__bridge NSString *)kCTForegroundColorFromContextAttributeName:@YES,(__bridge NSString *)kCTKernAttributeName:@(SHNativeNumber(s,@"letterSpacing",0.5)),(__bridge NSString *)kCTParagraphStyleAttributeName:(__bridge id)style};
    self.styleCache[cacheKey]=cached; CFRelease(style); CFRelease(created);
    }
    CTFontRef base=(__bridge CTFontRef)cached[(__bridge NSString *)kCTFontAttributeName];
    NSMutableAttributedString *result=[[NSMutableAttributedString alloc] init];
    NSArray *runs=block.runs.count ? block.runs : @[@{@"text":block.text ?: @""}];
    for (NSDictionary *run in runs) {
        NSMutableDictionary *a=[cached mutableCopy]; CTFontSymbolicTraits traits=0;
        if ([run[@"bold"] boolValue] || title || [block.kind isEqual:@"heading"]) traits|=kCTFontBoldTrait;
        if ([run[@"italic"] boolValue]) traits|=kCTFontItalicTrait;
        CTFontRef styled=traits ? CTFontCreateCopyWithSymbolicTraits(base,size,NULL,traits,traits) : NULL;
        if (styled) a[(__bridge NSString *)kCTFontAttributeName]=(__bridge id)styled;
        NSString *ruby=SHString(run[@"ruby"]); NSString *text=SHString(run[@"text"]);
        // Ruby was introduced in iOS 8. Resolve it dynamically; iOS 7 gets an inline annotation.
        typedef CTRubyAnnotationRef (*RubyCreate)(CTRubyAlignment,CTRubyOverhang,CGFloat,CFStringRef *);
        static RubyCreate makeRuby; static CFStringRef *rubyKey; static dispatch_once_t once;
        dispatch_once(&once,^{ makeRuby=(RubyCreate)dlsym(RTLD_DEFAULT,"CTRubyAnnotationCreate"); rubyKey=(CFStringRef *)dlsym(RTLD_DEFAULT,"kCTRubyAnnotationAttributeName"); });
        if (ruby.length && makeRuby && rubyKey && ![s[@"inlineRuby"] boolValue]) {
            CFStringRef texts[kCTRubyPositionCount]={(__bridge CFStringRef)ruby,NULL,NULL,NULL};
            CTRubyAnnotationRef annotation=makeRuby(kCTRubyAlignmentAuto,kCTRubyOverhangAuto,0.5,texts);
            if (annotation) { a[(__bridge NSString *)*rubyKey]=(__bridge id)annotation; CFRelease(annotation); }
        } else if (ruby.length) text=[text stringByAppendingFormat:@"（%@）",ruby];
        [result appendAttributedString:[[NSAttributedString alloc] initWithString:text attributes:a]]; if (styled) CFRelease(styled);
    }
    return result;
}
- (instancetype)initWithDocument:(SHReaderDocument *)document width:(CGFloat)width settings:(NSDictionary *)s imageSizes:(NSDictionary *)sizes {
    return [self initWithDocument:document width:width settings:s imageSizes:sizes reusingLayout:nil cancelled:nil];
}
- (instancetype)initWithDocument:(SHReaderDocument *)document width:(CGFloat)width settings:(NSDictionary *)s imageSizes:(NSDictionary *)sizes reusingLayout:(SHNativeLayout *)previous cancelled:(BOOL (^)(void))cancelled {
    if ((self=[super init])) {
        self.document=document; self.width=MAX(160,width); self.styleCache=[NSMutableDictionary dictionary]; self.textValues=[self.class values:s keys:[self.class textKeys]];
        BOOL reuse=previous.document==document && [previous.textValues isEqual:self.textValues];
        CGFloat left=MAX(0,MIN(80,SHNativeNumber(s,@"leftMargin",22))),right=MAX(0,MIN(80,SHNativeNumber(s,@"rightMargin",22)));
        CGFloat textWidth=MIN(760,MAX(80,self.width-left-right)); CGFloat x=left+MAX(0,(self.width-left-right-textWidth)/2);
        CGFloat y=MAX(0,SHNativeNumber(s,@"topMargin",24)),spacing=MAX(-15,MIN(81,SHNativeNumber(s,@"paragraphSpacing",14)));
        NSMutableArray *items=[NSMutableArray array];
        SHReaderBlock *heading=[[SHReaderBlock alloc] init]; heading.kind=@"heading"; heading.text=document.title; heading.runs=@[];
        NSArray *blocks=[@[heading] arrayByAddingObjectsFromArray:document.blocks];
        for (NSUInteger i=0;i<blocks.count;i++) {
            if (cancelled && cancelled()) return nil;
            SHReaderBlock *block=blocks[i]; SHNativeLayoutItem *item=[[SHNativeLayoutItem alloc] init]; item.block=block; item.blockIndex=(NSInteger)i-1;
            BOOL title=i==0; CGFloat quote=[block.kind isEqual:@"quote"] ? 14 : 0; CGFloat available=textWidth-quote;
            if ([block.kind isEqual:@"image"]) {
                CGSize size=CGSizeZero;
                if ([sizes[block.imageURL] isKindOfClass:[NSDictionary class]]) { NSDictionary *d=sizes[block.imageURL]; size=CGSizeMake([d[@"width"] doubleValue],[d[@"height"] doubleValue]); }
                CGFloat height=size.width>0 && size.height>0 ? available*size.height/size.width : available*1.35;
                item.rect=CGRectMake(x,y,available,MIN(4000,MAX(60,height))); y=CGRectGetMaxY(item.rect)+MAX(14,spacing); [items addObject:item]; continue;
            }
            SHNativeLayoutItem *old=reuse && i<previous.items.count ? previous.items[i] : nil;
            if (old.textFrame && fabs(old.rect.size.width-available)<0.01) {
                item.rect=CGRectMake(x+quote,y,available,old.rect.size.height); item.attributedText=old.attributedText;
                [item reuseFrameFromItem:old]; self.reusedTextFrameCount++;
            } else {
            item.attributedText=[self attributedBlock:block settings:s title:title];
            CTFramesetterRef setter=CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)item.attributedText);
            CGSize measured=CTFramesetterSuggestFrameSizeWithConstraints(setter,CFRangeMake(0,0),NULL,CGSizeMake(available,CGFLOAT_MAX),NULL);
            CGFloat height=MAX(1,ceil(measured.height)+4); item.rect=CGRectMake(x+quote,y,available,height);
            CGPathRef path=CGPathCreateWithRect(CGRectMake(0,0,available,height),NULL); CTFrameRef frame=CTFramesetterCreateFrame(setter,CFRangeMake(0,0),path,NULL);
            [item setFrameReference:frame]; CFRelease(frame); CGPathRelease(path); CFRelease(setter);
            self.builtTextFrameCount++;
            }
            SHNativeLayoutItem *previous=items.lastObject;
            if (spacing<0 && !title && previous.blockIndex>=0 && previous.textFrame) {
                CGRect previousInk=SHTextInkBounds(previous),ink=SHTextInkBounds(item);
                CGFloat clearance=MAX(1,SHNativeNumber(s,@"fontSize",20)*0.05);
                CGFloat adjustment=MAX(0,CGRectGetMaxY(previousInk)+clearance-ink.origin.y);
                if (adjustment>0) { item.rect=CGRectOffset(item.rect,0,adjustment); y+=adjustment; }
            }
            [items addObject:item]; y=CGRectGetMaxY(item.rect)+(title ? 28 : spacing);
        }
        self.items=items; self.height=ceil(y+MAX(0,SHNativeNumber(s,@"bottomMargin",32))); self.styleCache=nil;
    }
    return self;
}
- (SHNativeLayoutItem *)itemAtOffset:(CGFloat)offset {
    for (SHNativeLayoutItem *item in self.items) if (CGRectGetMaxY(item.rect)>offset) return item;
    return self.items.lastObject;
}
- (NSDictionary *)anchorAtOffset:(CGFloat)offset viewport:(CGFloat)viewport {
    CGFloat maximum=MAX(0,self.height-viewport),ratio=maximum ? MIN(1,MAX(0,offset/maximum)) : 0;
    if (offset<=0.5) return @{@"version":@3,@"ratio":@0};
    if (maximum>0 && offset>=maximum-0.5) return @{@"version":@3,@"ratio":@1,@"end":@YES};
    SHNativeLayoutItem *item=[self itemAtOffset:offset]; if (!item) return @{@"version":@3,@"ratio":@(ratio)};
    CGFloat relative=(offset-item.rect.origin.y)/MAX(1,item.rect.size.height);
    NSMutableDictionary *anchor=[@{@"version":@3,@"block":@(item.blockIndex),@"fraction":@(relative),@"ratio":@(ratio)} mutableCopy];
    NSArray *lines=SHLineBoxes(item);
    for (NSDictionary *line in lines) {
        CGFloat top=item.rect.origin.y+[line[@"top"] doubleValue],height=[line[@"height"] doubleValue];
        if (top+height>offset || line==lines.lastObject) { anchor[@"character"]=line[@"location"]; anchor[@"lineFraction"]=@((offset-top)/height); break; }
    }
    return anchor;
}
- (CGFloat)offsetForAnchor:(NSDictionary *)anchor viewport:(CGFloat)viewport {
    CGFloat maximum=MAX(0,self.height-viewport),ratio=MIN(1,MAX(0,[anchor[@"ratio"] doubleValue]));
    if ([anchor[@"end"] boolValue]) return maximum;
    SHNativeLayoutItem *selected;
    if ([anchor[@"version"] integerValue]>=2 && anchor[@"block"]) {
        for (SHNativeLayoutItem *item in self.items) if (item.blockIndex==[anchor[@"block"] integerValue]) { selected=item; break; }
    } else if (anchor[@"character"]) {
        NSUInteger old=[anchor[@"character"] unsignedIntegerValue];
        for (SHNativeLayoutItem *item in self.items) if (item.blockIndex>=0 && item.block.plainRange.location!=NSNotFound && NSLocationInRange(old,item.block.plainRange)) {
            NSMutableDictionary *migrated=[anchor mutableCopy]; migrated[@"version"]=@3; migrated[@"block"]=@(item.blockIndex); migrated[@"character"]=@(old-item.block.plainRange.location); migrated[@"lineFraction"]=@0; return [self offsetForAnchor:migrated viewport:viewport];
        }
    } else if (anchor[@"block"]) {
        for (SHNativeLayoutItem *item in self.items) if (item.blockIndex>=0 && item.block.legacyParagraph==[anchor[@"block"] unsignedIntegerValue]) { selected=item; break; }
    }
    CGFloat y=ratio*maximum;
    if (selected) {
        y=selected.rect.origin.y+[anchor[@"fraction"] doubleValue]*selected.rect.size.height;
        if ([anchor[@"version"] integerValue]>=2 && anchor[@"character"] && selected.textFrame) {
            NSArray *lines=SHLineBoxes(selected); NSDictionary *chosen=lines.firstObject;
            NSUInteger character=[anchor[@"character"] unsignedIntegerValue]; if ([anchor[@"version"] integerValue]==2) character=character>selected.block.leadingWhitespace ? character-selected.block.leadingWhitespace : 0;
            for (NSDictionary *line in lines) if ([line[@"location"] unsignedIntegerValue]<=character) chosen=line; else break;
            if (chosen) y=selected.rect.origin.y+[chosen[@"top"] doubleValue]+[chosen[@"height"] doubleValue]*[anchor[@"lineFraction"] doubleValue];
        }
    }
    return MIN(maximum,MAX(0,y));
}
- (NSString *)excerptAtOffset:(CGFloat)offset {
    SHNativeLayoutItem *item=[self itemAtOffset:offset]; if (!item) return @"";
    if ([item.block.kind isEqual:@"image"]) return @"插图";
    NSString *text=item.block.text ?: @""; NSDictionary *a=[self anchorAtOffset:offset viewport:0]; NSUInteger location=MIN(text.length,[a[@"character"] unsignedIntegerValue]);
    if (location>=text.length) return SHTrim(text);
    NSRange range=[text rangeOfComposedCharacterSequencesForRange:NSMakeRange(location,MIN((NSUInteger)90,text.length-location))]; return SHTrim([text substringWithRange:range]);
}
- (void)drawTextInContext:(CGContextRef)context clip:(CGRect)clip {
    for (SHNativeLayoutItem *item in self.items) {
        if (!item.textFrame || !CGRectIntersectsRect(item.rect,clip)) continue;
        CGContextSaveGState(context); CGContextTranslateCTM(context,item.rect.origin.x,CGRectGetMaxY(item.rect)); CGContextScaleCTM(context,1,-1); CGContextSetTextMatrix(context,CGAffineTransformIdentity); CTFrameDraw(item.textFrame,context); CGContextRestoreGState(context);
    }
}
@end
