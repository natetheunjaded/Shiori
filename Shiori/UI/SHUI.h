#import <UIKit/UIKit.h>
#import "SHModels.h"

UIColor *SHTintColor(void);
UIColor *SHBackgroundColor(void);
UIColor *SHColor(NSString *hex);
void SHMessage(NSString *title, NSString *message);
void SHShowError(NSError *error);
UIImage *SHIcon(NSString *name);
UINavigationController *SHNavigation(UIViewController *controller);
UITableViewCell *SHCell(UITableView *tableView, NSString *identifier, UITableViewCellStyle style);
void SHEmpty(UITableView *tableView, NSString *message);

@interface SHBookCell : UITableViewCell
- (void)configure:(SHBook *)book detail:(NSString *)detail;
@end

@interface SHChoicesController : UITableViewController
@property (nonatomic, copy) NSArray *choices;
@property (nonatomic, copy) void (^selection)(NSInteger index);
@property (nonatomic, copy) void (^deletion)(NSInteger index);
@property (nonatomic, assign) NSInteger selectedIndex;
- (instancetype)initWithTitle:(NSString *)title choices:(NSArray *)choices selected:(NSInteger)selected selection:(void (^)(NSInteger))selection;
@end
