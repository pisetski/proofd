#import "../BusyIndicator.h"
#import "../KeyCounts.h"
#import "../ReviewView.h"
#import "Expect.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static const NSTimeInterval kLongestWait = 10;

static KeyCounts keys;
static NSUInteger looksAtTheKeys;
static NSInteger changeCount;
static NSPoint cursor;
static NSUInteger looksAtTheCursor;
static CFTimeInterval stoppedClock;
static NSPanel *shown;
static BOOL reducesMotion;
static NSEventModifierFlags heldModifiers;
static NSString *announced;
static BOOL pressesAKeyAsTheCardOpens;

KeyCounts keyCounts(void) {
    looksAtTheKeys++;
    return keys;
}

CFTimeInterval CACurrentMediaTime(void) {
    return stoppedClock ?: [NSProcessInfo processInfo].systemUptime;
}

void NSAccessibilityPostNotificationWithUserInfo(id element, NSAccessibilityNotificationName notification, NSDictionary *userInfo) {
    announced = userInfo[NSAccessibilityAnnouncementKey];
}

static void keepWindowsOffTheScreen(void) {
    Method method = class_getInstanceMethod([NSPanel class], @selector(orderFrontRegardless));
    method_setImplementation(method, imp_implementationWithBlock(^(NSPanel *panel) {
        shown = panel;
    }));
}

static void takeThePlaceOfTheCursor(void) {
    method_setImplementation(class_getClassMethod([NSEvent class], @selector(mouseLocation)), imp_implementationWithBlock(^NSPoint(Class class) {
        if (pressesAKeyAsTheCardOpens) keys.presses++;
        pressesAKeyAsTheCardOpens = NO;
        looksAtTheCursor++;
        return cursor;
    }));
}

static void takeThePlaceOfTheClipboard(void) {
    Method method = class_getInstanceMethod([[NSPasteboard generalPasteboard] class], @selector(changeCount));
    method_setImplementation(method, imp_implementationWithBlock(^NSInteger(NSPasteboard *clipboard) {
        return changeCount;
    }));
}

static void takeThePlaceOfTheMotionSetting(void) {
    Method method = class_getInstanceMethod([NSWorkspace class], @selector(accessibilityDisplayShouldReduceMotion));
    method_setImplementation(method, imp_implementationWithBlock(^BOOL(NSWorkspace *workspace) {
        return reducesMotion;
    }));
}

static void takeThePlaceOfTheModifierKeys(void) {
    method_setImplementation(class_getClassMethod([NSEvent class], @selector(modifierFlags)), imp_implementationWithBlock(^NSEventModifierFlags(Class class) {
        return heldModifiers;
    }));
}

static void waitFor(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static BOOL becomesTrue(BOOL (^condition)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:kLongestWait];
    while (!condition() && deadline.timeIntervalSinceNow > 0) waitFor(0.005);
    return condition();
}

static void waitForALookAtTheKeys(void) {
    NSUInteger before = looksAtTheKeys;
    becomesTrue(^BOOL { return looksAtTheKeys > before; });
}

static void waitForALookAtTheCursor(void) {
    NSUInteger before = looksAtTheCursor;
    becomesTrue(^BOOL { return looksAtTheCursor > before; });
}

static void moveCursorTo(CGFloat x, CGFloat y) {
    cursor = NSMakePoint(x, y);
    waitForALookAtTheCursor();
}

static void letTheCardOpen(void) {
    waitForALookAtTheCursor();
    stoppedClock = CACurrentMediaTime() + 1;
    waitForALookAtTheCursor();
    stoppedClock = 0;
}

static BOOL closesAfter(dispatch_block_t action) {
    __block BOOL closed = NO;
    id observer = [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowWillCloseNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        closed = YES;
    }];
    @autoreleasepool {
        CursorBusyIndicator *releasedOnceFinished = [[CursorBusyIndicator alloc] init];
        closed = NO;
        [releasedOnceFinished finishWithReview:@[[Stretch stretchOf:StretchAdded text:@"hello"]]];
    }
    waitFor(0.3);
    expect(!closed, @"the card stays open for a review");
    action();
    waitForALookAtTheKeys();
    [[NSNotificationCenter defaultCenter] removeObserver:observer];
    return closed;
}

