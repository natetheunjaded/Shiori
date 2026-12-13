#import <Foundation/Foundation.h>

extern NSString * const SHLibraryDidChangeNotification;
extern NSString * const SHDownloadsDidChangeNotification;
extern NSString * const SHReaderSettingsDidChangeNotification;
extern NSString * const SHStorageErrorNotification;

NSString *SHString(id value);
NSString *SHTrim(NSString *value);
NSString *SHHTMLEscape(NSString *value);
NSString *SHDiskKey(NSString *value);
NSError *SHError(NSInteger code, NSString *message);

@interface SHChapter : NSObject
@property (nonatomic, copy) NSString *chapterID;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *volumeTitle;
@property (nonatomic, copy) NSString *volumeID;
@property (nonatomic, assign) NSInteger volumeIndex;
@property (nonatomic, assign) NSInteger chapterIndex;
+ (instancetype)fromDictionary:(NSDictionary *)dictionary;
- (NSDictionary *)dictionary;
@end

@interface SHBook : NSObject
@property (nonatomic, copy) NSString *bookID;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *author;
@property (nonatomic, copy) NSString *summary;
@property (nonatomic, copy) NSString *coverURL;
@property (nonatomic, copy) NSString *status;
@property (nonatomic, copy) NSString *updated;
@property (nonatomic, copy) NSArray *tags;
@property (nonatomic, copy) NSArray *chapters;
@property (nonatomic, assign) BOOL animated;
@property (nonatomic, assign) BOOL metadataComplete;
@property (nonatomic, readonly) BOOL sample;
+ (instancetype)fromDictionary:(NSDictionary *)dictionary;
- (NSDictionary *)dictionary;
@end

@interface SHContent : NSObject
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSString *html;
@property (nonatomic, copy) NSArray *imageURLs;
@property (nonatomic, assign) BOOL offlineComplete;
+ (instancetype)fromDictionary:(NSDictionary *)dictionary;
- (NSDictionary *)dictionary;
@end

@interface SHPage : NSObject
@property (nonatomic, copy) NSArray *books;
@property (nonatomic, assign) NSInteger page;
@property (nonatomic, assign) NSInteger pages;
@end
