#import "SHSettingsControllers.h"
#import "SHLibraryControllers.h"
#import "SHReaderSettings.h"
#import "SHStore.h"
#import "SHClient.h"
#import "SHDownloadManager.h"
#import "SHNetworkPolicy.h"

@interface SHReaderMetricCell : UITableViewCell
@property (nonatomic,strong) UILabel *name;
@property (nonatomic,strong) UIButton *valueButton;
@property (nonatomic,strong) UISlider *slider;
@end
@implementation SHReaderMetricCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if ((self=[super initWithStyle:style reuseIdentifier:identifier])) {
        self.selectionStyle=UITableViewCellSelectionStyleNone; self.name=[[UILabel alloc] init]; self.name.font=[UIFont systemFontOfSize:14];
        self.valueButton=[UIButton buttonWithType:UIButtonTypeSystem]; self.valueButton.titleLabel.font=[UIFont systemFontOfSize:14]; self.valueButton.contentHorizontalAlignment=UIControlContentHorizontalAlignmentRight;
        self.slider=[[UISlider alloc] init]; [self.contentView addSubview:self.name]; [self.contentView addSubview:self.valueButton]; [self.contentView addSubview:self.slider];
    } return self;
}
- (void)layoutSubviews { [super layoutSubviews]; CGFloat width=self.contentView.bounds.size.width; self.name.frame=CGRectMake(16,5,MAX(80,width-160),30); self.valueButton.frame=CGRectMake(width-140,0,124,40); self.slider.frame=CGRectMake(16,38,width-32,30); }
@end

