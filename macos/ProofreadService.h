#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface ProofreadService : NSObject

- (instancetype)initWithClipboard:(NSPasteboard *)clipboard;

- (void)proofreadService:(NSPasteboard *)pasteboard
                userData:(nullable NSString *)userData
                   error:(NSString *_Nullable *_Nullable)error;

- (void)proofreadClipboardService:(NSPasteboard *)pasteboard
                         userData:(nullable NSString *)userData
                            error:(NSString *_Nullable *_Nullable)error;

- (void)proofreadDoubleCopy;

@property (readonly) NSInteger changeCountOfRevision;

@end

NS_ASSUME_NONNULL_END
