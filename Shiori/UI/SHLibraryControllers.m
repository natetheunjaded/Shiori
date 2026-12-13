#import "SHLibraryControllers.h"
#import "SHStore.h"
#import "SHClient.h"
#import "SHDownloadManager.h"
#import "SHReaderController.h"
#import "SHSettingsControllers.h"
#import "SHShelfRefresher.h"
#import "SHShelfQuery.h"
#import "SHCatalogue.h"

@interface SHShelfController () <UIAlertViewDelegate, UISearchBarDelegate>
@property (nonatomic, assign) BOOL historyMode;
@property (nonatomic, copy) NSArray *books;
@property (nonatomic, copy) NSString *group;
@property (nonatomic,strong) UIBarButtonItem *refreshButton;
@property (nonatomic,strong) UIActivityIndicatorView *refreshSpinner;
@property (nonatomic,strong) SHShelfRefresher *refresher;
@property (nonatomic,copy) NSString *refreshSummary;
@property (nonatomic,strong) UISearchBar *shelfSearch;
@property (nonatomic,strong) UIBarButtonItem *groupButton;
@property (nonatomic,strong) UIBarButtonItem *sortButton;
@property (nonatomic,assign) SHShelfSort shelfSort;
@property (nonatomic,assign) BOOL reloadWhenEditingEnds;
@end
@implementation SHShelfController
- (instancetype)initWithHistory:(BOOL)history { if ((self=[super initWithStyle:UITableViewStylePlain])) { self.historyMode=history; self.title=history ? @"阅读历史" : @"书架"; self.group=@"全部"; } return self; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.tableView.rowHeight=104; self.tableView.tableFooterView=[[UIView alloc] init]; self.tableView.allowsMultipleSelectionDuringEditing=YES;
    self.navigationItem.rightBarButtonItem=self.editButtonItem;
    if (!self.historyMode) {
        self.groupButton=[[UIBarButtonItem alloc] initWithTitle:@"全部 ▾" style:UIBarButtonItemStylePlain target:self action:@selector(chooseGroup)];
        self.sortButton=[[UIBarButtonItem alloc] initWithTitle:@"排序" style:UIBarButtonItemStylePlain target:self action:@selector(chooseSort)];
        self.shelfSort=[SHShelfQuery sortFromValue:[[NSUserDefaults standardUserDefaults] integerForKey:@"shelfSort"]]; [self updateSortLabel];
        self.navigationItem.leftBarButtonItems=@[self.groupButton,self.sortButton];
        self.shelfSearch=[[UISearchBar alloc] initWithFrame:CGRectMake(0,0,self.tableView.bounds.size.width,44)]; self.shelfSearch.autoresizingMask=UIViewAutoresizingFlexibleWidth; self.shelfSearch.placeholder=@"搜索书架中的书名、作者或书号"; self.shelfSearch.delegate=self;
        self.shelfSearch.autocorrectionType=UITextAutocorrectionTypeNo; self.shelfSearch.autocapitalizationType=UITextAutocapitalizationTypeNone; self.tableView.tableHeaderView=self.shelfSearch;
        self.refreshButton=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(refreshAllBooks)]; self.refreshButton.accessibilityLabel=@"刷新所有书本信息";
        self.navigationItem.rightBarButtonItems=@[self.refreshButton,self.editButtonItem];
        self.refreshControl=[[UIRefreshControl alloc] init]; [self.refreshControl addTarget:self action:@selector(refreshAllBooks) forControlEvents:UIControlEventValueChanged];
        self.refresher=[[SHShelfRefresher alloc] initWithStore:[SHStore shared] client:[SHClient shared]];
    }
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reload) name:SHLibraryDidChangeNotification object:nil]; [self reload];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reload]; }
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (void)reload {
    if (self.editing) { self.reloadWhenEditingEnds=YES; return; }
    NSMutableArray *books=[NSMutableArray array]; SHStore *store=[SHStore shared];
    if (self.historyMode) for (NSString *bid in store.history) { SHBook *book=[store book:bid]; if (book) [books addObject:book]; }
    else [books addObjectsFromArray:[SHShelfQuery booksInStore:store group:self.group query:self.shelfSearch.text sort:self.shelfSort]];
    self.books=books; [self.tableView reloadData];
    NSString *empty=SHTrim(self.shelfSearch.text).length ? @"当前分组没有匹配的作品\n试试其他书名、作者或书号" : ([self.group isEqual:@"全部"] ? @"把喜欢的故事留在这里\n\n前往“发现”或“搜索”添加作品" : @"当前分组还没有作品");
    SHEmpty(self.tableView,books.count ? nil : empty);
}
- (void)updateSortLabel { self.sortButton.accessibilityLabel=[@"排序，当前：" stringByAppendingString:[SHShelfQuery sortTitles][self.shelfSort]]; self.sortButton.accessibilityHint=@"选择书架排序方式"; }
- (void)chooseSort {
    [self.shelfSearch resignFirstResponder]; if (self.editing) [self setEditing:NO animated:YES];
    __weak SHShelfController *w=self;
    [self.navigationController pushViewController:[[SHChoicesController alloc] initWithTitle:@"书架排序" choices:[SHShelfQuery sortTitles] selected:self.shelfSort selection:^(NSInteger index) {
        w.shelfSort=[SHShelfQuery sortFromValue:index]; [[NSUserDefaults standardUserDefaults] setInteger:w.shelfSort forKey:@"shelfSort"]; [w updateSortLabel]; [w reload];
    }] animated:YES];
}
- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)text { [self reload]; }
- (void)searchBarTextDidBeginEditing:(UISearchBar *)searchBar { if (self.editing) [self setEditing:NO animated:YES]; [searchBar setShowsCancelButton:YES animated:YES]; }
- (void)searchBarTextDidEndEditing:(UISearchBar *)searchBar { [searchBar setShowsCancelButton:NO animated:YES]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar { [searchBar resignFirstResponder]; }
- (void)searchBarCancelButtonClicked:(UISearchBar *)searchBar { searchBar.text=@""; [searchBar resignFirstResponder]; [self reload]; }
- (void)refreshAllBooks {
    if (self.refresher.running) return;
    [self.shelfSearch resignFirstResponder];
    NSArray *bookIDs=[SHStore shared].shelf;
    if (!bookIDs.count) { [self.refreshControl endRefreshing]; SHMessage(@"书架为空",@"先添加作品，再刷新书本信息。"); return; }
    if (self.editing) [self setEditing:NO animated:YES]; self.editButtonItem.enabled=NO; self.refreshSummary=nil;
    self.refreshSpinner=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray]; [self.refreshSpinner startAnimating];
    self.navigationItem.rightBarButtonItems=@[[[UIBarButtonItem alloc] initWithCustomView:self.refreshSpinner],self.editButtonItem];
    __weak SHShelfController *w=self;
    [self.refresher refreshBookIDs:bookIDs progress:^(NSUInteger completed,NSUInteger total) {
        SHShelfController *s=w; NSString *status=[NSString stringWithFormat:@"正在刷新书本信息 %lu / %lu",(unsigned long)completed,(unsigned long)total];
        s.navigationItem.prompt=status; s.refreshControl.attributedTitle=[[NSAttributedString alloc] initWithString:status]; [s reload];
    } completion:^(NSUInteger updated,NSUInteger skipped,NSArray *failures) {
        SHShelfController *s=w; if (!s) return;
        [s.refreshSpinner stopAnimating]; s.refreshSpinner=nil; s.navigationItem.rightBarButtonItems=@[s.refreshButton,s.editButtonItem]; s.editButtonItem.enabled=YES; s.navigationItem.prompt=nil;
        [s.refreshControl endRefreshing];
        NSString *summary=[NSString stringWithFormat:@"已更新 %lu 本%@",(unsigned long)updated,skipped ? [NSString stringWithFormat:@"，跳过 %lu 本本地作品或已移出的书籍",(unsigned long)skipped] : @""];
        if (failures.count) summary=[summary stringByAppendingFormat:@"，%lu 本未完全刷新",(unsigned long)failures.count];
        s.refreshSummary=summary; s.refreshControl.attributedTitle=[[NSAttributedString alloc] initWithString:summary]; [s reload];
        if (failures.count) {
            NSMutableArray *messages=[NSMutableArray arrayWithObject:summary];
            for (NSDictionary *failure in failures) { if (messages.count>5) break; [messages addObject:[NSString stringWithFormat:@"%@（%@）：%@",failure[@"title"],failure[@"id"],failure[@"message"]]]; }
            if (failures.count>5) [messages addObject:@"其余作品可再次点击刷新重试。"];
            if (s.navigationController.topViewController==s && s.view.window) SHMessage(@"刷新完成",[messages componentsJoinedByString:@"\n\n"]);
        }
    }];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section { return self.historyMode ? nil : self.refreshSummary; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.books.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    SHBookCell *cell=[tableView dequeueReusableCellWithIdentifier:@"book"] ?: [[SHBookCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"book"];
    SHBook *book=self.books[indexPath.row]; NSDictionary *p=[[SHStore shared] progress:book.bookID];
    NSString *detail=p ? [NSString stringWithFormat:@"继续阅读 · %@ · %.0f%%",SHString(p[@"title"]),[p[@"ratio"] doubleValue]*100] : (book.sample ? @"原创示例 · 可离线阅读" : [[SHStore shared] groupForBook:book.bookID]);
    [cell configure:book detail:detail]; cell.accessoryType=UITableViewCellAccessoryDetailDisclosureButton; return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.editing) return;
    [tableView deselectRowAtIndexPath:indexPath animated:YES]; SHBook *book=self.books[indexPath.row];
    if ([[SHStore shared] progress:book.bookID] && book.chapters.count) [self.navigationController pushViewController:[[SHReaderController alloc] initWithBook:book chapter:NSNotFound anchor:nil] animated:YES];
    else [self.navigationController pushViewController:[[SHDetailController alloc] initWithBook:book] animated:YES];
}
- (void)tableView:(UITableView *)tableView accessoryButtonTappedForRowWithIndexPath:(NSIndexPath *)indexPath { [self.navigationController pushViewController:[[SHDetailController alloc] initWithBook:self.books[indexPath.row]] animated:YES]; }
- (void)chooseGroup {
    [self.shelfSearch resignFirstResponder]; if (self.editing) [self setEditing:NO animated:YES];
    NSArray *choices=[@[@"全部"] arrayByAddingObjectsFromArray:[SHStore shared].groups]; __weak SHShelfController *w=self;
    SHChoicesController *picker=[[SHChoicesController alloc] initWithTitle:@"书架分组" choices:[choices arrayByAddingObject:@"新建分组…"] selected:[choices indexOfObject:self.group] selection:^(NSInteger index) {
        if ((NSUInteger)index==choices.count) { UIAlertView *alert=[[UIAlertView alloc] initWithTitle:@"新建分组" message:nil delegate:w cancelButtonTitle:@"取消" otherButtonTitles:@"创建",nil]; alert.alertViewStyle=UIAlertViewStylePlainTextInput; [alert show]; }
        else { w.group=choices[index]; w.groupButton.title=[w.group stringByAppendingString:@" ▾"]; [w reload]; }
    }]; [self.navigationController pushViewController:picker animated:YES];
}
- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex { if (buttonIndex) { NSString *group=SHTrim([alertView textFieldAtIndex:0].text); if (group.length) { [[SHStore shared] addGroup:group]; self.group=group; self.groupButton.title=[group stringByAppendingString:@" ▾"]; [self reload]; } } }
- (void)setEditing:(BOOL)editing animated:(BOOL)animated {
    if (editing && self.refresher.running) return;
    if (editing) [self.shelfSearch resignFirstResponder];
    [super setEditing:editing animated:animated];
    self.shelfSearch.userInteractionEnabled=!editing;
    UIBarButtonItem *move=[[UIBarButtonItem alloc] initWithTitle:@"移至分组" style:UIBarButtonItemStylePlain target:self action:@selector(moveSelected)];
    UIBarButtonItem *download=[[UIBarButtonItem alloc] initWithTitle:@"下载" style:UIBarButtonItemStylePlain target:self action:@selector(downloadSelected)];
    UIBarButtonItem *remove=[[UIBarButtonItem alloc] initWithTitle:@"移出书架" style:UIBarButtonItemStylePlain target:self action:@selector(removeSelected)];
    UIBarButtonItem *space=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil];
    self.toolbarItems=@[move,space,download,space,remove]; [self.navigationController setToolbarHidden:!editing animated:animated];
    if (!editing && self.reloadWhenEditingEnds) { self.reloadWhenEditingEnds=NO; [self reload]; }
}
- (NSArray *)selectedBooks { NSMutableArray *books=[NSMutableArray array]; for (NSIndexPath *p in self.tableView.indexPathsForSelectedRows) if ((NSUInteger)p.row<self.books.count) [books addObject:self.books[p.row]]; return books; }
- (NSArray *)selectedIDs { NSMutableArray *ids=[NSMutableArray array]; for (SHBook *b in self.selectedBooks) [ids addObject:b.bookID]; return ids; }
- (void)moveSelected { NSArray *ids=self.selectedIDs; if (!ids.count) { SHMessage(@"选择作品",@"请先点选要移动的作品。"); return; } NSArray *groups=[SHStore shared].groups; __weak SHShelfController *w=self; [self.navigationController pushViewController:[[SHChoicesController alloc] initWithTitle:@"移至分组" choices:groups selected:-1 selection:^(NSInteger i) { [[SHStore shared] setGroup:groups[i] forBooks:ids]; [w setEditing:NO animated:YES]; [w reload]; }] animated:YES]; }
- (void)removeSelected { [[SHStore shared] removeFromShelf:self.selectedIDs]; [self setEditing:NO animated:YES]; [self reload]; }
- (void)downloadSelected { NSArray *books=self.selectedBooks; if (!books.count) { SHMessage(@"选择作品",@"请先点选要下载的作品。"); return; } for (SHBook *b in books) [[SHClient shared] loadBook:b refresh:NO completion:^(SHBook *book,NSError *error) { if (error) SHShowError(error); else [[SHDownloadManager shared] enqueueBook:book chapters:book.chapters]; }]; [self setEditing:NO animated:YES]; }
@end

