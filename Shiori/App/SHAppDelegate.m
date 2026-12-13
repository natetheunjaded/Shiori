#import "SHAppDelegate.h"
#import "SHLibraryControllers.h"
#import "SHSettingsControllers.h"
#import "SHStore.h"
#import "SHClient.h"
#import "SHDownloadManager.h"

@implementation SHAppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    [SHStore shared];
    self.window=[[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds]; self.window.tintColor=SHTintColor();
    UIViewController *shelf=[[SHShelfController alloc] initWithHistory:NO],*discover=[[SHDiscoverController alloc] init],*search=[[SHSearchController alloc] init],*more=[[SHMoreController alloc] init];
    NSArray *controllers=@[shelf,discover,search,more],*icons=@[@"shelf",@"discover",@"search",@"more"]; NSMutableArray *tabs=[NSMutableArray array];
    for (NSUInteger i=0;i<controllers.count;i++) { UIViewController *c=controllers[i]; UINavigationController *nav=SHNavigation(c); nav.tabBarItem=[[UITabBarItem alloc] initWithTitle:c.title image:SHIcon(icons[i]) tag:i]; [tabs addObject:nav]; }
    UITabBarController *root=[[UITabBarController alloc] init]; root.viewControllers=tabs; self.window.rootViewController=root; self.window.backgroundColor=[UIColor whiteColor]; [self.window makeKeyAndVisible];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(storageError:) name:SHStorageErrorNotification object:nil];
    return YES;
}
- (void)storageError:(NSNotification *)notification { SHShowError(notification.object); }
- (void)applicationDidBecomeActive:(UIApplication *)application { [[SHDownloadManager shared] resume]; [[SHClient shared] autoSignIfNeeded]; [self importSharedFiles]; }
- (void)applicationWillResignActive:(UIApplication *)application { [[SHDownloadManager shared] pauseForBackground]; }
- (BOOL)application:(UIApplication *)application openURL:(NSURL *)url sourceApplication:(NSString *)sourceApplication annotation:(id)annotation { return [self importURL:url]; }
- (BOOL)importURL:(NSURL *)url {
    NSError *error; BOOL success=NO;
    if ([url.pathExtension.lowercaseString isEqual:@"txt"]) success=[[SHStore shared] importText:url error:&error]!=nil;
    else if ([url.pathExtension.lowercaseString isEqual:@"json"]) success=[[SHStore shared] importBackup:url error:&error];
    else return NO;
    if (!success) SHShowError(error); else { UITabBarController *tabs=(id)self.window.rootViewController; tabs.selectedIndex=0; }
    return success;
}
- (void)importSharedFiles {
    NSString *documents=[NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES) firstObject];
    NSArray *files=[[NSFileManager defaultManager] contentsOfDirectoryAtPath:documents error:NULL];
    NSMutableArray *imported=[[[NSUserDefaults standardUserDefaults] arrayForKey:@"sharedImports"] mutableCopy] ?: [NSMutableArray array];
    for (NSString *file in files) {
        if (![file.pathExtension.lowercaseString isEqual:@"txt"]) continue;
        NSString *path=[documents stringByAppendingPathComponent:file]; NSDictionary *attrs=[[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
        NSString *identity=[NSString stringWithFormat:@"%@-%@-%@",file,attrs[NSFileSize],attrs[NSFileModificationDate]];
        if ([imported containsObject:identity]) continue;
        if ([self importURL:[NSURL fileURLWithPath:path]]) [imported addObject:identity];
    }
    [[NSUserDefaults standardUserDefaults] setObject:imported forKey:@"sharedImports"];
}
@end
