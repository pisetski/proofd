#import "../ReviewView.h"
#import "Expect.h"

static const CGFloat kTallestCard = 430;
static const CGFloat kWidestCard = 412;
static const CGFloat kWidestLongCard = 512;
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
    expect(size.width <= (card.hiddenChanges ? kWidestLongCard : kWidestCard) && size.height <= kTallestCard, [NSString stringWithFormat:@"%@ is %@", what, NSStringFromSize(size)]);
}

static void expectTheCountToMatchWhatIsHidden(void) {
    expect(cardOfFixes(3).hiddenChanges == nil, @"nothing is said about hidden changes when all are shown");

    ReviewView *card = cardOfFixes(200);
    NSUInteger shown = timesIn(card.shownText, @"word");
    NSString *hidden = [NSString stringWithFormat:@"%lu more changes not shown", 200 - shown];
    expect(shown > 5 && [card.hiddenChanges isEqualToString:hidden], [NSString stringWithFormat:@"%lu are shown, but it says %@", shown, card.hiddenChanges]);
    expect([card.shownText hasSuffix:@"…"], @"it shows that there is more");
    expectSmallEnough(card, @"a card of 200 changes");
    card.showsOriginal = YES;
    expect(timesIn(card.shownText, @"wrod") == shown, @"the original shows the same changes");
}

static ReviewView *cardOfLongSentences(NSUInteger count) {
    NSString *original = [@"" stringByPaddingToLength:115 * count withString:@"The latches ocassionally pop open when you tilt the frames, and I tagged all the stands accept the two by the dock. " startingAtIndex:0];
    NSString *revised = [[original stringByReplacingOccurrencesOfString:@"ocassionally" withString:@"occasionally"] stringByReplacingOccurrencesOfString:@"accept" withString:@"except"];
    return [[ReviewView alloc] initWithReview:stretchesBetween(original, revised)];
}

static void expectMostCorrectionsOfALongTextToBeShown(void) {
    expect(cardOfLongSentences(4).hiddenChanges == nil, cardOfLongSentences(4).hiddenChanges);
    expect(cardOfLongSentences(12).markedTexts.count >= 11, cardOfLongSentences(12).hiddenChanges);
    expectSmallEnough(cardOfFixes(3), @"a card of a short text");
}

static NSTextField *labelIn(ReviewView *card, NSString *text) {
    for (NSView *view in card.subviews) {
        if ([view isKindOfClass:[NSTextField class]] && [((NSTextField *)view).stringValue isEqualToString:text] && !view.hidden) return (NSTextField *)view;
    }
    return nil;
}

static void expectHiddenChangesToBeHardToMiss(void) {
    ReviewView *partial = cardOfFixes(200);
    expect([labelIn(partial, partial.hiddenChanges).textColor isEqual:[NSColor labelColor]], @"the note about hidden changes is as dark as the text");
    NSString *hidden = [NSString stringWithFormat:@"%@. Press Command V to paste.", partial.hiddenChanges];
    expect([partial.spokenReview hasPrefix:@"200 changes."] && [partial.spokenReview hasSuffix:hidden], partial.spokenReview);
}

static void expectOneHugeChangeToFit(void) {
    NSString *huge = [@"" stringByPaddingToLength:4000 withString:@"gone " startingAtIndex:0];
    ReviewView *card = [[ReviewView alloc] initWithReview:@[[Stretch stretchOf:StretchKept text:@"so "], [Stretch stretchOf:StretchRemoved text:huge]]];
    card.showsOriginal = YES;
    expect(card.hiddenChanges == nil && [card.shownText containsString:@"…"], card.shownText);
    expectSmallEnough(card, @"a card of one huge change");
}

static void expectAChangeAfterManyShortLinesToBeInView(void) {
    NSString *list = [@"" stringByPaddingToLength:14 * 9 withString:@"- item x\n" startingAtIndex:0];
    NSString *original = [list stringByAppendingString:@"plese check the list"], *revised = [list stringByAppendingString:@"please check the list"];
    ReviewView *card = [[ReviewView alloc] initWithReview:stretchesBetween(original, revised)];
    expect(card.frame.size.height < kTallestCard - 80, [NSString stringWithFormat:@"the card is cut off at %@", NSStringFromSize(card.frame.size)]);
    expect([card.shownText hasPrefix:@"…"] && [card.shownText containsString:@"- item x\nplease check"], card.shownText);
    NSString *lines = [@"" stringByPaddingToLength:60 withString:@"a\n" startingAtIndex:0];
    card = [[ReviewView alloc] initWithReview:@[[Stretch stretchOf:StretchKept text:lines], [Stretch stretchOf:StretchAdded text:lines], [Stretch stretchOf:StretchKept text:lines]]];
    expect(card.frame.size.height < kTallestCard - 20, [NSString stringWithFormat:@"a change of many lines is cut off at %@", NSStringFromSize(card.frame.size)]);
}