@interface SHResultsController ()
@property (nonatomic, copy) NSString *kind;
@property (nonatomic, copy) NSString *value;
@property (nonatomic, strong) NSMutableArray *books;
@property (nonatomic, assign) NSInteger page;
@property (nonatomic, assign) NSInteger pages;
@property (nonatomic, assign) NSInteger filter;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, strong) UIButton *footer;
@property (nonatomic, strong) NSError *lastError;
@end
@implementation SHResultsController
- (instancetype)initWithTitle:(NSString *)title kind:(NSString *)kind value:(NSString *)value { if ((self=[super initWithStyle:UITableViewStylePlain])) { self.title=title; self.kind=kind; self.value=value; self.books=[NSMutableArray array]; self.pages=1; } return self; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.tableView.rowHeight=104; self.refreshControl=[[UIRefreshControl alloc] init]; [self.refreshControl addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged];
    self.footer=[UIButton buttonWithType:UIButtonTypeSystem]; self.footer.frame=CGRectMake(0,0,320,52); [self.footer setTitle:@"加载下一页" forState:UIControlStateNormal]; [self.footer addTarget:self action:@selector(loadMore) forControlEvents:UIControlEventTouchUpInside]; self.tableView.tableFooterView=self.footer;
    if ([self.kind isEqual:@"tag"]) { UISegmentedControl *s=[[UISegmentedControl alloc] initWithItems:@[@"更新",@"热门",@"完结",@"动画化"]]; s.frame=CGRectMake(12,12,296,30); s.autoresizingMask=UIViewAutoresizingFlexibleWidth; s.selectedSegmentIndex=self.filter; [s addTarget:self action:@selector(filterChanged:) forControlEvents:UIControlEventValueChanged]; UIView *header=[[UIView alloc] initWithFrame:CGRectMake(0,0,320,54)]; [header addSubview:s]; self.tableView.tableHeaderView=header; }
    [[SHStore shared] rememberBrowse:@{@"title":self.title,@"kind":self.kind,@"value":self.value ?: @""}]; [self loadMore];
}
- (void)filterChanged:(UISegmentedControl *)sender { if (self.loading) { sender.selectedSegmentIndex=self.filter; return; } self.filter=sender.selectedSegmentIndex; [self refresh]; }
- (void)refresh { if (self.loading) { [self.refreshControl endRefreshing]; return; } self.lastError=nil; self.page=0; self.pages=1; [self.books removeAllObjects]; [self.tableView reloadData]; [self loadMore]; }
- (void)loadMore {
    if (self.lastError.code==37) { [self connectionHelp]; return; }
    if (self.loading || (self.page && self.page>=self.pages)) return;
    self.loading=YES; [self.footer setTitle:@"正在加载…" forState:UIControlStateNormal]; self.footer.enabled=NO;
    __weak SHResultsController *w=self;
    void (^done)(SHPage *,NSError *)=^(SHPage *result,NSError *error) {
        SHResultsController *s=w; if (!s) return; s.loading=NO; [s.refreshControl endRefreshing]; s.footer.enabled=YES;
        s.lastError=error;
        if (error) { [s.footer setTitle:error.code==37 ? @"前往登录文库账号" : @"加载失败，点此重试" forState:UIControlStateNormal]; s.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:error.code==37 ? @"登录" : @"网络设置" style:UIBarButtonItemStylePlain target:s action:@selector(connectionHelp)]; SHEmpty(s.tableView,s.books.count ? nil : error.localizedDescription); return; }
        s.navigationItem.rightBarButtonItem=nil;
        s.page=result.page; s.pages=result.pages;
        NSMutableSet *ids=[NSMutableSet set]; for (SHBook *book in s.books) [ids addObject:book.bookID]; for (SHBook *book in result.books) if (![ids containsObject:book.bookID]) { [s.books addObject:book]; [ids addObject:book.bookID]; }
        [s.tableView reloadData]; [s.footer setTitle:s.page<s.pages ? @"加载下一页" : @"已显示全部作品" forState:UIControlStateNormal]; s.footer.enabled=s.page<s.pages;
        SHEmpty(s.tableView,s.books.count ? nil : @"没有找到作品\n可尝试其他关键词或筛选条件");
    };
    if ([self.kind hasPrefix:@"search"]) [[SHClient shared] search:self.value author:[self.kind isEqual:@"searchAuthor"] page:self.page+1 completion:done];
    else [[SHClient shared] list:self.kind value:self.value filter:self.filter page:self.page+1 completion:done];
}
- (void)connectionHelp { [self.navigationController pushViewController:self.lastError.code==37 ? [[SHAccountController alloc] init] : [[SHMoreController alloc] init] animated:YES]; }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; if (self.lastError.code==37 && [SHClient shared].username.length && !self.loading) { self.lastError=nil; [self refresh]; } }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.books.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath { SHBookCell *c=[tableView dequeueReusableCellWithIdentifier:@"book"] ?: [[SHBookCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"book"]; [c configure:self.books[indexPath.row] detail:nil]; return c; }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath { [tableView deselectRowAtIndexPath:indexPath animated:YES]; [self.navigationController pushViewController:[[SHDetailController alloc] initWithBook:self.books[indexPath.row]] animated:YES]; }
- (void)scrollViewDidScroll:(UIScrollView *)scrollView { if (self.page && !self.loading && self.page<self.pages && scrollView.contentOffset.y>scrollView.contentSize.height-scrollView.bounds.size.height-200) [self loadMore]; }
@end

@implementation SHDiscoverController
- (instancetype)init { if ((self=[super initWithStyle:UITableViewStyleGrouped])) self.title=@"发现"; return self; }
- (void)viewDidLoad { [super viewDidLoad]; self.tableView.rowHeight=50; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 4; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return [@[@4,@13,@1,@([SHStore shared].browseHistory.count)][section] integerValue]; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return @[@"遇见下一段故事",@"排行榜",@"分类",@"最近浏览"][section]; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section!=0) return nil;
    return [SHClient shared].isBiliNovelActive
        ? @"当前小说源：哔哩轻小说 (BiliNovel)。可在“更多 → 当前小说源”切换回 Wenku8。"
        : @"当前小说源：轻小说文库 (Wenku8)。可在“更多 → 当前小说源”切换至 BiliNovel。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *c=SHCell(tableView,@"discover",UITableViewCellStyleDefault);
    if (p.section==0) c.textLabel.text=@[@"最近更新",@"新作上架",@"完结全本",@"已动画化"][p.row];
    else if (p.section==1) c.textLabel.text=@[@"总人气榜",@"月人气榜",@"周人气榜",@"日人气榜",@"总推荐榜",@"月推荐榜",@"周推荐榜",@"日推荐榜",@"收藏榜",@"字数榜",@"最近更新",@"最新入库",@"完结全本"][p.row];
    else if (p.section==2) c.textLabel.text=@"按题材与标签浏览";
    else c.textLabel.text=[SHStore shared].browseHistory[p.row][@"title"];
    c.accessoryType=UITableViewCellAccessoryDisclosureIndicator; return c;
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self.tableView reloadData]; }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)p {
    [tableView deselectRowAtIndexPath:p animated:YES];
    if (p.section==2 || (p.section==0 && p.row==3)) { [self showTags:p.section==0]; return; }
    NSString *title,*kind=@"rank",*value;
    if (p.section==0) { title=@[@"最近更新",@"新作上架",@"完结全本"][p.row]; value=@[@"lastupdate",@"postdate",@""][p.row]; if (p.row==2) kind=@"completed"; }
    else if (p.section==1) { title=@[@"总人气榜",@"月人气榜",@"周人气榜",@"日人气榜",@"总推荐榜",@"月推荐榜",@"周推荐榜",@"日推荐榜",@"收藏榜",@"字数榜",@"最近更新",@"最新入库",@"完结全本"][p.row]; value=@[@"allvisit",@"monthvisit",@"weekvisit",@"dayvisit",@"allvote",@"monthvote",@"weekvote",@"dayvote",@"goodnum",@"size",@"lastupdate",@"postdate",@"done"][p.row]; if (p.row==12) kind=@"completed"; }
    else { NSDictionary *entry=[SHStore shared].browseHistory[p.row]; title=entry[@"title"]; kind=entry[@"kind"]; value=entry[@"value"]; }
    [self.navigationController pushViewController:[[SHResultsController alloc] initWithTitle:title kind:kind value:value] animated:YES];
}
- (void)showTags:(BOOL)animatedOnly {
    __weak SHDiscoverController *w=self;
    [[SHClient shared] tags:^(NSArray *tags,NSError *error) {
        if (!tags.count) tags=@[@"校园",@"恋爱",@"奇幻",@"冒险",@"青春",@"悬疑",@"日常",@"治愈",@"穿越",@"科幻"];
        NSArray *choices=tags;
        [w.navigationController pushViewController:[[SHChoicesController alloc] initWithTitle:animatedOnly ? @"动画化 · 选择题材" : @"分类标签" choices:choices selected:-1 selection:^(NSInteger index) {
            SHResultsController *results=[[SHResultsController alloc] initWithTitle:choices[index] kind:@"tag" value:choices[index]];
            if (animatedOnly) results.filter=3; [w.navigationController pushViewController:results animated:YES];
        }] animated:YES];
    }];
}
@end

