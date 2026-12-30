#import "../ReviewView.h"
#import "Expect.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static const CGFloat kTallestCard = 430;
static const CGFloat kWidestCard = 412;
static const CGFloat kWidestLongCard = 512;
static const CGFloat kFooterTop = 36;
static const NSInteger kPixelsPerPoint = 8;

static BOOL reducesMotion;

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
    BOOL isLong = [card.shownCount containsString:@"not shown"];
    expect(size.width <= (isLong ? kWidestLongCard : kWidestCard) && size.height <= kTallestCard, [NSString stringWithFormat:@"%@ is %@", what, NSStringFromSize(size)]);
}

static void expectTheCountToMatchWhatIsShown(void) {
    expect([cardOfFixes(1).shownCount isEqualToString:@"1 change"], cardOfFixes(1).shownCount);
    expect([cardOfFixes(3).shownCount isEqualToString:@"3 changes"], cardOfFixes(3).shownCount);

    ReviewView *card = cardOfFixes(200);
    NSUInteger shown = timesIn(card.shownText, @"word");
    NSString *count = [NSString stringWithFormat:@"%lu more changes not shown", 200 - shown];
    expect(shown > 5 && [card.shownCount isEqualToString:count], [NSString stringWithFormat:@"%lu are shown, but it says %@", shown, card.shownCount]);
    expect([card.shownText hasSuffix:@"…"], @"it shows that there is more");
    expectSmallEnough(card, @"a card of 200 changes");
}

static ReviewView *cardOfLongSentences(NSUInteger count) {
    NSString *original = [@"" stringByPaddingToLength:115 * count withString:@"The latches ocassionally pop open when you tilt the frames, and I tagged all the stands accept the two by the dock. " startingAtIndex:0];
    NSString *revised = [[original stringByReplacingOccurrencesOfString:@"ocassionally" withString:@"occasionally"] stringByReplacingOccurrencesOfString:@"accept" withString:@"except"];
    return [[ReviewView alloc] initWithReview:stretchesBetween(original, revised)];
}

static void expectMostCorrectionsOfALongTextToBeShown(void) {
    expect([cardOfLongSentences(4).shownCount isEqualToString:@"8 changes"], cardOfLongSentences(4).shownCount);
    expect(cardOfLongSentences(12).wordsAboveTheLine.count >= 11, cardOfLongSentences(12).shownCount);
    expectSmallEnough(cardOfFixes(3), @"a card of a short text");
}

static NSTextField *labelIn(ReviewView *card, NSString *text) {
    for (NSView *view in card.subviews) {
        if ([view isKindOfClass:[NSTextField class]] && [((NSTextField *)view).stringValue isEqualToString:text]) return (NSTextField *)view;
    }
    return nil;
}

static void expectHiddenChangesToBeHardToMiss(void) {
    ReviewView *partial = cardOfFixes(200), *whole = cardOfFixes(3);
    expect([labelIn(partial, partial.shownCount).textColor isEqual:[NSColor labelColor]], @"the note about hidden changes is as dark as the text");
    expect([labelIn(whole, whole.shownCount).textColor isEqual:[NSColor secondaryLabelColor]], @"the count stays quiet when all changes are shown");
    NSString *hidden = [NSString stringWithFormat:@"%@. Press Command V to paste.", partial.shownCount];
    expect([partial.spokenReview hasPrefix:@"200 changes."] && [partial.spokenReview hasSuffix:hidden], partial.spokenReview);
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
    expect([card.shownText hasPrefix:@"…"] && [card.shownText containsString:@"- item x\nplease check"], card.shownText);
    expect([card.wordsAboveTheLine isEqualToArray:@[@"plese"]], card.wordsAboveTheLine.description);
    NSString *lines = [@"" stringByPaddingToLength:60 withString:@"a\n" startingAtIndex:0];
    card = [[ReviewView alloc] initWithReview:@[[Stretch stretchOf:StretchKept text:lines], [Stretch stretchOf:StretchAdded text:lines], [Stretch stretchOf:StretchKept text:lines]]];
    expect(card.frame.size.height < kTallestCard - 20, [NSString stringWithFormat:@"a change of many lines is cut off at %@", NSStringFromSize(card.frame.size)]);
}

