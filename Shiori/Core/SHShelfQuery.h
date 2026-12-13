#import "SHModels.h"
@class SHStore;

typedef NS_ENUM(NSInteger, SHShelfSort) {
    SHShelfSortRecentRead = 0,
    SHShelfSortRecentAdded,
    SHShelfSortTitle,
    SHShelfSortAuthor,
    SHShelfSortUpdated
};

@interface SHShelfQuery : NSObject
+ (NSArray *)sortTitles;
+ (SHShelfSort)sortFromValue:(NSInteger)value;
+ (NSArray *)booksInStore:(SHStore *)store group:(NSString *)group query:(NSString *)query sort:(SHShelfSort)sort;
@end