static void expectAKeyPressedAsTheCardOpensToCloseIt(void) {
    __block BOOL closed = NO;
    CursorBusyIndicator *indicator = [[CursorBusyIndicator alloc] init];
    id observer = [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowWillCloseNotification object:shown queue:nil usingBlock:^(NSNotification *note) {
        closed = YES;
    }];
    pressesAKeyAsTheCardOpens = YES;
    [indicator finishWithReview:@[[Stretch stretchOf:StretchAdded text:@"hello"]]];
    waitForALookAtTheKeys();
    [[NSNotificationCenter defaultCenter] removeObserver:observer];
    expect(closed, @"a ⌘V pressed as the card opens closes it");
}

static NSView *viewIn(NSView *view, Class kind) {
    if ([view isKindOfClass:kind]) return view;
    for (NSView *subview in view.subviews) {
        NSView *found = viewIn(subview, kind);
        if (found) return found;
    }
    return nil;
}

static void expectTheCardToFollowTheCursor(void) {
    NSRect screen = [NSScreen screens].firstObject.visibleFrame;
    cursor = NSMakePoint(NSMidX(screen), NSMidY(screen));
    CursorBusyIndicator *indicator = [[CursorBusyIndicator alloc] init];
    [indicator finishWithReview:@[[Stretch stretchOf:StretchAdded text:@"hello there, this is a card wide enough to reach the edge"]]];
    letTheCardOpen();
    expect(NSEqualSizes(shown.frame.size, viewIn(shown.contentView, [ReviewView class]).frame.size), @"the card opens to its full size");
    NSRect before = shown.frame;
    moveCursorTo(cursor.x - 60, cursor.y + 40);
    expect(NSEqualRects(shown.frame, NSOffsetRect(before, -60, 40)), [NSString stringWithFormat:@"the card follows the cursor from %@ to %@", NSStringFromRect(before), NSStringFromRect(shown.frame)]);

    CGFloat last = NSMinX(shown.frame);
    for (CGFloat x = cursor.x; x < NSMaxX(screen); x += 40) {
        moveCursorTo(x, cursor.y);
        expect(NSMinX(shown.frame) - last > -1, [NSString stringWithFormat:@"the card doesn't jump back as the cursor nears the edge, at %g", x]);
        expect(NSContainsRect(screen, shown.frame), [NSString stringWithFormat:@"the card stays on the screen at %g", x]);
        last = NSMinX(shown.frame);
    }
    for (CGFloat y = cursor.y; y > NSMinY(screen); y -= 40) {
        moveCursorTo(cursor.x, y);
        expect(!NSPointInRect(cursor, shown.frame), [NSString stringWithFormat:@"the card doesn't cover the cursor at %g", y]);
        expect(NSContainsRect(screen, shown.frame), [NSString stringWithFormat:@"the card stays on the screen at height %g", y]);
    }
}

static CGFloat spinnerFromTop(void) {
    NSView *spinner = viewIn(shown.contentView, [NSProgressIndicator class]);
    return spinner ? NSHeight(shown.contentView.frame) - NSMaxY(spinner.frame) : NAN;
}

static void expectTheCardToStayByTheCursorWhileItOpens(void) {
    NSRect screen = [NSScreen screens].firstObject.visibleFrame;
    cursor = NSMakePoint(NSMidX(screen), NSMidY(screen));
    CursorBusyIndicator *indicator = [[CursorBusyIndicator alloc] init];
    CGFloat right = NSMinX(shown.frame) - cursor.x, below = cursor.y - NSMaxY(shown.frame);
    [indicator finishWithReview:@[[Stretch stretchOf:StretchAdded text:@"hello there, this is a card wide enough to take a while to open"]]];
    NSUInteger sizes = 0;
    CGFloat fromTop = spinnerFromTop();
    CGFloat width = NSWidth(shown.frame);
    stoppedClock = CACurrentMediaTime();
    for (NSUInteger step = 0; step < 6; step++) {
        moveCursorTo(cursor.x - 20, cursor.y + 10);
        stoppedClock += 0.03;
        NSPoint offset = NSMakePoint(NSMinX(shown.frame) - cursor.x, cursor.y - NSMaxY(shown.frame));
        expect(fabs(offset.x - right) <= 1 && fabs(offset.y - below) <= 1, [NSString stringWithFormat:@"the card is at %@ from the cursor while it opens", NSStringFromPoint(offset)]);
        CGFloat moved = fabs(spinnerFromTop() - fromTop);
        expect(isnan(moved) || moved <= 1, [NSString stringWithFormat:@"the spinner fades %g away from where it was, over the text", moved]);
        sizes += NSWidth(shown.frame) > width;
        width = NSWidth(shown.frame);
    }
    stoppedClock = 0;
    expect(sizes >= 3, @"the card grows step by step");
}

