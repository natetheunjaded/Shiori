#import "SHReaderController.h"
#import "SHLibraryControllers.h"
#import "SHSettingsControllers.h"
#import "SHReaderSettings.h"
#import "SHClient.h"
#import "SHStore.h"
#import "SHNativeReaderView.h"
#import <QuartzCore/QuartzCore.h>
#import "SHReaderStatus.h"

@interface SHIllustrationController : UIViewController <UIScrollViewDelegate>
@property (nonatomic,strong) UIImage *image;
@property (nonatomic,strong) UIImageView *imageView;
@property (nonatomic,strong) UIScrollView *scroll;
@end
@implementation SHIllustrationController
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"插图"; self.view.backgroundColor=[UIColor blackColor]; self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(done)];
    self.scroll=[[UIScrollView alloc] initWithFrame:self.view.bounds]; self.scroll.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight; self.scroll.delegate=self; self.scroll.maximumZoomScale=4;
    self.imageView=[[UIImageView alloc] initWithImage:self.image]; self.imageView.contentMode=UIViewContentModeScaleAspectFit; [self.scroll addSubview:self.imageView]; [self.view addSubview:self.scroll];
}
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; if (self.scroll.zoomScale==1) { self.imageView.frame=self.scroll.bounds; self.scroll.contentSize=self.scroll.bounds.size; } }
- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView { return self.imageView; }
- (void)done { [self dismissViewControllerAnimated:YES completion:nil]; }
@end

@interface SHReaderController () <UIScrollViewDelegate>
@property (nonatomic,strong) SHBook *book;
@property (nonatomic,assign) NSUInteger index;
@property (nonatomic,strong) SHContent *content;
@property (nonatomic,strong) SHNativeReaderView *readingScroll;
@property (nonatomic,strong) UIView *bottomBar;
@property (nonatomic,strong) UIToolbar *toolbar;
@property (nonatomic,strong) UILabel *progressLabel;
@property (nonatomic,strong) UISlider *progressSlider;
@property (nonatomic,strong) UIActivityIndicatorView *spinner;
@property (nonatomic,strong) UIButton *retry;
@property (nonatomic,strong) NSTimer *saveTimer;
@property (nonatomic,strong) CADisplayLink *displayLink;
@property (nonatomic,assign) CFTimeInterval lastFrame;
@property (nonatomic,assign) BOOL chromeHidden;
@property (nonatomic,assign) BOOL ready;
@property (nonatomic,assign) BOOL visible;
@property (nonatomic,assign) BOOL automatic;
@property (nonatomic,assign) BOOL rendering;
@property (nonatomic,assign) NSUInteger generation;
@property (nonatomic,strong) NSDictionary *pendingAnchor;
@property (nonatomic,strong) NSDictionary *lastLocation;
@property (nonatomic,strong) UIBarButtonItem *autoButton;
@property (nonatomic,assign) BOOL chapterTransition;
@property (nonatomic,strong) NSDictionary *resizeAnchor;
@property (nonatomic,strong) UIView *topStatus;
@property (nonatomic,strong) UIView *bottomStatus;
@property (nonatomic,strong) UILabel *topClock;
@property (nonatomic,strong) UILabel *topChapter;
@property (nonatomic,strong) UILabel *topBattery;
@property (nonatomic,strong) UILabel *bottomPosition;
@property (nonatomic,strong) UILabel *bottomProgress;
@property (nonatomic,strong) NSDateFormatter *clockFormatter;
@property (nonatomic,assign) BOOL previousBatteryMonitoring;
@property (nonatomic,assign) BOOL systemBarVisible;
@property (nonatomic,assign) CGSize statusGeometry;
@property (nonatomic,copy) NSDictionary *statusValues;
@property (nonatomic,assign) NSInteger displayedMinute;
@property (nonatomic,copy) NSString *batteryCaption;
@end

