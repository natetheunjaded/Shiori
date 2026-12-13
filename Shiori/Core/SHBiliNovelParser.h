#import "SHModels.h"

@interface SHBiliNovelParser : NSObject

+ (BOOL)isBiliBookID:(NSString *)bookID;
+ (NSString *)rawNumericID:(NSString *)bookID;
+ (NSString *)prefixedBookID:(NSString *)numericID;

+ (SHBook *)bookDetailFromHTML:(NSString *)html numericID:(NSString *)numericID baseURL:(NSURL *)baseURL;
+ (NSArray *)catalogueFromHTML:(NSString *)html numericID:(NSString *)numericID;
+ (SHContent *)chapterContentFromHTML:(NSString *)html baseURL:(NSURL *)baseURL error:(NSError **)error;
+ (SHPage *)bookListFromHTML:(NSString *)html page:(NSInteger)page baseURL:(NSURL *)baseURL;

// Relay JSON parsers
+ (SHBook *)bookFromRelayJSON:(NSDictionary *)json numericID:(NSString *)numericID;
+ (SHContent *)contentFromRelayJSON:(NSDictionary *)json baseURL:(NSURL *)baseURL;
+ (SHPage *)bookListFromRelayJSON:(NSDictionary *)json page:(NSInteger)page;

@end
