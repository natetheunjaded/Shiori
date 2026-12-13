#import "SHModels.h"

@interface SHReaderStatus : NSObject
+ (NSString *)batteryText:(double)level charging:(BOOL)charging;
+ (NSString *)chapterPosition:(NSUInteger)index total:(NSUInteger)total;
+ (double)bookProgress:(NSUInteger)index total:(NSUInteger)total chapterProgress:(double)ratio;
+ (NSString *)pageTextForHeight:(double)height viewport:(double)viewport offset:(double)offset;
+ (NSString *)progressText:(double)chapterRatio bookRatio:(double)bookRatio showChapter:(BOOL)chapter showBook:(BOOL)book;
@end
