#import "ReviewView.h"
#import "FixesView.h"
#import "Style.h"

static const CGFloat kPadding = 16;
static const CGFloat kWidestText = 380;
static const CGFloat kWidestTextOfALongReview = 480;
static const NSUInteger kMostTextBesideAChange = 40;
static const NSUInteger kMostTextBesideAChangeOfALongReview = 20;
static const CGFloat kTallestText = 360;
static const CGFloat kFooterFontSize = 12;
static const CGFloat kFooterGap = 12;
static const CGFloat kFooterItemGap = 5;
static const CGFloat kNarrowestFooterMiddle = 28;
static const CGFloat kKeyPadding = 5;
static const CGFloat kKeyHeight = 18;
static const CGFloat kKeyRadius = 5;

@interface KeyView : NSView
@end

@implementation KeyView

- (instancetype)initWithKey:(NSString *)key {
    NSTextField *label = [NSTextField labelWithString:key];
    label.font = roundedFont(kFooterFontSize, NSFontWeightSemibold);
    label.textColor = [NSColor labelColor];
    [label sizeToFit];
    CGFloat textInset = (NSWidth(label.frame) - ceil(label.attributedStringValue.size.width)) / 2;
    if (!(self = [super initWithFrame:NSMakeRect(0, 0, NSWidth(label.frame) + 2 * (kKeyPadding - textInset), kKeyHeight)])) return nil;
    [label setFrameOrigin:NSMakePoint(kKeyPadding - textInset, (kKeyHeight - NSHeight(label.frame)) / 2)];
    [self addSubview:label];
    return self;
}

- (void)drawRect:(NSRect)dirtyRect {
    [[[NSColor labelColor] colorWithAlphaComponent:0.1] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:kKeyRadius yRadius:kKeyRadius] fill];
}

@end

static NSColor *readableGrey(void) {
    if (shouldIncreaseContrast()) return [NSColor labelColor];
    return appearanceColor([NSColor colorWithSRGBRed:0.37 green:0.36 blue:0.32 alpha:1], [NSColor colorWithSRGBRed:0.7 green:0.69 blue:0.64 alpha:1]);
}

static NSTextField *footerLabel(NSString *text, NSColor *color) {
    NSTextField *label = [NSTextField labelWithString:text];
    label.font = roundedFont(kFooterFontSize, NSFontWeightRegular);
    label.textColor = color;
    [label sizeToFit];
    return label;
}

static NSString *describedCount(NSUInteger changes) {
    return changes == 1 ? @"1 change" : [NSString stringWithFormat:@"%lu changes", changes];
}

static NSString *describedHiddenCount(NSUInteger hidden) {
    return [NSString stringWithFormat:hidden == 1 ? @"%lu more change not shown" : @"%lu more changes not shown", hidden];
}

static NSString *spokenName(NSString *text) {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length > 0) return [NSString stringWithFormat:@"“%@”", trimmed];
    return [text containsString:@"\n"] ? @"a line break" : @"a space";
}

static NSString *spokenChanges(NSArray<Stretch *> *review) {
    NSMutableArray<NSString *> *spoken = [NSMutableArray array];
    for (NSUInteger i = 0; i < review.count; i++) {
        if (review[i].kind == StretchKept) continue;
        NSString *name = spokenName(review[i].text);
        BOOL isReplaced = review[i].kind == StretchRemoved && i + 1 < review.count && review[i + 1].kind == StretchAdded;
        if (isReplaced) [spoken addObject:[NSString stringWithFormat:@"%@ is now %@.", name, spokenName(review[++i].text)]];
        else [spoken addObject:[NSString stringWithFormat:@"%@ %@.", review[i].kind == StretchRemoved ? @"Removed" : @"Added", name]];
    }
    return [spoken componentsJoinedByString:@" "];
}

@implementation ReviewView {
    FixesView *_fixes;
}

- (instancetype)initWithReview:(NSArray<Stretch *> *)review {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    NSArray<Stretch *> *brief = withoutTextFarFromChanges(review, kMostTextBesideAChange), *shownReview = brief;
    NSUInteger all = numberOfChanges(review), shown = all;
    FixesView *text = [[FixesView alloc] initWithReview:brief widest:kWidestText tallest:kTallestText];
    if (!text.fits) {
        shownReview = brief = withoutTextFarFromChanges(review, kMostTextBesideAChangeOfALongReview);
        text = [[FixesView alloc] initWithReview:brief widest:kWidestTextOfALongReview tallest:kTallestText];
    }
    if (!text.fits) {
        shownReview = upToChange(1, brief);
        text = [[FixesView alloc] initWithReview:shownReview widest:kWidestTextOfALongReview tallest:kTallestText];
        for (shown = 1; shown < all; shown++) {
            NSArray<Stretch *> *longerReview = upToChange(shown + 1, brief);
            FixesView *longer = [[FixesView alloc] initWithReview:longerReview widest:kWidestTextOfALongReview tallest:kTallestText];
            if (!longer.fits) break;
            text = longer;
            shownReview = longerReview;
        }
    }

    KeyView *key = [[KeyView alloc] initWithKey:@"⌘V"];
    NSTextField *paste = footerLabel(@"to paste", readableGrey()), *count = footerLabel(describedCount(all), [NSColor secondaryLabelColor]);
    if (shown < all) count = footerLabel(describedHiddenCount(all - shown), [NSColor labelColor]);
    CGFloat narrowestFooter = NSWidth(key.frame) + kFooterItemGap + NSWidth(paste.frame) + kNarrowestFooterMiddle + NSWidth(count.frame);
    CGFloat contentWidth = ceil(MAX(NSWidth(text.frame), narrowestFooter));
    [self setFrameSize:NSMakeSize(contentWidth + 2 * kPadding, NSHeight(text.frame) + kFooterGap + kKeyHeight + 2 * kPadding)];

    CGFloat labelBottom = floor(kPadding + (kKeyHeight - NSHeight(paste.frame)) / 2);
    [key setFrameOrigin:NSMakePoint(kPadding, kPadding)];
    [paste setFrameOrigin:NSMakePoint(NSMaxX(key.frame) + kFooterItemGap, labelBottom)];
    CGFloat countEnd = count.alignmentRectInsets.left + count.attributedStringValue.size.width;
    [count setFrameOrigin:NSMakePoint(ceil(kPadding + contentWidth - countEnd), labelBottom)];
    [text setFrameOrigin:NSMakePoint(kPadding, kPadding + kKeyHeight + kFooterGap)];
    for (NSView *view in @[text, key, paste, count]) [self addSubview:view];
    _fixes = text;
    _shownCount = count.stringValue;
    NSString *spokenHiddenCount = shown < all ? [describedHiddenCount(all - shown) stringByAppendingString:@". "] : @"";
    _spokenReview = [NSString stringWithFormat:@"%@. %@ %@Press Command V to paste.", describedCount(all), spokenChanges(shownReview), spokenHiddenCount];
    return self;
}

- (void)playFixes {
    [_fixes play];
}

- (NSString *)shownText {
    return _fixes.text;
}

- (NSArray<NSString *> *)wordsAboveTheLine {
    return _fixes.wordsAbove;
}

- (NSArray<NSValue *> *)framesOfWordsAboveTheLine {
    NSMutableArray<NSValue *> *frames = [NSMutableArray array];
    for (NSValue *frame in _fixes.framesOfWordsAbove) [frames addObject:[NSValue valueWithRect:[self convertRect:frame.rectValue fromView:_fixes]]];
    return frames;
}

@end
