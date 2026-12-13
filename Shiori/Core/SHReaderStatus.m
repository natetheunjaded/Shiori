#import "SHReaderStatus.h"

static double SHStatusRatio(double ratio) { return isfinite(ratio) ? MIN(1,MAX(0,ratio)) : 0; }
@implementation SHReaderStatus
+ (NSString *)batteryText:(double)level charging:(BOOL)charging { return level<0 || !isfinite(level) ? @"电量 --" : [NSString stringWithFormat:@"%@%.0f%%",charging ? @"充电 " : @"电量 ",SHStatusRatio(level)*100]; }
+ (NSString *)chapterPosition:(NSUInteger)index total:(NSUInteger)total { return total ? [NSString stringWithFormat:@"%lu / %lu 章",(unsigned long)(MIN(index,total-1)+1),(unsigned long)total] : @"暂无章节"; }
+ (double)bookProgress:(NSUInteger)index total:(NSUInteger)total chapterProgress:(double)ratio { return total ? MIN(1,(MIN(index,total-1)+SHStatusRatio(ratio))/(double)total) : 0; }
+ (NSString *)pageTextForHeight:(double)height viewport:(double)viewport offset:(double)offset {
    if (!isfinite(height) || !isfinite(viewport) || viewport<=0) return @"1 / 1 屏";
    NSUInteger pages=MAX(1,(NSUInteger)ceil(MAX(0,height)/viewport)); double maximum=MAX(0,height-viewport); offset=isfinite(offset) ? MAX(0,MIN(maximum,offset)) : 0;
    NSUInteger page=offset>=maximum-0.5 ? pages : MIN(pages,(NSUInteger)floor(offset/viewport)+1);
    return [NSString stringWithFormat:@"%lu / %lu 屏",(unsigned long)page,(unsigned long)pages];
}
+ (NSString *)progressText:(double)chapterRatio bookRatio:(double)bookRatio showChapter:(BOOL)chapter showBook:(BOOL)book {
    NSMutableArray *parts=[NSMutableArray array]; if (chapter) [parts addObject:[NSString stringWithFormat:@"本章 %.0f%%",SHStatusRatio(chapterRatio)*100]];
    if (book) [parts addObject:[NSString stringWithFormat:@"全书约 %.1f%%",SHStatusRatio(bookRatio)*100]]; return [parts componentsJoinedByString:@" · "];
}
@end
