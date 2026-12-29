#import <AppKit/AppKit.h>
#import "Review.h"

NS_ASSUME_NONNULL_BEGIN

NSColor *appearanceColor(NSColor *light, NSColor *dark);

// The corrected text with its changes marked, and how to paste it. As large as it needs to be.
@interface ReviewView : NSView

- (instancetype)initWithReview:(NSArray<Stretch *> *)review;

@property (readonly) NSString *shownText;
@property (readonly) NSString *shownCount;

@end

NS_ASSUME_NONNULL_END
