#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@protocol CopiedMessage <NSObject>

@property (readonly) NSString *text;

+ (nullable instancetype)messageOnPasteboard:(NSPasteboard *)pasteboard;
- (nullable NSDictionary<NSPasteboardType, NSData *> *)pasteboardDataRevisedTo:(NSString *)revised;

@end

NS_ASSUME_NONNULL_END
