#import "SHReaderSettings.h"
#import "SHModels.h"

@interface SHReaderSettings ()
@property (nonatomic,strong) NSUserDefaults *preferences;
@end

@implementation SHReaderSettings
+ (instancetype)shared { static id s; static dispatch_once_t once; dispatch_once(&once, ^{ s = [[self alloc] init]; }); return s; }
+ (NSArray *)adjustableMetrics {
    return @[@[@"fontSize",@"字体大小",@12,@40,@1,@"点"], @[@"letterSpacing",@"字距",@-1,@8,@0.25,@"点"], @[@"lineHeight",@"行高倍数",@1.1,@3,@0.05,@"倍"], @[@"paragraphSpacing",@"段落间距",@0,@96,@1,@""], @[@"indentCharacters",@"首行缩进字符",@0,@8,@0.5,@"字符"],
             @[@"leftMargin",@"正文左边距",@0,@80,@1,@"点"], @[@"rightMargin",@"正文右边距",@0,@80,@1,@"点"], @[@"topMargin",@"正文上留白",@0,@100,@1,@"点"], @[@"bottomMargin",@"正文下留白",@0,@100,@1,@"点"], @[@"autoSpeed",@"自动滚动速度",@5,@100,@1,@"点/秒"]];
}
- (NSNumber *)numberFromInput:(NSString *)input forSetting:(NSString *)key error:(NSError **)error {
    NSArray *metric=nil; for (NSArray *item in [self.class adjustableMetrics]) if ([item[0] isEqual:key]) { metric=item; break; }
    NSString *text=[[SHTrim(input) stringByFoldingWithOptions:NSWidthInsensitiveSearch locale:[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]] stringByReplacingOccurrencesOfString:@"−" withString:@"-"];
    text=[text stringByReplacingOccurrencesOfString:@"," withString:@"."];
    NSScanner *scanner=[NSScanner scannerWithString:text]; scanner.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    double value=0;
    if (!metric || !text.length || ![scanner scanDouble:&value] || !scanner.isAtEnd || !isfinite(value)) { if (error) *error=SHError(70,@"请输入有效的数字，可以包含小数点和负号。"); return nil; }
    if (value<[metric[2] doubleValue] || value>[metric[3] doubleValue]) { if (error) *error=SHError(71,[NSString stringWithFormat:@"%@的范围是 %g～%g %@。",metric[1],[metric[2] doubleValue],[metric[3] doubleValue],metric[5]]); return nil; }
    return @(round(value*1000)/1000);
}
- (instancetype)init { return [self initWithUserDefaults:[NSUserDefaults standardUserDefaults]]; }
- (instancetype)initWithUserDefaults:(NSUserDefaults *)defaults {
    if ((self=[super init])) {
        self.preferences=defaults;
        NSDictionary *saved=[defaults dictionaryForKey:@"readerSettings"];
        if (saved && [saved[@"paragraphSpacingVersion"] integerValue]<2) {
            NSMutableDictionary *migrated=[saved mutableCopy]; id old=saved[@"paragraphSpacing"];
            if ([old isKindOfClass:[NSNumber class]] && isfinite([old doubleValue])) migrated[@"paragraphSpacing"]=@(MIN(48,MAX(0,[old doubleValue]))+15);
            else [migrated removeObjectForKey:@"paragraphSpacing"];
            migrated[@"paragraphSpacingVersion"]=@2; [defaults setObject:migrated forKey:@"readerSettings"];
        }
    }
    return self;
}
- (NSDictionary *)defaults {
    return @{@"fontSize": @20, @"letterSpacing": @0.5, @"lineHeight": @1.85, @"paragraphSpacing": @29,
             @"leftMargin": @22, @"rightMargin": @22, @"topMargin": @24, @"bottomMargin": @32,
             @"indent": @YES, @"indentCharacters": @2, @"justify": @YES, @"theme": @0, @"font": @0,
             @"autoSpeed": @24, @"keepAwake": @YES, @"autoNext": @YES, @"tapPaging": @NO,
             @"readerTopStatus":@YES, @"readerBottomStatus":@YES, @"systemStatusBar":@NO, @"statusTime":@YES, @"statusBattery":@YES,
             @"statusChapterTitle":@YES, @"statusChapterProgress":@YES, @"statusBookProgress":@YES, @"statusPages":@YES};
}
- (id)value:(NSString *)key {
    id value=[self.preferences dictionaryForKey:@"readerSettings"][key];
    if (![value isKindOfClass:[NSNumber class]] || !isfinite([value doubleValue])) return self.defaults[key];
    if ([@[@"theme",@"font"] containsObject:key]) {
        NSInteger max=[key isEqual:@"theme"] ? 3 : 2;
        return @(MAX(0,MIN(max,[value integerValue])));
    }
    if ([key isEqual:@"paragraphSpacing"]) return @(MIN(96,MAX(0,[value doubleValue])));
    if ([key isEqual:@"indentCharacters"]) return @(MIN(8,MAX(0,[value doubleValue])));
    return value;
}
- (double)number:(NSString *)key { return [[self value:key] doubleValue]; }
- (void)setValue:(id)value forSetting:(NSString *)key {
    if (!self.defaults[key] || ![value isKindOfClass:[NSNumber class]] || !isfinite([value doubleValue])) return;
    NSDictionary *ranges = @{@"fontSize": @[@12, @40], @"letterSpacing": @[@-1, @8], @"lineHeight": @[@1.1, @3.0], @"paragraphSpacing": @[@0, @96], @"indentCharacters":@[@0,@8],
                             @"leftMargin": @[@0, @80], @"rightMargin": @[@0, @80], @"topMargin": @[@0, @100], @"bottomMargin": @[@0, @100], @"autoSpeed": @[@5, @100], @"theme": @[@0, @3], @"font": @[@0, @2]};
    NSArray *range = ranges[key]; if (range) value = @(MIN([range[1] doubleValue], MAX([range[0] doubleValue], [value doubleValue])));
    if ([[self value:key] isEqual:value]) return;
    NSMutableDictionary *d = [[self.preferences dictionaryForKey:@"readerSettings"] mutableCopy] ?: [NSMutableDictionary dictionary];
    d[key] = value; d[@"paragraphSpacingVersion"]=@2; [self.preferences setObject:d forKey:@"readerSettings"];
    [[NSNotificationCenter defaultCenter] postNotificationName:SHReaderSettingsDidChangeNotification object:self];
}
- (void)reset { [self.preferences removeObjectForKey:@"readerSettings"]; [[NSNotificationCenter defaultCenter] postNotificationName:SHReaderSettingsDidChangeNotification object:self]; }
- (NSString *)backgroundHex { return @[@"#F6F0E3", @"#FFFFFF", @"#E6EFE4", @"#191B1E"][(NSInteger)[self number:@"theme"]]; }
- (NSString *)foregroundHex { return [self number:@"theme"] == 3 ? @"#CAC7BF" : @"#302F2B"; }
- (NSDictionary *)renderValues {
    NSMutableDictionary *d = [NSMutableDictionary dictionary]; for (NSString *key in self.defaults) d[key] = [self value:key];
    // Slider 15 is the former zero; negative layout adjustments tighten Core Text's natural paragraph padding.
    d[@"paragraphSpacing"]=@([self number:@"paragraphSpacing"]-15);
    d[@"background"] = self.backgroundHex; d[@"foreground"] = self.foregroundHex; return d;
}
@end
