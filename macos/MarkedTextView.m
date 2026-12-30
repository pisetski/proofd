#import "MarkedTextView.h"
#import "Style.h"

static const CGFloat kFontSize = 15;
static const CGFloat kLineSpacing = 4;
static const CGFloat kMarkBelowBaseline = 4;
static const CGFloat kMarkHeight = 1.5;
static const CGFloat kMarkHeightWithMoreContrast = 2;
static const CGFloat kMarkHeightOnCoarseScreens = 2;
static const NSUInteger kFarthestMark = 100;

static NSColor *fixColor(void) {
    if (shouldIncreaseContrast()) {
        return appearanceColor([NSColor colorWithSRGBRed:0 green:0.25 blue:0.65 alpha:1], [NSColor colorWithSRGBRed:0.6 green:0.8 blue:1 alpha:1]);
    }
    return appearanceColor([NSColor colorWithSRGBRed:0 green:0.4 blue:0.9 alpha:1], [NSColor colorWithSRGBRed:0.42 green:0.68 blue:1 alpha:1]);
}

static NSRange rangeWithoutEdgeSpaces(NSString *text, NSRange range) {
    NSCharacterSet *visible = [NSCharacterSet whitespaceAndNewlineCharacterSet].invertedSet;
    NSRange first = [text rangeOfCharacterFromSet:visible options:0 range:range];
    NSRange last = [text rangeOfCharacterFromSet:visible options:NSBackwardsSearch range:range];
    return first.location == NSNotFound ? NSMakeRange(range.location, 0) : NSUnionRange(first, last);
}

static NSRange firstWordIn(NSString *text, NSRange range, NSStringEnumerationOptions direction) {
    __block NSRange word = NSMakeRange(range.location, 0);
    [text enumerateSubstringsInRange:range options:NSStringEnumerationByWords | NSStringEnumerationSubstringNotRequired | direction
                          usingBlock:^(NSString *substring, NSRange found, NSRange enclosing, BOOL *stop) {
        word = found;
        *stop = YES;
    }];
    return word;
}

static NSRange wordBeside(NSUInteger place, NSString *text, NSRange area) {
    if (area.length == 0) return area;
    NSRange before = firstWordIn(text, NSMakeRange(area.location, place - area.location), NSStringEnumerationReverse);
    return before.length > 0 ? before : firstWordIn(text, NSMakeRange(place, NSMaxRange(area) - place), 0);
}

static NSRange characterBeside(NSUInteger place, NSString *text, NSRange area) {
    NSRange before = rangeWithoutEdgeSpaces(text, NSMakeRange(area.location, place - area.location));
    if (before.length > 0) return [text rangeOfComposedCharacterSequenceAtIndex:NSMaxRange(before) - 1];
    NSRange after = rangeWithoutEdgeSpaces(text, NSMakeRange(place, NSMaxRange(area) - place));
    return after.length > 0 ? [text rangeOfComposedCharacterSequenceAtIndex:after.location] : after;
}

static NSRange textBeside(NSUInteger place, NSString *text, BOOL preferSameLine) {
    NSUInteger start = place - MIN(place, kFarthestMark), end = MIN(place + kFarthestMark, text.length);
    NSRange nearby = [text rangeOfComposedCharacterSequencesForRange:NSMakeRange(start, end - start)];
    NSRange beside = NSMakeRange(place, 0);
    if (preferSameLine) beside = wordBeside(place, text, NSIntersectionRange(nearby, [text lineRangeForRange:beside]));
    if (beside.length == 0) beside = wordBeside(place, text, nearby);
    return beside.length > 0 ? beside : characterBeside(place, text, nearby);
}

static BOOL isReplaced(NSArray<Stretch *> *review, NSUInteger index) {
    if (review[index].kind == StretchRemoved) return index + 1 < review.count && review[index + 1].kind == StretchAdded;
    return index > 0 && review[index - 1].kind == StretchRemoved;
}

@implementation MarkedTextView {
    NSTextStorage *_storage;
    NSLayoutManager *_layout;
    NSTextContainer *_container;
    NSArray<NSValue *> *_marks;
    ReviewSide _side;
    CGFloat _textStart;
}

- (instancetype)initWithReview:(NSArray<Stretch *> *)review side:(ReviewSide)side widest:(CGFloat)widest {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    _side = side;
    StretchKind shownKind = side == ReviewSideCorrected ? StretchAdded : StretchRemoved;
    NSMutableString *text = [NSMutableString string];
    NSMutableArray<NSValue *> *changes = [NSMutableArray array];
    NSMutableIndexSet *changesOfSpace = [NSMutableIndexSet indexSet];
    for (NSUInteger i = 0; i < review.count; i++) {
        BOOL isChange = review[i].kind != StretchKept, isShown = !isChange || review[i].kind == shownKind;
        NSUInteger start = text.length;
        if (isShown) [text appendString:[review[i].text stringByReplacingOccurrencesOfString:@"\uFFFC" withString:@"▫︎"]];
        if (!isChange || (!isShown && isReplaced(review, i))) continue;
        if (rangeWithoutEdgeSpaces(review[i].text, NSMakeRange(0, review[i].text.length)).length == 0) [changesOfSpace addIndex:changes.count];
        [changes addObject:[NSValue valueWithRange:NSMakeRange(start, text.length - start)]];
    }
    NSCharacterSet *lineBreaks = [NSCharacterSet newlineCharacterSet];
    while (text.length > 0 && [lineBreaks characterIsMember:[text characterAtIndex:text.length - 1]]) [text deleteCharactersInRange:NSMakeRange(text.length - 1, 1)];
    _marks = [self marksFor:changes ofSpace:changesOfSpace in:text];
    [self layOut:text widest:widest];
    return self;
}

