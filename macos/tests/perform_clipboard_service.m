#import <AppKit/AppKit.h>

typedef NS_ENUM(int, ClipboardOutcome) {
    ClipboardOutcomeFixed = 0,
    ClipboardOutcomeUnchanged = 1,
    ClipboardOutcomeNotRun = 2,
    ClipboardOutcomeLostFocus = 3,
};

static const NSTimeInterval kSecondsToGetFocus = 2;
static const NSTimeInterval kSecondsToSettle = 1;
static const NSTimeInterval kLongerThanProofdCanTake = 32;
// Asks clipboard managers not to keep the test sentence: https://nspasteboard.org
static NSPasteboardType const kTransientType = @"org.nspasteboard.TransientType";

static BOOL waitUntil(BOOL (^isDone)(void), NSTimeInterval seconds) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (!isDone()) {
        if (deadline.timeIntervalSinceNow <= 0) return NO;
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny
                                            untilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]
                                               inMode:NSDefaultRunLoopMode
                                              dequeue:YES];
        if (event) [NSApp sendEvent:event];
    }
    return YES;
}

static void letTheFocusSettle(void) {
    waitUntil(^BOOL { return NO; }, kSecondsToSettle);
}

static NSArray<NSPasteboardItem *> *copiesOfItemsOn(NSPasteboard *clipboard) {
    NSMutableArray<NSPasteboardItem *> *copies = [NSMutableArray array];
    for (NSPasteboardItem *item in clipboard.pasteboardItems) {
        NSPasteboardItem *copy = [[NSPasteboardItem alloc] init];
        for (NSPasteboardType type in item.types) {
            NSData *data = [item dataForType:type];
            if (data) [copy setData:data forType:type];
        }
        [copies addObject:copy];
    }
    return copies;
}

static NSWindow *windowWithTextInFocus(void) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 320, 80)
                                                   styleMask:NSWindowStyleMaskTitled
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.releasedWhenClosed = NO;
    window.title = @"Testing proofd, don't click away";
    NSTextView *text = [[NSTextView alloc] initWithFrame:window.contentView.bounds];
    [window.contentView addSubview:text];
    [window center];
    [window makeKeyAndOrderFront:nil];
    [window makeFirstResponder:text];
    return window;
}

static ClipboardOutcome outcomeOfProofreading(NSString *input, NSPasteboard *clipboard, NSWindow *window) {
    BOOL (^hasFocus)(void) = ^BOOL { return NSApp.active && window.keyWindow; };
    if (!waitUntil(hasFocus, kSecondsToGetFocus)) {
        fprintf(stderr, "the test window never got the focus\n");
        return ClipboardOutcomeNotRun;
    }
    // Leaving a full-screen app slides to another Space, which ends by focusing the window again.
    letTheFocusSettle();
    NSInteger copied = clipboard.changeCount;
    if (!NSPerformService(@"Proofread Clipboard", [NSPasteboard pasteboardWithUniqueName])) {
        fprintf(stderr, "NSPerformService failed: service not registered or not enabled\n");
        return ClipboardOutcomeNotRun;
    }
    // The call returns before proofd is done.
    waitUntil(^BOOL { return clipboard.changeCount != copied; }, kLongerThanProofdCanTake);
    letTheFocusSettle();

    NSString *output = [clipboard stringForType:NSPasteboardTypeString];
    printf("%s\n", output.UTF8String ?: "");
    if (!hasFocus()) {
        fprintf(stderr, "in front instead: %s\n", NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier.UTF8String ?: "unknown");
        return ClipboardOutcomeLostFocus;
    }
    return output.length == 0 || [output isEqualToString:input] ? ClipboardOutcomeUnchanged : ClipboardOutcomeFixed;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 2) {
            fprintf(stderr, "usage: %s <text>\n", argv[0]);
            return ClipboardOutcomeNotRun;
        }
        NSRunningApplication *appInUse = NSWorkspace.sharedWorkspace.frontmostApplication;
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];
        NSWindow *window = windowWithTextInFocus();
        [NSApp activateIgnoringOtherApps:YES];

        NSPasteboard *clipboard = [NSPasteboard generalPasteboard];
        NSArray<NSPasteboardItem *> *original = copiesOfItemsOn(clipboard);
        [clipboard declareTypes:@[NSPasteboardTypeString, kTransientType] owner:nil];
        [clipboard setString:@(argv[1]) forType:NSPasteboardTypeString];
        [clipboard setData:[NSData data] forType:kTransientType];

        ClipboardOutcome outcome = outcomeOfProofreading(@(argv[1]), clipboard, window);

        [clipboard clearContents];
        [clipboard writeObjects:original];
        [window close];
        [appInUse activateWithOptions:0];
        return outcome;
    }
}
