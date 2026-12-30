#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface ProofreadService : NSObject

- (instancetype)initWithClipboard:(NSPasteboard *)clipboard;

- (void)proofreadDoubleCopy;

@property (nonatomic) NSTimeInterval longestRun;
@property (readonly) NSInteger changeCountOfRevision;

@end

NS_ASSUME_NONNULL_END