static ReviewView *cardFrom(NSString *original, NSString *revised) {
    return [[ReviewView alloc] initWithReview:stretchesBetween(original, revised)];
}

static void expectSides(ReviewView *card, NSString *corrected, NSArray<NSString *> *fixes, NSString *original, NSArray<NSString *> *mistakes) {
    expect([card.shownText isEqualToString:corrected], card.shownText);
    expect([card.markedTexts isEqualToArray:fixes], [NSString stringWithFormat:@"in \"%@\", marked %@", corrected, card.markedTexts]);
    card.showsOriginal = YES;
    expect([card.shownText isEqualToString:original], card.shownText);
    expect([card.markedTexts isEqualToArray:mistakes], [NSString stringWithFormat:@"in the original \"%@\", marked %@", original, card.markedTexts]);
    card.showsOriginal = NO;
    expect([card.shownText isEqualToString:corrected], @"the corrected text comes back");
}

static void expectOnlyOneTextAtATime(void) {
    expectSides(cardFrom(@"i think their going to merge it tomorow", @"I think they're going to merge it tomorrow"),
                @"I think they're going to merge it tomorrow", @[@"I", @"they're", @"tomorrow"],
                @"i think their going to merge it tomorow", @[@"i", @"their", @"tomorow"]);
    expectSides(cardFrom(@"now their is two", @"now there are two"), @"now there are two", @[@"there are"], @"now their is two", @[@"their is"]);
}

static void expectAMarkWhereAWordCameOrWent(void) {
    expectSides(cardFrom(@"I do not think so", @"I do think so"), @"I do think so", @[@"do"], @"I do not think so", @[@"not"]);
    expectSides(cardFrom(@"sat on chair", @"sat on a chair"), @"sat on a chair", @[@"a"], @"sat on chair", @[@"on"]);
    expectSides(cardFrom(@"So we agree", @"we agree"), @"we agree", @[@"we"], @"So we agree", @[@"So"]);
    expectSides(cardFrom(@"soon as possible for you.", @"soon as possible."), @"soon as possible.", @[@"possible"], @"soon as possible for you.", @[@"for you"]);
}

static void expectAMarkOnTheLineThatChanged(void) {
    expectSides(cardFrom(@"Hi Tom,\n\nbasically we agree", @"Hi Tom,\n\nwe agree"),
                @"Hi Tom,\n\nwe agree", @[@"we"], @"Hi Tom,\n\nbasically we agree", @[@"basically"]);
    expectSides(cardFrom(@"Yes.\nno\n\nbye", @"Yes.\n\nbye"), @"Yes.\n\nbye", @[@"Yes"], @"Yes.\nno\n\nbye", @[@"no"]);
}

static void expectAMarkInATextWithoutWords(void) {
    expectSides(cardFrom(@"🎉  🎉", @"🎉 🎉"), @"🎉 🎉", @[@"🎉"], @"🎉  🎉", @[@"🎉"]);
}

static void expectAnImageToHaveAPlace(void) {
    expectSides(cardFrom(@"teh \uFFFC file", @"the \uFFFC file"), @"the ▫︎ file", @[@"the"], @"teh ▫︎ file", @[@"teh"]);
}

static void expectNoRoomForLineBreaksAtTheEnd(void) {
    CGFloat height = NSHeight(cardFrom(@"helo there", @"hello there").frame);
    for (NSString *end in @[@"\n\n", @"\r\n\r\n", @"\r"]) {
        ReviewView *card = cardFrom([@"helo there" stringByAppendingString:end], [@"hello there" stringByAppendingString:end]);
        expect(NSHeight(card.frame) == height, [NSString stringWithFormat:@"line breaks at the end make the card %g high, not %g", NSHeight(card.frame), height]);
    }
}