@interface SHReaderSettingsController () <UIAlertViewDelegate>
@property (nonatomic,copy) NSArray *metrics;
@property (nonatomic,strong) NSMutableDictionary *pendingValues;
@property (nonatomic,strong) NSTimer *valueTimer;
@property (nonatomic,assign) NSInteger inputMetric;
@end
@implementation SHReaderSettingsController
- (instancetype)init { if ((self=[super initWithStyle:UITableViewStyleGrouped])) self.title=@"阅读设置"; return self; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.metrics=[SHReaderSettings adjustableMetrics]; self.pendingValues=[NSMutableDictionary dictionary];
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"恢复默认" style:UIBarButtonItemStylePlain target:self action:@selector(reset)];
    if (self.navigationController.viewControllers.count==1) self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(done)];
}
- (void)done { [self flushValues]; [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)reset { [self.valueTimer invalidate]; self.valueTimer=nil; [self.pendingValues removeAllObjects]; [[SHReaderSettings shared] reset]; [self.tableView reloadData]; }
- (void)viewWillDisappear:(BOOL)animated { [self flushValues]; [super viewWillDisappear:animated]; }
- (void)dealloc { [self.valueTimer invalidate]; }
- (NSArray *)statusKeys { return @[@"readerTopStatus",@"readerBottomStatus",@"systemStatusBar",@"statusTime",@"statusBattery",@"statusChapterTitle",@"statusChapterProgress",@"statusBookProgress",@"statusPages"]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 5; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return [@[@2,@5,@5,@5,@9][section] integerValue]; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return @[@"阅读方式与主题",@"文字排版",@"正文留白与滚动",@"阅读习惯",@"阅读状态栏"][section]; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section==0) return @"原生滚动阅读。轻点插图可放大查看，长按正文可复制段落。";
    if (section==1) return @"点击右侧数值可以直接输入。首行默认缩进 2 个字符；段落间距 15 等于旧版 0，默认 29 保持原留白。";
    if (section==2) return @"左右边距可以独立调整。宽屏下正文最大宽度为 760 点。设置会即时应用并保存。";
    if (section==3) return @"首行缩进默认开启，可在“文字排版”调整字符数。点击正文中央可显示或隐藏菜单；开启点击翻屏后，两侧可上下翻屏。";
    if (section==4) return @"顶部和底部信息栏可分别关闭，收起阅读菜单后仍显示。全书进度按章节估算；屏数随字号、留白和屏幕变化。iOS 系统状态栏可另行开关。";
    return nil;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)p {
    SHReaderSettings *s=[SHReaderSettings shared];
    if (p.section==1 || p.section==2) {
        NSInteger index=p.section==1 ? p.row : p.row+5; NSArray *metric=self.metrics[index];
        SHReaderMetricCell *cell=[tableView dequeueReusableCellWithIdentifier:@"metric"];
        if (!cell) {
            cell=[[SHReaderMetricCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"metric"];
            [cell.slider addTarget:self action:@selector(slider:) forControlEvents:UIControlEventValueChanged];
            [cell.slider addTarget:self action:@selector(sliderEnded:) forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel];
            [cell.valueButton addTarget:self action:@selector(editValue:) forControlEvents:UIControlEventTouchUpInside];
        }
        double value=self.pendingValues[metric[0]] ? [self.pendingValues[metric[0]] doubleValue] : [s number:metric[0]];
        cell.name.text=metric[1]; cell.slider.minimumValue=[metric[2] floatValue]; cell.slider.maximumValue=[metric[3] floatValue]; cell.slider.value=value; cell.slider.tag=index; cell.slider.accessibilityLabel=metric[1];
        cell.valueButton.tag=index; cell.valueButton.accessibilityLabel=[metric[1] stringByAppendingString:@"，点击输入数值"]; [cell.valueButton setTitle:[NSString stringWithFormat:@"%g %@",value,metric[5]] forState:UIControlStateNormal]; return cell;
    }
    UITableViewCell *cell=SHCell(tableView,@"setting",UITableViewCellStyleValue1); cell.accessoryView=nil;
    if (p.section==0) {
        cell.textLabel.text=@[@"阅读主题",@"正文字体"][p.row];
        cell.detailTextLabel.text=p.row==0 ? @[@"纸张",@"纯白",@"护眼",@"夜间"][(NSInteger)[s number:@"theme"]] : @[@"系统字体",@"宋体",@"黑体"][(NSInteger)[s number:@"font"]];
        cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
    } else {
        NSString *key=p.section==4 ? [self statusKeys][p.row] : @[@"indent",@"justify",@"keepAwake",@"autoNext",@"tapPaging"][p.row];
        cell.textLabel.text=p.section==4 ? @[@"顶部信息栏",@"底部信息栏",@"iOS 系统状态栏",@"显示时间",@"显示电量",@"显示章节标题",@"显示本章进度",@"显示全书估算进度",@"显示本章屏数"][p.row] : @[@"首行缩进",@"两端对齐",@"阅读时保持亮屏",@"自动滚动时续读下一章",@"点击正文两侧翻屏"][p.row];
        UISwitch *toggle=[[UISwitch alloc] init]; toggle.on=[s number:key]>0; toggle.tag=p.section==4 ? 100+p.row : p.row; [toggle addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged]; cell.accessoryView=toggle; cell.detailTextLabel.text=nil; cell.accessoryType=UITableViewCellAccessoryNone;
    }
    return cell;
}
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)p { return p.section==1 || p.section==2 ? 78 : 48; }
- (void)slider:(UISlider *)slider {
    NSArray *metric=self.metrics[slider.tag]; double step=[metric[4] doubleValue]; double value=round(slider.value/step)*step;
    value=MIN([metric[3] doubleValue],MAX([metric[2] doubleValue],value)); self.pendingValues[metric[0]]=@(value);
    for (SHReaderMetricCell *cell in self.tableView.visibleCells) if ([cell isKindOfClass:[SHReaderMetricCell class]] && cell.slider==slider) [cell.valueButton setTitle:[NSString stringWithFormat:@"%g %@",value,metric[5]] forState:UIControlStateNormal];
    if (!self.valueTimer) { self.valueTimer=[NSTimer timerWithTimeInterval:0.08 target:self selector:@selector(flushValues) userInfo:nil repeats:NO]; [[NSRunLoop mainRunLoop] addTimer:self.valueTimer forMode:NSRunLoopCommonModes]; }
}
- (void)sliderEnded:(UISlider *)slider { [self slider:slider]; [self flushValues]; }
- (void)flushValues { [self.valueTimer invalidate]; self.valueTimer=nil; NSDictionary *values=[self.pendingValues copy]; [self.pendingValues removeAllObjects]; for (NSString *key in values) [[SHReaderSettings shared] setValue:values[key] forSetting:key]; }
- (void)editValue:(UIButton *)button {
    [self flushValues]; self.inputMetric=button.tag; NSArray *metric=self.metrics[button.tag];
    UIAlertView *alert=[[UIAlertView alloc] initWithTitle:metric[1] message:[NSString stringWithFormat:@"输入 %g～%g %@，支持小数。",[metric[2] doubleValue],[metric[3] doubleValue],metric[5]] delegate:self cancelButtonTitle:@"取消" otherButtonTitles:@"确定",nil];
    alert.alertViewStyle=UIAlertViewStylePlainTextInput; UITextField *field=[alert textFieldAtIndex:0]; field.text=[NSString stringWithFormat:@"%g",[[SHReaderSettings shared] number:metric[0]]]; field.keyboardType=UIKeyboardTypeNumbersAndPunctuation; field.clearButtonMode=UITextFieldViewModeWhileEditing; field.autocorrectionType=UITextAutocorrectionTypeNo; [alert show];
}
- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)index {
    if (!index) return; NSArray *metric=self.metrics[self.inputMetric]; NSError *error; NSNumber *number=[[SHReaderSettings shared] numberFromInput:[alertView textFieldAtIndex:0].text forSetting:metric[0] error:&error];
    if (!number) { SHShowError(error); return; } [[SHReaderSettings shared] setValue:number forSetting:metric[0]]; [self.tableView reloadData];
}
- (void)toggle:(UISwitch *)toggle { [[SHReaderSettings shared] setValue:@(toggle.on) forSetting:toggle.tag>=100 ? [self statusKeys][toggle.tag-100] : @[@"indent",@"justify",@"keepAwake",@"autoNext",@"tapPaging"][toggle.tag]]; }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)p {
    [tableView deselectRowAtIndexPath:p animated:YES]; if (p.section!=0) return;
    NSArray *choices=p.row==0 ? @[@"纸张",@"纯白",@"护眼",@"夜间"] : @[@"系统字体",@"宋体",@"黑体"];
    NSString *key=@[@"theme",@"font"][p.row]; __weak SHReaderSettingsController *w=self;
    [self.navigationController pushViewController:[[SHChoicesController alloc] initWithTitle:@[@"阅读主题",@"正文字体"][p.row] choices:choices selected:[[SHReaderSettings shared] number:key] selection:^(NSInteger i) { [[SHReaderSettings shared] setValue:@(i) forSetting:key]; [w.tableView reloadData]; }] animated:YES];
}
@end

