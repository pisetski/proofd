#import <AppKit/AppKit.h>
#import "Review.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, ReviewSide) {
    ReviewSideCorrected,
    ReviewSideOriginal,
};

// One side of a review as plain text, with a line under what changed.
@interface MarkedTextView : NSView

- (instancetype)initWithReview:(NSArray<Stretch *> *)review side:(ReviewSide)side widest:(CGFloat)widest;

@property (readonly) NSString *text;
@property (readonly) NSArray<NSString *> *markedTexts;

@end

NS_ASSUME_NONNULL_END