@implementation SHReaderController
- (instancetype)initWithBook:(SHBook *)book chapter:(NSUInteger)index anchor:(NSDictionary *)anchor {
    if ((self=[super init])) {
        self.book=book; self.hidesBottomBarWhenPushed=YES;
        NSDictionary *progress=[[SHStore shared] progress:book.bookID];
        if (index==NSNotFound) {
            index=0; NSString *cid=progress[@"chapterID"];
            for (NSUInteger i=0;i<book.chapters.count;i++) if ([[book.chapters[i] chapterID] isEqual:cid]) { index=i; break; }
            self.pendingAnchor=progress[@"anchor"] ?: @{ @"ratio":progress[@"ratio"] ?: @0 };
        }
        self.index=MIN(index,book.chapters.count ? book.chapters.count-1 : 0);
        if (anchor) self.pendingAnchor=anchor;
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad]; self.edgesForExtendedLayout=UIRectEdgeNone; self.view.backgroundColor=SHColor([SHReaderSettings shared].backgroundHex);
    self.navigationItem.rightBarButtonItems=@[[[UIBarButtonItem alloc] initWithTitle:@"Aa" style:UIBarButtonItemStylePlain target:self action:@selector(settings)],[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(bookmark)]];
    self.bottomBar=[[UIView alloc] init]; self.bottomBar.backgroundColor=SHBackgroundColor();
    self.progressLabel=[[UILabel alloc] init]; self.progressLabel.font=[UIFont systemFontOfSize:11]; self.progressLabel.textColor=[UIColor grayColor]; self.progressLabel.textAlignment=NSTextAlignmentCenter;
    self.progressSlider=[[UISlider alloc] init]; self.progressSlider.accessibilityLabel=@"章节内进度"; [self.progressSlider addTarget:self action:@selector(seek:) forControlEvents:UIControlEventValueChanged];
    self.toolbar=[[UIToolbar alloc] init]; self.toolbar.tintColor=SHTintColor();
    UIBarButtonItem *previous=[[UIBarButtonItem alloc] initWithTitle:@"上一章" style:UIBarButtonItemStylePlain target:self action:@selector(previous)];
    UIBarButtonItem *catalogue=[[UIBarButtonItem alloc] initWithTitle:@"目录" style:UIBarButtonItemStylePlain target:self action:@selector(catalogue)];
    UIBarButtonItem *marks=[[UIBarButtonItem alloc] initWithTitle:@"书签" style:UIBarButtonItemStylePlain target:self action:@selector(bookmarks)];
    self.autoButton=[[UIBarButtonItem alloc] initWithTitle:@"自动" style:UIBarButtonItemStylePlain target:self action:@selector(toggleAuto)];
    UIBarButtonItem *next=[[UIBarButtonItem alloc] initWithTitle:@"下一章" style:UIBarButtonItemStylePlain target:self action:@selector(next)];
    UIBarButtonItem *space=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil]; self.toolbar.items=@[previous,space,catalogue,space,marks,space,self.autoButton,space,next];
    [self.bottomBar addSubview:self.progressLabel]; [self.bottomBar addSubview:self.progressSlider]; [self.bottomBar addSubview:self.toolbar]; [self.view addSubview:self.bottomBar];
    self.spinner=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray]; self.spinner.hidesWhenStopped=YES; [self.view addSubview:self.spinner];
    self.retry=[UIButton buttonWithType:UIButtonTypeSystem]; self.retry.titleLabel.numberOfLines=0; self.retry.titleLabel.textAlignment=NSTextAlignmentCenter; self.retry.hidden=YES; [self.retry addTarget:self action:@selector(loadChapter) forControlEvents:UIControlEventTouchUpInside]; [self.view addSubview:self.retry];
    self.readingScroll=[[SHNativeReaderView alloc] initWithFrame:self.view.bounds]; self.readingScroll.delegate=self; [self.view insertSubview:self.readingScroll atIndex:0];
    __weak SHReaderController *weakSelf=self;
    self.readingScroll.tapHandler=^(CGFloat x) { SHReaderController *s=weakSelf; CGFloat width=s.readingScroll.bounds.size.width; if ([[SHReaderSettings shared] number:@"tapPaging"] && (x<width*0.25 || x>width*0.75)) [s pageBy:x<width*0.25 ? -1 : 1]; else [s setChromeHidden:!s.chromeHidden]; };
    self.readingScroll.imageHandler=^(UIImage *image) { SHReaderController *s=weakSelf; [s stopAuto]; SHIllustrationController *viewer=[[SHIllustrationController alloc] init]; viewer.image=image; [s presentViewController:SHNavigation(viewer) animated:YES completion:nil]; };
    self.readingScroll.layoutHandler=^{ SHReaderController *s=weakSelf; if (!s) return; BOOL first=s.rendering; s.ready=YES; s.rendering=NO; s.readingScroll.userInteractionEnabled=YES; [s.spinner stopAnimating]; [s updateProgress]; if (first) [s saveProgress]; if (first && s.automatic && s.visible) [s startDisplayLink]; };
    self.topStatus=[[UIView alloc] init]; self.bottomStatus=[[UIView alloc] init]; self.topStatus.userInteractionEnabled=NO; self.bottomStatus.userInteractionEnabled=NO;
    NSMutableArray *statusLabels=[NSMutableArray array]; for (NSUInteger i=0;i<5;i++) { UILabel *label=[[UILabel alloc] init]; label.font=[UIFont systemFontOfSize:11]; label.lineBreakMode=NSLineBreakByTruncatingMiddle; [statusLabels addObject:label]; }
    self.topClock=statusLabels[0]; self.topChapter=statusLabels[1]; self.topBattery=statusLabels[2]; self.bottomPosition=statusLabels[3]; self.bottomProgress=statusLabels[4];
    self.topChapter.textAlignment=NSTextAlignmentCenter; self.topBattery.textAlignment=NSTextAlignmentRight; self.bottomProgress.textAlignment=NSTextAlignmentRight;
    for (UILabel *label in @[self.topClock,self.topChapter,self.topBattery]) [self.topStatus addSubview:label]; for (UILabel *label in @[self.bottomPosition,self.bottomProgress]) { label.adjustsFontSizeToFitWidth=YES; label.minimumScaleFactor=0.75; [self.bottomStatus addSubview:label]; }
    [self.view addSubview:self.topStatus]; [self.view addSubview:self.bottomStatus]; self.clockFormatter=[[NSDateFormatter alloc] init]; self.clockFormatter.dateFormat=@"HH:mm"; self.displayedMinute=-1;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateStatus) name:UIDeviceBatteryLevelDidChangeNotification object:nil]; [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateStatus) name:UIDeviceBatteryStateDidChangeNotification object:nil];
    [self applyStatusPreferences];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(settingsChanged) name:SHReaderSettingsDidChangeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(background) name:UIApplicationWillResignActiveNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(foreground) name:UIApplicationDidBecomeActiveNotification object:nil];
    [self loadChapter];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated]; self.visible=YES; [self.navigationController setToolbarHidden:YES animated:NO]; [self setChromeHidden:self.chromeHidden];
    self.navigationController.navigationBar.barStyle=[[SHReaderSettings shared] number:@"theme"]==3 ? UIBarStyleBlack : UIBarStyleDefault;
    [UIApplication sharedApplication].idleTimerDisabled=[[SHReaderSettings shared] number:@"keepAwake"]>0;
    self.previousBatteryMonitoring=[UIDevice currentDevice].batteryMonitoringEnabled; [UIDevice currentDevice].batteryMonitoringEnabled=YES; [self applyStatusPreferences];
    self.saveTimer=[NSTimer scheduledTimerWithTimeInterval:2 target:self selector:@selector(saveProgress) userInfo:nil repeats:YES];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated]; [self saveProgress]; self.visible=NO; [self.saveTimer invalidate]; self.saveTimer=nil; [self stopAuto];
    [UIApplication sharedApplication].idleTimerDisabled=NO; [self.navigationController setNavigationBarHidden:NO animated:NO]; self.navigationController.navigationBar.barStyle=UIBarStyleDefault;
    [UIDevice currentDevice].batteryMonitoringEnabled=self.previousBatteryMonitoring;
}
- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self]; [self.saveTimer invalidate]; [self.displayLink invalidate];
    self.readingScroll.delegate=nil;
}
- (BOOL)prefersStatusBarHidden { return self.chromeHidden && !self.systemBarVisible; }
- (UIStatusBarStyle)preferredStatusBarStyle { return [[SHReaderSettings shared] number:@"theme"]==3 ? UIStatusBarStyleLightContent : UIStatusBarStyleDefault; }
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews]; CGFloat width=self.view.bounds.size.width,height=self.view.bounds.size.height;
    CGFloat bottomInset=0,topInset=0;
    // Access the inset dynamically so the same binary still loads on iOS 7.
    SEL safeSelector=NSSelectorFromString(@"safeAreaInsets");
    if ([self.view respondsToSelector:safeSelector]) { UIEdgeInsets (*insets)(id,SEL)=(void *)[self.view methodForSelector:safeSelector]; UIEdgeInsets safe=insets(self.view,safeSelector); bottomInset=safe.bottom; if (self.chromeHidden) topInset=safe.top; }
    CGFloat barHeight=92+bottomInset; self.bottomBar.frame=CGRectMake(0,height-barHeight,width,barHeight);
    self.progressLabel.frame=CGRectMake(12,2,width-24,16); self.progressSlider.frame=CGRectMake(18,20,width-36,24); self.toolbar.frame=CGRectMake(0,48,width,44);
    CGFloat topHeight=[self.statusValues[@"readerTopStatus"] boolValue] ? 24 : 0,bottomHeight=[self.statusValues[@"readerBottomStatus"] boolValue] ? 24 : 0;
    CGFloat contentBottom=self.chromeHidden ? height-bottomInset : height-barHeight;
    if (!self.ready) self.statusGeometry=CGSizeMake(topHeight,bottomHeight);
    self.topStatus.frame=CGRectMake(0,topInset,width,topHeight); self.bottomStatus.frame=CGRectMake(0,contentBottom-bottomHeight,width,bottomHeight);
    CGFloat clockWidth=[self.statusValues[@"statusTime"] boolValue] ? 44 : 0,batteryWidth=[self.statusValues[@"statusBattery"] boolValue] ? 78 : 0;
    self.topClock.frame=CGRectMake(12,0,clockWidth,topHeight); self.topBattery.frame=CGRectMake(width-12-batteryWidth,0,batteryWidth,topHeight); self.topChapter.frame=CGRectMake(18+clockWidth,0,MAX(0,width-36-clockWidth-batteryWidth),topHeight);
    CGFloat positionWidth=MAX(90,width*0.40); self.bottomPosition.frame=CGRectMake(12,0,positionWidth,bottomHeight); self.bottomProgress.frame=CGRectMake(18+positionWidth,0,MAX(0,width-positionWidth-30),bottomHeight);
    CGRect readingFrame=CGRectMake(0,topInset+topHeight,width,MAX(0,contentBottom-bottomHeight-topInset-topHeight));
    self.readingScroll.frame=readingFrame; [self.readingScroll layoutIfNeeded];
    NSDictionary *resizeAnchor=self.resizeAnchor; self.resizeAnchor=nil;
    if (resizeAnchor && self.ready) [self restoreAnchor:resizeAnchor];
    self.spinner.center=CGPointMake(width/2,height/2); self.retry.frame=CGRectMake(24,height/2-60,width-48,120);
    [self.view bringSubviewToFront:self.bottomBar]; [self.view bringSubviewToFront:self.spinner]; [self.view bringSubviewToFront:self.retry];
    [self.view bringSubviewToFront:self.topStatus]; [self.view bringSubviewToFront:self.bottomStatus];
}
- (void)setChromeHidden:(BOOL)hidden {
    if (self.ready && _chromeHidden!=hidden) {
        __weak SHReaderController *w=self; [self capture:^(NSDictionary *location) { w.resizeAnchor=location[@"anchor"]; [w applyChromeHidden:hidden]; }]; return;
    }
    [self applyChromeHidden:hidden];
}
- (void)applyChromeHidden:(BOOL)hidden {
    _chromeHidden=hidden; self.bottomBar.hidden=hidden; [self.navigationController setNavigationBarHidden:hidden animated:NO]; [self setNeedsStatusBarAppearanceUpdate]; [self.view setNeedsLayout];
}
- (void)loadChapter {
    if (!self.book.chapters.count) { [self.retry setTitle:@"作品尚无目录，请返回详情刷新。" forState:UIControlStateNormal]; self.retry.hidden=NO; return; }
    [self.readingScroll cancelPendingLayout];
    self.ready=NO; self.rendering=NO; self.chapterTransition=NO; self.retry.hidden=YES; self.readingScroll.userInteractionEnabled=NO; [self.spinner startAnimating];
    NSUInteger generation=++self.generation; SHChapter *chapter=self.book.chapters[self.index]; self.title=chapter.title;
    __weak SHReaderController *w=self;
    [[SHClient shared] content:self.book chapter:chapter completion:^(SHContent *content,NSError *error) {
        SHReaderController *s=w; if (!s || generation!=s.generation) return;
        if (error) { [s.spinner stopAnimating]; [s stopAuto]; [s.retry setTitle:[NSString stringWithFormat:@"%@\n\n点击重试",error.localizedDescription] forState:UIControlStateNormal]; s.retry.hidden=NO; return; }
        s.content=content; [s render];
    }];
}
- (void)render {
    self.rendering=YES; self.ready=NO;
    self.view.backgroundColor=SHColor([SHReaderSettings shared].backgroundHex);
    [self.view setNeedsLayout]; [self.view layoutIfNeeded];
    SHReaderDocument *document=[SHReaderDocument documentWithContent:self.content title:[self.book.chapters[self.index] title]];
    [self.readingScroll displayDocument:document settings:[SHReaderSettings shared].renderValues anchor:self.pendingAnchor]; self.pendingAnchor=nil;
}
- (void)restoreAnchor:(NSDictionary *)anchor {
    [self.readingScroll restoreAnchor:anchor];
}
- (double)maxOffset { return MAX(0,self.readingScroll.contentSize.height-self.readingScroll.bounds.size.height); }
- (double)ratio { double max=[self maxOffset]; return max ? MIN(1,MAX(0,self.readingScroll.contentOffset.y/max)) : 0; }
- (void)capture:(void (^)(NSDictionary *location))completion {
    if (!self.ready || !self.content) { completion(self.lastLocation ?: @{}); return; }
    completion(self.readingScroll.location);
}
- (void)saveProgress {
    [self updateStatus];
    if (!self.ready || !self.book.chapters.count) return;
    SHChapter *chapter=self.book.chapters[self.index]; NSUInteger generation=self.generation; SHBook *book=self.book; __weak SHReaderController *w=self;
    [self capture:^(NSDictionary *location) {
        if (!location.count) return; NSMutableDictionary *progress=[location mutableCopy]; progress[@"chapterID"]=chapter.chapterID; progress[@"title"]=chapter.title; progress[@"updated"]=@([[NSDate date] timeIntervalSince1970]);
        [[SHStore shared] saveProgress:progress book:book]; if (w.generation==generation) w.lastLocation=location;
    }];
}
- (void)settingsChanged {
    [UIApplication sharedApplication].idleTimerDisabled=self.visible && [[SHReaderSettings shared] number:@"keepAwake"];
    [self applyStatusPreferences];
    if (!self.content || (!self.ready && !self.rendering)) return;
    self.view.backgroundColor=SHColor([SHReaderSettings shared].backgroundHex);
    self.navigationController.navigationBar.barStyle=[[SHReaderSettings shared] number:@"theme"]==3 ? UIBarStyleBlack : UIBarStyleDefault; [self setNeedsStatusBarAppearanceUpdate];
    [self.readingScroll applySettings:[SHReaderSettings shared].renderValues]; [self updateProgress];
}
- (void)updateProgress {
    if (!self.ready) return; double ratio=[self ratio];
    if (!self.progressSlider.tracking) self.progressSlider.value=ratio;
    self.progressLabel.text=[NSString stringWithFormat:@"%lu / %lu 章    本章 %.0f%%",(unsigned long)self.index+1,(unsigned long)self.book.chapters.count,ratio*100];
    [self updateStatus];
}
- (void)applyStatusPreferences {
    SHReaderSettings *s=[SHReaderSettings shared]; CGSize geometry=CGSizeMake([s number:@"readerTopStatus"] ? 24 : 0,[s number:@"readerBottomStatus"] ? 24 : 0); BOOL system=[s number:@"systemStatusBar"]>0;
    if (self.ready && (!CGSizeEqualToSize(geometry,self.statusGeometry) || system!=self.systemBarVisible)) self.resizeAnchor=self.readingScroll.location[@"anchor"];
    self.statusGeometry=geometry; self.systemBarVisible=system; self.topStatus.hidden=geometry.width==0; self.bottomStatus.hidden=geometry.height==0;
    self.statusValues=s.renderValues; self.displayedMinute=-1; self.batteryCaption=nil;
    UIColor *paper=SHColor(s.backgroundHex),*ink=[SHColor(s.foregroundHex) colorWithAlphaComponent:0.65]; self.topStatus.backgroundColor=paper; self.bottomStatus.backgroundColor=paper;
    for (UILabel *label in @[self.topClock,self.topChapter,self.topBattery,self.bottomPosition,self.bottomProgress]) label.textColor=ink;
    [self setNeedsStatusBarAppearanceUpdate]; [self.view setNeedsLayout]; [self updateStatus];
}
- (void)updateStatus {
    if (!self.topStatus || (self.topStatus.hidden && self.bottomStatus.hidden)) return; NSDictionary *s=self.statusValues; UIDevice *device=[UIDevice currentDevice];
    NSInteger minute=(NSInteger)floor([NSDate date].timeIntervalSince1970/60); if (minute!=self.displayedMinute) { self.displayedMinute=minute; self.topClock.text=[s[@"statusTime"] boolValue] ? [self.clockFormatter stringFromDate:[NSDate date]] : @""; }
    NSString *battery=[s[@"statusBattery"] boolValue] ? [SHReaderStatus batteryText:device.batteryLevel charging:device.batteryState==UIDeviceBatteryStateCharging || device.batteryState==UIDeviceBatteryStateFull] : @"";
    if (![battery isEqual:self.batteryCaption]) { self.batteryCaption=battery; self.topBattery.text=battery; }
    SHChapter *chapter=self.index<self.book.chapters.count ? self.book.chapters[self.index] : nil; self.topChapter.text=[s[@"statusChapterTitle"] boolValue] ? chapter.title : @"";
    NSString *position=[SHReaderStatus chapterPosition:self.index total:self.book.chapters.count];
    if ([s[@"statusPages"] boolValue]) position=[position stringByAppendingFormat:@" · %@",[SHReaderStatus pageTextForHeight:self.readingScroll.contentSize.height viewport:self.readingScroll.bounds.size.height offset:self.readingScroll.contentOffset.y]];
    self.bottomPosition.text=position; double ratio=[self ratio];
    self.bottomProgress.text=[SHReaderStatus progressText:ratio bookRatio:[SHReaderStatus bookProgress:self.index total:self.book.chapters.count chapterProgress:ratio] showChapter:[s[@"statusChapterProgress"] boolValue] showBook:[s[@"statusBookProgress"] boolValue]];
}
- (void)scrollViewDidScroll:(UIScrollView *)scrollView { [self updateProgress]; }
- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView { if (self.automatic) [self stopAuto]; }
- (void)seek:(UISlider *)slider { if (!self.ready) return; [self stopAuto]; self.readingScroll.contentOffset=CGPointMake(0,[self maxOffset]*slider.value); }
- (void)pageBy:(NSInteger)direction { if (!self.ready) return; [self stopAuto]; CGFloat y=self.readingScroll.contentOffset.y+direction*self.readingScroll.bounds.size.height*0.85; [self.readingScroll setContentOffset:CGPointMake(0,MAX(0,MIN([self maxOffset],y))) animated:YES]; }
- (void)previous { [self stopAuto]; if (self.index>0) [self go:self.index-1 anchor:nil]; }
- (void)next { [self stopAuto]; if (self.index+1<self.book.chapters.count) [self go:self.index+1 anchor:nil]; else SHMessage(@"已读到最后一章",@"这段故事暂时告一段落。"); }
- (void)go:(NSUInteger)index anchor:(NSDictionary *)anchor {
    if (index>=self.book.chapters.count || self.chapterTransition) return; self.chapterTransition=YES;
    __weak SHReaderController *w=self;
    [self capture:^(NSDictionary *location) {
        SHReaderController *s=w; if (!s) return;
        if (s.ready && location.count) {
            NSMutableDictionary *progress=[location mutableCopy]; SHChapter *chapter=s.book.chapters[s.index]; progress[@"chapterID"]=chapter.chapterID; progress[@"title"]=chapter.title; progress[@"updated"]=@([[NSDate date] timeIntervalSince1970]);
            [[SHStore shared] saveProgress:progress book:s.book];
        }
        s.pendingAnchor=anchor ?: @{@"ratio":@0}; s.index=index; s.lastLocation=nil; [s loadChapter];
    }];
}
- (void)catalogue {
    [self stopAuto]; [self saveProgress]; [self setChromeHidden:NO]; __weak SHReaderController *w=self;
    [self.navigationController pushViewController:[[SHCatalogueController alloc] initWithBook:self.book current:[self.book.chapters[self.index] chapterID] selection:^(NSUInteger index) { [w go:index anchor:nil]; }] animated:YES];
}
- (void)settings { [self stopAuto]; [self presentViewController:SHNavigation([[SHReaderSettingsController alloc] init]) animated:YES completion:nil]; }
- (void)bookmark {
    if (!self.ready) return; SHChapter *chapter=self.book.chapters[self.index]; SHBook *book=self.book;
    [self capture:^(NSDictionary *location) {
        if (!location.count) return; NSMutableDictionary *bookmark=[location mutableCopy]; bookmark[@"chapterID"]=chapter.chapterID; bookmark[@"title"]=chapter.title; bookmark[@"date"]=@([[NSDate date] timeIntervalSince1970]);
        [[SHStore shared] addBookmark:bookmark book:book]; SHMessage(@"已添加书签",SHString(location[@"excerpt"]));
    }];
}
- (void)bookmarks {
    [self stopAuto]; NSMutableArray *bookmarks=[[[SHStore shared] bookmarks:self.book.bookID] mutableCopy];
    if (!bookmarks.count) { SHMessage(@"还没有书签",@"点击右上角“＋”保存当前位置。"); return; }
    NSMutableArray *titles=[NSMutableArray array]; for (NSDictionary *b in bookmarks) [titles addObject:[NSString stringWithFormat:@"%@ · %.0f%%\n%@",b[@"title"],[b[@"ratio"] doubleValue]*100,SHString(b[@"excerpt"])]];
    __weak SHReaderController *w=self; [self setChromeHidden:NO];
    SHChoicesController *picker=[[SHChoicesController alloc] initWithTitle:@"书签" choices:titles selected:-1 selection:^(NSInteger i) {
        NSDictionary *bookmark=bookmarks[i];
        for (NSUInteger j=0;j<w.book.chapters.count;j++) if ([[w.book.chapters[j] chapterID] isEqual:bookmark[@"chapterID"]]) { [w go:j anchor:bookmark[@"anchor"] ?: @{@"ratio":bookmark[@"ratio"] ?: @0}]; break; }
    }];
    picker.deletion=^(NSInteger i) { [[SHStore shared] removeBookmark:i bookID:w.book.bookID]; [bookmarks removeObjectAtIndex:i]; };
    [self.navigationController pushViewController:picker animated:YES];
}
- (void)toggleAuto { if (self.automatic) [self stopAuto]; else if (self.ready) { self.automatic=YES; self.autoButton.title=@"暂停"; [self startDisplayLink]; } }
- (void)startDisplayLink { if (self.displayLink) return; self.lastFrame=0; self.displayLink=[CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)]; self.displayLink.frameInterval=2; [self.displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes]; }
- (void)stopAuto { self.automatic=NO; [self.displayLink invalidate]; self.displayLink=nil; self.autoButton.title=@"自动"; self.lastFrame=0; }
- (void)tick:(CADisplayLink *)link {
    if (!self.ready || !self.visible) { self.lastFrame=0; return; }
    if (self.chapterTransition) return;
    if (!self.lastFrame) { self.lastFrame=link.timestamp; return; } CFTimeInterval delta=MIN(0.1,link.timestamp-self.lastFrame); self.lastFrame=link.timestamp;
    CGFloat y=self.readingScroll.contentOffset.y+delta*[[SHReaderSettings shared] number:@"autoSpeed"];
    if (y>=[self maxOffset]) {
        if ([[SHReaderSettings shared] number:@"autoNext"] && self.index+1<self.book.chapters.count) [self go:self.index+1 anchor:nil]; else [self stopAuto];
    } else self.readingScroll.contentOffset=CGPointMake(0,y);
}
- (void)willRotateToInterfaceOrientation:(UIInterfaceOrientation)orientation duration:(NSTimeInterval)duration { [super willRotateToInterfaceOrientation:orientation duration:duration]; __weak SHReaderController *w=self; [self capture:^(NSDictionary *location) { w.resizeAnchor=location[@"anchor"]; }]; }
- (void)background { [self saveProgress]; [self stopAuto]; [UIApplication sharedApplication].idleTimerDisabled=NO; }
- (void)foreground { if (self.visible) [UIApplication sharedApplication].idleTimerDisabled=[[SHReaderSettings shared] number:@"keepAwake"]>0; }
@end