@implementation SHDownloadsController
- (instancetype)init { if ((self=[super initWithStyle:UITableViewStylePlain])) self.title=@"离线下载"; return self; }
- (void)viewDidLoad { [super viewDidLoad]; self.tableView.rowHeight=78; self.tableView.tableFooterView=[[UIView alloc] init]; [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reload) name:SHDownloadsDidChangeNotification object:nil]; [self reload]; }
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (void)reload { [self.tableView reloadData]; SHEmpty(self.tableView,[SHDownloadManager shared].jobs.count ? nil : @"下载后，故事就能随身携带\n\n在作品详情中选择“下载全部章节”"); }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return [SHDownloadManager shared].jobs.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)p {
    NSDictionary *job=[SHDownloadManager shared].jobs[p.row]; UITableViewCell *cell=SHCell(tableView,@"download",UITableViewCellStyleSubtitle); cell.textLabel.text=job[@"title"];
    NSString *state=@{@"running":@"下载中 · 点击暂停",@"paused":@"已暂停 · 点击继续",@"done":@"已完成",@"error":@"下载失败 · 点击重试"}[job[@"state"]] ?: @"等待中";
    cell.detailTextLabel.text=[NSString stringWithFormat:@"%@ / %lu 章  %@\n%@",job[@"index"],(unsigned long)[job[@"chapters"] count],state,SHString(job[@"error"])]; cell.detailTextLabel.numberOfLines=2; cell.detailTextLabel.textColor=[UIColor grayColor]; return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)p { [tableView deselectRowAtIndexPath:p animated:YES]; [[SHDownloadManager shared] toggleJob:[SHDownloadManager shared].jobs[p.row][@"id"]]; }
- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)p { [[SHDownloadManager shared] removeJob:[SHDownloadManager shared].jobs[p.row][@"id"]]; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section { return @"下载包含正文和插图。进入后台后暂停调度，回到前台后继续；退出应用后可点击任务续传。移除任务会保留已缓存章节。"; }
@end

@interface SHAccountController () <UITextFieldDelegate>
@property (nonatomic,strong) UITextField *user;
@property (nonatomic,strong) UITextField *password;
@property (nonatomic,strong) UITextField *code;
@property (nonatomic,strong) UIButton *captchaButton;
@property (nonatomic,assign) BOOL busy;
@end
@implementation SHAccountController
- (instancetype)init { if ((self=[super initWithStyle:UITableViewStyleGrouped])) self.title=@"文库账号"; return self; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.user=[self field:@"用户名或邮箱"]; self.password=[self field:@"密码"]; self.password.secureTextEntry=YES; self.code=[self field:@"验证码"]; self.user.text=[SHClient shared].username;
    self.captchaButton=[UIButton buttonWithType:UIButtonTypeSystem]; self.captchaButton.frame=CGRectMake(0,0,112,38); [self.captchaButton setTitle:@"获取验证码" forState:UIControlStateNormal]; [self.captchaButton addTarget:self action:@selector(captcha) forControlEvents:UIControlEventTouchUpInside];
    if (![SHClient shared].username.length) [self captcha];
}
- (UITextField *)field:(NSString *)placeholder { UITextField *f=[[UITextField alloc] initWithFrame:CGRectMake(16,6,280,36)]; f.placeholder=placeholder; f.autocorrectionType=UITextAutocorrectionTypeNo; f.autocapitalizationType=UITextAutocapitalizationTypeNone; f.delegate=self; f.autoresizingMask=UIViewAutoresizingFlexibleWidth; f.clearButtonMode=UITextFieldViewModeWhileEditing; return f; }
- (void)captcha { if (self.busy) return; self.busy=YES; self.code.text=@""; [self.captchaButton setTitle:@"加载中…" forState:UIControlStateNormal]; [[SHClient shared] captcha:^(NSData *image,NSError *error) { self.busy=NO; UIImage *captcha=[UIImage imageWithData:image]; [self.captchaButton setBackgroundImage:captcha forState:UIControlStateNormal]; [self.captchaButton setTitle:captcha ? @"" : @"点击重试" forState:UIControlStateNormal]; if (error) SHShowError(error); }]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section==0 ? ([SHClient shared].username.length ? 2 : 5) : 4; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    if (p.section==0 && [SHClient shared].username.length && p.row==0) { cell.textLabel.text=[@"已登录 · " stringByAppendingString:[SHClient shared].username]; cell.selectionStyle=UITableViewCellSelectionStyleNone; }
    else if (p.section==0 && (([SHClient shared].username.length && p.row==1) || p.row==4)) { cell.textLabel.text=@"网站登录／验证"; cell.textLabel.textColor=SHTintColor(); cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator; }
    else if (p.section==0 && p.row<3) { UITextField *field=@[self.user,self.password,self.code][p.row]; field.frame=CGRectMake(16,6,tableView.bounds.size.width-(p.row==2 ? 150 : 32),36); [cell.contentView addSubview:field]; if (p.row==2) cell.accessoryView=self.captchaButton; }
    else if (p.section==0) { cell.textLabel.text=@"登录"; cell.textLabel.textColor=SHTintColor(); }
    else {
        cell.textLabel.text=@[@"导入文库书架",@"签到",@"自动签到",@"退出登录"][p.row]; cell.textLabel.textColor=SHTintColor();
        if (p.row==2) { UISwitch *toggle=[[UISwitch alloc] init]; toggle.on=[[NSUserDefaults standardUserDefaults] boolForKey:@"autoSign"]; [toggle addTarget:self action:@selector(autoSign:) forControlEvents:UIControlEventValueChanged]; cell.accessoryView=toggle; }
    }
    return cell;
}
- (void)autoSign:(UISwitch *)toggle { [[NSUserDefaults standardUserDefaults] setBool:toggle.on forKey:@"autoSign"]; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section { if (!section) return @"使用文库网站账号。密码仅用于本次登录，应用保存网站会话 Cookie；点击验证码可刷新。"; return [[NSUserDefaults standardUserDefaults] stringForKey:@"lastSignMessage"] ?: @"导入会把在线收藏合并到本地书架。在线收藏可在作品详情添加。"; }
- (BOOL)textFieldShouldReturn:(UITextField *)textField { [textField resignFirstResponder]; return YES; }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)p {
    [tableView deselectRowAtIndexPath:p animated:YES]; [self.view endEditing:YES];
    if (p.section==0 && (([SHClient shared].username.length && p.row==1) || p.row==4)) [self.navigationController pushViewController:[[SHWebController alloc] initWithURL:[NSURL URLWithString:[[SHClient shared].siteURL stringByAppendingString:@"/login.php"]] title:@"网站登录／验证"] animated:YES];
    if (p.section==0 && p.row==3 && !self.busy) { self.busy=YES; [[SHClient shared] login:self.user.text password:self.password.text captcha:self.code.text completion:^(NSError *error) { self.busy=NO; self.password.text=@""; if (error) { SHShowError(error); [self captcha]; } else { [self.tableView reloadData]; [[SHClient shared] autoSignIfNeeded]; } }]; }
    if (p.section==1 && p.row==0) [[SHClient shared] cloudShelf:^(NSArray *books,NSError *error) { if (error) SHShowError(error); else { for (SHBook *book in books) [[SHStore shared] addToShelf:book]; SHMessage(@"导入完成",[NSString stringWithFormat:@"已合并 %lu 本作品到本地书架。",(unsigned long)books.count]); } }];
    if (p.section==1 && p.row==1) [[SHClient shared] signIn:^(NSString *message,NSError *error) { SHMessage(error ? @"签到未完成" : @"签到",error.localizedDescription ?: message); }];
    if (p.section==1 && p.row==3) { [[SHClient shared] logout]; self.password.text=@""; [self.tableView reloadData]; [self captcha]; }
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self.tableView reloadData]; }
@end

