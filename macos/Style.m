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

NSColor *brightYellow(void) {
    return [NSColor colorWithSRGBRed:1 green:0.8 blue:0.11 alpha:1];
}

NSFont *roundedFont(CGFloat size, NSFontWeight weight) {
    NSFont *font = [NSFont systemFontOfSize:size weight:weight];
    NSFontDescriptor *rounded = [font.fontDescriptor fontDescriptorWithDesign:NSFontDescriptorSystemDesignRounded];
    return (rounded ? [NSFont fontWithDescriptor:rounded size:size] : nil) ?: font;
}
