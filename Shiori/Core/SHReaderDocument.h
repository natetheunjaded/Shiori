#import <Foundation/Foundation.h>
#import "SHModels.h"

// A reading document is data, independent of any browser or UI framework.
@interface SHReaderBlock : NSObject
@property (nonatomic,copy) NSString *kind;
@property (nonatomic,copy) NSString *text;
@property (nonatomic,copy) NSArray *runs;
@property (nonatomic,copy) NSString *imageURL;
@property (nonatomic,assign) NSUInteger legacyParagraph;
@property (nonatomic,assign) NSRange plainRange;
@property (nonatomic,assign) NSUInteger leadingWhitespace;
@end

@interface SHReaderDocument : NSObject
@property (nonatomic,copy) NSString *title;
@property (nonatomic,copy) NSArray *blocks;
@property (nonatomic,copy) NSArray *imageURLs;
+ (instancetype)documentWithContent:(SHContent *)content title:(NSString *)title;
@end