@interface SHServerController : UITableViewController <UITextFieldDelegate>
@property (nonatomic,strong) UITextField *site;
@property (nonatomic,strong) UITextField *api;
@property (nonatomic,strong) UITextField *biliSite;
@property (nonatomic,strong) UITextField *biliRelay;
@property (nonatomic,strong) UITextField *sign;
@property (nonatomic,strong) UISwitch *legacy;
@end
@implementation SHServerController
- (instancetype)init { if ((self=[super initWithStyle:UITableViewStyleGrouped])) self.title=@"网络与接口"; return self; }
- (void)viewDidLoad { [super viewDidLoad]; self.site=[[UITextField alloc] init]; self.site.text=[SHClient shared].siteURL; self.api=[[UITextField alloc] init]; self.api.text=[SHClient shared].apiURL;
    self.biliSite=[[UITextField alloc] init]; self.biliSite.text=[SHClient shared].biliSiteURL; self.biliRelay=[[UITextField alloc] init]; self.biliRelay.text=[SHClient shared].biliRelayURL;
    self.sign=[[UITextField alloc] init]; self.sign.text=[SHClient shared].signURL; self.legacy=[[UISwitch alloc] init]; self.legacy.on=[SHClient shared].legacySignEnabled; [self.legacy addTarget:self action:@selector(legacyChanged) forControlEvents:UIControlEventValueChanged];
    for (UITextField *f in @[self.site,self.api,self.biliSite,self.biliRelay,self.sign]) { f.keyboardType=UIKeyboardTypeURL; f.autocapitalizationType=UITextAutocapitalizationTypeNone; f.autocorrectionType=UITextAutocorrectionTypeNo; f.clearButtonMode=UITextFieldViewModeWhileEditing; f.delegate=self; }
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemSave target:self action:@selector(save)];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 5; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section==0 || section==2 || section==3 ? 2 : (section==4 ? 3 : 1); }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return @[@"文库线路",@"wenku8-api 服务（可选）",@"哔哩轻小说（直连 / 中转）",@"签到连接",@"连接检查"][section]; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section==0) return @"推荐 wenku8.cc。排行榜、分类与搜索需要先登录文库账号；作品详情和目录可以按书号访问。";
    if (section==1) return @"此服务提供目录和正文；留空时直接连接文库。";
    if (section==2) return @"第一行为直连线路（默认 https://www.linovelib.com），第二行为可选自建中转（如 http://局域网IP:8765）；在“搜索 → 哔哩书号”输入数字书号（如 2547）即可体验。";
    if (section==3) return @"旧签到接口为 HTTP，HTTPS 证书域名不匹配。开启兼容后签到内容不加密，不发送账号密码；服务器仍可能拒绝旧接口。可改填可用的 HTTPS 签到地址。";
    return @"应用保留证书链、域名及有效期验证，并为旧系统补充 ISRG Root X1。检查设备日期是否正确。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *c=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    if ((p.section==0 && p.row==1) || p.section==4) { c.textLabel.text=p.section==0 ? @"选择常用线路" : @[@"检查连接",@"网站登录／验证",@"确认登录状态"][p.row]; c.textLabel.textColor=SHTintColor(); c.accessoryType=UITableViewCellAccessoryDisclosureIndicator; return c; }
    if (p.section==3 && p.row==1) { c.textLabel.text=@"旧签到 HTTP 兼容"; c.accessoryView=self.legacy; return c; }
    UITextField *f=p.section==0 ? self.site : (p.section==1 ? self.api : (p.section==2 ? (p.row==0 ? self.biliSite : self.biliRelay) : self.sign));
    f.frame=CGRectMake(16,6,tableView.bounds.size.width-32,36); f.autoresizingMask=UIViewAutoresizingFlexibleWidth;
    f.placeholder=p.section==1 ? @"留空使用网站" : (p.section==2 ? (p.row==0 ? @"https://www.linovelib.com" : @"中转地址（留空直连）") : [SHNetworkPolicy defaultSite]);
    [c.contentView addSubview:f]; return c;
}
- (void)legacyChanged { if (self.legacy.on) SHMessage(@"旧签到兼容",@"该接口使用 HTTP，签到请求不加密。应用不会在此请求发送账号密码；此选项无法解决服务器对旧接口的拒绝。"); }
- (BOOL)textFieldShouldReturn:(UITextField *)textField { [textField resignFirstResponder]; return YES; }
- (BOOL)persist { NSError *error; BOOL ok=[[SHClient shared] setSiteURL:self.site.text apiURL:self.api.text error:&error] && [[SHClient shared] setBiliSiteURL:self.biliSite.text relayURL:self.biliRelay.text error:&error] && [[SHClient shared] setSignURL:self.sign.text legacyHTTP:self.legacy.on error:&error]; if (!ok) SHShowError(error); return ok; }
- (void)save { if ([self persist]) [self.navigationController popViewControllerAnimated:YES]; }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)p {
    [tableView deselectRowAtIndexPath:p animated:YES]; [self.view endEditing:YES];
    if (p.section==0 && p.row==1) { NSArray *sites=@[@"https://www.wenku8.cc",@"https://www.wenku8.net"]; __weak SHServerController *w=self; [self.navigationController pushViewController:[[SHChoicesController alloc] initWithTitle:@"常用线路" choices:@[@"wenku8.cc（推荐）",@"wenku8.net"] selected:[sites indexOfObject:self.site.text] selection:^(NSInteger i) { w.site.text=sites[i]; }] animated:YES]; }
    if (p.section==4 && [self persist]) {
        if (p.row==0) { self.navigationItem.rightBarButtonItem.enabled=NO; [[SHClient shared] checkConnection:^(NSString *report) { self.navigationItem.rightBarButtonItem.enabled=YES; SHMessage(@"连接检查",report); }]; }
        if (p.row==1) [self.navigationController pushViewController:[[SHWebController alloc] initWithURL:[NSURL URLWithString:[[SHClient shared].siteURL stringByAppendingString:@"/login.php"]] title:@"网站登录／验证"] animated:YES];
        if (p.row==2) [[SHClient shared] refreshAccount:^(NSError *error) { if (error) SHShowError(error); else SHMessage(@"登录有效",[SHClient shared].username); }];
    }
}
@end

