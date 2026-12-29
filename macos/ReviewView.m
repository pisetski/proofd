#import "ReviewView.h"

static const CGFloat kPadding = 16;
static const CGFloat kWidestText = 380;
static const CGFloat kTallestText = 240;
static const CGFloat kTextFontSize = 14;
static const CGFloat kLineSpacing = 5;
static const CGFloat kMarkOutset = 2;
static const CGFloat kMarkRadius = 4;
static const CGFloat kFooterFontSize = 11;
static const CGFloat kFooterGap = 14;
static const CGFloat kFooterItemGap = 5;
static const CGFloat kNarrowestFooterMiddle = 28;
static const CGFloat kKeyPadding = 5;
static const CGFloat kKeyHeight = 18;
static const CGFloat kKeyRadius = 5;

NSColor *appearanceColor(NSColor *light, NSColor *dark) {
    return [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
        BOOL isDark = [[appearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]]
            isEqualToString:NSAppearanceNameDarkAqua];
        return isDark ? dark : light;
    }];
}

static NSColor *removedColor(void) {
    return appearanceColor([NSColor colorWithSRGBRed:0.75 green:0.11 blue:0.09 alpha:1], [NSColor colorWithSRGBRed:1 green:0.50 blue:0.46 alpha:1]);
}

static NSColor *addedColor(void) {
    return appearanceColor([NSColor colorWithSRGBRed:0.04 green:0.42 blue:0.16 alpha:1], [NSColor colorWithSRGBRed:0.47 green:0.88 blue:0.56 alpha:1]);
}

static NSColor *markColor(NSColor *color, CGFloat strength) {
    return [color colorWithAlphaComponent:strength];
}

@interface MarkLayoutManager : NSLayoutManager
@end

@implementation MarkLayoutManager

- (void)fillBackgroundRectArray:(const NSRect *)rects count:(NSUInteger)count forCharacterRange:(NSRange)range color:(NSColor *)color {
    [color setFill];
    NSRange glyphs = [self glyphRangeForCharacterRange:range actualCharacterRange:NULL];
    [self enumerateLineFragmentsForGlyphRange:glyphs
                                   usingBlock:^(NSRect line, NSRect usedLine, NSTextContainer *container, NSRange lineGlyphs, BOOL *stop) {
        NSRange marked = NSIntersectionRange(glyphs, lineGlyphs);
        NSRect mark = NSIntersectionRect([self boundingRectForGlyphRange:marked inTextContainer:container], usedLine);
        mark.size.height = [self defaultLineHeightForFont:[NSFont systemFontOfSize:kTextFontSize]];
        mark = NSInsetRect(mark, -kMarkOutset, -1);
        [[NSBezierPath bezierPathWithRoundedRect:mark xRadius:kMarkRadius yRadius:kMarkRadius] fill];
    }];
}

@end

static NSRange rangeWithoutEdgeSpaces(NSString *text) {
    NSRange first = [text rangeOfCharacterFromSet:[NSCharacterSet whitespaceCharacterSet].invertedSet];
    NSRange last = [text rangeOfCharacterFromSet:[NSCharacterSet whitespaceCharacterSet].invertedSet options:NSBackwardsSearch];
    return first.location == NSNotFound ? NSMakeRange(0, text.length) : NSUnionRange(first, last);
}

static void makeRoomForMark(NSRange mark, NSMutableAttributedString *text) {
    BOOL isBeforeSpace = NSMaxRange(mark) < text.length && [text.string characterAtIndex:NSMaxRange(mark)] == ' ';
    if (mark.location > 0) [text addAttribute:NSKernAttributeName value:@(kMarkOutset) range:NSMakeRange(mark.location - 1, 1)];
    if (isBeforeSpace) [text addAttribute:NSKernAttributeName value:@(kMarkOutset) range:NSMakeRange(NSMaxRange(mark), 1)];
}

static NSAttributedString *markedText(NSArray<Stretch *> *review) {
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.lineSpacing = kLineSpacing;
    NSDictionary *plain = @{
        NSFontAttributeName: [NSFont systemFontOfSize:kTextFontSize],
        NSForegroundColorAttributeName: [NSColor labelColor],
        NSParagraphStyleAttributeName: paragraph,
    };
    NSFont *strong = [NSFont systemFontOfSize:kTextFontSize weight:NSFontWeightSemibold];
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] init];
    NSMutableArray<NSValue *> *marks = [NSMutableArray array];
    [review enumerateObjectsUsingBlock:^(Stretch *stretch, NSUInteger i, BOOL *stop) {
        NSString *shown = [stretch.text stringByReplacingOccurrencesOfString:@"\uFFFC" withString:@"▫︎"];
        BOOL isRemoved = stretch.kind == StretchRemoved;
        if (isRemoved) shown = [shown stringByReplacingOccurrencesOfString:@"\n" withString:@"↵"];
        NSUInteger start = text.length;
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:shown attributes:plain]];
        if (stretch.kind == StretchKept) return;

        NSRange changed = rangeWithoutEdgeSpaces(shown);
        changed.location += start;
        [text addAttribute:NSForegroundColorAttributeName value:isRemoved ? removedColor() : addedColor() range:changed];
        if (isRemoved) [text addAttribute:NSStrikethroughStyleAttributeName value:@(NSUnderlineStyleSingle) range:changed];
        BOOL isReplaced = isRemoved && i + 1 < review.count && review[i + 1].kind == StretchAdded;
        if (isReplaced) {
            [text appendAttributedString:[[NSAttributedString alloc] initWithString:@" " attributes:plain]];
            return;
        }
        [text addAttribute:NSFontAttributeName value:strong range:changed];
        [text addAttribute:NSBackgroundColorAttributeName value:isRemoved ? markColor(removedColor(), 0.2) : markColor(addedColor(), 0.14) range:changed];
        [marks addObject:[NSValue valueWithRange:changed]];
    }];
    for (NSValue *mark in marks) makeRoomForMark(mark.rangeValue, text);
    while ([text.string hasSuffix:@"\n"]) [text deleteCharactersInRange:NSMakeRange(text.length - 1, 1)];
    return text;
}