@interface SHSearchController () <UISearchBarDelegate>
@property (nonatomic,strong) UISearchBar *searchBar;
@property (nonatomic,strong) UISegmentedControl *type;
@end
@implementation SHSearchController
- (instancetype)init { if ((self=[super initWithStyle:UITableViewStyleGrouped])) self.title=@"搜索"; return self; }
- (void)viewDidLoad {
    [super viewDidLoad]; UIView *header=[[UIView alloc] initWithFrame:CGRectMake(0,0,320,106)];
    self.searchBar=[[UISearchBar alloc] initWithFrame:CGRectMake(0,0,320,56)]; self.searchBar.autoresizingMask=UIViewAutoresizingFlexibleWidth; self.searchBar.placeholder=@"搜索书名、作者或输入书号"; self.searchBar.delegate=self;
    self.type=[[UISegmentedControl alloc] initWithItems:@[@"书名",@"作者",@"书号"]]; self.type.frame=CGRectMake(16,64,288,30); self.type.autoresizingMask=UIViewAutoresizingFlexibleWidth; self.type.selectedSegmentIndex=0;
    [header addSubview:self.searchBar]; [header addSubview:self.type]; self.tableView.tableHeaderView=header;
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"清空历史" style:UIBarButtonItemStylePlain target:self action:@selector(clear)];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.searchBar.placeholder=[SHClient shared].isBiliNovelActive ? @"搜索 BiliNovel 书名或输入书号" : @"搜索 Wenku8 书名、作者或书号";
    [self.tableView reloadData];
}
- (void)clear { [[SHStore shared] clearSearchHistory]; [self.tableView reloadData]; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return [SHStore shared].searchHistory.count; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return @"最近搜索"; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)p { UITableViewCell *c=SHCell(tableView,@"searchHistory",UITableViewCellStyleDefault); c.textLabel.text=[SHStore shared].searchHistory[p.row]; c.accessoryType=UITableViewCellAccessoryDisclosureIndicator; return c; }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)p { self.searchBar.text=[SHStore shared].searchHistory[p.row]; [self searchBarSearchButtonClicked:self.searchBar]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    NSString *query=SHTrim(searchBar.text); if (!query.length) return; [searchBar resignFirstResponder]; [[SHStore shared] rememberSearch:query];
    if (self.type.selectedSegmentIndex==2) {
        NSCharacterSet *invalid=[[NSCharacterSet decimalDigitCharacterSet] invertedSet];
        if ([query rangeOfCharacterFromSet:invalid].location!=NSNotFound || query.length>8 || query.integerValue<=0) { SHMessage(@"书号无效",@"请输入作品的数字书号，例如 2547。"); return; }
        BOOL isBili = [SHClient shared].isBiliNovelActive;
        NSString *bid = isBili ? [@"bili-" stringByAppendingString:query] : query;
        NSString *title = isBili ? [@"哔哩轻小说 " stringByAppendingString:query] : [@"作品 " stringByAppendingString:query];
        [self.navigationController pushViewController:[[SHDetailController alloc] initWithBook:[SHBook fromDictionary:@{@"id":bid,@"title":title}]] animated:YES]; return;
    }
    [self.navigationController pushViewController:[[SHResultsController alloc] initWithTitle:query kind:self.type.selectedSegmentIndex==1 ? @"searchAuthor" : @"search" value:query] animated:YES];
}
@end