@interface SHMoreController () <UIDocumentInteractionControllerDelegate>
@property (nonatomic,strong) UIDocumentInteractionController *document;
@end
@implementation SHMoreController
- (instancetype)init { if ((self=[super initWithStyle:UITableViewStyleGrouped])) self.title=@"更多"; return self; }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self.tableView reloadData]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return [@[@3,@4,@2][section] integerValue]; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return @[@"我的阅读",@"偏好与数据",@"栞 Shiori"][section]; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *c=SHCell(tableView,@"more",UITableViewCellStyleValue1);
    c.textLabel.text=@[@[@"文库账号",@"阅读历史",@"离线下载"],@[@"当前小说源",@"阅读设置",@"网络与接口",@"导出书架备份"],@[@"导入本地文件",@"关于与参考项目"]][p.section][p.row];
    c.detailTextLabel.text=(p.section==1 && p.row==0) ? ([SHClient shared].isBiliNovelActive ? @"BiliNovel" : @"Wenku8") : @"";
    c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
    return c;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)p {
    [tableView deselectRowAtIndexPath:p animated:YES]; UIViewController *controller;
    if (p.section==0) controller=p.row==0 ? [[SHAccountController alloc] init] : (p.row==1 ? [[SHShelfController alloc] initWithHistory:YES] : [[SHDownloadsController alloc] init]);
    if (p.section==1 && p.row==0) {
        __weak SHMoreController *w=self;
        controller=[[SHChoicesController alloc] initWithTitle:@"当前小说源"
                                                      choices:@[@"轻小说文库 (Wenku8，默认)",@"哔哩轻小说 (BiliNovel)"]
                                                     selected:[SHClient shared].isBiliNovelActive ? 1 : 0
                                                    selection:^(NSInteger index) {
            [[SHClient shared] setActiveSource:(index==1 ? @"bilinovel" : @"wenku8")];
            [w.tableView reloadData];
        }];
    }
    if (p.section==1 && p.row==1) controller=[[SHReaderSettingsController alloc] init];
    if (p.section==1 && p.row==2) controller=[[SHServerController alloc] init];
    if (p.section==1 && p.row==3) { NSError *error; NSURL *url=[[SHStore shared] exportBackup:&error]; if (error) SHShowError(error); else { self.document=[UIDocumentInteractionController interactionControllerWithURL:url]; self.document.delegate=self; [self.document presentOptionsMenuFromRect:[tableView rectForRowAtIndexPath:p] inView:tableView animated:YES]; } }
    if (p.section==2 && p.row==0) SHMessage(@"导入本地文件",@"在其他应用中打开 TXT 或栞的 JSON 备份，选择“拷贝到栞”。也可以通过 Finder／iTunes 文件共享，把 TXT 放进栞的 Documents，下一次进入前台时导入。支持 UTF-8 和 GB18030；20 MB 内文本会自动分段。");
    if (p.section==2 && p.row==1) SHMessage(@"栞 Shiori 1.5.0",@"为旧设备保留一页好故事。\n\niOS 7.0+ · 支持 Wenku8 / BiliNovel 切换\n\n功能参考：niuhuan/wild\n接口参考：pierre0210/wenku8-api、wzk0/python-wenku8-api\n排版交互参考：安卓阅读 Legado\n\n附带小说为原创示例。\nMIT License · 2026 Shiori contributors");
    if (controller) [self.navigationController pushViewController:controller animated:YES];
}
@end

