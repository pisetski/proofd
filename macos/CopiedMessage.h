#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

// Longer than any model can proofread before the service times out.
static const NSUInteger kMostCharacters = 100000;

@protocol CopiedMessage <NSObject>

// What the model gets, and the same text as it is pasted, with the bullets the model leaves out.
@property (readonly) NSString *text;
@property (readonly) NSString *originalText;

+ (nullable instancetype)messageOnPasteboard:(NSPasteboard *)pasteboard;
- (nullable NSString *)textRevisedTo:(NSString *)revised;
- (nullable NSDictionary<NSPasteboardType, NSData *> *)pasteboardDataRevisedTo:(NSString *)revised;

@end

NS_ASSUME_NONNULL_END
