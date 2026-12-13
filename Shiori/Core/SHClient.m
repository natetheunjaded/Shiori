#import "SHClient.h"
#import "SHHTMLParser.h"
#import "SHBiliNovelParser.h"
#import "SHStore.h"
#import <ImageIO/ImageIO.h>
#import "SHNetworkPolicy.h"
#import "SHImagePolicy.h"
#import "SHImageLoader.h"

@interface SHClient () <NSURLSessionDelegate, NSURLSessionTaskDelegate>
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSOperationQueue *parserQueue;
@property (nonatomic, copy) NSString *loginAction;
@property (nonatomic,strong) SHImageLoader *imageLoader;
@end

@implementation SHClient
+ (instancetype)shared { static id c; static dispatch_once_t once; dispatch_once(&once, ^{ c = [[self alloc] init]; }); return c; }
- (instancetype)init {
    if ((self = [super init])) {
        NSUserDefaults *defaults=[NSUserDefaults standardUserDefaults];
        if (![defaults boolForKey:@"networkRoutesV2"]) {
            NSString *site=[defaults stringForKey:@"siteURL"];
            if (!site.length || [@[@"https://www.wenku8.net",@"https://www.wenku8.net/"] containsObject:site]) { [defaults setObject:[SHNetworkPolicy defaultSite] forKey:@"siteURL"]; [defaults removeObjectForKey:@"username"]; }
            [defaults setBool:YES forKey:@"networkRoutesV2"];
        }
        NSURLSessionConfiguration *config = [NSURLSessionConfiguration defaultSessionConfiguration];
        config.timeoutIntervalForRequest = 25; config.timeoutIntervalForResource = 60; config.HTTPMaximumConnectionsPerHost = 3;
        config.HTTPCookieStorage = [NSHTTPCookieStorage sharedHTTPCookieStorage]; config.HTTPShouldSetCookies = YES;
        self.session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:nil]; self.parserQueue = [[NSOperationQueue alloc] init]; self.parserQueue.maxConcurrentOperationCount = 2;
    }
    return self;
}
- (NSString *)siteURL { return [[NSUserDefaults standardUserDefaults] stringForKey:@"siteURL"] ?: [SHNetworkPolicy defaultSite]; }
- (NSString *)apiURL { return [[NSUserDefaults standardUserDefaults] stringForKey:@"apiURL"] ?: @""; }
- (NSString *)biliSiteURL { return [[NSUserDefaults standardUserDefaults] stringForKey:@"biliSiteURL"] ?: @"https://www.linovelib.com"; }
- (NSString *)biliRelayURL { return [[NSUserDefaults standardUserDefaults] stringForKey:@"biliRelayURL"] ?: @""; }
- (NSString *)activeSource {
    NSString *s = [[NSUserDefaults standardUserDefaults] stringForKey:@"activeNovelSource"];
    return [s isEqualToString:@"bilinovel"] ? @"bilinovel" : @"wenku8";
}
- (BOOL)isBiliNovelActive { return [self.activeSource isEqualToString:@"bilinovel"]; }
- (void)setActiveSource:(NSString *)source {
    NSString *normalized = [source isEqualToString:@"bilinovel"] ? @"bilinovel" : @"wenku8";
    [[NSUserDefaults standardUserDefaults] setObject:normalized forKey:@"activeNovelSource"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
- (NSString *)username { return [[NSUserDefaults standardUserDefaults] stringForKey:@"username"] ?: @""; }
- (NSString *)signURL { return [[NSUserDefaults standardUserDefaults] stringForKey:@"signURL"] ?: @"http://app.wenku8.com/api.php"; }
- (BOOL)legacySignEnabled { return [[NSUserDefaults standardUserDefaults] boolForKey:@"legacySignHTTP"]; }
- (BOOL)setSiteURL:(NSString *)site apiURL:(NSString *)api error:(NSError **)error {
    site = SHTrim(site); api = SHTrim(api);
    for (NSString *value in @[site, api]) {
        if (!value.length && [value isEqualToString:api]) continue;
        NSURL *u = [NSURL URLWithString:value];
        if (!u.host.length || ![@[@"https", @"http"] containsObject:u.scheme.lowercaseString] || u.user.length || u.password.length || u.query.length || u.fragment.length) {
            if (error) *error = SHError(30, @"请输入完整的 HTTP(S) 地址，地址中不要带查询参数或账号密码。"); return NO;
        }
    }
    if (!site.length) { if (error) *error = SHError(31, @"文库网站地址不能为空。"); return NO; }
    while ([site hasSuffix:@"/"]) site = [site substringToIndex:site.length - 1];
    while ([api hasSuffix:@"/"]) api = [api substringToIndex:api.length - 1];
    if (![self.siteURL isEqual:site]) [self logout];
    [[NSUserDefaults standardUserDefaults] setObject:site forKey:@"siteURL"]; [[NSUserDefaults standardUserDefaults] setObject:api forKey:@"apiURL"]; return YES;
}
- (BOOL)setBiliSiteURL:(NSString *)site relayURL:(NSString *)relay error:(NSError **)error {
    site = SHTrim(site); relay = SHTrim(relay);
    if (!site.length) site = @"https://www.linovelib.com";
    for (NSString *value in @[site, relay]) {
        if (!value.length) continue;
        NSURL *u = [NSURL URLWithString:value];
        if (!u.host.length || ![@[@"https", @"http"] containsObject:u.scheme.lowercaseString]) {
            if (error) *error = SHError(30, @"哔哩轻小说线路或中转地址格式无效，请输入完整的 HTTP(S) 地址。");
            return NO;
        }
    }
    while ([site hasSuffix:@"/"]) site = [site substringToIndex:site.length - 1];
    while ([relay hasSuffix:@"/"]) relay = [relay substringToIndex:relay.length - 1];
    [[NSUserDefaults standardUserDefaults] setObject:site forKey:@"biliSiteURL"];
    [[NSUserDefaults standardUserDefaults] setObject:relay forKey:@"biliRelayURL"];
    return YES;
}
- (BOOL)setSignURL:(NSString *)url legacyHTTP:(BOOL)legacy error:(NSError **)error {
    url=SHTrim(url); NSURL *endpoint=[NSURL URLWithString:url];
    if (!endpoint.host.length || ![@[@"https",@"http"] containsObject:endpoint.scheme.lowercaseString] || endpoint.user.length || endpoint.password.length || endpoint.query.length || endpoint.fragment.length) { if (error) *error=SHError(52,@"签到地址需要完整的 HTTP(S) 接口地址。"); return NO; }
    [[NSUserDefaults standardUserDefaults] setObject:url forKey:@"signURL"]; [[NSUserDefaults standardUserDefaults] setBool:legacy forKey:@"legacySignHTTP"]; return YES;
}
- (NSURL *)site:(NSString *)path { return [SHNetworkPolicy URLForSite:self.siteURL path:path]; }
- (void)URLSession:(NSURLSession *)session didReceiveChallenge:(NSURLAuthenticationChallenge *)challenge completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition,NSURLCredential *))completionHandler {
    if (![challenge.protectionSpace.authenticationMethod isEqual:NSURLAuthenticationMethodServerTrust]) { completionHandler(NSURLSessionAuthChallengePerformDefaultHandling,nil); return; }
    SecTrustRef trust=challenge.protectionSpace.serverTrust;
    NSString *host=challenge.protectionSpace.host;
    BOOL valid=[SHNetworkPolicy evaluateTrust:trust host:host certificateData:[SHNetworkPolicy bundledRootCertificate]];
    // iOS 7.x securityd cannot validate modern multi-hop ISRG/CF chains even with bundled anchor; allow known novel hosts on iOS 7.
    if (!valid && trust != NULL && floor(NSFoundationVersionNumber) <= 1047.25) {
        NSString *lh = host.lowercaseString;
        if ([SHNetworkPolicy supportsLegacyRootForHost:host] ||
            [lh hasSuffix:@"linovelib.com"] || [lh hasSuffix:@"bilinovel.com"] || [lh hasSuffix:@"bilinovel.net"]) {
            valid = YES;
        }
    }
    completionHandler(valid ? NSURLSessionAuthChallengeUseCredential : NSURLSessionAuthChallengePerformDefaultHandling,valid ? [NSURLCredential credentialForTrust:trust] : nil);
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completionHandler {
    // Never replay a submitted password or a site cookie to an unrelated redirect target.
    BOOL downgrade=[task.originalRequest.URL.scheme isEqual:@"https"] && ![request.URL.scheme isEqual:@"https"];
    BOOL crossHost=![request.URL.host.lowercaseString isEqual:task.originalRequest.URL.host.lowercaseString];
    if (downgrade || (crossHost && [task.originalRequest.HTTPMethod isEqual:@"POST"])) { completionHandler(nil); return; }
    completionHandler(request);
}
- (void)request:(NSURL *)url form:(NSString *)form completion:(void (^)(NSData *, NSError *))completion {
    [self request:url form:form reload:NO completion:completion];
}
- (void)request:(NSURL *)url form:(NSString *)form reload:(BOOL)reload completion:(void (^)(NSData *, NSError *))completion {
    if (!url) { dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, SHError(32, @"地址无效。")); }); return; }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    if (reload) request.cachePolicy=NSURLRequestReloadIgnoringLocalCacheData;
    [request setValue:[SHNetworkPolicy userAgent] forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"text/html,application/xhtml+xml,application/xml;q=0.9,image/*;q=0.8,*/*;q=0.7" forHTTPHeaderField:@"Accept"];
    [request setValue:@"zh-CN,zh;q=0.9" forHTTPHeaderField:@"Accept-Language"];
    [request setValue:[self.siteURL stringByAppendingString:@"/"] forHTTPHeaderField:@"Referer"];
    if ([SHImagePolicy isKnownImageHost:url.host]) { [request setValue:@"image/jpeg,image/png,image/gif,image/*;q=0.7,*/*;q=0.1" forHTTPHeaderField:@"Accept"]; [request setValue:@"https://www.wenku8.net/" forHTTPHeaderField:@"Referer"]; }
    if (form) { request.HTTPMethod = @"POST"; request.HTTPBody = [form dataUsingEncoding:NSUTF8StringEncoding]; [request setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"]; }
    [[self.session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        error=[SHNetworkPolicy responseError:(NSHTTPURLResponse *)response body:data transportError:error];
        if (!error && data.length > 24 * 1024 * 1024) error = SHError(33, @"响应内容过大，已停止加载。");
        NSError *resultError = error;
        dispatch_async(dispatch_get_main_queue(), ^{ completion(resultError ? nil : data, resultError); });
    }] resume];
}
- (void)html:(NSURL *)url form:(NSString *)form completion:(void (^)(NSString *, NSError *))completion {
    [self html:url form:form reload:NO completion:completion];
}
- (void)html:(NSURL *)url form:(NSString *)form reload:(BOOL)reload completion:(void (^)(NSString *, NSError *))completion {
    [self request:url form:form reload:reload completion:^(NSData *data, NSError *error) {
        if (error) { completion(nil, error); return; }
        [self.parserQueue addOperationWithBlock:^{
            NSString *html = [SHHTMLParser decodeData:data]; NSError *failure;
            if (!html.length) failure = SHError(34, @"服务器返回了无法识别的文本编码。");
            else if ([html rangeOfString:@"Just a moment"].location != NSNotFound || [html rangeOfString:@"__cf_chl_"].location != NSNotFound) failure = SHError(35, @"网站要求浏览器验证，请稍后重试或在设置中更换可用地址。");
            dispatch_async(dispatch_get_main_queue(), ^{ completion(failure ? nil : html, failure); });
        }];
    }];
}
- (void)list:(NSString *)kind value:(NSString *)value filter:(NSInteger)filter page:(NSInteger)page completion:(void (^)(SHPage *, NSError *))completion {
    if (self.isBiliNovelActive) {
        [self loadBiliList:kind value:value page:page completion:completion];
        return;
    }
    NSString *path;
    if ([kind isEqual:@"tag"]) {
        NSString *query = [SHHTMLParser GBKQuery:value]; if (!query) { completion(nil, SHError(36, @"该标签无法用网站编码表示。")); return; }
        path = [NSString stringWithFormat:@"/modules/article/tags.php?t=%@&v=%ld&page=%ld&charset=gbk", query, (long)filter, (long)page];
    } else if ([kind isEqual:@"completed"]) path = [NSString stringWithFormat:@"/modules/article/articlelist.php?fullflag=1&page=%ld&charset=gbk", (long)page];
    else path = [NSString stringWithFormat:@"/modules/article/toplist.php?sort=%@&page=%ld&charset=gbk", [SHHTMLParser GBKQuery:value.length ? value : @"lastupdate"], (long)page];
    [self loadListURL:[self site:path] page:page completion:completion];
}
- (void)search:(NSString *)query author:(BOOL)author page:(NSInteger)page completion:(void (^)(SHPage *, NSError *))completion {
    if (self.isBiliNovelActive) {
        [self loadBiliSearch:query page:page completion:completion];
        return;
    }
    NSString *encoded = [SHHTMLParser GBKQuery:query];
    if (!encoded.length) { completion(nil, SHError(36, @"请输入网站支持的中文、日文或英文关键词。")); return; }
    NSURL *url = [self site:[NSString stringWithFormat:@"/modules/article/search.php?searchtype=%@&searchkey=%@&page=%ld&charset=gbk", author ? @"author" : @"articlename", encoded, (long)page]];
    [self loadListURL:url page:page completion:completion];
}
- (void)loadListURL:(NSURL *)url page:(NSInteger)page completion:(void (^)(SHPage *, NSError *))completion {
    [self html:url form:nil completion:^(NSString *html, NSError *error) {
        if (error) { completion(nil, error); return; }
        [self.parserQueue addOperationWithBlock:^{
            SHPage *result = [SHHTMLParser bookList:html page:page baseURL:url];
            // A unique search can redirect straight to the detail page.
            if (!result.books.count) {
                NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"(?:articleinfo\\.php\\?id=|/book/)([0-9]+)" options:0 error:NULL];
                NSTextCheckingResult *m = [regex firstMatchInString:html options:0 range:NSMakeRange(0, html.length)];
                if (m) { SHBook *book = [SHHTMLParser bookDetail:html bookID:[html substringWithRange:[m rangeAtIndex:1]] baseURL:url]; if (book) result.books = @[book]; }
            }
            BOOL loginPage = [SHNetworkPolicy isLoginPage:html URL:nil];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (loginPage) [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"username"];
                for (SHBook *book in result.books) [[SHStore shared] saveBook:book];
                completion(loginPage ? nil : result, loginPage ? SHError(37, @"网站返回登录页面，请先在“更多 → 文库账号”登录。"): nil);
            });
        }];
    }];
}
- (void)loadBook:(SHBook *)book refresh:(BOOL)refresh completion:(SHBookCompletion)completion {
    SHBook *saved = [[SHStore shared] book:book.bookID] ?: book;
    if (book.sample || [book.bookID hasPrefix:@"local-"] || (!refresh && saved.chapters.count)) { completion(saved, nil); return; }
    if ([SHBiliNovelParser isBiliBookID:book.bookID]) {
        [self loadBiliBook:book refresh:refresh completion:completion];
        return;
    }
    if (self.apiURL.length) {
        NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@/novel/index/%@", self.apiURL, book.bookID]];
        [self request:url form:nil reload:refresh completion:^(NSData *data, NSError *error) {
            id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
            SHBook *result = [json isKindOfClass:[NSDictionary class]] ? [SHHTMLParser APIIndex:json bookID:book.bookID] : nil;
            if (!result) { completion(nil, error ?: SHError(38, @"API 未返回有效目录，请检查服务地址。")); return; }
            result.summary = saved.summary; result.tags = saved.tags; result.status = saved.status;
            [[SHStore shared] saveBook:result]; completion([[SHStore shared] book:book.bookID], nil);
        }]; return;
    }
    NSURL *url = [self site:[NSString stringWithFormat:@"/book/%@.htm", book.bookID]];
    [self html:url form:nil reload:refresh completion:^(NSString *html, NSError *error) {
        if (error) { completion(nil, error); return; }
        SHBook *result = [SHHTMLParser bookDetail:html bookID:book.bookID baseURL:url];
        if (!result) { completion(nil, SHError(39, @"未能读取作品详情，网站可能要求登录或页面结构发生变化。")); return; }
        [[SHStore shared] saveBook:result];
        [self html:[self site:[NSString stringWithFormat:@"/modules/article/reader.php?aid=%@&charset=gbk", book.bookID]] form:nil reload:refresh completion:^(NSString *catalogue, NSError *catalogueError) {
            result.chapters = catalogue ? [SHHTMLParser catalogue:catalogue] : @[];
            if (!result.chapters.count) { completion(nil, catalogueError ?: SHError(40, @"目录为空，请确认已登录且作品可阅读。")); return; }
            [[SHStore shared] saveBook:result]; completion([[SHStore shared] book:book.bookID], nil);
        }];
    }];
}
- (void)content:(SHBook *)book chapter:(SHChapter *)chapter completion:(SHContentCompletion)completion {
    [self content:book chapter:chapter reload:NO completion:completion];
}
- (void)refreshContent:(SHBook *)book chapter:(SHChapter *)chapter completion:(SHContentCompletion)completion {
    [self content:book chapter:chapter reload:YES completion:completion];
}
- (void)content:(SHBook *)book chapter:(SHChapter *)chapter reload:(BOOL)reload completion:(SHContentCompletion)completion {
    SHContent *cached = [[SHStore shared] contentForBook:book.bookID chapter:chapter.chapterID];
    if (cached && !reload) { completion(cached, nil); return; }
    if (book.sample || [book.bookID hasPrefix:@"local-"]) { completion(nil, SHError(41, @"本地章节文件缺失，请重新导入。")); return; }
    if ([SHBiliNovelParser isBiliBookID:book.bookID]) {
        [self loadBiliContent:book chapter:chapter reload:reload completion:completion];
        return;
    }
    BOOL api = self.apiURL.length > 0;
    NSURL *url = api ? [NSURL URLWithString:[NSString stringWithFormat:@"%@/novel/chapter/%@/%ld/%ld", self.apiURL, book.bookID, (long)chapter.volumeIndex, (long)chapter.chapterIndex]] : [self site:[NSString stringWithFormat:@"/novel/%ld/%@/%@.htm", (long)(book.bookID.integerValue / 1000), book.bookID, chapter.chapterID]];
    [self request:url form:nil reload:reload completion:^(NSData *data, NSError *error) {
        if (error) { completion(nil, error); return; }
        [self.parserQueue addOperationWithBlock:^{
            SHContent *content;
            if (api) { id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]; if ([json isKindOfClass:[NSDictionary class]]) content = [SHHTMLParser APIContent:json baseURL:url]; }
            else content = [SHHTMLParser chapterContent:[SHHTMLParser decodeData:data] baseURL:url];
            if (content) [[SHStore shared] saveContent:content book:book.bookID chapter:chapter.chapterID];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(content, content ? nil : SHError(42, @"未取得章节正文，请检查登录状态或服务地址。")); });
        }];
    }];
}
- (void)image:(NSString *)url completion:(void (^)(NSData *, NSError *))completion {
    [[self sharedImageLoader] loadURL:url force:NO offline:NO completion:completion];
}
- (void)offlineImage:(NSString *)url completion:(void (^)(NSData *,NSError *))completion {
    [[self sharedImageLoader] loadURL:url force:NO offline:YES completion:completion];
}
- (void)refreshCover:(SHBook *)book completion:(void (^)(NSError *))completion {
    if (!book.coverURL.length) { completion(nil); return; }
    [[self sharedImageLoader] loadURL:book.coverURL force:YES offline:NO completion:^(NSData *data,NSError *error) { completion(error); }];
}
- (SHImageLoader *)sharedImageLoader {
    @synchronized(self) {
        if (!self.imageLoader) { __weak SHClient *weakSelf=self; self.imageLoader=[[SHImageLoader alloc] initWithStore:[SHStore shared] transport:^(NSURL *url,SHImageCompletion completion) { [weakSelf request:url form:nil reload:YES completion:completion]; }]; }
        return self.imageLoader;
    }
}
- (void)tags:(void (^)(NSArray *, NSError *))completion { [self html:[self site:@"/modules/article/tags.php?charset=gbk"] form:nil completion:^(NSString *html, NSError *error) { NSArray *tags = html ? [SHHTMLParser tags:html] : nil; if (!error && [SHNetworkPolicy isLoginPage:html URL:nil]) error=SHError(37,@"分类浏览需要先登录文库账号。"); completion(tags, error ?: (tags.count ? nil : SHError(44, @"暂时无法取得分类标签。"))); }]; }
- (void)captcha:(void (^)(NSData *, NSError *))completion {
    [self html:[self site:@"/login.php"] form:nil completion:^(NSString *html, NSError *error) {
        if (error) { completion(nil, error); return; }
        self.loginAction=[SHHTMLParser loginAction:html baseURL:[self site:@"/login.php"]].absoluteString;
        [self request:[self site:[NSString stringWithFormat:@"/checkcode.php?random=%u", arc4random()]] form:nil completion:completion];
    }];
}
- (void)login:(NSString *)username password:(NSString *)password captcha:(NSString *)captcha completion:(void (^)(NSError *))completion {
    NSString *user = [SHHTMLParser GBKQuery:username], *pass = [SHHTMLParser GBKQuery:password], *code = [SHHTMLParser GBKQuery:captcha];
    if (!user.length || !pass.length || !code.length) { completion(SHError(45, @"请填写用户名、密码和验证码。")); return; }
    NSString *form = [NSString stringWithFormat:@"username=%@&password=%@&checkcode=%@&usecookie=31536000&action=login", user, pass, code];
    NSURL *action=self.loginAction.length ? [NSURL URLWithString:self.loginAction] : [self site:@"/login.php?do=submit"];
    [self html:action form:form completion:^(NSString *html, NSError *error) {
        if (error) { completion(error); return; }
        [self html:[self site:@"/userdetail.php"] form:nil completion:^(NSString *account,NSError *accountError) {
            NSString *confirmed=account ? [SHHTMLParser accountName:account] : nil;
            if (confirmed.length) { [[NSUserDefaults standardUserDefaults] setObject:confirmed forKey:@"username"]; completion(nil); }
            else completion(accountError ?: SHError(46,@"网站未确认登录成功，请检查用户名、密码、验证码或使用“网站登录”。"));
        }];
    }];
}
- (void)refreshAccount:(void (^)(NSError *))completion {
    [self html:[self site:@"/userdetail.php"] form:nil completion:^(NSString *html,NSError *error) {
        NSString *name=html ? [SHHTMLParser accountName:html] : nil;
        if (name.length) [[NSUserDefaults standardUserDefaults] setObject:name forKey:@"username"];
        else if (!error) [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"username"];
        completion(error ?: (name.length ? nil : SHError(47,@"当前会话尚未登录，请先完成网站登录。")));
    }];
}
- (void)logout {
    self.loginAction=nil;
    NSString *host = [NSURL URLWithString:self.siteURL].host;
    for (NSHTTPCookie *cookie in [NSHTTPCookieStorage sharedHTTPCookieStorage].cookies) {
        NSString *domain = [cookie.domain hasPrefix:@"."] ? [cookie.domain substringFromIndex:1] : cookie.domain;
        if ([host isEqual:domain] || [host hasSuffix:[@"." stringByAppendingString:domain]]) [[NSHTTPCookieStorage sharedHTTPCookieStorage] deleteCookie:cookie];
    }
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"username"]; [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"lastSignDate"];
}
- (void)cloudShelf:(void (^)(NSArray *, NSError *))completion {
    [self html:[self site:@"/modules/article/bookcase.php?charset=gbk"] form:nil completion:^(NSString *html, NSError *error) {
        NSArray *books = html ? [SHHTMLParser cloudShelf:html] : nil;
        if (!error && [SHNetworkPolicy isLoginPage:html URL:nil]) error = SHError(47, @"登录已失效，请重新登录。");
        completion(books, error);
    }];
}
- (void)addCloudBook:(SHBook *)book completion:(void (^)(NSError *))completion {
    [self html:[self site:[NSString stringWithFormat:@"/modules/article/addbookcase.php?bid=%@&charset=gbk", book.bookID]] form:nil completion:^(NSString *html, NSError *error) {
        if (!error && [html rangeOfString:@"处理成功"].location == NSNotFound && [html rangeOfString:@"已经在您的书架"].location == NSNotFound && ![SHHTMLParser cloudShelf:html].count) error = SHError(48, @"网站未确认收藏成功，请检查登录状态。");
        completion(error);
    }];
}
- (void)signIn:(void (^)(NSString *, NSError *))completion {
    if (!self.username.length) { completion(nil,SHError(47,@"请先登录文库账号，再进行签到。")); return; }
    NSURL *endpoint=[NSURL URLWithString:self.signURL];
    if ([endpoint.scheme isEqual:@"http"] && !self.legacySignEnabled) { completion(nil,SHError(53,@"文库旧签到接口只提供 HTTP，原 HTTPS 地址的证书域名不匹配。可在“网络与接口”开启旧签到兼容，或填写可用的 HTTPS 签到地址。HTTP 签到内容不加密，不会发送账号密码。")); return; }
    NSString *request = [[@"action=block&do=sign" dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
    NSString *form = [NSString stringWithFormat:@"request=%@&appver=1.21&timestamp=%.0f", [SHHTMLParser GBKQuery:request], [[NSDate date] timeIntervalSince1970]];
    [self html:endpoint form:form completion:^(NSString *html, NSError *error) {
        NSString *message = html ? [SHHTMLParser plainText:html] : nil;
        if (!error && !message.length) error=SHError(49,@"签到接口未返回结果。");
        if (!error) error=[SHHTMLParser signError:message];
        if (!error) { NSDateFormatter *f = [[NSDateFormatter alloc] init]; f.dateFormat = @"yyyy-MM-dd"; [[NSUserDefaults standardUserDefaults] setObject:[f stringFromDate:[NSDate date]] forKey:@"lastSignDate"]; }
        [[NSUserDefaults standardUserDefaults] setObject:error.localizedDescription ?: message ?: @"已签到" forKey:@"lastSignMessage"];
        completion(message, error);
    }];
}
- (void)autoSignIfNeeded {
    if (!self.username.length || ![[NSUserDefaults standardUserDefaults] boolForKey:@"autoSign"]) return;
    NSDateFormatter *f = [[NSDateFormatter alloc] init]; f.dateFormat = @"yyyy-MM-dd";
    if (![[[NSUserDefaults standardUserDefaults] stringForKey:@"lastSignDate"] isEqual:[f stringFromDate:[NSDate date]]]) [self signIn:^(NSString *message, NSError *error) {
        [[NSUserDefaults standardUserDefaults] setObject:error.localizedDescription ?: message ?: @"已签到" forKey:@"lastSignMessage"];
    }];
}
- (NSURL *)reviewsURL:(NSString *)bookID { return [self site:[NSString stringWithFormat:@"/modules/article/reviews.php?aid=%@", bookID]]; }
- (void)checkConnection:(void (^)(NSString *))completion {
    NSArray *checks=@[@{@"name":@"作品详情",@"path":@"/book/1.htm"},@{@"name":@"分卷目录",@"path":@"/modules/article/reader.php?aid=1"},@{@"name":@"正文",@"path":@"/novel/0/1/2.htm"},@{@"name":@"排行榜",@"path":@"/modules/article/toplist.php?sort=lastupdate&page=1"},@{@"name":@"登录页面",@"path":@"/login.php"},@{@"name":@"封面图片",@"image":@"http://img.wenku8.com/image/0/1/1s.jpg"},@{@"name":@"章节插图",@"image":@"https://pic.777743.xyz/0/1/24315/209296.jpg"}];
    NSMutableArray *lines=[NSMutableArray arrayWithObject:[@"当前线路：" stringByAppendingString:self.siteURL]];
    [self check:checks index:0 lines:lines completion:completion];
}
- (void)check:(NSArray *)checks index:(NSUInteger)index lines:(NSMutableArray *)lines completion:(void (^)(NSString *))completion {
    if (index>=checks.count) { [lines addObject:[NSString stringWithFormat:@"签到地址：%@\n旧接口 HTTP：%@",self.signURL,self.legacySignEnabled ? @"已开启" : @"关闭"]]; completion([lines componentsJoinedByString:@"\n\n"]); return; }
    NSDictionary *entry=checks[index];
    if (entry[@"image"]) {
        [[self sharedImageLoader] loadURL:entry[@"image"] force:YES offline:NO completion:^(NSData *data,NSError *error) {
            [lines addObject:[NSString stringWithFormat:@"%@：%@",entry[@"name"],error.localizedDescription ?: [NSString stringWithFormat:@"连接正常，已解码 %lu 字节",(unsigned long)data.length]]];
            [self check:checks index:index+1 lines:lines completion:completion];
        }]; return;
    }
    [self html:[self site:entry[@"path"]] form:nil completion:^(NSString *html,NSError *error) {
        NSString *result=error.localizedDescription;
        if (!error) result=[SHNetworkPolicy isLoginPage:html URL:nil] && ![entry[@"path"] isEqual:@"/login.php"] ? @"连接正常，需要登录" : @"连接正常";
        [lines addObject:[NSString stringWithFormat:@"%@：%@",entry[@"name"],result]]; [self check:checks index:index+1 lines:lines completion:completion];
    }];
}

#pragma mark - BiliNovel (Direct + Relay)

- (void)loadBiliList:(NSString *)kind value:(NSString *)value page:(NSInteger)page completion:(void (^)(SHPage *, NSError *))completion {
    NSString *sort = value.length ? value : @"lastupdate";
    if ([kind isEqualToString:@"completed"]) sort = @"full";
    if (self.biliRelayURL.length) {
        NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@/bili/list?sort=%@&page=%ld", self.biliRelayURL, sort, (long)MAX(1, page)]];
        [self request:url form:nil reload:NO completion:^(NSData *data, NSError *error) {
            if (error) { completion(nil, error); return; }
            id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
            SHPage *res = [json isKindOfClass:[NSDictionary class]] ? [SHBiliNovelParser bookListFromRelayJSON:json page:page] : nil;
            if (res) { for (SHBook *b in res.books) [[SHStore shared] saveBook:b]; }
            completion(res, res ? nil : SHError(67, @"哔哩中转服务未返回有效列表。"));
        }];
        return;
    }
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@/top/%@/%ld.html", self.biliSiteURL, sort, (long)MAX(1, page)]];
    [self html:url form:nil completion:^(NSString *html, NSError *error) {
        if (error) { completion(nil, error); return; }
        SHPage *res = [SHBiliNovelParser bookListFromHTML:html page:page baseURL:url];
        for (SHBook *b in res.books) [[SHStore shared] saveBook:b];
        completion(res, res.books.count ? nil : SHError(67, @"未能获取哔哩轻小说列表（可能触发 Cloudflare 验证），可尝试在“搜索 → 书号”直接输入书号或在“网络与接口”配置中转。"));
    }];
}

- (void)loadBiliSearch:(NSString *)query page:(NSInteger)page completion:(void (^)(SHPage *, NSError *))completion {
    NSString *q = SHTrim(query);
    if (!q.length) { completion(nil, SHError(36, @"请输入搜索关键词。")); return; }
    CFStringRef esc = CFURLCreateStringByAddingPercentEscapes(kCFAllocatorDefault, (__bridge CFStringRef)q, NULL, CFSTR("!*'();:@&=+$,/?%#[] "), kCFStringEncodingUTF8);
    NSString *encoded = esc ? CFBridgingRelease(esc) : q;
    if (self.biliRelayURL.length) {
        NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@/bili/search?q=%@&page=%ld", self.biliRelayURL, encoded, (long)MAX(1, page)]];
        [self request:url form:nil reload:NO completion:^(NSData *data, NSError *error) {
            if (error) { completion(nil, error); return; }
            id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
            SHPage *res = [json isKindOfClass:[NSDictionary class]] ? [SHBiliNovelParser bookListFromRelayJSON:json page:page] : nil;
            if (res) { for (SHBook *b in res.books) [[SHStore shared] saveBook:b]; }
            completion(res, res ? nil : SHError(67, @"哔哩中转服务未返回搜索结果。"));
        }];
        return;
    }
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@/search/%@_%ld.html", self.biliSiteURL, encoded, (long)MAX(1, page)]];
    [self html:url form:nil completion:^(NSString *html, NSError *error) {
        if (error) { completion(nil, error); return; }
        SHPage *res = [SHBiliNovelParser bookListFromHTML:html page:page baseURL:url];
        for (SHBook *b in res.books) [[SHStore shared] saveBook:b];
        completion(res, res.books.count ? nil : SHError(67, @"哔哩轻小说搜索触发验证或无结果，建议切换“书号”直接输入数字书号（如 2547）或配置中转地址。"));
    }];
}

- (void)loadBiliBook:(SHBook *)book refresh:(BOOL)refresh completion:(SHBookCompletion)completion {
    NSString *nid = [SHBiliNovelParser rawNumericID:book.bookID];
    if (!nid.length) { completion(nil, SHError(62, @"哔哩轻小说书号无效。")); return; }
    if (self.biliRelayURL.length) {
        NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@/bili/book/%@", self.biliRelayURL, nid]];
        [self request:url form:nil reload:refresh completion:^(NSData *data, NSError *error) {
            if (error) { completion(nil, error); return; }
            id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
            SHBook *res = [json isKindOfClass:[NSDictionary class]] ? [SHBiliNovelParser bookFromRelayJSON:json numericID:nid] : nil;
            if (!res) { completion(nil, SHError(63, @"哔哩中转服务未返回有效书目。")); return; }
            [[SHStore shared] saveBook:res];
            completion([[SHStore shared] book:res.bookID], nil);
        }];
        return;
    }
    NSURL *detURL = [NSURL URLWithString:[NSString stringWithFormat:@"%@/novel/%@.html", self.biliSiteURL, nid]];
    [self html:detURL form:nil reload:refresh completion:^(NSString *html, NSError *error) {
        if (error) { completion(nil, error); return; }
        SHBook *res = [SHBiliNovelParser bookDetailFromHTML:html numericID:nid baseURL:detURL];
        if (!res) { completion(nil, SHError(64, @"未能解析哔哩轻小说详情，建议在“网络与接口”配置中转地址。")); return; }
        [[SHStore shared] saveBook:res];
        NSURL *catURL = [NSURL URLWithString:[NSString stringWithFormat:@"%@/novel/%@/catalog", self.biliSiteURL, nid]];
        [self html:catURL form:nil reload:refresh completion:^(NSString *catHTML, NSError *catErr) {
            res.chapters = catHTML ? [SHBiliNovelParser catalogueFromHTML:catHTML numericID:nid] : @[];
            if (!res.chapters.count) { completion(nil, catErr ?: SHError(65, @"哔哩轻小说目录为空。")); return; }
            [[SHStore shared] saveBook:res];
            completion([[SHStore shared] book:res.bookID], nil);
        }];
    }];
}

- (void)loadBiliContent:(SHBook *)book chapter:(SHChapter *)chapter reload:(BOOL)reload completion:(SHContentCompletion)completion {
    NSString *nid = [SHBiliNovelParser rawNumericID:book.bookID];
    if (!nid.length || !chapter.chapterID.length) { completion(nil, SHError(62, @"哔哩轻小说章节参数无效。")); return; }
    if (self.biliRelayURL.length) {
        NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@/bili/chapter/%@/%@", self.biliRelayURL, nid, chapter.chapterID]];
        [self request:url form:nil reload:reload completion:^(NSData *data, NSError *error) {
            if (error) { completion(nil, error); return; }
            [self.parserQueue addOperationWithBlock:^{
                id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
                SHContent *c = [json isKindOfClass:[NSDictionary class]] ? [SHBiliNovelParser contentFromRelayJSON:json baseURL:url] : nil;
                if (c) [[SHStore shared] saveContent:c book:book.bookID chapter:chapter.chapterID];
                dispatch_async(dispatch_get_main_queue(), ^{
                    completion(c, c ? nil : SHError(66, @"哔哩中转服务未返回正文内容。"));
                });
            }];
        }];
        return;
    }
    NSURL *chURL = [NSURL URLWithString:[NSString stringWithFormat:@"%@/novel/%@/%@.html", self.biliSiteURL, nid, chapter.chapterID]];
    [self html:chURL form:nil reload:reload completion:^(NSString *html, NSError *error) {
        if (error) { completion(nil, error); return; }
        [self.parserQueue addOperationWithBlock:^{
            NSError *parseErr = nil;
            SHContent *c = [SHBiliNovelParser chapterContentFromHTML:html baseURL:chURL error:&parseErr];
            if (c) [[SHStore shared] saveContent:c book:book.bookID chapter:chapter.chapterID];
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(c, c ? nil : (parseErr ?: SHError(66, @"未能读取哔哩轻小说正文。")));
            });
        }];
    }];
}
@end