#pragma mark - iOS 7 UIWebView Legacy TLS Protocol

@interface SHLegacyWebTLSProtocol : NSURLProtocol <NSURLConnectionDataDelegate>
@property (nonatomic,strong) NSURLConnection *conn;
@end

@implementation SHLegacyWebTLSProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    if ([NSURLProtocol propertyForKey:@"SHLegacyWebTLSHandled" inRequest:request]) return NO;
    if (![request.URL.scheme.lowercaseString isEqualToString:@"https"]) return NO;
    return [SHNetworkPolicy supportsLegacyRootForHost:request.URL.host];
}
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    NSMutableURLRequest *req = [self.request mutableCopy];
    [NSURLProtocol setProperty:@YES forKey:@"SHLegacyWebTLSHandled" inRequest:req];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    self.conn = [[NSURLConnection alloc] initWithRequest:req delegate:self startImmediately:YES];
#pragma clang diagnostic pop
}
- (void)stopLoading { [self.conn cancel]; self.conn = nil; }
- (void)connection:(NSURLConnection *)connection willSendRequestForAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge {
    if ([challenge.protectionSpace.authenticationMethod isEqualToString:NSURLAuthenticationMethodServerTrust] && challenge.protectionSpace.serverTrust != NULL) {
        [challenge.sender useCredential:[NSURLCredential credentialForTrust:challenge.protectionSpace.serverTrust] forAuthenticationChallenge:challenge];
        return;
    }
    [challenge.sender performDefaultHandlingForAuthenticationChallenge:challenge];
}
- (void)connection:(NSURLConnection *)connection didReceiveResponse:(NSURLResponse *)response {
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
}
- (void)connection:(NSURLConnection *)connection didReceiveData:(NSData *)data {
    [self.client URLProtocol:self didLoadData:data];
}
- (void)connectionDidFinishLoading:(NSURLConnection *)connection {
    [self.client URLProtocolDidFinishLoading:self];
}
- (void)connection:(NSURLConnection *)connection didFailWithError:(NSError *)error {
    [self.client URLProtocol:self didFailWithError:error];
}
@end

