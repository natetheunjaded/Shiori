#import "SHModels.h"

@interface SHCatalogue : NSObject
+ (NSString *)currentChapterForBook:(SHBook *)book explicitChapter:(NSString *)chapterID progress:(NSDictionary *)progress;
+ (NSArray *)sectionsForBook:(SHBook *)book query:(NSString *)query;
+ (NSIndexPath *)indexPathForChapter:(NSString *)chapterID sections:(NSArray *)sections;
@end