@interface SHDetailController ()
@property (nonatomic,strong) SHBook *book;
@property (nonatomic,strong) NSError *loadError;
@property (nonatomic,assign) BOOL loading;
@end
@implementation SHDetailController
- (instancetype)initWithBook:(SHBook *)book { if ((self=[super initWithStyle:UITableViewStyleGrouped])) { self.book=book; self.title=@"作品详情"; } return self; }
- (void)viewDidLoad { [super viewDidLoad]; self.refreshControl=[[UIRefreshControl alloc] init]; [self.refreshControl addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged]; [self load:NO]; }
- (void)refresh { [self load:YES]; }
- (void)load:(BOOL)refresh {
    if (self.loading) return; self.loading=YES; __weak SHDetailController *w=self;
    [[SHClient shared] loadBook:self.book refresh:refresh completion:^(SHBook *book,NSError *error) { SHDetailController *s=w; s.loading=NO; [s.refreshControl endRefreshing]; s.loadError=error; if (book) s.book=book; [s.tableView reloadData]; }]; [self.tableView reloadData];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section==0 ? 2 : (section==1 ? 4 : 3); }
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)p { if (p.section==0 && p.row==0) return 104; if (p.section==0) { CGRect r=[(self.book.summary ?: @"") boundingRectWithSize:CGSizeMake(tableView.bounds.size.width-40,CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin attributes:@{NSFontAttributeName:[UIFont systemFontOfSize:14]} context:nil]; return MAX(80,r.size.height+28); } return 48; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)p {
    if (p.section==0 && p.row==0) { SHBookCell *c=[[SHBookCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil]; [c configure:self.book detail:[self.book.tags componentsJoinedByString:@" · "]]; c.accessoryType=UITableViewCellAccessoryNone; c.selectionStyle=UITableViewCellSelectionStyleNone; return c; }
    UITableViewCell *c=SHCell(tableView,@"detail",UITableViewCellStyleDefault); c.textLabel.numberOfLines=0; c.textLabel.font=[UIFont systemFontOfSize:p.section==0 ? 14 : 16]; c.accessoryType=UITableViewCellAccessoryDisclosureIndicator; c.textLabel.textColor=[UIColor blackColor];
    if (p.section==0) { c.textLabel.text=self.book.summary.length ? self.book.summary : @"正在加载简介…"; c.accessoryType=UITableViewCellAccessoryNone; }
    if (p.section==1) {
        c.textLabel.text=@[[[SHStore shared] progress:self.book.bookID] ? @"继续阅读" : @"开始阅读", [[SHStore shared] onShelf:self.book.bookID] ? @"移出本地书架" : @"加入本地书架", @"下载全部章节", @"收藏到文库账号"][p.row]; c.textLabel.textColor=SHTintColor();
        if (p.row==0 && !self.book.chapters.count) c.textLabel.text=self.loading ? @"正在加载目录…" : @"重新加载作品";
    }
    if (p.section==2) c.textLabel.text=@[[NSString stringWithFormat:@"目录 · %lu 章",(unsigned long)self.book.chapters.count],@"查看书评与讨论",[NSString stringWithFormat:@"作者 · %@",self.book.author.length ? self.book.author : @"未知"]][p.row];
    return c;
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section { return section==0 ? (self.loadError.localizedDescription ?: (self.book.updated.length ? [@"最后更新 " stringByAppendingString:self.book.updated] : nil)) : nil; }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)p {
    [tableView deselectRowAtIndexPath:p animated:YES];
    if (p.section==1 && p.row==0) { if (!self.book.chapters.count) [self load:YES]; else [self.navigationController pushViewController:[[SHReaderController alloc] initWithBook:self.book chapter:NSNotFound anchor:nil] animated:YES]; }
    if (p.section==1 && p.row==1) { if ([[SHStore shared] onShelf:self.book.bookID]) [[SHStore shared] removeFromShelf:@[self.book.bookID]]; else [[SHStore shared] addToShelf:self.book]; [tableView reloadData]; }
    if (p.section==1 && p.row==2) { if (!self.book.chapters.count) { SHMessage(@"目录尚未就绪",@"请等待目录加载完成后再下载。"); return; } [[SHDownloadManager shared] enqueueBook:self.book chapters:self.book.chapters]; [self.navigationController pushViewController:[[SHDownloadsController alloc] init] animated:YES]; }
    if (p.section==1 && p.row==3) { if (self.book.sample || [self.book.bookID hasPrefix:@"local-"]) { SHMessage(@"本地作品",@"该作品保存在本地书架。"); return; } [[SHClient shared] addCloudBook:self.book completion:^(NSError *error) { if (error) SHShowError(error); else SHMessage(@"已收藏",@"作品已添加到文库书架。"); }]; }
    if (p.section==2 && p.row==0) { __weak SHDetailController *w=self; [self.navigationController pushViewController:[[SHCatalogueController alloc] initWithBook:self.book current:nil selection:^(NSUInteger i) { [w.navigationController pushViewController:[[SHReaderController alloc] initWithBook:w.book chapter:i anchor:nil] animated:YES]; }] animated:YES]; }
    if (p.section==2 && p.row==1) { if (self.book.sample) SHMessage(@"原创示例",@"示例作品没有在线书评。"); else [self.navigationController pushViewController:[[SHWebController alloc] initWithURL:[[SHClient shared] reviewsURL:self.book.bookID] title:@"书评与讨论"] animated:YES]; }
    if (p.section==2 && p.row==2 && self.book.author.length) [self.navigationController pushViewController:[[SHResultsController alloc] initWithTitle:self.book.author kind:@"searchAuthor" value:self.book.author] animated:YES];
}
@end

@interface SHCatalogueController () <UISearchBarDelegate>
@property (nonatomic,strong) SHBook *book;
@property (nonatomic,copy) NSString *current;
@property (nonatomic,copy) void (^selection)(NSUInteger);
@property (nonatomic,copy) NSArray *sections;
@property (nonatomic,copy) NSArray *titles;
@property (nonatomic,strong) UISearchBar *chapterSearch;
@property (nonatomic,assign) BOOL shouldLocate;
@end
@implementation SHCatalogueController
- (instancetype)initWithBook:(SHBook *)book current:(NSString *)chapterID selection:(void (^)(NSUInteger))selection { if ((self=[super initWithStyle:UITableViewStylePlain])) { self.book=book; self.current=[SHCatalogue currentChapterForBook:book explicitChapter:chapterID progress:[[SHStore shared] progress:book.bookID]]; self.selection=selection; self.title=@"目录"; self.shouldLocate=YES; } return self; }
- (void)viewDidLoad { [super viewDidLoad]; self.chapterSearch=[[UISearchBar alloc] initWithFrame:CGRectMake(0,0,320,44)]; self.chapterSearch.placeholder=@"查找章节"; self.chapterSearch.delegate=self; self.tableView.tableHeaderView=self.chapterSearch; if (self.current.length) self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"当前章节" style:UIBarButtonItemStylePlain target:self action:@selector(locateCurrent)]; [self filter:@""]; }
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; if (self.shouldLocate) { self.shouldLocate=NO; [self scrollToCurrent]; } }
- (void)scrollToCurrent { NSIndexPath *path=[SHCatalogue indexPathForChapter:self.current sections:self.sections]; if (path) { [self.tableView layoutIfNeeded]; [self.tableView scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO]; } }
- (void)locateCurrent { self.chapterSearch.text=@""; [self.chapterSearch resignFirstResponder]; [self filter:@""]; [self scrollToCurrent]; }
- (void)filter:(NSString *)query {
    NSArray *sections=[SHCatalogue sectionsForBook:self.book query:query]; NSMutableArray *titles=[NSMutableArray array];
    for (NSArray *chapters in sections) { SHChapter *first=chapters.firstObject; [titles addObject:first.volumeTitle.length ? first.volumeTitle : @"正文"]; }
    self.sections=sections; self.titles=titles; [self.tableView reloadData]; SHEmpty(self.tableView,sections.count ? nil : @"没有匹配的章节");
}
- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText { [self filter:searchText]; if (!SHTrim(searchText).length) [self scrollToCurrent]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar { [searchBar resignFirstResponder]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.sections.count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return [self.sections[section] count]; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return self.titles[section]; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)p {
    SHChapter *chapter=self.sections[p.section][p.row]; UITableViewCell *c=SHCell(tableView,@"chapter",UITableViewCellStyleSubtitle); c.textLabel.text=chapter.title; c.textLabel.font=[UIFont systemFontOfSize:15]; c.textLabel.numberOfLines=2;
    SHContent *cached=[[SHStore shared] contentForBook:self.book.bookID chapter:chapter.chapterID]; BOOL current=[chapter.chapterID isEqual:self.current];
    NSString *cache=cached ? (cached.offlineComplete ? @"已离线保存" : @"正文已缓存") : nil;
    c.detailTextLabel.text=current ? (cache.length ? [@"正在阅读 · " stringByAppendingString:cache] : @"正在阅读") : cache; c.detailTextLabel.textColor=[UIColor grayColor];
    c.accessoryType=current ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone; c.accessibilityLabel=[NSString stringWithFormat:@"%@，%@",chapter.title,c.detailTextLabel.text ?: @""]; return c;
}
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)p { return 60; }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)p { SHChapter *chapter=self.sections[p.section][p.row]; NSUInteger i=[self.book.chapters indexOfObject:chapter]; void (^selected)(NSUInteger)=self.selection; [self.navigationController popViewControllerAnimated:NO]; if (selected) selected(i); }
@end
