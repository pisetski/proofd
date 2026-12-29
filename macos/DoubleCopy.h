#import <Foundation/Foundation.h>
#import "KeyCounts.h"

NS_ASSUME_NONNULL_BEGIN

// Tells ⌘C pressed twice from the clipboard's change count and the number of keys pressed, without reading either.
@interface DoubleCopy : NSObject

- (instancetype)initWithChangeCount:(NSInteger)changeCount;
- (void)startOverFrom:(NSInteger)changeCount;
- (BOOL)isCompletedByChangeCount:(NSInteger)changeCount
                     commandDown:(BOOL)commandDown
                            keys:(KeyCounts)keys
                              at:(NSTimeInterval)time;

@end

NS_ASSUME_NONNULL_END
