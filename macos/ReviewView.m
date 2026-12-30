#import "ReviewView.h"
#import "MarkedTextView.h"
#import "Style.h"

static const CGFloat kPadding = 16;
static const CGFloat kWidestText = 380;
static const CGFloat kWidestTextOfALongReview = 480;
static const NSUInteger kMostTextBesideAChange = 40;
static const NSUInteger kMostTextBesideAChangeOfALongReview = 20;
static const CGFloat kTallestText = 340;
static const CGFloat kFooterFontSize = 12;
static const CGFloat kFooterGap = 12;
static const CGFloat kFooterItemGap = 5;
static const CGFloat kNarrowestFooterMiddle = 28;
static const CGFloat kHiddenChangesGap = 4;
static const CGFloat kKeyPadding = 5;
static const CGFloat kKeyHeight = 18;
static const CGFloat kKeyRadius = 5;

static CGFloat insetOfText(NSTextField *label) {
    return (NSWidth(label.frame) - ceil(label.attributedStringValue.size.width)) / 2;
}

static NSTextField *makeLabel(NSString *text, NSFontWeight weight, NSColor *color) {
    NSTextField *label = [NSTextField labelWithString:text];
    label.font = [NSFont systemFontOfSize:kFooterFontSize weight:weight];
    label.textColor = color;
    [label sizeToFit];
    return label;
}

@interface KeyView : NSView
@end

@implementation KeyView

- (instancetype)initWithKey:(NSString *)key {
    NSTextField *label = makeLabel(key, NSFontWeightMedium, [NSColor labelColor]);
    CGFloat textInset = insetOfText(label);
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

static NSSize sizeForBoth(NSArray<MarkedTextView *> *sides) {
    return NSMakeSize(MAX(NSWidth(sides[0].frame), NSWidth(sides[1].frame)), MAX(NSHeight(sides[0].frame), NSHeight(sides[1].frame)));
}

static NSArray<MarkedTextView *> *bothSides(NSArray<Stretch *> *review, CGFloat widest) {
    return @[
        [[MarkedTextView alloc] initWithReview:review side:ReviewSideCorrected widest:widest],
        [[MarkedTextView alloc] initWithReview:review side:ReviewSideOriginal widest:widest],
    ];
}

@implementation ReviewView {
    MarkedTextView *_corrected;
    MarkedTextView *_original;
    NSArray<NSView *> *_correctedFooter;
    NSTextField *_originalFooter;
}

- (instancetype)initWithReview:(NSArray<Stretch *> *)review {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    NSArray<Stretch *> *brief = withoutTextFarFromChanges(review, kMostTextBesideAChange), *shownReview = brief;
    NSUInteger all = numberOfChanges(review), shown = all;
    BOOL (^fits)(NSArray<MarkedTextView *> *) = ^(NSArray<MarkedTextView *> *sides) { return (BOOL)(sizeForBoth(sides).height <= kTallestText); };
    NSArray<MarkedTextView *> *sides = bothSides(brief, kWidestText);
    if (!fits(sides)) {
        shownReview = brief = withoutTextFarFromChanges(review, kMostTextBesideAChangeOfALongReview);
        sides = bothSides(brief, kWidestTextOfALongReview);
    }
    if (!fits(sides)) {
        shownReview = upToChange(1, brief);
        sides = bothSides(shownReview, kWidestTextOfALongReview);
        for (shown = 1; shown < all; shown++) {
            NSArray<Stretch *> *longerReview = upToChange(shown + 1, brief);
            NSArray<MarkedTextView *> *longer = bothSides(longerReview, kWidestTextOfALongReview);
            if (!fits(longer)) break;
            sides = longer;
            shownReview = longerReview;
        }
    }
    _corrected = sides[0];
    _original = sides[1];
    if (shown < all) _hiddenChanges = describedHiddenCount(all - shown);
    [self layOut];
    self.showsOriginal = NO;
    NSString *spokenHiddenCount = _hiddenChanges ? [_hiddenChanges stringByAppendingString:@". "] : @"";
    _spokenReview = [NSString stringWithFormat:@"%@. %@ %@Press Command V to paste.", describedCount(all), spokenChanges(shownReview), spokenHiddenCount];
    return self;
}

- (void)layOut {
    KeyView *key = [[KeyView alloc] initWithKey:@"⌘V"];
    NSTextField *paste = makeLabel(@"to paste", NSFontWeightRegular, readableGrey());
    NSTextField *hint = makeLabel(@"Hold ⌥ for original", NSFontWeightRegular, readableGrey());
    NSTextField *hidden = _hiddenChanges ? makeLabel(_hiddenChanges, NSFontWeightMedium, [NSColor labelColor]) : nil;
    _originalFooter = makeLabel(@"Your original", NSFontWeightRegular, readableGrey());
    _correctedFooter = @[key, paste, hint];

    NSSize text = sizeForBoth(@[_corrected, _original]);
    text.height = MIN(text.height, kTallestText);
    CGFloat narrowestFooter = NSWidth(key.frame) + kFooterItemGap + NSWidth(paste.frame) + kNarrowestFooterMiddle + NSWidth(hint.frame);
    CGFloat contentWidth = ceil(MAX(text.width, narrowestFooter)), footerTop = kPadding + kKeyHeight;
    CGFloat textBottom = footerTop + kFooterGap + (hidden ? ceil(NSHeight(hidden.frame)) + kHiddenChangesGap : 0);
    [self setFrameSize:NSMakeSize(contentWidth + 2 * kPadding, textBottom + text.height + kPadding)];

    CGFloat labelBottom = kPadding + (kKeyHeight - NSHeight(paste.frame)) / 2;
    [key setFrameOrigin:NSMakePoint(kPadding, kPadding)];
    [paste setFrameOrigin:NSMakePoint(NSMaxX(key.frame) + kFooterItemGap, labelBottom)];
    CGFloat hintEnd = hint.alignmentRectInsets.left + hint.attributedStringValue.size.width;
    [hint setFrameOrigin:NSMakePoint(ceil(kPadding + contentWidth - hintEnd), labelBottom)];
    [_originalFooter setFrameOrigin:NSMakePoint(kPadding - insetOfText(_originalFooter), labelBottom)];
    [hidden setFrameOrigin:NSMakePoint(kPadding - insetOfText(hidden), footerTop + kFooterGap)];
    for (MarkedTextView *side in @[_corrected, _original]) {
        CGFloat height = MIN(NSHeight(side.frame), text.height);
        side.frame = NSMakeRect(kPadding, textBottom + text.height - height, NSWidth(side.frame), height);
        [self addSubview:side];
    }
    for (NSView *view in [_correctedFooter arrayByAddingObject:_originalFooter]) [self addSubview:view];
    if (hidden) [self addSubview:hidden];
}

- (void)setShowsOriginal:(BOOL)showsOriginal {
    _showsOriginal = showsOriginal;
    _corrected.hidden = showsOriginal;
    _original.hidden = !showsOriginal;
    for (NSView *view in _correctedFooter) view.hidden = showsOriginal;
    _originalFooter.hidden = !showsOriginal;
}

- (MarkedTextView *)shownSide {
    return _showsOriginal ? _original : _corrected;
}

- (NSString *)shownText {
    return self.shownSide.text;
}

- (NSArray<NSString *> *)markedTexts {
    return self.shownSide.markedTexts;
}

@end