// What came or went without leaving anything to see here is marked on the text beside it.
- (NSArray<NSValue *> *)marksFor:(NSArray<NSValue *> *)changes ofSpace:(NSIndexSet *)changesOfSpace in:(NSString *)text {
    NSMutableArray<NSValue *> *marks = [NSMutableArray array];
    for (NSUInteger i = 0; i < changes.count; i++) {
        NSRange change = changes[i].rangeValue;
        NSUInteger start = MIN(change.location, text.length);
        NSRange mark = rangeWithoutEdgeSpaces(text, NSMakeRange(start, MIN(NSMaxRange(change), text.length) - start));
        if (mark.length == 0) mark = textBeside(start, text, ![changesOfSpace containsIndex:i]);
        if (mark.length == 0) continue;
        NSRange last = marks.lastObject.rangeValue;
        NSUInteger lastEnd = NSMaxRange(last);
        BOOL touchesLast = marks.count > 0 && (mark.location <= lastEnd || rangeWithoutEdgeSpaces(text, NSMakeRange(lastEnd, mark.location - lastEnd)).length == 0);
        if (touchesLast) {
            mark = NSUnionRange(last, mark);
            [marks removeLastObject];
        }
        [marks addObject:[NSValue valueWithRange:mark]];
    }
    return marks;
}

- (void)layOut:(NSString *)text widest:(CGFloat)widest {
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.lineSpacing = kLineSpacing;
    _storage = [[NSTextStorage alloc] initWithString:text attributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:kFontSize],
        NSForegroundColorAttributeName: [NSColor labelColor],
        NSParagraphStyleAttributeName: paragraph,
    }];
    _layout = [[NSLayoutManager alloc] init];
    _container = [[NSTextContainer alloc] initWithSize:NSMakeSize(widest, CGFLOAT_MAX)];
    _container.lineFragmentPadding = 0;
    [_layout addTextContainer:_container];
    [_storage addLayoutManager:_layout];
    [_layout ensureLayoutForTextContainer:_container];
    NSRect used = [_layout usedRectForTextContainer:_container];
    _textStart = floor(NSMinX(used));
    [self setFrameSize:NSMakeSize(ceil(NSMaxX(used)) - _textStart, ceil(NSHeight(used)) + kLineSpacing)];
}

- (NSString *)text {
    return _storage.string;
}

- (NSArray<NSString *> *)markedTexts {
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    for (NSValue *mark in _marks) [texts addObject:[self.text substringWithRange:mark.rangeValue]];
    return texts;
}

- (BOOL)isFlipped {
    return YES;
}

- (BOOL)clipsToBounds {
    return YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    [_side == ReviewSideCorrected ? fixColor() : readableGrey() setFill];
    for (NSValue *mark in _marks) [self drawLineUnder:mark.rangeValue];
    [_layout drawGlyphsForGlyphRange:[_layout glyphRangeForTextContainer:_container] atPoint:NSMakePoint(-_textStart, 0)];
}

- (void)drawLineUnder:(NSRange)mark {
    CGFloat scale = self.window ? self.window.backingScaleFactor : 2;
    CGFloat height = shouldIncreaseContrast() ? kMarkHeightWithMoreContrast : scale < 2 ? kMarkHeightOnCoarseScreens : kMarkHeight;
    NSRange glyphs = [_layout glyphRangeForCharacterRange:mark actualCharacterRange:NULL];
    [_layout enumerateLineFragmentsForGlyphRange:glyphs usingBlock:^(NSRect line, NSRect used, NSTextContainer *container, NSRange lineGlyphs, BOOL *stop) {
        NSRange characters = [self->_layout characterRangeForGlyphRange:NSIntersectionRange(glyphs, lineGlyphs) actualGlyphRange:NULL];
        NSRange visible = [self->_layout glyphRangeForCharacterRange:rangeWithoutEdgeSpaces(self.text, characters) actualCharacterRange:NULL];
        if (visible.length == 0) return;
        CGFloat baseline = NSMinY(line) + [self->_layout locationForGlyphAtIndex:visible.location].y;
        CGFloat top = round((baseline + kMarkBelowBaseline) * scale) / scale;
        // The bounding rect has room for all that the glyphs draw, which in scripts like Devanagari is wider than the word.
        [self->_layout enumerateEnclosingRectsForGlyphRange:visible withinSelectedGlyphRange:NSMakeRange(NSNotFound, 0)
                                            inTextContainer:container usingBlock:^(NSRect words, BOOL *stopWords) {
            NSRectFill(NSMakeRect(NSMinX(words) - self->_textStart, top, NSWidth(words), height));
        }];
    }];
}

@end