static void expectAMarkWhereOnlySpaceChanged(void) {
    expectSides(cardFrom(@"one  two", @"one two"), @"one two", @[@"one"], @"one  two", @[@"one"]);
    expectSides(cardFrom(@"one\n\ntwo\n", @"one\ntwo\n"), @"one\ntwo", @[@"one"], @"one\n\ntwo", @[@"one"]);
    for (NSString *lineBreak in @[@"\r\n", @"\r", @"\u2028"]) {
        NSArray<Stretch *> *review = @[[Stretch stretchOf:StretchKept text:@"one"], [Stretch stretchOf:StretchRemoved text:lineBreak], [Stretch stretchOf:StretchKept text:@"two"]];
        expectSides([[ReviewView alloc] initWithReview:review], @"onetwo", @[@"one"], [NSString stringWithFormat:@"one%@two", lineBreak], @[@"one"]);
    }
}

static void expectTheFooterToSayWhatIsShown(void) {
    ReviewView *card = cardFrom(@"the test pass", @"the test passes");
    NSRect frame = card.frame;
    expect(labelIn(card, @"to paste") && labelIn(card, @"Hold ⌥ for original") && !labelIn(card, @"Your original"), @"the corrected text says how to paste it");
    card.showsOriginal = YES;
    expect(labelIn(card, @"Your original") && !labelIn(card, @"to paste") && !labelIn(card, @"Hold ⌥ for original"), @"the original doesn't look like what will be pasted");
    expect(NSEqualRects(card.frame, frame), @"the card keeps its size");
}

static NSBitmapImageRep *enlargedPictureOf(ReviewView *card) {
    NSInteger width = (NSInteger)(NSWidth(card.frame) * kPixelsPerPoint), height = (NSInteger)(NSHeight(card.frame) * kPixelsPerPoint);
    NSBitmapImageRep *drawn = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:width pixelsHigh:height bitsPerSample:8 samplesPerPixel:4
                                                                        hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    drawn.size = card.frame.size;
    [card cacheDisplayInRect:card.bounds toBitmapImageRep:drawn];
    return drawn;
}

static BOOL isMarkColored(const unsigned char *pixel) {
    return pixel[3] >= 100 && pixel[2] - pixel[0] > 60;
}

static void expectTheMarkToStayClearOfTheLetters(void) {
    NSBitmapImageRep *drawn = enlargedPictureOf(cardFrom(@"jgpqy", @"jgpqyy"));
    NSInteger firstMark = NSIntegerMax, lastMark = -1, lowestInk = -1;
    for (NSInteger y = 0; y < drawn.pixelsHigh - (NSInteger)kFooterTop * kPixelsPerPoint; y++) {
        for (NSInteger x = 0; x < drawn.pixelsWide; x++) {
            unsigned char *pixel = drawn.bitmapData + y * drawn.bytesPerRow + x * 4;
            if (pixel[3] < 100) continue;
            if (isMarkColored(pixel)) {
                firstMark = MIN(firstMark, y);
                lastMark = MAX(lastMark, y);
            } else {
                lowestInk = MAX(lowestInk, y);
            }
        }
    }
    expect(lastMark >= 0 && firstMark > lowestInk, [NSString stringWithFormat:@"the mark starts at %ld, the letters end at %ld", firstMark, lowestInk]);
    expect(lastMark - firstMark + 1 >= kPixelsPerPoint, @"the mark is thick enough to see");
}

typedef struct {
    NSInteger top, bottom, end, markStart, markEnd;
} Drawn;

static Drawn textDrawnIn(ReviewView *card) {
    NSBitmapImageRep *picture = enlargedPictureOf(card);
    Drawn drawn = {NSIntegerMax, -1, -1, NSIntegerMax, -1};
    for (NSInteger y = 0; y < picture.pixelsHigh - (NSInteger)kFooterTop * kPixelsPerPoint; y++) {
        for (NSInteger x = 0; x < picture.pixelsWide; x++) {
            unsigned char *pixel = picture.bitmapData + y * picture.bytesPerRow + x * 4;
            if (pixel[3] < 100) continue;
            drawn.top = MIN(drawn.top, y);
            drawn.bottom = MAX(drawn.bottom, y);
            drawn.end = MAX(drawn.end, x);
            if (!isMarkColored(pixel)) continue;
            drawn.markStart = MIN(drawn.markStart, x);
            drawn.markEnd = MAX(drawn.markEnd, x);
        }
    }
    return drawn;
}

