#import "SHNativeReaderView.h"
#import "SHUI.h"
#import "SHClient.h"
#import "SHStore.h"
#import <QuartzCore/QuartzCore.h>
#import <ImageIO/ImageIO.h>
#import "SHLayoutScheduler.h"
#import "SHImagePolicy.h"

static UIImage *SHReaderImage(NSString *url) {
    NSData *data=[NSData dataWithContentsOfFile:[[SHStore shared] imagePath:url]];
    CGImageRef cg=[SHImagePolicy createImageFromData:data maximumPixelSize:1600];
    UIImage *image=cg ? [UIImage imageWithCGImage:cg] : nil; if (cg) CGImageRelease(cg); return image;
}

@interface SHReaderCanvas : UIView
@property (atomic,strong) SHNativeLayout *layout;
@property (atomic,strong) UIColor *paper;
@property (atomic,strong) UIColor *ink;
@property (nonatomic,strong) NSCache *images;
@end
@implementation SHReaderCanvas
+ (Class)layerClass { return [CATiledLayer class]; }
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        CATiledLayer *layer=(CATiledLayer *)self.layer; layer.tileSize=CGSizeMake(512,512); layer.levelsOfDetail=1; layer.levelsOfDetailBias=0;
        self.contentScaleFactor=[UIScreen mainScreen].scale; self.opaque=YES; self.images=[[NSCache alloc] init]; self.images.totalCostLimit=16*1024*1024;
    } return self;
}
- (void)drawRect:(CGRect)rect {
    CGContextRef context=UIGraphicsGetCurrentContext(); SHNativeLayout *layout=self.layout; UIColor *paper=self.paper ?: [UIColor whiteColor],*ink=self.ink ?: [UIColor darkGrayColor];
    CGContextSetFillColorWithColor(context,paper.CGColor); CGContextFillRect(context,rect); CGContextSetFillColorWithColor(context,ink.CGColor); [layout drawTextInContext:context clip:rect];
    for (SHNativeLayoutItem *item in layout.items) {
        if (![item.block.kind isEqual:@"image"] || !CGRectIntersectsRect(rect,item.rect)) continue;
        UIImage *image=[self.images objectForKey:item.block.imageURL];
        if (!image) { image=SHReaderImage(item.block.imageURL); if (image) [self.images setObject:image forKey:item.block.imageURL cost:(NSUInteger)(image.size.width*image.size.height*4)]; }
        if (image) {
            CGContextSaveGState(context); CGContextTranslateCTM(context,item.rect.origin.x,CGRectGetMaxY(item.rect)); CGContextScaleCTM(context,1,-1); CGContextDrawImage(context,CGRectMake(0,0,item.rect.size.width,item.rect.size.height),image.CGImage); CGContextRestoreGState(context);
        } else {
            CGContextSetStrokeColorWithColor(context,[ink colorWithAlphaComponent:0.2].CGColor); CGContextStrokeRect(context,CGRectInset(item.rect,1,1));
            [@"插图 · 点击加载或重试" drawInRect:CGRectInset(item.rect,16,16) withAttributes:@{NSFontAttributeName:[UIFont systemFontOfSize:13],NSForegroundColorAttributeName:ink}];
        }
    }
}
@end