@interface SHWebController () <UIWebViewDelegate>
@property (nonatomic,strong) NSURL *url;
@property (nonatomic,strong) UIWebView *web;
@property (nonatomic,assign) BOOL registeredLegacyTLS;
@end
@implementation SHWebController
- (instancetype)initWithURL:(NSURL *)url title:(NSString *)title { if ((self=[super init])) { self.url=url; self.title=title; } return self; }
- (void)viewDidLoad {
    [super viewDidLoad];
    if (floor(NSFoundationVersionNumber) <= 1047.25) {
        [NSURLProtocol registerClass:[SHLegacyWebTLSProtocol class]];
        self.registeredLegacyTLS = YES;
    }
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{@"UserAgent":[SHNetworkPolicy userAgent]}];
    self.web=[[UIWebView alloc] initWithFrame:self.view.bounds]; self.web.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight; self.web.delegate=self; self.web.scalesPageToFit=YES; [self.view addSubview:self.web];
    self.navigationItem.rightBarButtonItems=@[[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(reload)],[[UIBarButtonItem alloc] initWithTitle:@"确认登录" style:UIBarButtonItemStylePlain target:self action:@selector(confirm)]];
    [self reload];
}
- (void)confirm { [[SHClient shared] refreshAccount:^(NSError *error) { if (error) SHShowError(error); else { SHMessage(@"登录有效",[SHClient shared].username); [self.navigationController popViewControllerAnimated:YES]; } }]; }
- (void)reload { [self.web loadRequest:[NSURLRequest requestWithURL:self.url]]; }
- (void)dealloc {
    self.web.delegate=nil; [self.web stopLoading];
    if (self.registeredLegacyTLS) [NSURLProtocol unregisterClass:[SHLegacyWebTLSProtocol class]];
}
- (BOOL)webView:(UIWebView *)webView shouldStartLoadWithRequest:(NSURLRequest *)request navigationType:(UIWebViewNavigationType)navigationType { NSString *scheme=request.URL.scheme.lowercaseString; return [@[@"https",@"http",@"about"] containsObject:scheme]; }
- (void)webView:(UIWebView *)webView didFailLoadWithError:(NSError *)error { if (error.code!=NSURLErrorCancelled) SHShowError(error); }
@end