static void expectAReplacedCardToStopFollowing(void) {
    NSRect screen = [NSScreen screens].firstObject.visibleFrame;
    cursor = NSMakePoint(NSMidX(screen), NSMidY(screen));
    CursorBusyIndicator *replaced = [[CursorBusyIndicator alloc] init];
    [replaced finishWithReview:@[[Stretch stretchOf:StretchAdded text:@"hello"]]];
    NSPanel *closed = shown;
    CursorBusyIndicator *current = [[CursorBusyIndicator alloc] init];
    waitFor(0.4);
    NSRect before = closed.frame;
    cursor.x -= 60;
    waitFor(0.1);
    expect(NSEqualRects(closed.frame, before), @"a card replaced while it opens stops following the cursor");
    [current finishWithNoChanges];
}

static NSMutableSet<NSString *> *propertiesAnimatedIn(CALayer *layer) {
    NSMutableSet<NSString *> *properties = [NSMutableSet set];
    for (NSString *key in layer.animationKeys) {
        CAAnimation *animation = [layer animationForKey:key];
        if ([animation isKindOfClass:[CAPropertyAnimation class]]) [properties addObject:((CAPropertyAnimation *)animation).keyPath];
    }
    for (CALayer *sublayer in layer.sublayers) [properties unionSet:propertiesAnimatedIn(sublayer)];
    return properties;
}

static NSSet<NSString *> *propertiesAnimatedInside(NSView *view) {
    NSMutableSet<NSString *> *properties = propertiesAnimatedIn(view.layer);
    for (NSView *subview in view.subviews) [properties unionSet:propertiesAnimatedInside(subview)];
    return properties;
}

static BOOL moves(NSSet<NSString *> *properties) {
    return [properties objectsPassingTest:^BOOL(NSString *property, BOOL *stop) {
        return [property hasPrefix:@"transform"] || [property hasPrefix:@"position"];
    }].count > 0;
}

static void expectTheBadgeToShowAtOnce(void) {
    CursorBusyIndicator *indicator = [[CursorBusyIndicator alloc] init];
    expect(shown.alphaValue == 1, @"the badge doesn't fade in");
    [indicator finishWithNoChanges];
}

static void expectTheOutcomeToReplaceTheSpinner(void) {
    CursorBusyIndicator *indicator = [[CursorBusyIndicator alloc] init];
    expect(viewIn(shown.contentView, [NSProgressIndicator class]) != nil, @"a spinner shows that proofd works");
    [indicator finishWithNoChanges];
    expect(becomesTrue(^BOOL { return viewIn(shown.contentView, [NSProgressIndicator class]) == nil; }), @"the spinner goes away");
    NSString *noChanges = ((NSImageView *)viewIn(shown.contentView, [NSImageView class])).image.accessibilityDescription;
    indicator = [[CursorBusyIndicator alloc] init];
    [indicator finishWithFailure:@"Timed out"];
    NSString *failure = ((NSImageView *)viewIn(shown.contentView, [NSImageView class])).image.accessibilityDescription;
    expect([noChanges isEqualToString:@"Proofread"] && [failure isEqualToString:@"Proofreading failed"], [NSString stringWithFormat:@"each outcome has its symbol: %@, %@", noChanges, failure]);
}

