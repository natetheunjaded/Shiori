#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import "SHModels.h"
#import "SHHTMLParser.h"
#import "SHStore.h"

static NSUInteger checks=0;
static void Check(BOOL condition, NSString *message) { checks++; if (!condition) { NSLog(@"FAIL: %@",message); exit(1); } }
static id JSON(NSString *value) { return [NSJSONSerialization JSONObjectWithData:[value dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL]; }

int main(int argc,const char *argv[]) {
    @autoreleasepool {
        Check(argc==2,@"external test directory required");
        NSString *root=[NSString stringWithUTF8String:argv[1]];
        NSString *phrase=@"轻小说 文学少女 & +";
        NSData *gbk=[phrase dataUsingEncoding:CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000)];
        Check([[SHHTMLParser decodeData:gbk] isEqual:phrase],@"GB18030 round-trip");
        Check([[SHHTMLParser GBKQuery:@"轻小说 a&+"] isEqual:@"%C7%E1%D0%A1%CB%B5%20a%26%2B"],@"GBK query bytes, percent encoding and ampersands");
        Check([SHHTMLEscape(@"<script>\"&'") isEqual:@"&lt;script&gt;&quot;&amp;&#39;"],@"HTML escaping");
        Check(![SHDiskKey(@"../../outside") containsString:@"/"],@"disk keys cannot traverse directories");

        NSURL *site=[NSURL URLWithString:@"https://www.wenku8.net"];
        NSString *list=@"<table class='grid'><tr><td><div><a href='/book/1234.htm' title='测试作品'><img src='/a.jpg'></a><a href='/book/1234.htm'>测试作品</a><p>作者:作者甲/分类:文库</p></div></td></tr></table><em id='pagestats'>2/8</em>";
        SHPage *page=[SHHTMLParser bookList:list page:2 baseURL:site];
        Check(page.books.count==1 && page.page==2 && page.pages==8,@"list deduplication and page totals");
        Check([[(SHBook *)page.books[0] coverURL] isEqual:@"https://www.wenku8.net/a.jpg"],@"relative cover URL");
        SHPage *empty=[SHHTMLParser bookList:@"<html>No results</html>" page:1 baseURL:site];
        Check(!empty.books.count && empty.pages==1,@"empty lists stop pagination");
        NSString *catalogue=@"<table class='css'><tr><td class='vcss' vid='11'>第一卷</td></tr><tr><td class='ccss'><a href='https://www.wenku8.net/read.php?aid=1234&amp;cid=20'>序章</a></td><td class='ccss'><a href='21.htm'>第一章</a></td></tr><tr><td class='vcss' vid='12'>第二卷</td></tr><tr><td class='ccss'><a href='22.htm'>续章</a></td></tr></table>";
        NSArray *chapters=[SHHTMLParser catalogue:catalogue];
        Check(chapters.count==3,@"relative and query-string catalogue links");
        SHChapter *last=chapters[2]; Check(last.volumeIndex==2 && last.chapterIndex==1 && [last.volumeID isEqual:@"12"],@"volume and chapter API ordinals are one-based");
        SHContent *content=[SHHTMLParser chapterContent:@"<div id='content'>第一段<br><br>第二段<script>bad()</script><ul>watermark</ul><p onclick='bad()'><ruby>字<rt>zi</rt></ruby><img src='/test.jpg' onerror='bad()'><img src='javascript:bad()'></p></div>" baseURL:site];
        Check(content.imageURLs.count==1 && !content.offlineComplete,@"only HTTP(S) illustrations accepted");
        Check([content.html rangeOfString:@"script"].location==NSNotFound && [content.html rangeOfString:@"onclick"].location==NSNotFound && [content.text rangeOfString:@"watermark"].location==NSNotFound,@"scripts, event handlers and watermark blocks removed");
        Check([content.html rangeOfString:@"<ruby>"].location!=NSNotFound && [content.text rangeOfString:@"第一段\n\n第二段"].location!=NSNotFound,@"ruby preserved and paragraph breaks retained");
        Check([SHHTMLParser chapterContent:@"<html>login</html>" baseURL:site]==nil,@"login pages never cached as chapter content");
        Check([SHHTMLParser chapterContent:@"<div id='content'><form><input type='password'>请登录</form></div>" baseURL:site]==nil,@"login forms inside content rejected");

        NSDictionary *api=JSON(@"{\"index\":{\"title\":\"测试\",\"author\":\"作者\",\"volumeList\":[{\"title\":\"第一卷\",\"vid\":99,\"chapterList\":[{\"title\":\"序\",\"cid\":123}]}]}}");
        SHBook *book=[SHHTMLParser APIIndex:api bookID:@"321"];
        Check(book.chapters.count==1 && [[book.chapters[0] chapterID] isEqual:@"123"],@"wenku8-api index contract");
        SHContent *apiContent=[SHHTMLParser APIContent:JSON(@"{\"chapter\":{\"content\":\"A < B\\n第二行\",\"urls\":[\"https://pic.wenku8.com/a.jpg\"]}}") baseURL:site];
        Check([apiContent.html rangeOfString:@"A &lt; B"].location!=NSNotFound && apiContent.imageURLs.count==1,@"API content escaped and illustrations normalized");
        Check([SHHTMLParser APIIndex:@{@"index":[NSNull null]} bookID:@"321"]==nil,@"malformed API index rejected");

        SHStore *store=[[SHStore alloc] initWithRootPath:[root stringByAppendingPathComponent:@"library-a"]];
        [store addToShelf:book]; [store addToShelf:book]; Check(store.shelf.count==1,@"shelf idempotency");
        [store setGroup:@"在读" forBooks:@[book.bookID]]; Check([[store groupForBook:book.bookID] isEqual:@"在读"],@"local group membership");
        NSDictionary *progress=@{@"chapterID":@"123",@"title":@"序",@"ratio":@0.37,@"anchor":@{@"block":@4,@"fraction":@0.2}};
        [store saveProgress:progress book:book]; [store addBookmark:progress book:book];
        Check([store saveContent:apiContent book:book.bookID chapter:@"123"],@"content atomic write");
        SHStore *reopened=[[SHStore alloc] initWithRootPath:store.rootPath];
        Check([[reopened progress:book.bookID][@"ratio"] doubleValue]==0.37 && [reopened bookmarks:book.bookID].count==1,@"progress and bookmarks survive reopening");
        Check([reopened contentForBook:book.bookID chapter:@"123"].imageURLs.count==1,@"cached content survives reopening");
        NSError *error; NSURL *backup=[NSURL fileURLWithPath:[root stringByAppendingPathComponent:@"backup.json"]];
        Check([store exportBackupToURL:backup error:&error],@"backup export");
        SHStore *restored=[[SHStore alloc] initWithRootPath:[root stringByAppendingPathComponent:@"library-b"]];
        Check([restored importBackup:backup error:&error] && [[restored book:@"321"].title isEqual:@"测试"],@"backup round-trip");
        Check([restored importBackup:backup error:&error] && restored.shelf.count==1,@"backup merges without duplicate shelf entries");
        NSMutableDictionary *damaged=[JSON([NSString stringWithContentsOfURL:backup encoding:NSUTF8StringEncoding error:NULL]) mutableCopy]; damaged[@"books"]=@{@"321":@"bad data"};
        [[NSJSONSerialization dataWithJSONObject:damaged options:0 error:NULL] writeToURL:backup atomically:YES]; error=nil;
        Check(![restored importBackup:backup error:&error] && error && [[restored book:@"321"].title isEqual:@"测试"],@"invalid backups rejected before mutation");
        NSString *text=[@"第一段 😀\n\n" stringByPaddingToLength:27000 withString:@"轻小说\n\n" startingAtIndex:0];
        NSURL *txt=[NSURL fileURLWithPath:[root stringByAppendingPathComponent:@"本地测试.txt"]]; [text writeToURL:txt atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        SHBook *local=[restored importText:txt error:&error]; Check(local.chapters.count==3,@"long TXT split into small chapters");
        NSMutableString *reconstructed=[NSMutableString string]; for (SHChapter *chapter in local.chapters) [reconstructed appendString:[restored contentForBook:local.bookID chapter:chapter.chapterID].text];
        Check([reconstructed isEqual:text],@"TXT splitting preserves every character and Unicode sequence");
        [restored removeBookmark:0 bookID:book.bookID]; Check(![restored bookmarks:book.bookID].count,@"bookmark removal");
        NSString *cloud=@"<table><tr><td><table><tr><td><a href='/modules/article/readbookcase.php?aid=11&amp;bid=100'>目录</a><a href='/novel/0/11/55.htm'>第一章</a></td></tr><tr><td><a href='/book/11.htm'>正确书名</a><input type='checkbox'></td><td><a href='/modules/article/authorarticle.php?author=a'>作者甲</a></td></tr><tr><td><a href='/modules/article/readbookcase.php?bid=101&amp;aid=12&amp;cid=66'>第二卷 序章</a><a href='/modules/article/readbookcase.php?aid=12'>目录</a></td></tr><tr><td><a href='/modules/article/readbookcase.php?aid=13'>第三本</a><a href='/modules/article/readbookcase.php?aid=13&amp;cid=77'>终章</a></td></tr></table></td></tr></table>";
        NSArray *cloudBooks=[SHHTMLParser cloudShelf:cloud];
        Check(cloudBooks.count==3,@"cloud shelf deduplicates book IDs across links and nested tables");
        SHBook *cloudFirst=cloudBooks[0],*cloudSecond=cloudBooks[1];
        Check([cloudFirst.bookID isEqual:@"11"] && [cloudFirst.title isEqual:@"正确书名"] && [cloudFirst.author isEqual:@"作者甲"],@"book title wins over catalogue link and preserves row author");
        Check([cloudSecond.title isEqual:@"作品 12"] && !cloudSecond.metadataComplete,@"chapter and catalogue labels cannot become imported book titles");
        SHStore *metadata=[[SHStore alloc] initWithRootPath:[root stringByAppendingPathComponent:@"metadata"]];
        SHBook *bad=[SHBook fromDictionary:@{@"id":@"11",@"title":@"目录"}]; [metadata addToShelf:bad]; [metadata setGroup:@"在读" forBooks:@[@"11"]]; [metadata saveProgress:progress book:bad]; [metadata addBookmark:progress book:bad]; [metadata saveContent:apiContent book:@"11" chapter:@"123"];
        SHBook *verified=[SHBook fromDictionary:@{@"id":@"11",@"title":@"正确书名",@"author":@"作者甲",@"summary":@"完整简介",@"cover":@"https://example.test/cover.jpg",@"metadataComplete":@YES,@"animated":@YES,@"chapters":@[[last dictionary]]}];
        [metadata saveBook:verified];
        Check([[metadata book:@"11"].title isEqual:@"正确书名"] && [metadata book:@"11"].metadataComplete,@"verified detail repairs old corrupt shelf title");
        [metadata saveBook:[SHBook fromDictionary:@{@"id":@"11",@"title":@"目录",@"author":@"章节作者",@"cover":@"https://example.test/wrong.jpg"}]];
        Check([[metadata book:@"11"].title isEqual:@"正确书名"] && [[metadata book:@"11"].coverURL isEqual:verified.coverURL] && [metadata book:@"11"].chapters.count==1,@"later summary rows cannot overwrite verified metadata or catalogue");
        verified.title=@"更新书名"; verified.animated=NO; [metadata saveBook:verified];
        Check([[metadata book:@"11"].title isEqual:@"更新书名"] && ![metadata book:@"11"].animated,@"a new verified response can update authoritative metadata");
        Check([metadata.shelf isEqual:@[@"11"]] && [[metadata groupForBook:@"11"] isEqual:@"在读"] && [[metadata progress:@"11"] isEqual:progress] && [metadata bookmarks:@"11"].count==1 && [metadata contentForBook:@"11" chapter:@"123"].text.length>0,@"metadata refresh preserves shelf order, groups, progress, bookmarks and downloaded content");
        SHBook *old=[SHBook fromDictionary:@{@"id":@"old",@"title":@"旧版已验证作品",@"author":@"作者乙",@"chapters":@[[last dictionary]]}];
        Check(old.metadataComplete && [SHBook fromDictionary:verified.dictionary].metadataComplete,@"metadata protection migrates old full records and survives serialization");
        printf("PASS: %lu native core checks\n",(unsigned long)checks);
    }
    return 0;
}
