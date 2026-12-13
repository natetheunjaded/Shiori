#import <Foundation/Foundation.h>
@class SHStore;

typedef void (^SHImageCompletion)(NSData *data,NSError *error);
typedef void (^SHImageTransport)(NSURL *url,SHImageCompletion completion);

// Displaying an existing decodable image and completing an offline download have different requirements.
@interface SHImageLoader : NSObject
- (instancetype)initWithStore:(SHStore *)store transport:(SHImageTransport)transport;
- (void)loadURL:(NSString *)source force:(BOOL)force offline:(BOOL)offline completion:(SHImageCompletion)completion;
@end
