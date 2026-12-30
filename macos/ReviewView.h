#import <AppKit/AppKit.h>
#import "Review.h"

NS_ASSUME_NONNULL_BEGIN

// The corrected text and how to paste it, or the original in its place. As large as the larger of them needs.
@interface ReviewView : NSView

- (instancetype)initWithReview:(NSArray<Stretch *> *)review;

@property (nonatomic) BOOL showsOriginal;

@property (readonly) NSString *shownText;
@property (readonly) NSArray<NSString *> *markedTexts;
@property (readonly, nullable) NSString *hiddenChanges;
@property (readonly) NSString *spokenReview;

@end

NS_ASSUME_NONNULL_END
