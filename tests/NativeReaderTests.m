#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>
#import <ImageIO/ImageIO.h>
#import "SHReaderDocument.h"
#import "SHNativeLayout.h"

static NSUInteger checks=0;
static void Check(BOOL value,NSString *message) { checks++; if (!value) { NSLog(@"FAIL: %@",message); exit(1); } }
static NSDictionary *Settings(void) { return @{@"fontSize":@20,@"letterSpacing":@0.5,@"lineHeight":@1.85,@"paragraphSpacing":@14,@"leftMargin":@22,@"rightMargin":@22,@"topMargin":@24,@"bottomMargin":@32,@"indent":@YES,@"justify":@YES,@"font":@0,@"foreground":@"#302F2B"}; }
static SHNativeLayoutItem *Body(SHNativeLayout *layout,NSInteger index) { for (SHNativeLayoutItem *item in layout.items) if (item.blockIndex==index) return item; return nil; }
static NSArray *LineGeometry(SHNativeLayoutItem *item) {
    CFArrayRef lines=CTFrameGetLines(item.textFrame); CFIndex count=CFArrayGetCount(lines); CGPoint *origins=calloc((size_t)count,sizeof(CGPoint)); CTFrameGetLineOrigins(item.textFrame,CFRangeMake(0,0),origins); NSMutableArray *result=[NSMutableArray array];
    for (CFIndex i=0;i<count;i++) { CTLineRef line=CFArrayGetValueAtIndex(lines,i); CGFloat a=0,d=0,l=0; CTLineGetTypographicBounds(line,&a,&d,&l); CFRange range=CTLineGetStringRange(line); [result addObject:@{@"x":@(origins[i].x),@"top":@(item.rect.origin.y+item.rect.size.height-origins[i].y-a),@"length":@(range.length),@"location":@(range.location)}]; } free(origins); return result;
}
static CGRect InkBounds(SHNativeLayoutItem *item) {
    CFArrayRef lines=CTFrameGetLines(item.textFrame); CFIndex count=CFArrayGetCount(lines); CGPoint *origins=calloc((size_t)count,sizeof(CGPoint)); CTFrameGetLineOrigins(item.textFrame,CFRangeMake(0,0),origins); CGFloat top=CGFLOAT_MAX,bottom=-CGFLOAT_MAX;
    for (CFIndex i=0;i<count;i++) { CGFloat a=0,d=0; CTLineGetTypographicBounds(CFArrayGetValueAtIndex(lines,i),&a,&d,NULL); top=MIN(top,item.rect.origin.y+item.rect.size.height-origins[i].y-a); bottom=MAX(bottom,item.rect.origin.y+item.rect.size.height-origins[i].y+d); } free(origins); return CGRectMake(0,top,1,bottom-top);
}
static void CheckVisibleCharacter(SHNativeLayout *layout,NSDictionary *anchor,CGFloat y,CGFloat viewport) {
    NSDictionary *restored=[layout anchorAtOffset:y viewport:viewport]; Check([restored[@"block"] integerValue]==[anchor[@"block"] integerValue],@"reflow keeps the same paragraph");
    SHNativeLayoutItem *item=Body(layout,[restored[@"block"] integerValue]); NSArray *lines=LineGeometry(item); NSUInteger target=[anchor[@"character"] unsignedIntegerValue]; BOOL contains=NO;
    for (NSDictionary *line in lines) if ([line[@"location"] unsignedIntegerValue]==[restored[@"character"] unsignedIntegerValue]) contains=NSLocationInRange(target,NSMakeRange([line[@"location"] unsignedIntegerValue],[line[@"length"] unsignedIntegerValue]));
    Check(contains,@"reflow keeps the bookmarked character on the visible line");
}