@interface MarkedTextView : NSView
@property (readonly) NSTextStorage *storage;
@property (readonly) BOOL fits;
@end

@implementation MarkedTextView {
    NSLayoutManager *_layout;
    NSTextContainer *_container;
}

- (instancetype)initWithText:(NSAttributedString *)text {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    _storage = [[NSTextStorage alloc] initWithAttributedString:text];
    _layout = [[MarkLayoutManager alloc] init];
    _container = [[NSTextContainer alloc] initWithSize:NSMakeSize(kWidestText, CGFLOAT_MAX)];
    _container.lineFragmentPadding = kMarkOutset;
    [_layout addTextContainer:_container];
    [_storage addLayoutManager:_layout];
    [_layout ensureLayoutForTextContainer:_container];
    NSSize used = [_layout usedRectForTextContainer:_container].size;
    _fits = used.height <= kTallestText;
    [self setFrameSize:NSMakeSize(ceil(used.width), MIN(ceil(used.height), kTallestText) + 2 * kMarkOutset)];
    return self;
}

- (BOOL)isFlipped {
    return YES;
}

- (BOOL)clipsToBounds {
    return YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    NSAffineTransform *insetForMarks = [NSAffineTransform transform];
    [insetForMarks translateXBy:0 yBy:kMarkOutset];
    [insetForMarks concat];
    NSRange glyphs = [_layout glyphRangeForTextContainer:_container];
    [_layout drawBackgroundForGlyphRange:glyphs atPoint:NSZeroPoint];
    [_layout drawGlyphsForGlyphRange:glyphs atPoint:NSZeroPoint];
}

@end

@interface KeyView : NSView
@end

@implementation KeyView

- (instancetype)initWithKey:(NSString *)key {
    NSTextField *label = [NSTextField labelWithString:key];
    label.font = [NSFont systemFontOfSize:kFooterFontSize weight:NSFontWeightMedium];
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

static NSTextField *footerLabel(NSString *text) {
    NSTextField *label = [NSTextField labelWithString:text];
    label.font = [NSFont systemFontOfSize:kFooterFontSize];
    label.textColor = [NSColor secondaryLabelColor];
    [label sizeToFit];
    return label;
}

static NSString *describedCount(NSUInteger shown, NSUInteger all) {
    if (shown < all) return [NSString stringWithFormat:@"First %lu of %lu changes", shown, all];
    return all == 1 ? @"1 change" : [NSString stringWithFormat:@"%lu changes", all];
}

@implementation ReviewView

- (instancetype)initWithReview:(NSArray<Stretch *> *)review {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    NSArray<Stretch *> *brief = withoutTextFarFromChanges(review);
    NSUInteger all = numberOfChanges(brief), shown = all;
    MarkedTextView *text = [[MarkedTextView alloc] initWithText:markedText(brief)];
    if (!text.fits) {
        text = [[MarkedTextView alloc] initWithText:markedText(upToChange(1, brief))];
        for (shown = 1; shown < all; shown++) {
            MarkedTextView *longer = [[MarkedTextView alloc] initWithText:markedText(upToChange(shown + 1, brief))];
            if (!longer.fits) break;
            text = longer;
        }
    }

    KeyView *key = [[KeyView alloc] initWithKey:@"⌘V"];
    NSTextField *paste = footerLabel(@"to paste"), *count = footerLabel(describedCount(shown, all));
    CGFloat narrowestFooter = NSWidth(key.frame) + kFooterItemGap + NSWidth(paste.frame) + kNarrowestFooterMiddle + NSWidth(count.frame);
    CGFloat contentWidth = ceil(MAX(NSWidth(text.frame) - 2 * kMarkOutset, narrowestFooter));
    [self setFrameSize:NSMakeSize(contentWidth + 2 * kPadding, NSHeight(text.frame) - 2 * kMarkOutset + kFooterGap + kKeyHeight + 2 * kPadding)];

    CGFloat labelBottom = floor(kPadding + (kKeyHeight - NSHeight(paste.frame)) / 2);
    [key setFrameOrigin:NSMakePoint(kPadding, kPadding)];
    [paste setFrameOrigin:NSMakePoint(NSMaxX(key.frame) + kFooterItemGap, labelBottom)];
    CGFloat countEnd = count.alignmentRectInsets.left + count.attributedStringValue.size.width;
    [count setFrameOrigin:NSMakePoint(ceil(kPadding + contentWidth - countEnd), labelBottom)];
    [text setFrameOrigin:NSMakePoint(kPadding - kMarkOutset, kPadding + kKeyHeight + kFooterGap - kMarkOutset)];
    for (NSView *view in @[text, key, paste, count]) [self addSubview:view];
    _shownText = text.storage.string;
    _shownCount = count.stringValue;
    return self;
}

@end