static void expectOnlyOneSideToBeDrawn(void) {
    ReviewView *card = cardFrom(@"nice", @"nice to see so much more room here");
    Drawn longer = textDrawnIn(card);
    card.showsOriginal = YES;
    Drawn shorter = textDrawnIn(card);
    expect(shorter.bottom >= 0 && shorter.end < longer.end / 2, @"the corrected text is gone while the original shows");
    expect(longer.markEnd >= 0 && shorter.markEnd < 0, @"the marks in the original don't look like fixes");
    expect(shorter.bottom == longer.bottom, @"the original is marked too");

    card = cardFrom(@"nice", @"nice\nto\nsee");
    longer = textDrawnIn(card);
    card.showsOriginal = YES;
    shorter = textDrawnIn(card);
    expect(labs(shorter.top - longer.top) <= 1, @"both texts start at the same height");
    card.showsOriginal = NO;
    expect(textDrawnIn(card).bottom == longer.bottom, @"the original is gone when the corrected text comes back");
}

static void expectTheMarkToBeAsWideAsItsWordInAnyScript(void) {
    for (NSArray<NSString *> *texts in @[@[@"मै घर जा रहा हूँ", @"मैं घर जा रहा हूँ", @"मैं"], @[@"สวัสดิ ครับ ผม", @"สวัสดี ครับ ผม", @"สวัสดี"]]) {
        ReviewView *card = cardFrom(texts[0], texts[1]);
        expect([card.markedTexts isEqualToArray:@[texts[2]]], card.markedTexts.description);
        CGFloat width = [texts[2] sizeWithAttributes:@{NSFontAttributeName: [NSFont systemFontOfSize:15]}].width;
        Drawn drawn = textDrawnIn(card);
        CGFloat start = (CGFloat)drawn.markStart / kPixelsPerPoint, end = (CGFloat)(drawn.markEnd + 1) / kPixelsPerPoint;
        expect(fabs(start - 16) <= 1 && fabs(end - start - width) <= 1, [NSString stringWithFormat:@"the mark under \"%@\" goes from %g to %g, for a width of %g", texts[2], start, end, width]);
    }
}

static NSString *repeated(NSString *text, NSUInteger times) {
    return [@"" stringByPaddingToLength:text.length * times withString:text startingAtIndex:0];
}

static void expectBlankSpaceNotToFillTheCard(void) {
    for (NSNumber *lineBreaks in @[@40, @80]) {
        NSString *blank = repeated(@"\n", lineBreaks.unsignedIntegerValue);
        ReviewView *card = cardFrom([NSString stringWithFormat:@"teh start%@teh end", blank], [NSString stringWithFormat:@"the start%@the end", blank]);
        expect([card.markedTexts isEqualToArray:(@[@"the", @"the"])] && NSHeight(card.frame) < 300, [NSString stringWithFormat:@"%@ blank lines between two fixes make %@", lineBreaks, NSStringFromSize(card.frame.size)]);
        card = cardFrom([NSString stringWithFormat:@"one%@two", blank], @"one\n\ntwo");
        expect(NSHeight(card.frame) < 300, [NSString stringWithFormat:@"%@ removed blank lines make %@", lineBreaks, NSStringFromSize(card.frame.size)]);
    }
    for (NSNumber *tabs in @[@200, @400]) {
        NSString *blank = repeated(@"\t", tabs.unsignedIntegerValue);
        expectSmallEnough(cardFrom([NSString stringWithFormat:@"teh%@teh", blank], [NSString stringWithFormat:@"the%@the", blank]), [NSString stringWithFormat:@"a card of %@ tabs", tabs]);
    }
}

static void expectShortTextToShowFromRightToLeft(void) {
    for (NSArray<NSString *> *texts in @[@[@"hello wrld", @"hello world"], @[@"שלומ עולם", @"שלום עולם"]]) {
        ReviewView *card = cardFrom(texts[0], texts[1]);
        CGFloat width = [texts[1] sizeWithAttributes:@{NSFontAttributeName: [NSFont systemFontOfSize:15]}].width;
        Drawn drawn = textDrawnIn(card);
        expect(drawn.markEnd >= 0, [NSString stringWithFormat:@"\"%@\" is marked", texts[1]]);
        expect(drawn.bottom - drawn.top > 10 * kPixelsPerPoint, [NSString stringWithFormat:@"\"%@\" has its letters above the mark", texts[1]]);
        expect(fabs((CGFloat)drawn.end / kPixelsPerPoint - 16 - width) <= 2, [NSString stringWithFormat:@"\"%@\" ends at %g", texts[1], (CGFloat)drawn.end / kPixelsPerPoint]);
    }
}

