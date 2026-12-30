#import "Style.h"

BOOL shouldAnimateMotion(void) {
    return ![[NSWorkspace sharedWorkspace] accessibilityDisplayShouldReduceMotion];
}

BOOL shouldIncreaseContrast(void) {
    return [[NSWorkspace sharedWorkspace] accessibilityDisplayShouldIncreaseContrast];
}

NSColor *appearanceColor(NSColor *light, NSColor *dark) {
    return [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
        BOOL isDark = [[appearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]]
            isEqualToString:NSAppearanceNameDarkAqua];
        return isDark ? dark : light;
    }];
}

NSColor *readableGrey(void) {
    if (shouldIncreaseContrast()) return [NSColor labelColor];
    return appearanceColor([NSColor colorWithSRGBRed:0.4 green:0.4 blue:0.42 alpha:1], [NSColor colorWithSRGBRed:0.68 green:0.68 blue:0.7 alpha:1]);
}
