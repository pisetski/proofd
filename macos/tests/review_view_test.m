#import "../ReviewView.h"
#import "Expect.h"

static const CGFloat kTallestCard = 320;
static const CGFloat kWidestCard = 420;
static const CGFloat kFooterTop = 36;
static const NSInteger kPixelsPerPoint = 8;

static NSUInteger timesIn(NSString *text, NSString *word) {
    return [text componentsSeparatedByString:word].count - 1;
}

static ReviewView *cardOfFixes(NSUInteger count) {
    NSString *original = [@"" stringByPaddingToLength:22 * count withString:@"One more wrod for you " startingAtIndex:0];
    NSString *revised = [original stringByReplacingOccurrencesOfString:@"wrod" withString:@"word"];
    return [[ReviewView alloc] initWithReview:stretchesBetween(original, revised)];
}

static void expectSmallEnough(ReviewView *card, NSString *what) {
    NSSize size = card.frame.size;
    expect(size.width <= kWidestCard && size.height <= kTallestCard, [NSString stringWithFormat:@"%@ is %@", what, NSStringFromSize(size)]);
}

static void expectTheCountToMatchWhatIsShown(void) {
    expect([cardOfFixes(1).shownCount isEqualToString:@"1 change"], cardOfFixes(1).shownCount);
    expect([cardOfFixes(3).shownCount isEqualToString:@"3 changes"], cardOfFixes(3).shownCount);

    ReviewView *card = cardOfFixes(200);
    NSUInteger shown = timesIn(card.shownText, @"word");
    NSString *count = [NSString stringWithFormat:@"First %lu of 200 changes", shown];
    expect(shown > 5 && [card.shownCount isEqualToString:count], [NSString stringWithFormat:@"%lu are shown, but it says %@", shown, card.shownCount]);
    expect([card.shownText hasSuffix:@"…"], @"it shows that there is more");
    expectSmallEnough(card, @"a card of 200 changes");
}

static void expectOneHugeChangeToFit(void) {
    NSString *huge = [@"" stringByPaddingToLength:4000 withString:@"gone " startingAtIndex:0];
    ReviewView *card = [[ReviewView alloc] initWithReview:@[[Stretch stretchOf:StretchKept text:@"so "], [Stretch stretchOf:StretchRemoved text:huge]]];
    expect([card.shownCount isEqualToString:@"1 change"] && [card.shownText containsString:@"…"], card.shownText);
    expectSmallEnough(card, @"a card of one huge change");
}

static void expectAChangeAfterManyShortLinesToBeInView(void) {
    NSString *list = [@"" stringByPaddingToLength:14 * 9 withString:@"- item x\n" startingAtIndex:0];
    NSString *original = [list stringByAppendingString:@"plese check the list"], *revised = [list stringByAppendingString:@"please check the list"];
    ReviewView *card = [[ReviewView alloc] initWithReview:stretchesBetween(original, revised)];
    expect(card.frame.size.height < kTallestCard - 80, [NSString stringWithFormat:@"the card is cut off at %@", NSStringFromSize(card.frame.size)]);
    expect([card.shownText hasPrefix:@"…"] && [card.shownText containsString:@"- item x\nplese please check"], card.shownText);
    NSString *lines = [@"" stringByPaddingToLength:60 withString:@"a\n" startingAtIndex:0];
    card = [[ReviewView alloc] initWithReview:@[[Stretch stretchOf:StretchKept text:lines], [Stretch stretchOf:StretchAdded text:lines], [Stretch stretchOf:StretchKept text:lines]]];
    expect(card.frame.size.height < kTallestCard - 20, [NSString stringWithFormat:@"a change of many lines is cut off at %@", NSStringFromSize(card.frame.size)]);
}

static void expectRemovedLineBreaksToBeSeen(void) {
    ReviewView *card = [[ReviewView alloc] initWithReview:stretchesBetween(@"one\n\ntwo\n", @"one\ntwo\n")];
    expect([card.shownText containsString:@"↵"] && [card.shownText hasSuffix:@"two"], card.shownText);
}

// How far the first and the last thing drawn in the footer are from the sides of the card.
static NSEdgeInsets spaceBesideTheFooter(ReviewView *card) {
    NSInteger width = (NSInteger)(NSWidth(card.frame) * kPixelsPerPoint), height = (NSInteger)(NSHeight(card.frame) * kPixelsPerPoint);
    NSBitmapImageRep *drawn = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:width pixelsHigh:height bitsPerSample:8 samplesPerPixel:4
                                                                        hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    drawn.size = card.frame.size;
    [card cacheDisplayInRect:card.bounds toBitmapImageRep:drawn];
    NSInteger first = width, last = -1;
    for (NSInteger y = height - (NSInteger)kFooterTop * kPixelsPerPoint; y < height; y++) {
        for (NSInteger x = 0; x < width; x++) {
            if (drawn.bitmapData[y * drawn.bytesPerRow + x * 4 + 3] < 10) continue;
            first = MIN(first, x);
            last = MAX(last, x);
        }
    }
    return NSEdgeInsetsMake(0, (CGFloat)first / kPixelsPerPoint, 0, (CGFloat)(width - 1 - last) / kPixelsPerPoint);
}

static void expectTheFooterToReachBothSidesEqually(void) {
    NSArray<ReviewView *> *cards = @[
        [[ReviewView alloc] initWithReview:stretchesBetween(@"ok thx", @"Ok thx")],
        [[ReviewView alloc] initWithReview:stretchesBetween(@"I has sent the reprot to @Dana", @"I have sent the report to @Dana")],
        cardOfFixes(3), cardOfFixes(12), cardOfFixes(200),
    ];
    for (ReviewView *card in cards) {
        NSEdgeInsets space = spaceBesideTheFooter(card);
        expect(fabs(space.left - space.right) <= 1, [NSString stringWithFormat:@"\"%@\" is %g from the side, ⌘V is %g", card.shownCount, space.right, space.left]);
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        expectTheCountToMatchWhatIsShown();
        expectOneHugeChangeToFit();
        expectAChangeAfterManyShortLinesToBeInView();
        expectRemovedLineBreaksToBeSeen();
        expectTheFooterToReachBothSidesEqually();
        return failures == 0 ? 0 : 1;
    }
}
