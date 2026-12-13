#import <Foundation/Foundation.h>
#import <Security/Security.h>

@interface SHNetworkPolicy : NSObject
+ (NSString *)defaultSite;
+ (NSString *)userAgent;
+ (BOOL)isWenkuHost:(NSString *)host;
+ (BOOL)supportsLegacyRootForHost:(NSString *)host;
+ (BOOL)isChallenge:(NSData *)body response:(NSHTTPURLResponse *)response;
+ (BOOL)isLoginPage:(NSString *)html URL:(NSURL *)url;
+ (NSURL *)URLForSite:(NSString *)site path:(NSString *)path;
+ (NSError *)responseError:(NSHTTPURLResponse *)response body:(NSData *)body transportError:(NSError *)error;
+ (BOOL)evaluateTrust:(SecTrustRef)trust host:(NSString *)host certificateData:(NSData *)rootDER;
+ (NSData *)bundledRootCertificate;
@end
