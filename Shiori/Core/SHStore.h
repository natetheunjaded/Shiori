#import "SHModels.h"

@interface SHStore : NSObject
@property (nonatomic, readonly) NSString *rootPath;
@property (nonatomic, readonly) NSArray *shelf;
@property (nonatomic, readonly) NSArray *history;
@property (nonatomic, readonly) NSArray *groups;
@property (nonatomic, readonly) NSArray *searchHistory;
@property (nonatomic, readonly) NSArray *browseHistory;
@property (nonatomic, readonly) NSArray *downloadJobs;
+ (instancetype)shared;
- (instancetype)initWithRootPath:(NSString *)rootPath;
- (SHBook *)book:(NSString *)bookID;
- (void)saveBook:(SHBook *)book;
- (BOOL)onShelf:(NSString *)bookID;
- (void)addToShelf:(SHBook *)book;
- (void)removeFromShelf:(NSArray *)bookIDs;
- (NSString *)groupForBook:(NSString *)bookID;
- (void)setGroup:(NSString *)group forBooks:(NSArray *)bookIDs;
- (void)addGroup:(NSString *)group;
- (NSDictionary *)progress:(NSString *)bookID;
- (void)saveProgress:(NSDictionary *)progress book:(SHBook *)book;
- (NSArray *)bookmarks:(NSString *)bookID;
- (void)addBookmark:(NSDictionary *)bookmark book:(SHBook *)book;
- (void)removeBookmark:(NSUInteger)index bookID:(NSString *)bookID;
- (void)rememberSearch:(NSString *)query;
- (void)clearSearchHistory;
- (void)rememberBrowse:(NSDictionary *)entry;
- (SHContent *)contentForBook:(NSString *)bookID chapter:(NSString *)chapterID;
- (BOOL)saveContent:(SHContent *)content book:(NSString *)bookID chapter:(NSString *)chapterID;
- (NSString *)imagePath:(NSString *)url;
- (BOOL)saveImage:(NSData *)data URL:(NSString *)url;
- (void)saveDownloadJobs:(NSArray *)jobs;
- (NSURL *)exportBackup:(NSError **)error;
- (BOOL)exportBackupToURL:(NSURL *)url error:(NSError **)error;
- (BOOL)importBackup:(NSURL *)url error:(NSError **)error;
- (SHBook *)importText:(NSURL *)url error:(NSError **)error;
@end
