#import "SHUI.h"
#import "SHClient.h"
#import <QuartzCore/QuartzCore.h>
#import "SHImagePolicy.h"

UIColor *SHColor(NSString *hex) { unsigned int rgb = 0; [[NSScanner scannerWithString:[hex stringByReplacingOccurrencesOfString:@"#" withString:@""]] scanHexInt:&rgb]; return [UIColor colorWithRed:((rgb >> 16) & 255)/255.0 green:((rgb >> 8) & 255)/255.0 blue:(rgb & 255)/255.0 alpha:1]; }
UIColor *SHTintColor(void) { return SHColor(@"#257A75"); }
UIColor *SHBackgroundColor(void) { return SHColor(@"#F7F7F3"); }
void SHMessage(NSString *title, NSString *message) { [[[UIAlertView alloc] initWithTitle:title message:message delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil] show]; }
void SHShowError(NSError *error) { if (error) SHMessage(@"暂时无法完成", error.localizedDescription); }
UINavigationController *SHNavigation(UIViewController *controller) { UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:controller]; nav.navigationBar.tintColor = SHTintColor(); return nav; }
UITableViewCell *SHCell(UITableView *tableView, NSString *identifier, UITableViewCellStyle style) { return [tableView dequeueReusableCellWithIdentifier:identifier] ?: [[UITableViewCell alloc] initWithStyle:style reuseIdentifier:identifier]; }
void SHEmpty(UITableView *tableView, NSString *message) {
    if (!message.length) { tableView.backgroundView = nil; return; }
    UILabel *label = [[UILabel alloc] initWithFrame:tableView.bounds]; label.text = message; label.textAlignment = NSTextAlignmentCenter; label.numberOfLines = 0;
    label.font = [UIFont systemFontOfSize:16]; label.textColor = [UIColor grayColor]; label.accessibilityLabel = message; tableView.backgroundView = label;
}
UIImage *SHIcon(NSString *name) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(26,26), NO, 0); CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextSetStrokeColorWithColor(c, [UIColor blackColor].CGColor); CGContextSetLineWidth(c,1.6); CGContextSetLineCap(c,kCGLineCapRound); CGContextSetLineJoin(c,kCGLineJoinRound);
    if ([name isEqual:@"shelf"]) {
        CGContextStrokeRect(c,CGRectMake(3,4,5,18)); CGContextStrokeRect(c,CGRectMake(11,4,5,18));
        CGContextMoveToPoint(c,20,5); CGContextAddLineToPoint(c,24,21); CGContextMoveToPoint(c,2,23); CGContextAddLineToPoint(c,25,23); CGContextStrokePath(c);
    } else if ([name isEqual:@"discover"]) {
        CGContextStrokeEllipseInRect(c,CGRectMake(2,2,22,22)); CGContextMoveToPoint(c,17,8); CGContextAddLineToPoint(c,15,15); CGContextAddLineToPoint(c,8,18); CGContextAddLineToPoint(c,11,11); CGContextClosePath(c); CGContextStrokePath(c);
    } else if ([name isEqual:@"search"]) {
        CGContextStrokeEllipseInRect(c,CGRectMake(3,2,16,16)); CGContextMoveToPoint(c,17,17); CGContextAddLineToPoint(c,24,24); CGContextStrokePath(c);
    } else {
        for (NSInteger i=0;i<3;i++) { CGContextSetFillColorWithColor(c,[UIColor blackColor].CGColor); CGContextFillEllipseInRect(c,CGRectMake(3+i*9,11,3,3)); }
    }
    UIImage *image = UIGraphicsGetImageFromCurrentImageContext(); UIGraphicsEndImageContext(); return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

