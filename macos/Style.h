#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

BOOL shouldAnimateMotion(void);
BOOL shouldIncreaseContrast(void);

NSColor *appearanceColor(NSColor *light, NSColor *dark);
NSColor *readableGrey(void);

NS_ASSUME_NONNULL_END
