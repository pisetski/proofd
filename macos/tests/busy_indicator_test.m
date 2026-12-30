#import "../BusyIndicator.h"
#import "../KeyCounts.h"
#import "Expect.h"
#import <objc/runtime.h>

static KeyCounts keys;
static NSInteger changeCount;
static NSPoint cursor;
static NSPanel *shown;

KeyCounts keyCounts(void) {
    return keys;
}

static void keepWindowsOffTheScreen(void) {
    Method method = class_getInstanceMethod([NSPanel class], @selector(orderFrontRegardless));
    method_setImplementation(method, imp_implementationWithBlock(^(NSPanel *panel) {
        shown = panel;
    }));
}

static void takeThePlaceOfTheCursor(void) {
    method_setImplementation(class_getClassMethod([NSEvent class], @selector(mouseLocation)), imp_implementationWithBlock(^NSPoint(Class class) {
        return cursor;
    }));
}

static void takeThePlaceOfTheClipboard(void) {
    Method method = class_getInstanceMethod([[NSPasteboard generalPasteboard] class], @selector(changeCount));
    method_setImplementation(method, imp_implementationWithBlock(^NSInteger(NSPasteboard *clipboard) {
        return changeCount;
    }));
}

static BOOL closesAfter(dispatch_block_t action) {
    __block BOOL closed = NO;
    id observer = [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowWillCloseNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        closed = YES;
    }];
    CursorBusyIndicator *indicator = [[CursorBusyIndicator alloc] init];
    closed = NO;
    [indicator finishWithReview:@[[Stretch stretchOf:StretchAdded text:@"hello"]]];
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
    expect(!closed, @"the card stays open for a review");
    action();
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.6]];
    [[NSNotificationCenter defaultCenter] removeObserver:observer];
    return closed;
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

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        keepWindowsOffTheScreen();
        takeThePlaceOfTheClipboard();
        takeThePlaceOfTheCursor();
        expectTheCardToFollowTheCursor();
        expectAReplacedCardToStopFollowing();
        expect(!closesAfter(^{}), @"the card stays while nothing happens");
        expect(!closesAfter(^{ keys.releases++; }), @"letting go of C doesn't close the card");
        expect(closesAfter(^{ keys.presses++; }), @"the next key press, like ⌘V, closes the card");
        expect(closesAfter(^{ changeCount++; }), @"a newer copy closes the card");
        return failures == 0 ? 0 : 1;
    }
}
