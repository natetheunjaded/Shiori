#import "SHCatalogue.h"

@implementation SHCatalogue
+ (NSString *)currentChapterForBook:(SHBook *)book explicitChapter:(NSString *)chapterID progress:(NSDictionary *)progress {
    for (NSString *candidate in @[chapterID ?: @"",SHString(progress[@"chapterID"])]) {
        if (!candidate.length) continue;
        for (SHChapter *chapter in book.chapters) if ([chapter.chapterID isEqual:candidate]) return candidate;
    }
    return nil;
}
+ (NSArray *)sectionsForBook:(SHBook *)book query:(NSString *)query {
    NSMutableArray *sections=[NSMutableArray array]; NSString *lastVolume=nil; query=SHTrim(query);
    for (SHChapter *chapter in book.chapters) {
        if (query.length && [chapter.title rangeOfString:query options:NSCaseInsensitiveSearch].location==NSNotFound && [chapter.volumeTitle rangeOfString:query options:NSCaseInsensitiveSearch].location==NSNotFound) continue;
        NSString *volume=[NSString stringWithFormat:@"%ld/%@/%@",(long)chapter.volumeIndex,chapter.volumeID ?: @"",chapter.volumeTitle ?: @""];
        if (![volume isEqual:lastVolume]) { [sections addObject:[NSMutableArray array]]; lastVolume=volume; }
        [[sections lastObject] addObject:chapter];
    }
    return sections;
}
+ (NSIndexPath *)indexPathForChapter:(NSString *)chapterID sections:(NSArray *)sections {
    if (!chapterID.length) return nil;
    for (NSUInteger section=0;section<sections.count;section++) {
        NSArray *chapters=sections[section];
        for (NSUInteger row=0;row<chapters.count;row++) if ([[chapters[row] chapterID] isEqual:chapterID]) { NSUInteger indexes[]={section,row}; return [NSIndexPath indexPathWithIndexes:indexes length:2]; }
    }
    return nil;
}
@end
