#import <AppKit/AppKit.h>
#import "Review.h"

NS_ASSUME_NONNULL_BEGIN

// A review as text to read: the new words in the line, the old ones above them.
@interface FixesView : NSView

- (instancetype)initWithReview:(NSArray<Stretch *> *)review widest:(CGFloat)widest tallest:(CGFloat)tallest;
- (void)play;

@property (readonly) BOOL fits;
@property (readonly) NSString *text;
@property (readonly) NSArray<NSString *> *wordsAbove;
@property (readonly) NSArray<NSValue *> *framesOfWordsAbove;

@end

NS_ASSUME_NONNULL_END
