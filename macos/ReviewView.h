#import <AppKit/AppKit.h>
#import "Review.h"

NS_ASSUME_NONNULL_BEGIN

// The corrected text with each old word above its fix, and how to paste it. As large as it needs to be.
@interface ReviewView : NSView

- (instancetype)initWithReview:(NSArray<Stretch *> *)review;

// Starts from the old words and lets each fix knock its own out of the line.
- (void)playFixes;

@property (readonly) NSString *shownText;
@property (readonly) NSString *shownCount;
@property (readonly) NSArray<NSString *> *wordsAboveTheLine;
@property (readonly) NSArray<NSValue *> *framesOfWordsAboveTheLine;
@property (readonly) NSString *spokenReview;

@end

NS_ASSUME_NONNULL_END