static void expectRemovedLineBreaksToBeSeen(void) {
    ReviewView *card = [[ReviewView alloc] initWithReview:stretchesBetween(@"one\n\ntwo\n", @"one\ntwo\n")];
    expect([card.wordsAboveTheLine isEqualToArray:@[@"↵"]] && [card.shownText hasSuffix:@"two"], card.shownText);
    for (NSString *lineBreak in @[@"\r\n", @"\r", @"\u2028"]) {
        NSArray<Stretch *> *review = @[[Stretch stretchOf:StretchKept text:@"one"], [Stretch stretchOf:StretchRemoved text:lineBreak], [Stretch stretchOf:StretchKept text:@"two"]];
        card = [[ReviewView alloc] initWithReview:review];
        expect([card.wordsAboveTheLine isEqualToArray:@[@"↵"]], card.wordsAboveTheLine.description);
    }
}

static ReviewView *cardFrom(NSString *original, NSString *revised) {
    return [[ReviewView alloc] initWithReview:stretchesBetween(original, revised)];
}

static void expectTheLineToReadAsItWillBePasted(void) {
    ReviewView *card = cardFrom(@"i think their going to merge it tomorow", @"I think they're going to merge it tomorrow");
    expect([card.shownText isEqualToString:@"I think they're going to merge it tomorrow"], card.shownText);
    expect([card.wordsAboveTheLine isEqualToArray:(@[@"i", @"their", @"tomorow"])], card.wordsAboveTheLine.description);

    card = cardFrom(@"sat on chair", @"sat on a chair");
    expect([card.wordsAboveTheLine isEqualToArray:@[@"+"]], @"an added word has a plus above it");
    card = cardFrom(@"She entered to the room", @"She entered the room");
    expect([card.wordsAboveTheLine isEqualToArray:@[@"to"]], @"a removed word stays above the place it left");
    card = cardFrom(@"one  two", @"one two");
    expect([card.wordsAboveTheLine isEqualToArray:@[@"␣"]], @"a removed space can be seen");
}

static void expectOldWordsToKeepApart(ReviewView *card, NSString *what) {
    NSArray<NSValue *> *frames = card.framesOfWordsAboveTheLine;
    [frames enumerateObjectsUsingBlock:^(NSValue *frame, NSUInteger i, BOOL *stop) {
        expect(NSContainsRect(NSInsetRect(card.bounds, 8, 4), frame.rectValue), [NSString stringWithFormat:@"%@: %@ is outside the card", what, NSStringFromRect(frame.rectValue)]);
        for (NSUInteger other = i + 1; other < frames.count; other++) {
            BOOL touch = NSIntersectsRect(NSInsetRect(frame.rectValue, -2, 0), frames[other].rectValue);
            expect(!touch, [NSString stringWithFormat:@"%@: \"%@\" touches \"%@\"", what, card.wordsAboveTheLine[i], card.wordsAboveTheLine[other]]);
        }
    }];
}

static void expectOldWordsNeverToOverlap(void) {
    expectOldWordsToKeepApart(cardOfFixes(12), @"many fixes");
    expectOldWordsToKeepApart(cardFrom(@"unfortunatelly definately ocassionally", @"I a b"), @"long words before short ones");
    ReviewView *crowded = cardFrom(@"unfortunatelly definately ocassionally", @"I a b");
    expect([crowded.wordsAboveTheLine isEqualToArray:@[@"unfortunatelly"]], @"an old word that can't be over its own fix stays in the line");
    expectOldWordsToKeepApart(cardFrom(@"a definately ocassionally unfortunatelly x", @"a so if no x"), @"long words close together");
}

