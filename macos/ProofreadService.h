#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface ProofreadService : NSObject

- (void)proofreadService:(NSPasteboard *)pasteboard
                userData:(nullable NSString *)userData
                   error:(NSString *_Nullable *_Nullable)error;

@end

NS_ASSUME_NONNULL_END
