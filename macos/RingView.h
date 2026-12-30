#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

// Two halves of a ring. They meet and turn with a gap between them while proofd works, close when all is well,
// and come apart when it failed.
@interface RingView : NSView

- (instancetype)initWithSize:(CGFloat)size;
- (void)close;
- (void)comeApart;

@end

NS_ASSUME_NONNULL_END
