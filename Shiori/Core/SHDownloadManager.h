#import "SHModels.h"
@class SHStore;

@protocol SHDownloadClient <NSObject>
- (void)content:(SHBook *)book chapter:(SHChapter *)chapter completion:(void (^)(SHContent *,NSError *))completion;
- (void)refreshContent:(SHBook *)book chapter:(SHChapter *)chapter completion:(void (^)(SHContent *,NSError *))completion;
- (void)image:(NSString *)url completion:(void (^)(NSData *,NSError *))completion;
@optional
- (void)offlineImage:(NSString *)url completion:(void (^)(NSData *,NSError *))completion;
@end

@interface SHDownloadManager : NSObject
@property (nonatomic, readonly) NSArray *jobs;
+ (instancetype)shared;
- (instancetype)initWithStore:(SHStore *)store client:(id<SHDownloadClient>)client;
- (void)enqueueBook:(SHBook *)book chapters:(NSArray *)chapters;
- (void)toggleJob:(NSString *)jobID;
- (void)removeJob:(NSString *)jobID;
- (void)resume;
- (void)pauseForBackground;
@end