@interface SHBookCell ()
@property (nonatomic, strong) UIImageView *cover;
@property (nonatomic, strong) UILabel *initial;
@property (nonatomic, strong) UILabel *bookTitle;
@property (nonatomic, strong) UILabel *author;
@property (nonatomic, strong) UILabel *meta;
@property (nonatomic, copy) NSString *representedID;
@property (nonatomic, copy) NSString *representedCover;
@end
@implementation SHBookCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if ((self = [super initWithStyle:style reuseIdentifier:identifier])) {
        self.cover = [[UIImageView alloc] init]; self.cover.contentMode = UIViewContentModeScaleAspectFill; self.cover.clipsToBounds = YES; self.cover.layer.cornerRadius = 3;
        self.initial = [[UILabel alloc] init]; self.initial.textAlignment = NSTextAlignmentCenter; self.initial.font = [UIFont fontWithName:@"STSong" size:23] ?: [UIFont systemFontOfSize:23]; self.initial.textColor = [UIColor whiteColor];
        self.bookTitle = [[UILabel alloc] init]; self.bookTitle.font = [UIFont systemFontOfSize:16]; self.bookTitle.numberOfLines = 2;
        self.author = [[UILabel alloc] init]; self.author.font = [UIFont systemFontOfSize:12]; self.author.textColor = [UIColor grayColor];
        self.meta = [[UILabel alloc] init]; self.meta.font = [UIFont systemFontOfSize:12]; self.meta.textColor = SHTintColor();
        for (UIView *view in @[self.cover,self.initial,self.bookTitle,self.author,self.meta]) [self.contentView addSubview:view];
        self.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat w = self.contentView.bounds.size.width;
    self.cover.frame = CGRectMake(16,12,52,74); self.initial.frame = self.cover.frame;
    self.bookTitle.frame = CGRectMake(82,12,w-94,42); self.author.frame = CGRectMake(82,58,w-94,16); self.meta.frame = CGRectMake(82,78,w-94,16);
}
- (void)configure:(SHBook *)book detail:(NSString *)detail {
    self.representedID = book.bookID; self.cover.image = nil; self.initial.hidden = NO;
    NSArray *colors = @[@"#557C86",@"#AA886A",@"#7F8C6C",@"#81728F"];
    self.cover.backgroundColor = SHColor(colors[book.bookID.hash % colors.count]); self.initial.text = book.title.length ? [book.title substringToIndex:1] : @"栞";
    self.bookTitle.text = book.title; self.author.text = book.author.length ? book.author : @"轻小说文库";
    self.meta.text = detail.length ? detail : [@[book.status ?: @"", book.animated ? @"已动画化" : @""] componentsJoinedByString:@"  "];
    self.accessibilityLabel = [NSString stringWithFormat:@"%@，%@，%@",book.title,self.author.text,self.meta.text];
    if (book.coverURL.length) {
        self.representedCover=book.coverURL; NSString *cover=book.coverURL;
        __weak SHBookCell *weakSelf = self; NSString *bid = book.bookID;
        [[SHClient shared] image:book.coverURL completion:^(NSData *data, NSError *error) {
            SHBookCell *cell = weakSelf; if (![cell.representedID isEqual:bid] || ![cell.representedCover isEqual:cover] || !data) return;
            CGImageRef image=[SHImagePolicy createImageFromData:data maximumPixelSize:256]; cell.cover.image=image ? [UIImage imageWithCGImage:image] : [UIImage imageWithData:data]; if (image) CGImageRelease(image); cell.initial.hidden = cell.cover.image != nil;
        }];
    } else self.representedCover=nil;
}
@end

@implementation SHChoicesController
- (instancetype)initWithTitle:(NSString *)title choices:(NSArray *)choices selected:(NSInteger)selected selection:(void (^)(NSInteger))selection {
    if ((self = [super initWithStyle:UITableViewStyleGrouped])) { self.title = title; self.choices = choices; self.selectedIndex = selected; self.selection = selection; } return self;
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.choices.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = SHCell(tableView,@"choice",UITableViewCellStyleDefault); cell.textLabel.text = self.choices[indexPath.row]; cell.textLabel.numberOfLines = 2;
    cell.accessoryType = indexPath.row == self.selectedIndex ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone; return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath { void (^selection)(NSInteger) = self.selection; [self.navigationController popViewControllerAnimated:NO]; if (selection) selection(indexPath.row); }
- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath { return self.deletion!=nil; }
- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (!self.deletion) return; self.deletion(indexPath.row); NSMutableArray *choices=[self.choices mutableCopy]; [choices removeObjectAtIndex:indexPath.row]; self.choices=choices; [tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
}
@end
