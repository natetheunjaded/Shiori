#import "SHModels.h"
@class SHStore;

@protocol SHShelfRefreshClient <NSObject>
- (void)loadBook:(SHBook *)book refresh:(BOOL)refresh completion:(void (^)(SHBook *,NSError *))completion;
- (void)refreshCover:(SHBook *)book completion:(void (^)(NSError *))completion;
@end

@interface SHShelfRefresher : NSObject
@property (nonatomic,assign,readonly) BOOL running;
- (instancetype)initWithStore:(SHStore *)store client:(id<SHShelfRefreshClient>)client;
- (void)refreshBookIDs:(NSArray *)bookIDs progress:(void (^)(NSUInteger completed,NSUInteger total))progress completion:(void (^)(NSUInteger updated,NSUInteger skipped,NSArray *failures))completion;
@end
