#import <AppKit/AppKit.h>
#import "Review.h"

NS_ASSUME_NONNULL_BEGIN

@interface CursorBusyIndicator : NSObject
- (void)finishWithSuccess;
- (void)finishWithNoChanges;
- (void)finishWithFailure:(NSString *)reason;
- (void)finishWithReview:(NSArray<Stretch *> *)review;
@end

NS_ASSUME_NONNULL_END
