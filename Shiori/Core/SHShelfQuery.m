#import "SHShelfQuery.h"
#import "SHStore.h"

@implementation SHShelfQuery
+ (NSArray *)sortTitles { return @[@"最近阅读",@"最近加入",@"书名",@"作者",@"最近更新"]; }
+ (SHShelfSort)sortFromValue:(NSInteger)value { return value>=SHShelfSortRecentRead && value<=SHShelfSortUpdated ? value : SHShelfSortRecentRead; }
+ (NSArray *)booksInStore:(SHStore *)store group:(NSString *)group query:(NSString *)query sort:(SHShelfSort)sort {
    NSArray *shelf=store.shelf,*history=store.history;
    NSMutableArray *rows=[NSMutableArray array]; NSMutableDictionary *historyRanks=[NSMutableDictionary dictionary];
    for (NSUInteger i=0;i<history.count;i++) historyRanks[history[i]]=@(i);
    NSArray *tokens=[SHTrim(query) componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    for (NSUInteger index=0;index<shelf.count;index++) {
        NSString *bookID=shelf[index]; SHBook *book=[store book:bookID]; if (!book) continue;
        if (group.length && ![group isEqual:@"全部"] && ![[store groupForBook:bookID] isEqual:group]) continue;
        NSString *haystack=[NSString stringWithFormat:@"%@\n%@\n%@",book.title,book.author,book.bookID]; BOOL matches=YES;
        for (NSString *token in tokens) if (token.length && [haystack rangeOfString:token options:NSCaseInsensitiveSearch|NSDiacriticInsensitiveSearch|NSWidthInsensitiveSearch].location==NSNotFound) { matches=NO; break; }
        if (!matches) continue;
        NSDictionary *progress=[store progress:bookID]; double readAt=[progress[@"updated"] doubleValue]; if (!isfinite(readAt) || readAt<0) readAt=0;
        NSNumber *historyRank=historyRanks[bookID];
        [rows addObject:@{@"book":book,@"index":@(index),@"read":@(progress!=nil || historyRank!=nil),@"readAt":@(readAt),@"historyRank":historyRank ?: @(NSUIntegerMax)}];
    }
    sort=[self sortFromValue:sort];
    [rows sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        SHBook *first=a[@"book"],*second=b[@"book"]; NSComparisonResult result=NSOrderedSame;
        if (sort==SHShelfSortRecentRead) {
            result=[b[@"read"] compare:a[@"read"]];
            if (result==NSOrderedSame) result=[b[@"readAt"] compare:a[@"readAt"]];
            if (result==NSOrderedSame) result=[a[@"historyRank"] compare:b[@"historyRank"]];
        } else if (sort==SHShelfSortTitle) result=[first.title localizedStandardCompare:second.title];
        else if (sort==SHShelfSortAuthor) {
            if (!first.author.length && second.author.length) result=NSOrderedDescending;
            else if (first.author.length && !second.author.length) result=NSOrderedAscending;
            else result=[first.author localizedStandardCompare:second.author];
            if (result==NSOrderedSame) result=[first.title localizedStandardCompare:second.title];
        } else if (sort==SHShelfSortUpdated) result=[second.updated compare:first.updated options:NSNumericSearch];
        // Use the underlying shelf order for ties and "recently added"; never mutate membership or saved order.
        return result==NSOrderedSame ? [a[@"index"] compare:b[@"index"]] : result;
    }];
    NSMutableArray *books=[NSMutableArray arrayWithCapacity:rows.count]; for (NSDictionary *row in rows) [books addObject:row[@"book"]]; return books;
}
@end
