#import "SHModels.h"
#import "SHShelfRefresher.h"
#import "SHDownloadManager.h"

typedef void (^SHBookCompletion)(SHBook *book, NSError *error);
typedef void (^SHContentCompletion)(SHContent *content, NSError *error);

@interface SHClient : NSObject <SHShelfRefreshClient, SHDownloadClient>
@property (nonatomic, readonly) NSString *siteURL;
@property (nonatomic, readonly) NSString *apiURL;
@property (nonatomic, readonly) NSString *biliSiteURL;
@property (nonatomic, readonly) NSString *biliRelayURL;
@property (nonatomic, readonly) NSString *activeSource; // @"wenku8" (default) or @"bilinovel"
@property (nonatomic, readonly) BOOL isBiliNovelActive;
@property (nonatomic, readonly) NSString *username;
@property (nonatomic, readonly) NSString *signURL;
@property (nonatomic, readonly) BOOL legacySignEnabled;
+ (instancetype)shared;
- (void)setActiveSource:(NSString *)source;
- (BOOL)setSiteURL:(NSString *)site apiURL:(NSString *)api error:(NSError **)error;
- (BOOL)setBiliSiteURL:(NSString *)site relayURL:(NSString *)relay error:(NSError **)error;
- (BOOL)setSignURL:(NSString *)url legacyHTTP:(BOOL)legacy error:(NSError **)error;
- (void)checkConnection:(void (^)(NSString *report))completion;
- (void)refreshAccount:(void (^)(NSError *error))completion;
- (void)list:(NSString *)kind value:(NSString *)value filter:(NSInteger)filter page:(NSInteger)page completion:(void (^)(SHPage *page, NSError *error))completion;
- (void)search:(NSString *)query author:(BOOL)author page:(NSInteger)page completion:(void (^)(SHPage *page, NSError *error))completion;
- (void)loadBook:(SHBook *)book refresh:(BOOL)refresh completion:(SHBookCompletion)completion;
- (void)content:(SHBook *)book chapter:(SHChapter *)chapter completion:(SHContentCompletion)completion;
- (void)image:(NSString *)url completion:(void (^)(NSData *data, NSError *error))completion;
- (void)offlineImage:(NSString *)url completion:(void (^)(NSData *data, NSError *error))completion;
- (void)refreshCover:(SHBook *)book completion:(void (^)(NSError *error))completion;
- (void)tags:(void (^)(NSArray *tags, NSError *error))completion;
- (void)captcha:(void (^)(NSData *image, NSError *error))completion;
- (void)login:(NSString *)username password:(NSString *)password captcha:(NSString *)captcha completion:(void (^)(NSError *error))completion;
- (void)logout;
- (void)cloudShelf:(void (^)(NSArray *books, NSError *error))completion;
- (void)addCloudBook:(SHBook *)book completion:(void (^)(NSError *error))completion;
- (void)signIn:(void (^)(NSString *message, NSError *error))completion;
- (void)autoSignIfNeeded;
- (NSURL *)reviewsURL:(NSString *)bookID;
@end
