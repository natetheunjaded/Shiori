#import <Foundation/Foundation.h>

@interface SHReaderSettings : NSObject
+ (instancetype)shared;
+ (NSArray *)adjustableMetrics;
- (NSNumber *)numberFromInput:(NSString *)input forSetting:(NSString *)key error:(NSError **)error;
- (instancetype)initWithUserDefaults:(NSUserDefaults *)defaults;
- (id)value:(NSString *)key;
- (double)number:(NSString *)key;
- (void)setValue:(id)value forSetting:(NSString *)key;
- (void)reset;
- (NSString *)backgroundHex;
- (NSString *)foregroundHex;
- (NSDictionary *)renderValues;
@end