@interface SHNativeReaderView () <UIGestureRecognizerDelegate>
@property (nonatomic,strong,readwrite) SHNativeLayout *nativeLayout;
@property (nonatomic,strong) SHReaderCanvas *canvas;
@property (nonatomic,strong) SHReaderDocument *document;
@property (nonatomic,copy) NSDictionary *settings;
@property (nonatomic,strong) NSMutableDictionary *imageSizes;
@property (nonatomic,assign) NSUInteger generation;
@property (nonatomic,assign) CGFloat laidOutWidth;
@property (nonatomic,copy) NSString *selectedText;
@property (nonatomic,strong) SHLayoutScheduler *scheduler;
@property (nonatomic,copy) NSDictionary *desiredAnchor;
@property (nonatomic,assign) CGFloat requestedWidth;
@property (nonatomic,assign) BOOL layoutPending;
@property (nonatomic,assign) BOOL applyingLayout;
@end
@implementation SHNativeReaderView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.alwaysBounceVertical=YES; self.canvas=[[SHReaderCanvas alloc] initWithFrame:CGRectZero]; [self addSubview:self.canvas]; self.imageSizes=[NSMutableDictionary dictionary]; self.scheduler=[[SHLayoutScheduler alloc] init];
        UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)]; tap.delegate=self; [self addGestureRecognizer:tap];
        UILongPressGestureRecognizer *copy=[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPress:)]; [self addGestureRecognizer:copy];
    } return self;
}
- (void)displayDocument:(SHReaderDocument *)document settings:(NSDictionary *)settings anchor:(NSDictionary *)anchor {
    [self cancelPendingLayout];
    self.generation++; self.document=document; self.settings=settings; [self.imageSizes removeAllObjects]; [self.canvas.images removeAllObjects];
    self.nativeLayout=nil; self.canvas.layout=nil; self.contentSize=self.bounds.size; [self setPaper:settings];
    for (NSString *url in document.imageURLs) [self readSize:url];
    [self rebuild:anchor]; [self loadImages:document.imageURLs index:0 generation:self.generation];
}
- (void)readSize:(NSString *)url {
    CGImageSourceRef source=CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:[[SHStore shared] imagePath:url]],NULL);
    if (!source) return;
    NSDictionary *properties=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source,0,NULL)); CFRelease(source);
    double w=[properties[(id)kCGImagePropertyPixelWidth] doubleValue],h=[properties[(id)kCGImagePropertyPixelHeight] doubleValue]; NSInteger orientation=[properties[(id)kCGImagePropertyOrientation] integerValue];
    if (orientation>=5 && orientation<=8) { double swap=w; w=h; h=swap; }
    if (w>0 && h>0) self.imageSizes[url]=@{@"width":@(w),@"height":@(h)};
}
- (void)loadImages:(NSArray *)images index:(NSUInteger)index generation:(NSUInteger)generation {
    if (index>=images.count || generation!=self.generation) return;
    NSString *url=images[index]; __weak SHNativeReaderView *weakSelf=self;
    [[SHClient shared] image:url completion:^(NSData *data,NSError *error) {
        SHNativeReaderView *s=weakSelf; if (!s || generation!=s.generation) return;
        if (data) { NSDictionary *anchor=[s.nativeLayout anchorAtOffset:s.contentOffset.y viewport:s.bounds.size.height]; NSDictionary *old=s.imageSizes[url]; [s readSize:url]; [s.canvas.images removeObjectForKey:url]; if (![old isEqual:s.imageSizes[url]]) [s rebuild:anchor]; else [s.canvas setNeedsDisplay]; }
        dispatch_async(dispatch_get_main_queue(),^{ [s loadImages:images index:index+1 generation:generation]; });
    }];
}
- (void)setPaper:(NSDictionary *)settings {
    UIColor *paper=SHColor(settings[@"background"] ?: @"#F6F0E3"),*ink=SHColor(settings[@"foreground"] ?: @"#302F2B");
    BOOL changed=![self.canvas.paper isEqual:paper] || ![self.canvas.ink isEqual:ink]; self.canvas.paper=paper; self.canvas.ink=ink; self.backgroundColor=paper; if (changed) [self.canvas setNeedsDisplay];
}
- (void)applySettings:(NSDictionary *)settings {
    NSDictionary *old=[SHNativeLayout geometryValues:self.settings],*current=[SHNativeLayout geometryValues:settings];
    NSDictionary *anchor=self.layoutPending ? self.desiredAnchor : [self.nativeLayout anchorAtOffset:self.contentOffset.y viewport:self.bounds.size.height];
    self.settings=settings; [self setPaper:settings];
    if ([old isEqual:current]) return;
    [self rebuild:anchor];
}
- (void)rebuild:(NSDictionary *)anchor {
    if (!self.document || self.bounds.size.width<1) return;
    if (!self.layoutPending) self.desiredAnchor=anchor ?: @{@"version":@3,@"ratio":@0};
    self.layoutPending=YES; self.requestedWidth=self.bounds.size.width;
    NSDictionary *settings=[self.settings copy]; NSUInteger generation=self.generation; __weak SHNativeReaderView *weakSelf=self;
    [self.scheduler requestDocument:self.document width:self.requestedWidth settings:settings imageSizes:self.imageSizes previous:self.nativeLayout completion:^(SHNativeLayout *layout) {
        SHNativeReaderView *s=weakSelf; if (!s || s.generation!=generation) return;
        NSDictionary *position=s.desiredAnchor; s.applyingLayout=YES; s.nativeLayout=layout; s.laidOutWidth=layout.width;
        s.canvas.layout=layout; s.canvas.frame=CGRectMake(0,0,layout.width,layout.height); s.contentSize=CGSizeMake(layout.width,layout.height);
        s.layoutPending=NO; s.desiredAnchor=nil; [s restoreAnchor:position]; s.applyingLayout=NO; [s.canvas setNeedsDisplay];
        s.canvas.isAccessibilityElement=YES; s.canvas.accessibilityLabel=[NSString stringWithFormat:@"%@。%@",s.document.title,[layout excerptAtOffset:s.contentOffset.y]];
        if (s.layoutHandler) s.layoutHandler();
    }];
}
- (void)layoutSubviews { [super layoutSubviews]; if (self.document && fabs((self.layoutPending ? self.requestedWidth : self.laidOutWidth)-self.bounds.size.width)>0.5) { NSDictionary *anchor=[self.nativeLayout anchorAtOffset:self.contentOffset.y viewport:self.bounds.size.height]; [self rebuild:anchor]; } }
- (NSDictionary *)location {
    NSDictionary *anchor=(self.layoutPending ? self.desiredAnchor : [self.nativeLayout anchorAtOffset:self.contentOffset.y viewport:self.bounds.size.height]) ?: @{@"version":@3,@"ratio":@0};
    return @{@"anchor":anchor,@"ratio":anchor[@"ratio"] ?: @0,@"excerpt":[self.nativeLayout excerptAtOffset:self.contentOffset.y] ?: @""};
}
- (void)restoreAnchor:(NSDictionary *)anchor { if (self.layoutPending) { self.desiredAnchor=anchor; return; } self.contentOffset=CGPointMake(0,[self.nativeLayout offsetForAnchor:anchor ?: @{@"ratio":@0} viewport:self.bounds.size.height]); }
- (void)setContentOffset:(CGPoint)contentOffset {
    [super setContentOffset:contentOffset];
    if (self.layoutPending && !self.applyingLayout && self.nativeLayout) self.desiredAnchor=[self.nativeLayout anchorAtOffset:self.contentOffset.y viewport:self.bounds.size.height];
}
- (void)dealloc { [self.scheduler cancel]; }
- (void)cancelPendingLayout { [self.scheduler cancel]; self.generation++; self.document=nil; self.layoutPending=NO; self.desiredAnchor=nil; }
- (void)tap:(UITapGestureRecognizer *)tap {
    if ([UIMenuController sharedMenuController].menuVisible) { [[UIMenuController sharedMenuController] setMenuVisible:NO animated:YES]; return; }
    CGPoint point=[tap locationInView:self.canvas];
    for (SHNativeLayoutItem *item in self.nativeLayout.items) if ([item.block.kind isEqual:@"image"] && CGRectContainsPoint(item.rect,point)) {
        UIImage *image=SHReaderImage(item.block.imageURL);
        if (image) { if (self.imageHandler) self.imageHandler(image); }
        else [self loadImages:@[item.block.imageURL] index:0 generation:self.generation];
        return;
    }
    if (self.tapHandler) self.tapHandler([tap locationInView:self].x);
}
- (BOOL)canBecomeFirstResponder { return YES; }
- (BOOL)canPerformAction:(SEL)action withSender:(id)sender { return action==@selector(copy:) && self.selectedText.length>0; }
- (void)copy:(id)sender { [UIPasteboard generalPasteboard].string=self.selectedText; }
- (void)longPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state!=UIGestureRecognizerStateBegan) return; CGPoint point=[gesture locationInView:self.canvas];
    for (SHNativeLayoutItem *item in self.nativeLayout.items) if (CGRectContainsPoint(item.rect,point) && ![item.block.kind isEqual:@"image"]) {
        self.selectedText=item.block.text; [self becomeFirstResponder]; UIMenuController *menu=[UIMenuController sharedMenuController]; [menu setTargetRect:CGRectMake(point.x,point.y,1,1) inView:self.canvas]; [menu setMenuVisible:YES animated:YES]; break;
    }
}
@end
