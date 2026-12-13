#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>
#import "SHReaderDocument.h"

@interface SHNativeLayoutItem : NSObject
@property (nonatomic,strong) SHReaderBlock *block;
@property (nonatomic,assign) NSInteger blockIndex;
@property (nonatomic,assign) CGRect rect;
@property (nonatomic,readonly) CTFrameRef textFrame;
@property (nonatomic,copy) NSAttributedString *attributedText;
@property (nonatomic,copy,readonly) NSArray *lineMetrics;
@property (nonatomic,assign,readonly) CGRect inkBounds;
- (void)setFrameReference:(CTFrameRef)frame;
@end

// Uses only Foundation + Core Text: the exact production layout also runs in macOS tests.
@interface SHNativeLayout : NSObject
@property (nonatomic,strong,readonly) SHReaderDocument *document;
@property (nonatomic,copy,readonly) NSArray *items;
@property (nonatomic,assign,readonly) CGFloat height;
@property (nonatomic,assign,readonly) CGFloat width;
@property (nonatomic,assign,readonly) NSUInteger builtTextFrameCount;
@property (nonatomic,assign,readonly) NSUInteger reusedTextFrameCount;
+ (NSDictionary *)geometryValues:(NSDictionary *)settings;
- (instancetype)initWithDocument:(SHReaderDocument *)document width:(CGFloat)width settings:(NSDictionary *)settings imageSizes:(NSDictionary *)sizes;
- (instancetype)initWithDocument:(SHReaderDocument *)document width:(CGFloat)width settings:(NSDictionary *)settings imageSizes:(NSDictionary *)sizes reusingLayout:(SHNativeLayout *)previous cancelled:(BOOL (^)(void))cancelled;
- (NSDictionary *)anchorAtOffset:(CGFloat)offset viewport:(CGFloat)viewport;
- (CGFloat)offsetForAnchor:(NSDictionary *)anchor viewport:(CGFloat)viewport;
- (NSString *)excerptAtOffset:(CGFloat)offset;
- (void)drawTextInContext:(CGContextRef)context clip:(CGRect)clip;
@end
