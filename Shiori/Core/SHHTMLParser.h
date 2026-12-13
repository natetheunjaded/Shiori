#import "SHModels.h"

@interface SHHTMLParser : NSObject
+ (NSString *)decodeData:(NSData *)data;
+ (SHPage *)bookList:(NSString *)html page:(NSInteger)page baseURL:(NSURL *)baseURL;
+ (SHBook *)bookDetail:(NSString *)html bookID:(NSString *)bookID baseURL:(NSURL *)baseURL;
+ (NSArray *)catalogue:(NSString *)html;
+ (SHContent *)chapterContent:(NSString *)html baseURL:(NSURL *)baseURL;
+ (NSArray *)tags:(NSString *)html;
+ (NSArray *)cloudShelf:(NSString *)html;
+ (SHBook *)APIIndex:(NSDictionary *)json bookID:(NSString *)bookID;
+ (SHContent *)APIContent:(NSDictionary *)json baseURL:(NSURL *)baseURL;
+ (NSString *)plainText:(NSString *)html;
+ (NSString *)GBKQuery:(NSString *)value;
+ (NSURL *)loginAction:(NSString *)html baseURL:(NSURL *)baseURL;
+ (NSString *)accountName:(NSString *)html;
+ (NSError *)signError:(NSString *)message;
@end