static void expectOldWordsToStayAboveAtTheEdges(void) {
    ReviewView *card = cardFrom(@"definately yes", @"so yes");
    expect([card.wordsAboveTheLine isEqualToArray:@[@"definately"]], @"a long word at the start of a line stays above its fix");
    for (NSUInteger letters = 1; letters < 60; letters++) {
        NSString *before = [@"" stringByPaddingToLength:letters withString:@"m" startingAtIndex:0];
        card = cardFrom([before stringByAppendingString:@" unfortunatelly"], [before stringByAppendingString:@" so"]);
        expectSmallEnough(card, [NSString stringWithFormat:@"a card with a long old word after %lu letters", letters]);
    }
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
    return pixel[3] >= 100 && pixel[0] - pixel[2] > 60;
}

static BOOL showsAMark(ReviewView *card) {
    NSBitmapImageRep *drawn = enlargedPictureOf(card);
    for (NSInteger y = 0; y < drawn.pixelsHigh; y++) {
        for (NSInteger x = 0; x < drawn.pixelsWide; x++) {
            if (isMarkColored(drawn.bitmapData + y * drawn.bytesPerRow + x * 4)) return YES;
        }
    }
    return NO;
}

static void expectALongRemovalToStayInTheLine(void) {
    NSString *removed = @"and that is everything that I wanted to say about it, ";
    ReviewView *card = cardFrom([NSString stringWithFormat:@"Thanks, %@bye", removed], @"Thanks, bye");
    expect(card.wordsAboveTheLine.count == 0 && [card.shownText containsString:@"and that is everything that I wanted to say about it,"], card.shownText);

    card = cardFrom(@"Thanks and that is everything that I wanted to say about it, bye", @"Thanks, bye");
    expect([card.shownText hasPrefix:@"Thanks and that is"], card.shownText);
    NSString *old = @" quick brown foxes that jumped over the lazy dog yesterday";
    card = [[ReviewView alloc] initWithReview:@[[Stretch stretchOf:StretchKept text:@"Intro"], [Stretch stretchOf:StretchRemoved text:old], [Stretch stretchOf:StretchAdded text:@" foxes"]]];
    expect([card.shownText isEqualToString:[NSString stringWithFormat:@"Intro%@ foxes", old]], card.shownText);
    card = [[ReviewView alloc] initWithReview:@[[Stretch stretchOf:StretchRemoved text:[old substringFromIndex:1]], [Stretch stretchOf:StretchAdded text:@"foxes"]]];
    expect([card.shownText hasSuffix:@"yesterday foxes"], card.shownText);

    card = cardFrom(@"I am writing to you in regard to the matter of the thing that we discussed, thanks", @"I am writing about what we discussed. Thanks.");
    expect([card.wordsAboveTheLine isEqualToArray:(@[@"to", @"you", @"discussed,", @"thanks"])], [@"a long old text doesn't push its neighbors into the line: " stringByAppendingString:card.shownText]);
}