static void expectTheCardToOpenWithItsTextInPlace(void) {
    NSArray<Stretch *> *review = stretchesBetween(@"if the test pass", @"if the test passes");
    CursorBusyIndicator *indicator = [[CursorBusyIndicator alloc] init];
    [indicator finishWithReview:review];
    ReviewView *card = (ReviewView *)viewIn(shown.contentView, [ReviewView class]);
    expect([card.shownText isEqualToString:@"if the test passes"], card.shownText);
    expect(!moves(propertiesAnimatedInside(card)), @"nothing in the card moves");

    reducesMotion = YES;
    indicator = [[CursorBusyIndicator alloc] init];
    [indicator finishWithReview:review];
    card = (ReviewView *)viewIn(shown.contentView, [ReviewView class]);
    expect(NSEqualSizes(shown.frame.size, card.frame.size), @"the card doesn't grow with Reduce Motion");
    reducesMotion = NO;
}

static void expectTheOriginalWhileOptionIsHeld(void) {
    CursorBusyIndicator *indicator = [[CursorBusyIndicator alloc] init];
    [indicator finishWithReview:stretchesBetween(@"if the test pass", @"if the test passes")];
    ReviewView *card = (ReviewView *)viewIn(shown.contentView, [ReviewView class]);
    waitFor(0.3);
    expect([card.shownText isEqualToString:@"if the test passes"], card.shownText);
    heldModifiers = NSEventModifierFlagOption;
    expect(becomesTrue(^BOOL { return [card.shownText isEqualToString:@"if the test pass"]; }), @"holding ⌥ shows the original");
    heldModifiers = NSEventModifierFlagCommand;
    expect(becomesTrue(^BOOL { return [card.shownText isEqualToString:@"if the test passes"]; }), @"letting go of ⌥ brings the corrected text back");
    keys.presses++;
    waitForALookAtTheKeys();
    heldModifiers = NSEventModifierFlagOption;
    waitFor(0.15);
    expect([card.shownText isEqualToString:@"if the test passes"], @"a closed card no longer looks at ⌥");
    heldModifiers = 0;
}

static void expectVoiceOverToHearTheResult(void) {
    CursorBusyIndicator *indicator = [[CursorBusyIndicator alloc] init];
    [indicator finishWithNoChanges];
    expect([announced isEqualToString:@"No changes"], announced ?: @"nothing is announced when there are no changes");

    indicator = [[CursorBusyIndicator alloc] init];
    [indicator finishWithFailure:@"Timed out"];
    expect([announced isEqualToString:@"Timed out"], announced ?: @"a failure isn't announced");

    indicator = [[CursorBusyIndicator alloc] init];
    [indicator finishWithReview:stretchesBetween(@"if the test pass", @"if the test passes")];
    expect([announced containsString:@"“pass” is now “passes”"], announced ?: @"the changes aren't announced");
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        keepWindowsOffTheScreen();
        takeThePlaceOfTheClipboard();
        takeThePlaceOfTheCursor();
        takeThePlaceOfTheMotionSetting();
        takeThePlaceOfTheModifierKeys();
        expectTheBadgeToShowAtOnce();
        expectVoiceOverToHearTheResult();
        expectTheOutcomeToReplaceTheSpinner();
        expectTheCardToOpenWithItsTextInPlace();
        expectTheOriginalWhileOptionIsHeld();
        expectTheCardToFollowTheCursor();
        expectTheCardToStayByTheCursorWhileItOpens();
        expectAReplacedCardToStopFollowing();
        expect(!closesAfter(^{}), @"the card stays while nothing happens");
        expect(!closesAfter(^{ keys.releases++; }), @"letting go of C doesn't close the card");
        expect(!closesAfter(^{ heldModifiers = NSEventModifierFlagOption; }), @"holding ⌥ doesn't close the card");
        heldModifiers = 0;
        expect(closesAfter(^{ keys.presses++; }), @"the next key press, like ⌘V, closes the card at once");
        expectAKeyPressedAsTheCardOpensToCloseIt();
        expect(closesAfter(^{ changeCount++; }), @"a newer copy closes the card at once");
        return failures == 0 ? 0 : 1;
    }
}
