#import "SHNetworkPolicy.h"
#import "SHModels.h"
#import "SHHTMLParser.h"
#import <CommonCrypto/CommonDigest.h>

@implementation SHNetworkPolicy
+ (NSString *)defaultSite { return @"https://www.wenku8.cc"; }
+ (NSString *)userAgent { return @"Mozilla/5.0 (iPhone; CPU iPhone OS 8_4 like Mac OS X) AppleWebKit/600.1.4 (KHTML, like Gecko) Version/8.0 Mobile/12H143 Safari/600.1.4 Shiori/1.2"; }
+ (BOOL)isWenkuHost:(NSString *)host {
    host=host.lowercaseString;
    for (NSString *domain in @[@"wenku8.net",@"wenku8.cc",@"wenku8.com"]) if ([host isEqual:domain] || [host hasSuffix:[@"." stringByAppendingString:domain]]) return YES;
    return NO;
}
+ (BOOL)supportsLegacyRootForHost:(NSString *)host { return [self isWenkuHost:host] || [host.lowercaseString isEqual:@"pic.777743.xyz"]; }
+ (BOOL)isChallenge:(NSData *)body response:(NSHTTPURLResponse *)response {
    for (id key in response.allHeaderFields) if ([[SHString(key) lowercaseString] isEqual:@"cf-mitigated"] && [[SHString(response.allHeaderFields[key]) lowercaseString] isEqual:@"challenge"]) return YES;
    NSString *text=[[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding] ?: @"";
    return [text rangeOfString:@"__cf_chl_"].location!=NSNotFound || [text rangeOfString:@"Just a moment"].location!=NSNotFound || [text rangeOfString:@"Enable JavaScript and cookies to continue"].location!=NSNotFound;
}
+ (BOOL)isLoginPage:(NSString *)html URL:(NSURL *)url {
    if ([url.path.lowercaseString isEqual:@"/login.php"]) return YES;
    NSRegularExpression *regex=[NSRegularExpression regularExpressionWithPattern:@"<form[^>]+action\\s*=\\s*['\\\"][^'\\\"]*login\\.php[^>]*>" options:NSRegularExpressionCaseInsensitive error:NULL];
    BOOL form=[regex firstMatchInString:html ?: @"" options:0 range:NSMakeRange(0,html.length)]!=nil;
    // Detail pages also include a sidebar login form. A title or catalogue means this is real content.
    return form && [html rangeOfString:@"class=\"vcss\""].location==NSNotFound && [html rangeOfString:@"小说作者"].location==NSNotFound && [html rangeOfString:@"id=\"pagestats\""].location==NSNotFound;
}
+ (NSURL *)URLForSite:(NSString *)site path:(NSString *)path {
    NSURL *base=[NSURL URLWithString:site];
    if ([self isWenkuHost:base.host]) {
        // The web server rejects the Android-only charset switch; these pages are decoded from their bytes instead.
        path=[path stringByReplacingOccurrencesOfString:@"&charset=gbk" withString:@""];
        path=[path stringByReplacingOccurrencesOfString:@"?charset=gbk&" withString:@"?"];
        path=[path stringByReplacingOccurrencesOfString:@"?charset=gbk" withString:@""];
    }
    return [NSURL URLWithString:[site stringByAppendingString:path]];
}
+ (NSError *)responseError:(NSHTTPURLResponse *)response body:(NSData *)body transportError:(NSError *)error {
    NSString *host=response.URL.host ?: SHString(error.userInfo[NSURLErrorFailingURLStringErrorKey]);
    NSMutableDictionary *details=[NSMutableDictionary dictionary];
    if (response.URL) details[@"URL"]=response.URL.absoluteString;
    if (error) {
        if ([error.domain isEqual:NSURLErrorDomain] && error.code<=NSURLErrorSecureConnectionFailed && error.code>=NSURLErrorClientCertificateRequired) {
            details[NSLocalizedDescriptionKey]=[NSString stringWithFormat:@"无法验证 %@ 的 HTTPS 连接。请检查设备日期；证书域名不匹配或已过期时无法继续。可在“更多 → 网络与接口 → 检查连接”查看具体结果。",host.length ? host : @"服务器"];
            details[NSUnderlyingErrorKey]=error; return [NSError errorWithDomain:@"Shiori.Network" code:error.code userInfo:details];
        }
        return error;
    }
    if ([self isChallenge:body response:response]) {
        details[NSLocalizedDescriptionKey]=@"网站要求浏览器验证（Cloudflare），不是账号密码错误。请在“更多 → 网络与接口”选择 wenku8.cc 线路，或打开网站验证后重试。";
        return [NSError errorWithDomain:@"Shiori.Network" code:4031 userInfo:details];
    }
    if (response.statusCode<200 || response.statusCode>=300) {
        NSString *reason=response.statusCode==403 ? @"网站拒绝了此请求；请在网络设置检查线路，并确认已登录。" : @"请稍后重试或检查线路。";
        details[NSLocalizedDescriptionKey]=[NSString stringWithFormat:@"%@ 返回 HTTP %ld。%@",host,(long)response.statusCode,reason];
        return [NSError errorWithDomain:@"Shiori.Network" code:response.statusCode userInfo:details];
    }
    return nil;
}
+ (NSData *)bundledRootCertificate {
    NSString *path=[[NSBundle mainBundle] pathForResource:@"ISRGRootX1" ofType:@"pem"];
    NSString *pem=path ? [NSString stringWithContentsOfFile:path encoding:NSASCIIStringEncoding error:NULL] : nil;
    pem=[[pem stringByReplacingOccurrencesOfString:@"-----BEGIN CERTIFICATE-----" withString:@""] stringByReplacingOccurrencesOfString:@"-----END CERTIFICATE-----" withString:@""];
    NSData *der=[[NSData alloc] initWithBase64EncodedString:pem ?: @"" options:NSDataBase64DecodingIgnoreUnknownCharacters];
    // Public ISRG Root X1 fingerprint, verified against letsencrypt.org/certs/isrgrootx1.pem.
    unsigned char digest[CC_SHA256_DIGEST_LENGTH]; CC_SHA256(der.bytes,(CC_LONG)der.length,digest); NSMutableString *hex=[NSMutableString string]; for (NSUInteger i=0;i<sizeof(digest);i++) [hex appendFormat:@"%02x",digest[i]];
    return [hex isEqual:@"96bcec06264976f37460779acf28c5a7cfee8a3c0aae11a8ffcee05c0bddf08c6"] ? der : nil;
}
+ (BOOL)evaluateTrust:(SecTrustRef)trust host:(NSString *)host certificateData:(NSData *)rootDER {
    if (!trust || !host.length) return NO;
    SecPolicyRef policy=SecPolicyCreateSSL(YES,(__bridge CFStringRef)host);
    OSStatus status=SecTrustSetPolicies(trust,policy); CFRelease(policy); if (status!=errSecSuccess) return NO;
    SecTrustResultType result=kSecTrustResultInvalid;
    if (SecTrustEvaluate(trust,&result)==errSecSuccess && (result==kSecTrustResultProceed || result==kSecTrustResultUnspecified)) return YES;
    if (![self supportsLegacyRootForHost:host] || !rootDER.length) return NO;
    SecCertificateRef root=SecCertificateCreateWithData(NULL,(__bridge CFDataRef)rootDER); if (!root) return NO;
    status=SecTrustSetAnchorCertificates(trust,(__bridge CFArrayRef)@[(__bridge id)root]); CFRelease(root);
    if (status!=errSecSuccess || SecTrustSetAnchorCertificatesOnly(trust,NO)!=errSecSuccess) return NO;
    return SecTrustEvaluate(trust,&result)==errSecSuccess && (result==kSecTrustResultProceed || result==kSecTrustResultUnspecified);
}
@end