int main(int argc,const char *argv[]) {
    @autoreleasepool {
        Check(argc==2,@"external artifact directory provided");
        SHContent *mixed=[SHContent fromDictionary:@{@"text":@"开场\n\n银杏叶\n\n结尾",@"html":@"<p>开场</p><blockquote>引文 <strong>加粗</strong> 与 <em>强调</em></blockquote><p><ruby>银杏<rt>ぎんなん</rt><rp>(</rp></ruby>叶</p><img src='https://example.com/a.jpg'><p>结尾<script>bad()</script></p>"}];
        SHReaderDocument *document=[SHReaderDocument documentWithContent:mixed title:@"原生阅读测试"];
        Check(document.blocks.count==5,@"text, quotes, ruby and inline illustrations retain source order");
        SHReaderBlock *quote=document.blocks[1]; Check([quote.kind isEqual:@"quote"],@"blockquote kept as native quote");
        Check([document.imageURLs isEqual:@[@"https://example.com/a.jpg"]],@"image source extracted without web navigation");
        SHReaderBlock *ruby=document.blocks[2]; Check([ruby.text isEqual:@"银杏叶"] && [ruby.runs[0][@"ruby"] isEqual:@"ぎんなん"],@"ruby annotation separate from base characters");
        Check([[document.blocks[4] text] isEqual:@"结尾"],@"scripts never become reading text");
        SHNativeLayout *small=[[SHNativeLayout alloc] initWithDocument:document width:320 settings:Settings() imageSizes:@{@"https://example.com/a.jpg":@{@"width":@600,@"height":@900}}];
        Check(fabs(Body(small,0).rect.origin.x-22)<0.1 && fabs(Body(small,0).rect.size.width-276)<0.1,@"native left/right margins");
        Check(fabs(Body(small,3).rect.size.height-414)<0.1,@"illustration aspect ratio");
        Check(CGRectGetMaxY(Body(small,3).rect)<Body(small,4).rect.origin.y,@"illustrations reserve space before the following text");
        Check([small offsetForAnchor:@{@"ratio":@0} viewport:400]==0,@"new chapter starts at its title");
        Check([small offsetForAnchor:@{@"ratio":@9} viewport:400]==MAX(0,small.height-400),@"progress seeks clamp to chapter end");
        Check([small offsetForAnchor:@{@"ratio":@-1} viewport:400]==0,@"negative progress clamps to top");
        NSMutableDictionary *fallback=[Settings() mutableCopy]; fallback[@"inlineRuby"]=@YES;
        SHNativeLayout *legacyRuby=[[SHNativeLayout alloc] initWithDocument:document width:320 settings:fallback imageSizes:@{}];
        Check([Body(legacyRuby,2).attributedText.string isEqual:@"银杏（ぎんなん）叶"],@"iOS 7 ruby fallback uses readable inline annotation");

        NSMutableString *body=[NSMutableString string],*html=[NSMutableString string];
        NSString *sentence=@"这是一段用于原生排版的轻小说文字。风从窗边吹过，下一页的故事仍在继续。";
        for (NSUInteger i=0;i<50;i++) { NSString *paragraph=[NSString stringWithFormat:@"第%lu段。%@%@%@",(unsigned long)i,sentence,sentence,sentence]; [body appendFormat:@"%@\n\n",paragraph]; [html appendFormat:@"<p>%@</p>",paragraph]; if (i==8) [html appendString:@"<img src='https://example.com/late.jpg'>"]; }
        SHContent *longContent=[SHContent fromDictionary:@{@"text":body,@"html":html}]; SHReaderDocument *longDoc=[SHReaderDocument documentWithContent:longContent title:@"给明天的信"];
        NSDictionary *settings=Settings(); SHNativeLayout *original=[[SHNativeLayout alloc] initWithDocument:longDoc width:320 settings:settings imageSizes:@{}];
        SHNativeLayoutItem *item=Body(original,20); NSArray *lines=LineGeometry(item); Check(lines.count>=3,@"CJK paragraphs wrap using Core Text");
        CGFloat y=[lines[1][@"top"] doubleValue]+3; NSDictionary *anchor=[original anchorAtOffset:y viewport:476];
        Check([anchor[@"version"] integerValue]==3 && [anchor[@"block"] integerValue]==20,@"native anchor includes version, paragraph and character");
        Check(fabs([original offsetForAnchor:anchor viewport:476]-y)<0.1,@"anchor round-trip retains line fraction");
        NSMutableDictionary *changed=[settings mutableCopy]; changed[@"fontSize"]=@28; changed[@"lineHeight"]=@2.2; changed[@"letterSpacing"]=@2; changed[@"leftMargin"]=@35; changed[@"rightMargin"]=@11;
        SHNativeLayout *large=[[SHNativeLayout alloc] initWithDocument:longDoc width:320 settings:changed imageSizes:@{}];
        CGFloat reflowed=[large offsetForAnchor:anchor viewport:476]; CheckVisibleCharacter(large,anchor,reflowed,476);
        Check(fabs(Body(large,0).rect.origin.x-35)<0.1 && fabs(Body(large,0).rect.size.width-274)<0.1,@"independent native margins after reflow");
        Check(Body(large,0).rect.size.height>Body(original,0).rect.size.height,@"font, kern and line-height change native geometry");
        CGFloat kern=[Body(large,0).attributedText attribute:(__bridge NSString *)kCTKernAttributeName atIndex:0 effectiveRange:NULL] ? [[Body(large,0).attributedText attribute:(__bridge NSString *)kCTKernAttributeName atIndex:0 effectiveRange:NULL] doubleValue] : 0;
        Check(kern==2,@"character spacing reaches Core Text runs");
        SHNativeLayout *landscape=[[SHNativeLayout alloc] initWithDocument:longDoc width:568 settings:settings imageSizes:@{}]; CheckVisibleCharacter(landscape,anchor,[landscape offsetForAnchor:anchor viewport:250],250);
        SHNativeLayout *imagesLoaded=[[SHNativeLayout alloc] initWithDocument:longDoc width:320 settings:settings imageSizes:@{@"https://example.com/late.jpg":@{@"width":@600,@"height":@1600}}];
        CGFloat shifted=[imagesLoaded offsetForAnchor:anchor viewport:476]; CheckVisibleCharacter(imagesLoaded,anchor,shifted,476); Check(shifted>y,@"late image size changes keep text position instead of old scroll offset");
        SHReaderBlock *oldBlock=longDoc.blocks[20]; NSDictionary *oldText=@{@"character":@(oldBlock.plainRange.location+5),@"ratio":@0.2}; CGFloat migrated=[original offsetForAnchor:oldText viewport:476];
        Check([original anchorAtOffset:migrated viewport:476][@"block"] && [[original anchorAtOffset:migrated viewport:476][@"block"] integerValue]==20,@"old UITextView bookmark migration");
        CGFloat oldHTML=[original offsetForAnchor:@{@"block":@3,@"fraction":@0.35,@"ratio":@0.2} viewport:476]; Check([[original anchorAtOffset:oldHTML viewport:476][@"block"] integerValue]==3,@"old HTML paragraph bookmark migration");
        SHNativeLayout *tablet=[[SHNativeLayout alloc] initWithDocument:document width:1200 settings:settings imageSizes:@{}]; Check(Body(tablet,0).rect.size.width==760,@"tablet text measure capped without a browser");
        NSString *excerpt=[original excerptAtOffset:y]; Check(excerpt.length>0 && [excerpt rangeOfString:@"script"].location==NSNotFound,@"native bookmark excerpt");
        NSMutableDictionary *zero=[settings mutableCopy]; zero[@"paragraphSpacing"]=@0;
        NSMutableDictionary *negative=[settings mutableCopy]; negative[@"paragraphSpacing"]=@-15;
        NSMutableDictionary *maximum=[settings mutableCopy]; maximum[@"paragraphSpacing"]=@81;
        SHNativeLayout *oldZero=[[SHNativeLayout alloc] initWithDocument:longDoc width:320 settings:zero imageSizes:@{}];
        SHNativeLayout *tight=[[SHNativeLayout alloc] initWithDocument:longDoc width:320 settings:negative imageSizes:@{}];
        SHNativeLayout *wide=[[SHNativeLayout alloc] initWithDocument:longDoc width:320 settings:maximum imageSizes:@{}];
        CGFloat oldDelta=Body(oldZero,2).rect.origin.y-Body(oldZero,1).rect.origin.y,tightDelta=Body(tight,2).rect.origin.y-Body(tight,1).rect.origin.y;
        Check(tightDelta<oldDelta,@"new slider values below 15 actually reduce the old minimum paragraph gap");
        Check(wide.height>original.height && tight.height<oldZero.height,@"paragraph range expands both tighter and wider");
        BOOL noOverlap=YES;
        for (NSUInteger font=12;font<=40;font+=14) for (NSUInteger line=0;line<2;line++) {
            NSMutableDictionary *s=[negative mutableCopy]; s[@"fontSize"]=@(font); s[@"lineHeight"]=line ? @3 : @1.1;
            SHNativeLayout *layout=[[SHNativeLayout alloc] initWithDocument:longDoc width:320 settings:s imageSizes:@{}];
            for (NSUInteger i=1;i<layout.items.count;i++) { SHNativeLayoutItem *previous=layout.items[i-1],*next=layout.items[i]; if (previous.blockIndex>=0 && previous.textFrame && next.textFrame && CGRectGetMaxY(InkBounds(previous))+0.9>InkBounds(next).origin.y) noOverlap=NO; }
        }
        Check(noOverlap,@"tightest paragraph spacing prevents text overlap across font and line-height extremes");
        CheckVisibleCharacter(tight,anchor,[tight offsetForAnchor:anchor viewport:476],476);
        SHContent *indented=[SHContent fromDictionary:@{@"text":@"　　默认段落\n\n  第二段",@"html":@"<p>　　默认段落</p><p> <strong> </strong>&nbsp;第二段</p><blockquote>　 引文保留</blockquote>"}];
        SHReaderDocument *indentDoc=[SHReaderDocument documentWithContent:indented title:@"缩进"];
        SHReaderBlock *first=indentDoc.blocks[0],*second=indentDoc.blocks[1],*quoteBlock=indentDoc.blocks[2];
        Check([first.text isEqual:@"默认段落"] && first.leadingWhitespace==2 && [second.text isEqual:@"第二段"],@"source indentation is removed once across whitespace and styled runs");
        Check([quoteBlock.text hasPrefix:@"　 "],@"quote whitespace is not changed by paragraph normalization");
        Check(first.plainRange.location==2,@"plain text offsets keep source-to-normalized bookmark mapping");
        SHNativeLayout *indentLayout=[[SHNativeLayout alloc] initWithDocument:indentDoc width:320 settings:settings imageSizes:@{}];
        CGFloat indent=0; CTParagraphStyleRef paragraph=(__bridge CTParagraphStyleRef)[Body(indentLayout,0).attributedText attribute:(__bridge NSString *)kCTParagraphStyleAttributeName atIndex:0 effectiveRange:NULL]; CTParagraphStyleGetValueForSpecifier(paragraph,kCTParagraphStyleSpecifierFirstLineHeadIndent,sizeof(indent),&indent);
        Check(indent==40,@"default first line indentation is exactly two font-size units");
        NSMutableDictionary *customIndent=[settings mutableCopy]; customIndent[@"indentCharacters"]=@3.25;
        SHNativeLayout *customLayout=[[SHNativeLayout alloc] initWithDocument:indentDoc width:320 settings:customIndent imageSizes:@{}]; paragraph=(__bridge CTParagraphStyleRef)[Body(customLayout,0).attributedText attribute:(__bridge NSString *)kCTParagraphStyleAttributeName atIndex:0 effectiveRange:NULL]; CTParagraphStyleGetValueForSpecifier(paragraph,kCTParagraphStyleSpecifierFirstLineHeadIndent,sizeof(indent),&indent);
        Check(indent==65,@"fractional custom character count reaches native paragraph layout");
        customIndent[@"indent"]=@NO; customLayout=[[SHNativeLayout alloc] initWithDocument:indentDoc width:320 settings:customIndent imageSizes:@{}]; paragraph=(__bridge CTParagraphStyleRef)[Body(customLayout,0).attributedText attribute:(__bridge NSString *)kCTParagraphStyleAttributeName atIndex:0 effectiveRange:NULL]; CTParagraphStyleGetValueForSpecifier(paragraph,kCTParagraphStyleSpecifierFirstLineHeadIndent,sizeof(indent),&indent);
        Check(indent==0,@"the indentation switch still disables custom indentation");
        NSMutableDictionary *relocated=[settings mutableCopy]; relocated[@"topMargin"]=@47; relocated[@"bottomMargin"]=@63; relocated[@"paragraphSpacing"]=@31;
        SHNativeLayout *reused=[[SHNativeLayout alloc] initWithDocument:longDoc width:320 settings:relocated imageSizes:@{} reusingLayout:original cancelled:nil];
        Check(reused.builtTextFrameCount==0 && reused.reusedTextFrameCount==original.builtTextFrameCount && Body(reused,20).textFrame==Body(original,20).textFrame,@"spacing and vertical margins reuse all Core Text frames");
        Check(Body(original,20).rect.origin.y==item.rect.origin.y && Body(reused,20).rect.origin.y!=item.rect.origin.y,@"reusing frames never mutates the layout being drawn");
        CheckVisibleCharacter(reused,anchor,[reused offsetForAnchor:anchor viewport:476],476);
        NSMutableDictionary *behavior=[settings mutableCopy]; behavior[@"autoSpeed"]=@55; behavior[@"keepAwake"]=@NO; behavior[@"foreground"]=@"#CAC7BF"; behavior[@"background"]=@"#191B1E"; behavior[@"readerTopStatus"]=@YES; behavior[@"readerBottomStatus"]=@NO; behavior[@"statusTime"]=@NO;
        Check([[SHNativeLayout geometryValues:settings] isEqual:[SHNativeLayout geometryValues:behavior]],@"behavior and theme changes do not trigger geometry reflow");
        Check([Body(original,0).attributedText attribute:(__bridge NSString *)kCTForegroundColorFromContextAttributeName atIndex:0 effectiveRange:NULL]!=nil,@"theme colors can redraw existing native text without typesetting");
        SHNativeLayout *newFont=[[SHNativeLayout alloc] initWithDocument:longDoc width:320 settings:changed imageSizes:@{} reusingLayout:original cancelled:nil];
        Check(newFont.reusedTextFrameCount==0 && newFont.builtTextFrameCount==original.builtTextFrameCount,@"font and line changes invalidate incompatible Core Text frames");
        __block NSUInteger cancelChecks=0; SHNativeLayout *cancelled=[[SHNativeLayout alloc] initWithDocument:longDoc width:320 settings:settings imageSizes:@{} reusingLayout:nil cancelled:^BOOL { return ++cancelChecks>5; }];
        Check(!cancelled && cancelChecks==6,@"superseded layouts stop between paragraph builds");
        // Draw the exact production layout to a standalone bitmap; no WebKit or UIKit involved.
        CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB(); CGContextRef context=CGBitmapContextCreate(NULL,640,1136,8,0,space,kCGImageAlphaPremultipliedLast); CGColorSpaceRelease(space);
        CGContextSetRGBFillColor(context,0.965,0.941,0.89,1); CGContextFillRect(context,CGRectMake(0,0,640,1136)); CGContextTranslateCTM(context,0,1136); CGContextScaleCTM(context,2,-2); CGContextSetRGBFillColor(context,0.18,0.18,0.17,1); [small drawTextInContext:context clip:CGRectMake(0,0,320,568)];
        unsigned char *pixels=CGBitmapContextGetData(context); size_t bytesPerRow=CGBitmapContextGetBytesPerRow(context); NSUInteger darkPixels=0;
        for (NSUInteger row=0;row<1136;row++) for (NSUInteger column=0;column<640;column++) if (pixels[row*bytesPerRow+column*4]<120) darkPixels++;
        Check(darkPixels>500,@"cached text draws visible glyphs with the current theme foreground color");
        CGImageRef image=CGBitmapContextCreateImage(context); NSURL *preview=[NSURL fileURLWithPath:[[NSString stringWithUTF8String:argv[1]] stringByAppendingPathComponent:@"NativeReaderPreview.png"]]; CGImageDestinationRef destination=CGImageDestinationCreateWithURL((__bridge CFURLRef)preview,CFSTR("public.png"),1,NULL); CGImageDestinationAddImage(destination,image,NULL); Check(CGImageDestinationFinalize(destination),@"production Core Text draws a native reading artifact"); CFRelease(destination); CGImageRelease(image); CGContextRelease(context);
        printf("PASS: %lu native reader checks\n",(unsigned long)checks);
    }
    return 0;
}
