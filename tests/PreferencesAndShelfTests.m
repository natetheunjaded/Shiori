#import <Foundation/Foundation.h>
#import "SHReaderSettings.h"
#import "SHShelfQuery.h"
#import "SHStore.h"

static NSUInteger checks=0;
static void Check(BOOL value,NSString *message) { checks++; if (!value) { NSLog(@"FAIL: %@",message); exit(1); } }
static NSArray *IDs(NSArray *books) { NSMutableArray *result=[NSMutableArray array]; for (SHBook *book in books) [result addObject:book.bookID]; return result; }

// Exercise the real migration without reading or changing the developer's saved defaults.
@interface MemoryPreferences : NSUserDefaults
@property (nonatomic,strong) NSMutableDictionary *values;
@end
@implementation MemoryPreferences
- (instancetype)init { if ((self=[super init])) self.values=[NSMutableDictionary dictionary]; return self; }
- (NSDictionary *)dictionaryForKey:(NSString *)key { return self.values[key]; }
- (void)setObject:(id)object forKey:(NSString *)key { self.values[key]=object; }
- (void)removeObjectForKey:(NSString *)key { [self.values removeObjectForKey:key]; }
@end

int main(int argc,const char *argv[]) {
    @autoreleasepool {
        Check(argc==2,@"external test directory provided");
        MemoryPreferences *preferences=[[MemoryPreferences alloc] init];
        SHReaderSettings *settings=[[SHReaderSettings alloc] initWithUserDefaults:preferences];
        Check([settings number:@"paragraphSpacing"]==29 && [settings.renderValues[@"paragraphSpacing"] doubleValue]==14,@"new default label preserves the exact previous layout adjustment");
        [preferences setObject:@{@"paragraphSpacing":@0,@"fontSize":@24,@"theme":@3} forKey:@"readerSettings"];
        settings=[[SHReaderSettings alloc] initWithUserDefaults:preferences];
        Check([settings number:@"paragraphSpacing"]==15 && [settings.renderValues[@"paragraphSpacing"] doubleValue]==0,@"old zero becomes 15 without changing its geometry");
        Check([settings number:@"fontSize"]==24 && [settings number:@"theme"]==3,@"spacing migration preserves other settings");
        settings=[[SHReaderSettings alloc] initWithUserDefaults:preferences];
        Check([settings number:@"paragraphSpacing"]==15,@"reopening settings does not apply the offset twice");
        [preferences setObject:@{@"paragraphSpacing":@14} forKey:@"readerSettings"]; settings=[[SHReaderSettings alloc] initWithUserDefaults:preferences];
        Check([settings number:@"paragraphSpacing"]==29 && [settings.renderValues[@"paragraphSpacing"] doubleValue]==14,@"saved old default migrates to the new default label");
        [preferences setObject:@{@"paragraphSpacing":@48} forKey:@"readerSettings"]; settings=[[SHReaderSettings alloc] initWithUserDefaults:preferences];
        Check([settings number:@"paragraphSpacing"]==63 && [settings.renderValues[@"paragraphSpacing"] doubleValue]==48,@"old maximum gains 15 while retaining its layout");
        [settings setValue:@0 forSetting:@"paragraphSpacing"];
        Check([settings.renderValues[@"paragraphSpacing"] doubleValue]==-15,@"new lower range allows tighter paragraph layout");
        [settings setValue:@200 forSetting:@"paragraphSpacing"];
        Check([settings number:@"paragraphSpacing"]==96 && [settings.renderValues[@"paragraphSpacing"] doubleValue]==81,@"extended upper bound is clamped safely");
        [settings setValue:@-20 forSetting:@"paragraphSpacing"];
        Check([settings number:@"paragraphSpacing"]==0,@"negative slider input clamps to zero");
        [settings reset]; [settings setValue:@22 forSetting:@"fontSize"];
        settings=[[SHReaderSettings alloc] initWithUserDefaults:preferences];
        Check([settings number:@"paragraphSpacing"]==29 && [settings number:@"fontSize"]==22,@"reset and later changes do not trigger a second migration");
        Check([settings number:@"indent"]==1 && [settings number:@"indentCharacters"]==2,@"first line indentation defaults to enabled and two characters");
        [preferences setObject:@{@"indent":@NO,@"paragraphSpacingVersion":@2} forKey:@"readerSettings"]; settings=[[SHReaderSettings alloc] initWithUserDefaults:preferences];
        Check([settings number:@"indent"]==0 && [settings number:@"indentCharacters"]==2,@"an explicit disabled indentation choice is retained on upgrade");
        NSError *inputError=nil; NSNumber *input=[settings numberFromInput:@" 1.735 " forSetting:@"lineHeight" error:&inputError];
        Check(input && fabs(input.doubleValue-1.735)<0.000001 && !inputError,@"manual input accepts decimals finer than the slider step");
        input=[settings numberFromInput:@"－０．７５" forSetting:@"letterSpacing" error:&inputError];
        Check(input && fabs(input.doubleValue+0.75)<0.000001,@"numeric entry accepts full-width decimal and negative input");
        input=[settings numberFromInput:@"2,5" forSetting:@"indentCharacters" error:&inputError];
        Check(input && input.doubleValue==2.5,@"decimal comma is accepted for character indentation");
        Check([settings numberFromInput:@"96" forSetting:@"paragraphSpacing" error:NULL]!=nil && [settings numberFromInput:@"-1" forSetting:@"letterSpacing" error:NULL]!=nil,@"manual entry accepts exact range boundaries");
        Check(![settings numberFromInput:@"1000" forSetting:@"fontSize" error:&inputError] && inputError.code==71,@"out-of-range input reports the range instead of silently clamping");
        Check(![settings numberFromInput:@"20px" forSetting:@"fontSize" error:NULL] && ![settings numberFromInput:@"NaN" forSetting:@"fontSize" error:NULL] && ![settings numberFromInput:@"" forSetting:@"fontSize" error:NULL],@"empty, nonnumeric and nonfinite entries are rejected");
        [settings setValue:@2.5 forSetting:@"indentCharacters"]; settings=[[SHReaderSettings alloc] initWithUserDefaults:preferences];
        Check([settings number:@"indentCharacters"]==2.5,@"custom indentation persists");
        __block NSUInteger changes=0; id observer=[[NSNotificationCenter defaultCenter] addObserverForName:SHReaderSettingsDidChangeNotification object:settings queue:nil usingBlock:^(NSNotification *note) { changes++; }];
        [settings setValue:@2.5 forSetting:@"indentCharacters"]; [settings setValue:@3 forSetting:@"indentCharacters"]; [settings setValue:@3 forSetting:@"indentCharacters"];
        Check(changes==1,@"identical quantized slider values do not emit redundant notifications"); [[NSNotificationCenter defaultCenter] removeObserver:observer];
        Check([settings number:@"readerTopStatus"]==1 && [settings number:@"readerBottomStatus"]==1 && [settings number:@"systemStatusBar"]==0,@"reading information bars default on while system fullscreen bar is independent");
        [settings setValue:@NO forSetting:@"readerTopStatus"]; [settings setValue:@YES forSetting:@"systemStatusBar"];
        settings=[[SHReaderSettings alloc] initWithUserDefaults:preferences];
        Check([settings number:@"readerTopStatus"]==0 && [settings number:@"readerBottomStatus"]==1 && [settings number:@"systemStatusBar"]==1,@"top bottom and iOS status preferences persist independently");

        SHStore *store=[[SHStore alloc] initWithRootPath:[NSString stringWithUTF8String:argv[1]]];
        NSArray *items=@[@{@"id":@"1",@"title":@"Book 2",@"author":@"Writer B",@"updated":@"2026-10-01"},@{@"id":@"2",@"title":@"Book 10",@"author":@"Writer A",@"updated":@"2026-11-29"},@{@"id":@"3",@"title":@"Alpha",@"author":@"Writer A",@"updated":@"2025-01-01"},@{@"id":@"4",@"title":@"银河物语",@"author":@"星野"},@{@"id":@"5",@"title":@"Moonlight",@"author":@"月下"}];
        for (NSDictionary *item in items) [store addToShelf:[SHBook fromDictionary:item]];
        [store setGroup:@"在读" forBooks:@[@"1",@"3",@"4"]];
        [store saveProgress:@{@"chapterID":@"c",@"updated":@300} book:[store book:@"2"]];
        [store saveProgress:@{@"chapterID":@"c",@"updated":@100} book:[store book:@"1"]];
        [store saveProgress:@{@"chapterID":@"c"} book:[store book:@"5"]];
        NSArray *savedOrder=store.shelf,*savedHistory=store.history;
        Check([SHShelfQuery sortFromValue:-1]==SHShelfSortRecentRead && [SHShelfQuery sortFromValue:999]==SHShelfSortRecentRead,@"invalid sort preference falls back to recently read");
        Check([IDs([SHShelfQuery booksInStore:store group:@"全部" query:nil sort:SHShelfSortRecentRead]) isEqual:@[@"2",@"1",@"5",@"4",@"3"]],@"recent reading timestamps sort read books first with unread shelf order preserved");
        Check([IDs([SHShelfQuery booksInStore:store group:@"全部" query:nil sort:SHShelfSortRecentAdded]) isEqual:@[@"5",@"4",@"3",@"2",@"1"]],@"recently added follows stored membership order");
        Check([IDs([SHShelfQuery booksInStore:store group:@"在读" query:nil sort:SHShelfSortRecentRead]) isEqual:@[@"1",@"4",@"3"]],@"group filtering composes with recent reading order");
        Check([IDs([SHShelfQuery booksInStore:store group:@"全部" query:@"book" sort:SHShelfSortTitle]) isEqual:@[@"1",@"2"]],@"case-insensitive title search and natural numbered title sorting");
        Check([IDs([SHShelfQuery booksInStore:store group:@"全部" query:@"Writer A" sort:SHShelfSortAuthor]) isEqual:@[@"3",@"2"]],@"author search and title tie-breaker compose");
        Check([IDs([SHShelfQuery booksInStore:store group:@"全部" query:@"4" sort:SHShelfSortRecentRead]) isEqual:@[@"4"]],@"book ID search");
        Check([IDs([SHShelfQuery booksInStore:store group:@"全部" query:@"银河 星野" sort:SHShelfSortRecentRead]) isEqual:@[@"4"]],@"multiple search terms match across title and author");
        Check([IDs([SHShelfQuery booksInStore:store group:@"全部" query:@"ＢＯＯＫ" sort:SHShelfSortTitle]) isEqual:@[@"1",@"2"]],@"full-width Latin search supported");
        Check(![SHShelfQuery booksInStore:store group:@"在读" query:@"Writer A Book" sort:SHShelfSortRecentRead].count,@"search remains scoped to current group");
        Check([IDs([SHShelfQuery booksInStore:store group:@"全部" query:@"Writer" sort:SHShelfSortUpdated]) isEqual:@[@"2",@"1",@"3"]],@"latest-update ordering uses book metadata dates");
        Check([IDs([SHShelfQuery booksInStore:store group:@"全部" query:@"  \n " sort:SHShelfSortRecentAdded]) isEqual:savedOrder],@"empty or cleared query restores the full shelf");
        Check([store.shelf isEqual:savedOrder] && [store.history isEqual:savedHistory] && [[store progress:@"2"][@"updated"] integerValue]==300,@"searching and sorting never rewrite shelf membership or reading history");
        [store saveProgress:@{@"chapterID":@"c",@"updated":@400} book:[store book:@"4"]];
        Check([[IDs([SHShelfQuery booksInStore:store group:@"全部" query:nil sort:SHShelfSortRecentRead]) firstObject] isEqual:@"4"],@"new reading progress immediately determines the next shelf sort");
        SHStore *reopened=[[SHStore alloc] initWithRootPath:store.rootPath];
        Check([[IDs([SHShelfQuery booksInStore:reopened group:@"全部" query:nil sort:SHShelfSortRecentRead]) firstObject] isEqual:@"4"],@"recently-read sorting survives app restart");
        printf("PASS: %lu preferences and shelf query checks\n",(unsigned long)checks);
    }
    return 0;
}
