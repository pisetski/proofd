#import "../BusyIndicator.h"
#import "../KeyCounts.h"
#import "../RingView.h"
#import "Expect.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static KeyCounts keys;
static NSInteger changeCount;
static NSPoint cursor;
static NSPanel *shown;
static BOOL reducesMotion;
static NSString *announced;
static BOOL pressesAKeyAsTheCardOpens;

KeyCounts keyCounts(void) {
    return keys;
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
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
    expect(!closed, @"the card stays open for a review");
    action();
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.15]];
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
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.15]];
    [[NSNotificationCenter defaultCenter] removeObserver:observer];
    expect(closed, @"a ⌘V pressed as the card opens closes it");
}

static void waitFor(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static void expectTheCardToFollowTheCursor(void) {
    NSRect screen = [NSScreen screens].firstObject.visibleFrame;
    cursor = NSMakePoint(NSMidX(screen), NSMidY(screen));
    CursorBusyIndicator *indicator = [[CursorBusyIndicator alloc] init];
    [indicator finishWithReview:@[[Stretch stretchOf:StretchAdded text:@"hello there, this is a card wide enough to reach the edge"]]];
    waitFor(0.5);
    NSRect before = shown.frame;
    cursor.x -= 60;
    cursor.y += 40;
    waitFor(0.1);
    expect(NSEqualRects(shown.frame, NSOffsetRect(before, -60, 40)), [NSString stringWithFormat:@"the card follows the cursor from %@ to %@", NSStringFromRect(before), NSStringFromRect(shown.frame)]);

    CGFloat last = NSMinX(shown.frame);
    for (CGFloat x = cursor.x; x < NSMaxX(screen); x += 40) {
        cursor.x = x;
        waitFor(0.05);
        expect(NSMinX(shown.frame) - last > -1, [NSString stringWithFormat:@"the card doesn't jump back as the cursor nears the edge, at %g", x]);
        expect(NSContainsRect(screen, shown.frame), [NSString stringWithFormat:@"the card stays on the screen at %g", x]);
        last = NSMinX(shown.frame);
    }
    for (CGFloat y = cursor.y; y > NSMinY(screen); y -= 40) {
        cursor.y = y;
        waitFor(0.05);
        expect(!NSPointInRect(cursor, shown.frame), [NSString stringWithFormat:@"the card doesn't cover the cursor at %g", y]);
        expect(NSContainsRect(screen, shown.frame), [NSString stringWithFormat:@"the card stays on the screen at height %g", y]);
    }
}

static RingView *ringIn(NSView *view) {
    if ([view isKindOfClass:[RingView class]]) return (RingView *)view;
    for (NSView *subview in view.subviews) {
        RingView *ring = ringIn(subview);
        if (ring) return ring;
    }
    return nil;
}

static void expectTheCardToStayByTheCursorWhileItOpens(void) {
    NSRect screen = [NSScreen screens].firstObject.visibleFrame;
    cursor = NSMakePoint(NSMidX(screen), NSMidY(screen));
    CursorBusyIndicator *indicator = [[CursorBusyIndicator alloc] init];
    CGFloat right = NSMinX(shown.frame) - cursor.x, below = cursor.y - NSMaxY(shown.frame);
    [indicator finishWithReview:@[[Stretch stretchOf:StretchAdded text:@"hello there, this is a card wide enough to take a while to open"]]];
    NSUInteger sizes = 0;
    CGFloat width = NSWidth(shown.frame);
    for (NSUInteger step = 0; step < 6; step++) {
        cursor.x -= 20;
        cursor.y += 10;
        waitFor(0.035);
        NSPoint offset = NSMakePoint(NSMinX(shown.frame) - cursor.x, cursor.y - NSMaxY(shown.frame));
        expect(fabs(offset.x - right) <= 1 && fabs(offset.y - below) <= 1, [NSString stringWithFormat:@"the card is at %@ from the cursor while it opens", NSStringFromPoint(offset)]);
        RingView *ring = ringIn(shown.contentView);
        CGFloat ringFromTop = ring ? NSHeight(shown.contentView.frame) - NSMaxY(ring.frame) : 0;
        expect(fabs(ringFromTop) <= 1, [NSString stringWithFormat:@"the ring fades %g below where it was, over the text", ringFromTop]);
        sizes += NSWidth(shown.frame) > width;
        width = NSWidth(shown.frame);
    }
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

static void expectTheRingToTurnUnlessMotionIsReduced(void) {
    CursorBusyIndicator *turning = [[CursorBusyIndicator alloc] init];
    expect([propertiesAnimatedInside(shown.contentView) containsObject:@"transform.rotation.z"], @"the ring turns while proofd works");
    [turning finishWithNoChanges];

    reducesMotion = YES;
    CursorBusyIndicator *still = [[CursorBusyIndicator alloc] init];
    NSSet<NSString *> *animated = propertiesAnimatedInside(shown.contentView);
    expect(!moves(animated), @"the ring stays in place with Reduce Motion");
    expect([animated containsObject:@"opacity"], @"the ring fades with Reduce Motion, to show that proofd works");
    waitFor(0.1);
    [still finishWithNoChanges];
    expect(!moves(propertiesAnimatedInside(shown.contentView)), @"the ring closes without moving with Reduce Motion");
    CursorBusyIndicator *failing = [[CursorBusyIndicator alloc] init];
    waitFor(0.1);
    [failing finishWithFailure:@"Timed out"];
    expect(!moves(propertiesAnimatedInside(shown.contentView)), @"the ring breaks without moving with Reduce Motion");
    reducesMotion = NO;
}

static void expectTheFixesToMoveUnlessMotionIsReduced(void) {
    NSArray<Stretch *> *review = stretchesBetween(@"if the test pass", @"if the test passes");
    CursorBusyIndicator *moving = [[CursorBusyIndicator alloc] init];
    [moving finishWithReview:review];
    expect([propertiesAnimatedInside(shown.contentView) containsObject:@"transform"], @"the new words push the old ones up");

    reducesMotion = YES;
    CursorBusyIndicator *still = [[CursorBusyIndicator alloc] init];
    [still finishWithReview:review];
    expect(!moves(propertiesAnimatedInside(shown.contentView)), @"nothing in the card moves with Reduce Motion");
    reducesMotion = NO;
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
        expectTheBadgeToShowAtOnce();
        expectVoiceOverToHearTheResult();
        expectTheRingToTurnUnlessMotionIsReduced();
        expectTheFixesToMoveUnlessMotionIsReduced();
        expectTheCardToFollowTheCursor();
        expectTheCardToStayByTheCursorWhileItOpens();
        expectAReplacedCardToStopFollowing();
        expect(!closesAfter(^{}), @"the card stays while nothing happens");
        expect(!closesAfter(^{ keys.releases++; }), @"letting go of C doesn't close the card");
        expect(closesAfter(^{ keys.presses++; }), @"the next key press, like ⌘V, closes the card at once");
        expectAKeyPressedAsTheCardOpensToCloseIt();
        expect(closesAfter(^{ changeCount++; }), @"a newer copy closes the card at once");
        return failures == 0 ? 0 : 1;
    }
}
