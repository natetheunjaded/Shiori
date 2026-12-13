#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

@interface SHImagePolicy : NSObject
+ (NSURL *)URLForSource:(NSString *)source baseURL:(NSURL *)base;
+ (NSArray *)candidatesForURL:(NSString *)url;
+ (BOOL)isKnownImageHost:(NSString *)host;
+ (CGImageRef)createImageFromData:(NSData *)data maximumPixelSize:(NSUInteger)maximum CF_RETURNS_RETAINED;
+ (NSError *)displayValidationError:(NSData *)data URL:(NSURL *)url;
+ (NSError *)validationError:(NSData *)data URL:(NSURL *)url;
@end
