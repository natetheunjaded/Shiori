#import "SHUI.h"

@interface SHShelfController : UITableViewController
- (instancetype)initWithHistory:(BOOL)history;
@end
@interface SHDiscoverController : UITableViewController
@end
@interface SHSearchController : UITableViewController
@end
@interface SHResultsController : UITableViewController
- (instancetype)initWithTitle:(NSString *)title kind:(NSString *)kind value:(NSString *)value;
@end
@interface SHDetailController : UITableViewController
- (instancetype)initWithBook:(SHBook *)book;
@end
@interface SHCatalogueController : UITableViewController
- (instancetype)initWithBook:(SHBook *)book current:(NSString *)chapterID selection:(void (^)(NSUInteger index))selection;
@end
