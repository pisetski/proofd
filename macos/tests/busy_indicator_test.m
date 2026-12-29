#import "../BusyIndicator.h"
#import "../KeyCounts.h"
#import "Expect.h"
#import <objc/runtime.h>

static KeyCounts keys;
static NSInteger changeCount;

KeyCounts keyCounts(void) {
    return keys;
}

static void keepWindowsOffTheScreen(void) {
    Method method = class_getInstanceMethod([NSPanel class], @selector(orderFrontRegardless));
    method_setImplementation(method, imp_implementationWithBlock(^(NSPanel *panel) {}));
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

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        keepWindowsOffTheScreen();
        takeThePlaceOfTheClipboard();
        expect(!closesAfter(^{}), @"the card stays while nothing happens");
        expect(!closesAfter(^{ keys.releases++; }), @"letting go of C doesn't close the card");
        expect(closesAfter(^{ keys.presses++; }), @"the next key press, like ⌘V, closes the card");
        expect(closesAfter(^{ changeCount++; }), @"a newer copy closes the card");
        return failures == 0 ? 0 : 1;
    }
}