static void expectAMarkOverTwoLinesToEndWithItsWords(void) {
    ReviewView *card = cardFrom(@"hi their\nis nothing left to do here today", @"hi there\nare nothing left to do here today");
    expect([card.markedTexts isEqualToArray:@[@"there\nare"]], card.markedTexts.description);
    NSBitmapImageRep *drawn = enlargedPictureOf(card);
    NSInteger markEnd = -1;
    for (NSInteger y = 0; y < drawn.pixelsHigh; y++) {
        for (NSInteger x = 0; x < drawn.pixelsWide; x++) {
            if (isMarkColored(drawn.bitmapData + y * drawn.bytesPerRow + x * 4)) markEnd = MAX(markEnd, x);
        }
    }
    expect(markEnd > 0 && markEnd < 80 * kPixelsPerPoint, [NSString stringWithFormat:@"the mark goes on for %ld points", markEnd / kPixelsPerPoint]);
}

static CGFloat luminance(NSColor *srgb, CGFloat opacity, CGFloat behind) {
    CGFloat (^linear)(CGFloat) = ^(CGFloat value) {
        value = value * opacity + behind * (1 - opacity);
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4);
    };
    return 0.2126 * linear(srgb.redComponent) + 0.7152 * linear(srgb.greenComponent) + 0.0722 * linear(srgb.blueComponent);
}

static CGFloat contrast(NSColor *text, CGFloat background) {
    CGFloat one = luminance(text, text.alphaComponent, background) + 0.05, other = luminance(text, 0, background) + 0.05;
    return MAX(one, other) / MIN(one, other);
}

static void expectTheWayToPasteToBeReadable(void) {
    NSDictionary<NSAppearanceName, NSNumber *> *cards = @{
        NSAppearanceNameAqua: @1,
        NSAppearanceNameDarkAqua: @0.17,
    };
    for (NSView *view in cardOfFixes(1).subviews) {
        if (![view isKindOfClass:[NSTextField class]] || ![((NSTextField *)view).stringValue isEqualToString:@"to paste"]) continue;
        for (NSAppearanceName name in cards) {
            [[NSAppearance appearanceNamed:name] performAsCurrentDrawingAppearance:^{
                CGFloat reached = contrast([((NSTextField *)view).textColor colorUsingColorSpace:[NSColorSpace sRGBColorSpace]], cards[name].doubleValue);
                expect(reached >= 4.5, [NSString stringWithFormat:@"\"to paste\" has a contrast of %.2f in %@", reached, name]);
            }];
        }
        return;
    }
    expect(NO, @"the card says how to paste");
}

static void expectTheChangesToBeSpoken(void) {
    NSString *spoken = cardFrom(@"She entered to the room and sat on chair by the dor", @"She entered the room and sat on a chair by the door").spokenReview;
    expect([spoken isEqualToString:@"3 changes. Removed “to”. Added “a”. “dor” is now “door”. Press Command V to paste."], spoken);
    spoken = cardFrom(@"one\n\ntwo", @"one\ntwo").spokenReview;
    expect([spoken containsString:@"Removed a line break."], spoken);
}

static BOOL isSkinColored(const unsigned char *pixel) {
    return pixel[3] >= 100 && pixel[0] > 120 && pixel[0] < 200 && pixel[0] - pixel[2] > 50;
}

static void expectAnEmojiBeforeAFixToStayWhole(void) {
    NSBitmapImageRep *drawn = enlargedPictureOf(cardFrom(@"👍🏾teh", @"👍🏾the"));
    NSUInteger skinColored = 0;
    for (NSInteger y = 0; y < drawn.pixelsHigh; y++) {
        for (NSInteger x = 0; x < 34 * kPixelsPerPoint; x++) skinColored += isSkinColored(drawn.bitmapData + y * drawn.bytesPerRow + x * 4);
    }
    expect(skinColored > 1000, [NSString stringWithFormat:@"the thumb keeps its skin tone, with %lu pixels", skinColored]);
}

