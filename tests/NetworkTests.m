#import <Foundation/Foundation.h>
#import <Security/Security.h>
#import "SHNetworkPolicy.h"
#import "SHHTMLParser.h"

static NSUInteger checks=0;
static void Check(BOOL value,NSString *message) { checks++; if (!value) { NSLog(@"FAIL: %@",message); exit(1); } }
static NSData *DER(NSString *path) {
    NSString *pem=[NSString stringWithContentsOfFile:path encoding:NSASCIIStringEncoding error:NULL];
    pem=[[pem stringByReplacingOccurrencesOfString:@"-----BEGIN CERTIFICATE-----" withString:@""] stringByReplacingOccurrencesOfString:@"-----END CERTIFICATE-----" withString:@""];
    return [[NSData alloc] initWithBase64EncodedString:pem ?: @"" options:NSDataBase64DecodingIgnoreUnknownCharacters];
}
static SecTrustRef FixtureTrust(NSString *folder,NSString *host,NSDate *date,NSData *root) {
    NSMutableArray *certificates=[NSMutableArray array];
    for (NSUInteger i=0;i<3;i++) {
        NSData *data=DER([folder stringByAppendingPathComponent:[NSString stringWithFormat:@"www.wenku8.cc-%lu.pem",(unsigned long)i]]);
        SecCertificateRef certificate=data ? SecCertificateCreateWithData(NULL,(__bridge CFDataRef)data) : NULL;
        if (certificate) { [certificates addObject:(__bridge id)certificate]; CFRelease(certificate); }
    }
    SecPolicyRef policy=SecPolicyCreateSSL(YES,(__bridge CFStringRef)host); SecTrustRef trust=NULL;
    SecTrustCreateWithCertificates((__bridge CFArrayRef)certificates,policy,&trust); CFRelease(policy); SecTrustSetNetworkFetchAllowed(trust,NO);
    if (date) SecTrustSetVerifyDate(trust,(__bridge CFDateRef)date);
    if (root) { SecCertificateRef certificate=SecCertificateCreateWithData(NULL,(__bridge CFDataRef)root); SecTrustSetAnchorCertificates(trust,(__bridge CFArrayRef)@[(__bridge id)certificate]); SecTrustSetAnchorCertificatesOnly(trust,YES); CFRelease(certificate); }
    return trust;
}
int main(int argc,const char *argv[]) {
    @autoreleasepool {
        Check(argc==3,@"network fixtures and root certificate path"); NSString *folder=[NSString stringWithUTF8String:argv[1]],*rootPath=[NSString stringWithUTF8String:argv[2]];
        Check([SHNetworkPolicy isWenkuHost:@"www.wenku8.cc"] && ![SHNetworkPolicy isWenkuHost:@"wenku8.cc.evil.test"],@"certificate scope uses exact domain boundaries");
        Check([SHNetworkPolicy supportsLegacyRootForHost:@"pic.777743.xyz"] && ![SHNetworkPolicy supportsLegacyRootForHost:@"pic.777743.xyz.evil.test"],@"current illustration CDN gets old-system root support without broad wildcard trust");
        Check([[[SHNetworkPolicy URLForSite:@"https://www.wenku8.cc" path:@"/modules/article/toplist.php?sort=lastupdate&page=1&charset=gbk"] absoluteString] isEqual:@"https://www.wenku8.cc/modules/article/toplist.php?sort=lastupdate&page=1"],@"remove unsupported charset parameter causing 403");
        Check([[[SHNetworkPolicy URLForSite:@"https://example.test" path:@"/api?charset=gbk"] absoluteString] isEqual:@"https://example.test/api?charset=gbk"],@"custom service parameters preserved");
        NSHTTPURLResponse *challenge=[[NSHTTPURLResponse alloc] initWithURL:[NSURL URLWithString:@"https://www.wenku8.net/list"] statusCode:403 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Cf-Mitigated":@"challenge"}];
        NSError *error=[SHNetworkPolicy responseError:challenge body:[@"<html>Just a moment...</html>" dataUsingEncoding:NSUTF8StringEncoding] transportError:nil];
        Check(error.code==4031 && [error.localizedDescription rangeOfString:@"浏览器验证"].location!=NSNotFound,@"Cloudflare identified before generic HTTP rejection");
        error=[SHNetworkPolicy responseError:nil body:nil transportError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorServerCertificateUntrusted userInfo:nil]];
        Check([error.localizedDescription rangeOfString:@"HTTPS"].location!=NSNotFound && error.userInfo[NSUnderlyingErrorKey]!=nil,@"TLS errors keep underlying diagnostics");
        NSString *login=[NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:@"cc-login.txt"] encoding:NSUTF8StringEncoding error:NULL];
        NSString *detail=[NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:@"cc-detail.txt"] encoding:NSUTF8StringEncoding error:NULL];
        NSString *catalogue=[NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:@"cc-catalogue.txt"] encoding:NSUTF8StringEncoding error:NULL];
        Check([SHNetworkPolicy isLoginPage:login URL:nil],@"real login page detected");
        Check(![SHNetworkPolicy isLoginPage:detail URL:nil],@"sidebar login does not hide public book detail");
        Check([[[SHHTMLParser loginAction:login baseURL:[NSURL URLWithString:@"https://www.wenku8.cc/login.php"]] absoluteString] isEqual:@"https://www.wenku8.cc/login.php?do=submit"],@"use current site's actual login form action");
        Check([SHHTMLParser loginAction:@"<form action='https://other.test/login.php'><input name='username'><input name='password'></form>" baseURL:[NSURL URLWithString:@"https://www.wenku8.cc/login.php"]]==nil,@"login action cannot send password cross-origin");
        Check([SHHTMLParser accountName:login]==nil,@"login form cannot masquerade as a valid account");
        Check([[SHHTMLParser accountName:@"<table><tr><td class='odd'>用户名：</td><td class='even'>reader</td></tr></table>"] isEqual:@"reader"],@"account verified by user detail response");
        SHBook *book=[SHHTMLParser bookDetail:detail bookID:@"1" baseURL:[NSURL URLWithString:@"https://www.wenku8.cc/book/1.htm"]];
        Check([book.title isEqual:@"文学少女"] && [book.author isEqual:@"野村美月"] && book.summary.length>60,@"actual public book metadata parses");
        Check([SHHTMLParser catalogue:catalogue].count>100,@"actual online catalogue parses without charset switch");
        NSData *chapter=[NSData dataWithContentsOfFile:[folder stringByAppendingPathComponent:@"cc-chapter.body"]];
        Check([SHHTMLParser chapterContent:[SHHTMLParser decodeData:chapter] baseURL:[NSURL URLWithString:@"https://www.wenku8.cc/novel/0/1/2.htm"]].text.length>100,@"actual online chapter parses");
        Check([SHHTMLParser signError:@"0"].code==54,@"legacy API zero is a rejection, not a sign-in success");
        Check([SHHTMLParser signError:@"4"].code==47,@"separate mobile and website sessions reported");
        Check([SHHTMLParser signError:@"签到失败：未登录"]!=nil,@"failed sign-in not accepted by a success substring");
        Check([SHHTMLParser signError:@"签到成功"]==nil && [SHHTMLParser signError:@"今天已经签到"]==nil,@"explicit sign confirmations accepted");
        NSData *root=DER(rootPath); Check(root.length>1000,@"bundled public root certificate loaded");
        NSDate *date=[NSDate dateWithTimeIntervalSince1970:1795955500];
        SecTrustRef trust=FixtureTrust(folder,@"www.wenku8.cc",date,root);
        Check([SHNetworkPolicy evaluateTrust:trust host:@"www.wenku8.cc" certificateData:root],@"actual certificate chain validates with public ISRG root"); CFRelease(trust);
        trust=FixtureTrust(folder,@"app.wenku8.com",date,root);
        Check(![SHNetworkPolicy evaluateTrust:trust host:@"app.wenku8.com" certificateData:root],@"adding a root never permits hostname mismatch"); CFRelease(trust);
        trust=FixtureTrust(folder,@"www.wenku8.cc",[NSDate dateWithTimeIntervalSince1970:1893456000],root);
        Check(![SHNetworkPolicy evaluateTrust:trust host:@"www.wenku8.cc" certificateData:root],@"adding a root never permits expired leaf certificate"); CFRelease(trust);
        printf("PASS: %lu network and live-response checks\n",(unsigned long)checks);
    }
    return 0;
}