static void expectACrossedOutPhraseToHaveAColoredLineThroughIt(void) {
    ReviewView *card = cardFrom(@"Thanks and that is everything that I wanted to say about it, bye", @"Thanks, bye");
    NSBitmapImageRep *drawn = enlargedPictureOf(card);
    NSInteger lowestMark = -1, lowestInk = -1;
    for (NSInteger y = 0; y < drawn.pixelsHigh - (NSInteger)kFooterTop * kPixelsPerPoint; y++) {
        for (NSInteger x = 0; x < drawn.pixelsWide; x++) {
            unsigned char *pixel = drawn.bitmapData + y * drawn.bytesPerRow + x * 4;
            if (pixel[3] < 100) continue;
            if (isMarkColored(pixel)) lowestMark = y;
            else lowestInk = y;
        }
    }
    expect(lowestMark >= 0, @"a crossed out phrase has the color of the other changes");
    expect(lowestMark < lowestInk - 3 * kPixelsPerPoint, @"a crossed out phrase has no underline, which is for new words");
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

static BOOL isAnimated(CALayer *layer) {
    for (CALayer *sublayer in layer.sublayers) if (isAnimated(sublayer)) return YES;
    return layer.animationKeys.count > 0;
}

static BOOL isPlaying(NSView *view) {
    for (NSView *subview in view.subviews) if (isPlaying(subview)) return YES;
    return isAnimated(view.layer);
}

static void setMovingWordsHidden(NSView *view, BOOL hidden) {
    for (NSView *subview in view.subviews) {
        if (isAnimated(subview.layer) && subview.subviews.count == 0) subview.hidden = hidden;
        else setMovingWordsHidden(subview, hidden);
    }
}

static ReviewView *cardInAWindow(NSString *original, NSString *revised) {
    ReviewView *card = cardFrom(original, revised);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:card.bounds styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    window.releasedWhenClosed = NO;
    window.contentView.wantsLayer = YES;
    [window.contentView addSubview:card];
    CFBridgingRetain(window);
    return card;
}

static NSData *pixelsOf(ReviewView *card) {
    NSBitmapImageRep *drawn = [card bitmapImageRepForCachingDisplayInRect:card.bounds];
    [card cacheDisplayInRect:card.bounds toBitmapImageRep:drawn];
    return drawn.TIFFRepresentation;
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

static void expectTheCardToSettleIntoTheSamePicture(void) {
    NSString *original = @"i think their going to merge it tomorow, if the test pass.", *revised = @"I think they're going to merge it tomorrow, if the test passes.";
    ReviewView *still = cardInAWindow(original, revised), *played = cardInAWindow(original, revised);
    [played playFixes];
    expect(isPlaying(played), @"the fixes are played");
    expect(![pixelsOf(played) isEqualToData:pixelsOf(still)], @"the new words wait for their turn");
    setMovingWordsHidden(played, YES);
    expect(!showsAMark(played) && showsAMark(still), @"nothing is underlined before the new words arrive");
    setMovingWordsHidden(played, NO);
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.2]];
    expect(!isPlaying(played), @"the animation ends");
    expect([pixelsOf(played) isEqualToData:pixelsOf(still)], @"what is left is the same card as without the animation");
}

static void expectOldWordsToBeCrossedOutWithoutMotion(void) {
    NSData *withMotion = pixelsOf(cardFrom(@"the test pass", @"the test passes"));
    reducesMotion = YES;
    NSData *withoutMotion = pixelsOf(cardFrom(@"the test pass", @"the test passes"));
    reducesMotion = NO;
    expect(![withMotion isEqualToData:withoutMotion], @"with Reduce Motion, old words are crossed out, since nothing moved to show which they are");
}

static void takeThePlaceOfTheMotionSetting(void) {
    Method method = class_getInstanceMethod([NSWorkspace class], @selector(accessibilityDisplayShouldReduceMotion));
    method_setImplementation(method, imp_implementationWithBlock(^BOOL(NSWorkspace *workspace) {
        return reducesMotion;
    }));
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
        expect(fabs(space.left - space.right) <= 1, [NSString stringWithFormat:@"\"%@\" is %g from the side, ⌘V is %g", card.shownCount, space.right, space.left]);
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        takeThePlaceOfTheMotionSetting();
        expectTheCountToMatchWhatIsShown();
        expectOneHugeChangeToFit();
        expectAChangeAfterManyShortLinesToBeInView();
        expectRemovedLineBreaksToBeSeen();
        expectTheFooterToReachBothSidesEqually();
        expectTheLineToReadAsItWillBePasted();
        expectOldWordsNeverToOverlap();
        expectOldWordsToStayAboveAtTheEdges();
        expectTheMarkToEndBeforePunctuation();
        expectALongRemovalToStayInTheLine();
        expectMostCorrectionsOfALongTextToBeShown();
        expectACrossedOutPhraseToHaveAColoredLineThroughIt();
        expectHiddenChangesToBeHardToMiss();
        expectTheWayToPasteToBeReadable();
        expectTheChangesToBeSpoken();
        expectAnEmojiBeforeAFixToStayWhole();
        expectTheCardToSettleIntoTheSamePicture();
        expectOldWordsToBeCrossedOutWithoutMotion();
        return failures == 0 ? 0 : 1;
    }
}