// How far the first and the last thing drawn in the footer are from the sides of the card.
static NSEdgeInsets spaceBesideTheFooter(ReviewView *card) {
    NSBitmapImageRep *drawn = enlargedPictureOf(card);
    NSInteger width = drawn.pixelsWide, height = drawn.pixelsHigh, first = width, last = -1;
    for (NSInteger y = height - (NSInteger)kFooterTop * kPixelsPerPoint; y < height; y++) {
        for (NSInteger x = 0; x < width; x++) {
            if (drawn.bitmapData[y * drawn.bytesPerRow + x * 4 + 3] < 10) continue;
            first = MIN(first, x);
            last = MAX(last, x);
        }
    }
    return NSEdgeInsetsMake(0, (CGFloat)first / kPixelsPerPoint, 0, (CGFloat)(width - 1 - last) / kPixelsPerPoint);
}

static void expectTheMarkToEndBeforePunctuation(void) {
    NSBitmapImageRep *drawn = enlargedPictureOf(cardFrom(@"the test pass.", @"the test passes."));
    NSInteger width = drawn.pixelsWide, textBottom = drawn.pixelsHigh - (NSInteger)kFooterTop * kPixelsPerPoint, markEnd = -1;
    NSMutableIndexSet *inked = [NSMutableIndexSet indexSet];
    for (NSInteger y = 0; y < textBottom; y++) {
        for (NSInteger x = 0; x < width; x++) {
            unsigned char *pixel = drawn.bitmapData + y * drawn.bytesPerRow + x * 4;
            if (pixel[3] < 100) continue;
            if (isMarkColored(pixel)) markEnd = MAX(markEnd, x);
            else [inked addIndex:(NSUInteger)x];
        }
    }
    NSUInteger fullStop = inked.lastIndex;
    while (fullStop > 0 && [inked containsIndex:fullStop - 1]) fullStop--;
    expect(markEnd > 0 && markEnd < (NSInteger)fullStop, [NSString stringWithFormat:@"the mark ends at %ld, the full stop starts at %lu", markEnd, fullStop]);
}

static void expectTheFooterToReachBothSidesEqually(void) {
    NSArray<ReviewView *> *cards = @[
        [[ReviewView alloc] initWithReview:stretchesBetween(@"ok thx", @"Ok thx")],
        [[ReviewView alloc] initWithReview:stretchesBetween(@"I has sent the reprot to @Dana", @"I have sent the report to @Dana")],
        cardOfFixes(3), cardOfFixes(12), cardOfFixes(200),
    ];
    for (ReviewView *card in cards) {
        NSEdgeInsets space = spaceBesideTheFooter(card);
        expect(fabs(space.left - space.right) <= 1, [NSString stringWithFormat:@"\"%@\" is %g from the side, ⌘V is %g", card.shownText, space.right, space.left]);
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        if ([[NSUserDefaults standardUserDefaults] boolForKey:@"NSForceRightToLeftWritingDirection"]) {
            expectShortTextToShowFromRightToLeft();
            return failures == 0 ? 0 : 1;
        }
        expectOnlyOneTextAtATime();
        expectAMarkWhereAWordCameOrWent();
        expectAMarkOnTheLineThatChanged();
        expectAMarkInATextWithoutWords();
        expectAnImageToHaveAPlace();
        expectNoRoomForLineBreaksAtTheEnd();
        expectAMarkWhereOnlySpaceChanged();
        expectOnlyOneSideToBeDrawn();
        expectTheMarkToBeAsWideAsItsWordInAnyScript();
        expectTheFooterToSayWhatIsShown();
        expectTheCountToMatchWhatIsHidden();
        expectHiddenChangesToBeHardToMiss();
        expectOneHugeChangeToFit();
        expectBlankSpaceNotToFillTheCard();
        expectAChangeAfterManyShortLinesToBeInView();
        expectMostCorrectionsOfALongTextToBeShown();
        expectTheFooterToReachBothSidesEqually();
        expectTheMarkToEndBeforePunctuation();
        expectTheMarkToStayClearOfTheLetters();
        expectAMarkOverTwoLinesToEndWithItsWords();
        expectTheWayToPasteToBeReadable();
        expectTheChangesToBeSpoken();
        expectAnEmojiBeforeAFixToStayWhole();
        return failures == 0 ? 0 : 1;
    }
}
