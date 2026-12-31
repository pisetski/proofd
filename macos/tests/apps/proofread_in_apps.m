#import <AppKit/AppKit.h>

static const NSTimeInterval kLongestWait = 20;
static const NSTimeInterval kLongestWaitForAResult = 5;
static const NSTimeInterval kPollInterval = 0.05;
static const NSTimeInterval kBetweenPressesOfC = 0.1;
static const NSTimeInterval kTooLongForADoubleCopy = 0.7;
static const useconds_t kKeyDelay = 8000;
static NSString *const kNotes = @"com.apple.Notes";
static NSString *const kTextEdit = @"com.apple.TextEdit";
static NSString *const kSafari = @"com.apple.Safari";
static NSString *const kExcel = @"com.microsoft.Excel";
static NSString *const kVSCode = @"com.microsoft.VSCode";
static NSString *const kChrome = @"com.google.Chrome";
static NSString *const kProofd = @"io.github.pisetski.proofd";
// Google's own sample, which anyone can read but not edit.
static NSString *const kGoogleDoc = @"https://docs.google.com/document/d/195j9eDD3ccgjQRttHhJPymLJUCOUjs-jmwTrekvdjFE/edit";
static NSString *const kTable = @"\uFFFC";
static NSString *const kTwoItems = @"Buy milk for teh ofice\nCall teh bank";
static NSString *const kNestedItems = @"Open teh door\nTake teh keys\nClose teh door";

static NSString *screenshots;
static int failures = 0;

static void failCase(NSString *reason) {
    @throw [NSException exceptionWithName:@"Failure" reason:reason userInfo:nil];
}

static BOOL becomesTrue(NSTimeInterval longestWait, BOOL (^condition)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:longestWait];
    while (!condition()) {
        if (deadline.timeIntervalSinceNow < 0) return NO;
        // NSWorkspace learns which apps run from the run loop.
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:kPollInterval]];
    }
    return YES;
}

static void waitUntil(NSString *what, BOOL (^condition)(void)) {
    if (!becomesTrue(kLongestWait, condition)) failCase([NSString stringWithFormat:@"  waited in vain until %@", what]);
}

#pragma mark Accessibility

static id valueOf(id element, NSString *attribute) {
    CFTypeRef value = NULL;
    if (element) AXUIElementCopyAttributeValue((__bridge AXUIElementRef)element, (__bridge CFStringRef)attribute, &value);
    return CFBridgingRelease(value);
}

static id elementOf(NSString *bundleID) {
    NSRunningApplication *app = [NSRunningApplication runningApplicationsWithBundleIdentifier:bundleID].firstObject;
    return app ? CFBridgingRelease(AXUIElementCreateApplication(app.processIdentifier)) : nil;
}

static NSArray *elementsIn(id root, NSString *role) {
    NSMutableArray *found = [NSMutableArray array];
    if ([valueOf(root, @"AXRole") isEqual:role]) [found addObject:root];
    for (id child in (NSArray *)valueOf(root, @"AXChildren")) [found addObjectsFromArray:elementsIn(child, role)];
    return found;
}

static id elementTitled(NSString *title, NSString *role, id root) {
    for (id element in elementsIn(root, role)) {
        if ([valueOf(element, @"AXTitle") isEqual:title]) return element;
    }
    return nil;
}

static BOOL pressButton(NSString *title, NSString *bundleID) {
    id button = elementTitled(title, @"AXButton", elementOf(bundleID));
    return button && AXUIElementPerformAction((__bridge AXUIElementRef)button, kAXPressAction) == kAXErrorSuccess;
}

// Some questions come only once, and late when the VM is busy.
static void answerFirstTimeQuestion(NSString *button, NSString *bundleID) {
    static NSMutableSet<NSString *> *answered;
    answered = answered ?: [NSMutableSet set];
    if ([answered containsObject:button]) return;
    if (becomesTrue(kLongestWait, ^BOOL { return pressButton(button, bundleID); })) [answered addObject:button];
}

static CGPoint centerOf(id element) {
    id value = valueOf(element, @"AXFrame");
    if (!value) failCase(@"  an element to drag across is missing");
    CGRect frame = CGRectZero;
    AXValueGetValue((__bridge AXValueRef)value, kAXValueCGRectType, &frame);
    return CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
}

static id note(void) {
    return elementsIn(valueOf(elementOf(kNotes), @"AXFocusedWindow"), @"AXTextArea").firstObject;
}

static NSString *noteText(void) {
    return valueOf(note(), @"AXValue") ?: @"";
}

static CFRange selectionInNote(void) {
    CFRange range = {-1, 0};
    id selection = valueOf(note(), @"AXSelectedTextRange");
    if (selection) AXValueGetValue((__bridge AXValueRef)selection, kAXValueCFRangeType, &range);
    return range;
}

static void selectInNote(NSRange range) {
    CFRange wanted = {(CFIndex)range.location, (CFIndex)range.length};
    id value = CFBridgingRelease(AXValueCreate(kAXValueCFRangeType, &wanted));
    waitUntil([NSString stringWithFormat:@"%@ is selected", NSStringFromRange(range)], ^BOOL {
        AXUIElementRef element = (__bridge AXUIElementRef)note();
        if (!element) return NO;
        AXUIElementSetAttributeValue(element, kAXFocusedAttribute, kCFBooleanTrue);
        AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute, (__bridge CFTypeRef)value);
        CFRange selected = selectionInNote();
        return selected.location == wanted.location && selected.length == wanted.length;
    });
}

#pragma mark Keyboard and mouse

static void post(CGEventRef event, CGEventFlags flags) {
    CGEventSetFlags(event, flags);
    CGEventPost(kCGHIDEventTap, event);
    CFRelease(event);
    usleep(kKeyDelay);
}

static void pressKey(CGKeyCode key, CGEventFlags flags) {
    post(CGEventCreateKeyboardEvent(NULL, key, true), flags);
    post(CGEventCreateKeyboardEvent(NULL, key, false), flags);
}

static const CGKeyCode kReturnKey = 36, kTabKey = 48, kCommandKey = 55, kC = 8;

static void press(NSString *shortcut) {
    NSDictionary<NSString *, NSNumber *> *modifiers = @{
        @"cmd": @(kCGEventFlagMaskCommand), @"shift": @(kCGEventFlagMaskShift),
        @"ctrl": @(kCGEventFlagMaskControl), @"alt": @(kCGEventFlagMaskAlternate),
    };
    NSDictionary<NSString *, NSNumber *> *keys = @{
        @"a": @0, @"h": @4, @"v": @9, @"b": @11, @"9": @25, @"7": @26, @"8": @28, @"u": @32, @"l": @37, @"n": @45,
        @"tab": @(kTabKey), @"c": @(kC), @"i": @34, @"escape": @53, @"home": @115, @"f2": @120, @"right": @124, @"down": @125, @"up": @126,
    };
    NSArray<NSString *> *parts = [shortcut componentsSeparatedByString:@"+"];
    CGEventFlags flags = 0;
    for (NSString *part in parts) flags |= modifiers[part].unsignedLongLongValue;
    pressKey(keys[parts.lastObject].unsignedShortValue, flags);
}

static void type(NSString *text) {
    [text enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByComposedCharacterSequences
                          usingBlock:^(NSString *character, NSRange range, NSRange enclosing, BOOL *stop) {
        if ([character isEqual:@"\n"]) return pressKey(kReturnKey, 0);
        if ([character isEqual:@"\t"]) return pressKey(kTabKey, 0);
        unichar units[16];
        [text getCharacters:units range:range];
        for (int isDown = 1; isDown >= 0; isDown--) {
            CGEventRef event = CGEventCreateKeyboardEvent(NULL, 0, isDown);
            CGEventKeyboardSetUnicodeString(event, range.length, units);
            post(event, 0);
        }
    }];
}

static void dragMouse(CGPoint from, CGPoint to) {
    void (^move)(CGEventType, CGPoint) = ^(CGEventType type, CGPoint point) {
        post(CGEventCreateMouseEvent(NULL, type, point, kCGMouseButtonLeft), 0);
    };
    const int steps = 12;
    move(kCGEventMouseMoved, from);
    move(kCGEventLeftMouseDown, from);
    for (int i = 1; i <= steps; i++) {
        move(kCGEventLeftMouseDragged, CGPointMake(from.x + (to.x - from.x) * i / steps, from.y + (to.y - from.y) * i / steps));
        usleep(kKeyDelay);
    }
    move(kCGEventLeftMouseUp, to);
}

#pragma mark Clipboard

static NSPasteboard *clipboard(void) {
    return [NSPasteboard generalPasteboard];
}

static NSString *copiedText(void) {
    return [clipboard() stringForType:NSPasteboardTypeString] ?: @"";
}

static void pressCAndWaitForTheCopy(void) {
    NSInteger before = clipboard().changeCount;
    pressKey(kC, kCGEventFlagMaskCommand);
    waitUntil(@"⌘C changes the clipboard", ^BOOL { return clipboard().changeCount != before; });
}

static void holdCommandDuring(void (^presses)(void)) {
    post(CGEventCreateKeyboardEvent(NULL, kCommandKey, true), kCGEventFlagMaskCommand);
    @try {
        presses();
    } @finally {
        post(CGEventCreateKeyboardEvent(NULL, kCommandKey, false), 0);
    }
}

static void copyOnce(void) {
    [NSThread sleepForTimeInterval:kTooLongForADoubleCopy];
    holdCommandDuring(^{ pressCAndWaitForTheCopy(); });
}

// Excel names one type after an address in memory, a new one for each copy.
static NSArray<NSPasteboardType> *copiedTypes(void) {
    return [clipboard().types filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"NOT SELF CONTAINS '.0x'"]];
}

static NSAttributedString *copiedRichText(void) {
    NSData *rtf = [clipboard() dataForType:NSPasteboardTypeRTF], *rtfd = [clipboard() dataForType:NSPasteboardTypeRTFD];
    if (rtf) return [[NSAttributedString alloc] initWithRTF:rtf documentAttributes:nil];
    return rtfd ? [[NSAttributedString alloc] initWithRTFD:rtfd documentAttributes:nil] : nil;
}

#pragma mark What proofd shows

static NSArray<NSString *> *textsShownByProofd(void) {
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    for (id label in elementsIn(elementOf(kProofd), @"AXStaticText")) [texts addObject:valueOf(label, @"AXValue") ?: @""];
    return texts;
}

static void pressCTwice(void) {
    [NSThread sleepForTimeInterval:kTooLongForADoubleCopy];
    holdCommandDuring(^{
        pressCAndWaitForTheCopy();
        [NSThread sleepForTimeInterval:kBetweenPressesOfC];
        pressCAndWaitForTheCopy();
    });
}

static void pressCTwiceAndExpectProofdToShow(NSString *text) {
    waitUntil(@"proofd shows nothing", ^BOOL { return elementsIn(elementOf(kProofd), @"AXWindow").count == 0; });
    __block NSArray<NSString *> *shown = @[];
    // A busy VM can be too slow with the second copy, and then proofd ignores both.
    for (int tries = 0; tries < 3 && shown.count == 0; tries++) {
        pressCTwice();
        becomesTrue(kLongestWaitForAResult, ^BOOL { return (shown = textsShownByProofd()).count > 0; });
    }
    if (![shown containsObject:text]) failCase([NSString stringWithFormat:@"  proofd shows \"%@\" instead of \"%@\"", [shown componentsJoinedByString:@" "], text]);
}

static void expectProofdToRefuseTheCopy(void) {
    NSArray *types = copiedTypes();
    NSString *text = copiedText();
    pressCTwiceAndExpectProofdToShow(@"Unsupported format");
    if (![copiedTypes() isEqual:types] || ![copiedText() isEqual:text]) failCase(@"  the clipboard changed");
}

static void proofread(void) {
    pressCTwiceAndExpectProofdToShow(@"to paste");
}

#pragma mark Checks

static NSString *stylesIn(NSAttributedString *rich) {
    NSMutableString *styles = [NSMutableString string];
    [rich enumerateAttributesInRange:NSMakeRange(0, rich.length) options:0 usingBlock:^(NSDictionary *attributes, NSRange range, BOOL *stop) {
        NSString *text = [[rich.string substringWithRange:range] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSFont *font = attributes[NSFontAttributeName];
        BOOL isBold = font.fontDescriptor.symbolicTraits & NSFontDescriptorTraitBold;
        if (text.length == 0 || (!isBold && !attributes[NSLinkAttributeName])) return;
        if (isBold) [styles appendFormat:@"\nbold %gpt: %@", font.pointSize, text];
        if (attributes[NSLinkAttributeName]) [styles appendFormat:@"\nlink to %@: %@", attributes[NSLinkAttributeName], text];
    }];
    return styles;
}

// Notes writes ticks and nesting into its plain copy.
static NSString *copyOfNotes(void) {
    return [copiedText() stringByAppendingString:stylesIn(copiedRichText())];
}

static NSString *copyOfTextEdit(void) {
    NSAttributedString *rich = copiedRichText();
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    NSUInteger start = 0;
    for (NSString *line in [rich.string componentsSeparatedByString:@"\n"]) {
        NSParagraphStyle *paragraph = start < rich.length ? [rich attribute:NSParagraphStyleAttributeName atIndex:start effectiveRange:nil] : nil;
        NSTextTableBlock *cell = (NSTextTableBlock *)paragraph.textBlocks.lastObject;
        NSTextList *list = paragraph.textLists.lastObject;
        NSString *shown = line;
        if (list) {
            // Since macOS 26, reading a list leaves its markers out of the text.
            NSString *text = [line componentsSeparatedByString:@"\t"].lastObject;
            NSString *indent = [@"" stringByPaddingToLength:4 * (paragraph.textLists.count - 1) withString:@" " startingAtIndex:0];
            shown = [NSString stringWithFormat:@"%@%@ %@", indent, [list markerForItemNumber:[rich itemNumberInTextList:list atIndex:start]], text];
        }
        if (cell) shown = [NSString stringWithFormat:@"row %ld, column %ld: %@", cell.startingRow + 1, cell.startingColumn + 1, line];
        [lines addObject:shown];
        start += line.length + 1;
    }
    return [[lines componentsJoinedByString:@"\n"] stringByAppendingString:stylesIn(rich)];
}

static NSRange noteBelowItsTitle(void) {
    __block NSString *text;
    waitUntil(@"the note has text below its title", ^BOOL { return [text = noteText() containsString:@"\n"]; });
    NSUInteger start = NSMaxRange([text rangeOfString:@"\n"]);
    return NSMakeRange(start, text.length - start);
}

static void expect(NSString *expected, NSString *(^readBack)(void)) {
    __block NSString *actual;
    if (becomesTrue(kLongestWaitForAResult, ^BOOL { return [actual = readBack() isEqual:expected]; })) return;
    failCase([NSString stringWithFormat:@"  expected:\n%@\n  actual:\n%@", expected, actual]);
}

static void expectNote(NSString *expected) {
    expect(expected, ^{
        selectInNote(noteBelowItsTitle());
        copyOnce();
        return copyOfNotes();
    });
}

static void expectTextEdit(NSString *expected) {
    expect(expected, ^{
        press(@"cmd+a");
        copyOnce();
        return copyOfTextEdit();
    });
}

// A dialog left open would fail the next cases too.
static void quitApps(void) {
    for (NSString *bundleID in @[kNotes, kTextEdit, kSafari, kExcel, kVSCode, kChrome]) {
        NSRunningApplication *app = [NSRunningApplication runningApplicationsWithBundleIdentifier:bundleID].firstObject;
        [app forceTerminate];
        becomesTrue(kLongestWait, ^BOOL { return !app || app.terminated; });
    }
}

static void check(NSString *name, void (^steps)(void)) {
    @autoreleasepool {
        @try {
            steps();
            printf("ok   %s\n", name.UTF8String);
        } @catch (NSException *failure) {
            failures++;
            NSString *screenshot = [screenshots stringByAppendingPathComponent:[NSString stringWithFormat:@"%d.png", failures]];
            NSTask *capture = [NSTask launchedTaskWithLaunchPath:@"/usr/sbin/screencapture" arguments:@[@"-x", screenshot]];
            [capture waitUntilExit];
            answerFirstTimeQuestion(@"Allow", @"com.apple.UserNotificationCenter");
            printf("FAIL %s\n%s\n  screenshot: %s\n", name.UTF8String, failure.reason.UTF8String, screenshot.UTF8String);
            quitApps();
        }
    }
}

#pragma mark Apps

static void openWith(NSString *bundleID, NSArray<NSString *> *files) {
    [[NSTask launchedTaskWithLaunchPath:@"/usr/bin/open" arguments:[@[@"-b", bundleID] arrayByAddingObjectsFromArray:files]] waitUntilExit];
    waitUntil([NSString stringWithFormat:@"%@ is in front", bundleID], ^BOOL {
        return [[NSWorkspace sharedWorkspace].frontmostApplication.bundleIdentifier isEqual:bundleID];
    });
}

static void openDocument(NSString *file, NSString *bundleID) {
    openWith(bundleID, @[file]);
    NSString *name = file.lastPathComponent;
    waitUntil([NSString stringWithFormat:@"%@ is open", name], ^BOOL {
        return [valueOf(valueOf(elementOf(bundleID), @"AXFocusedWindow"), @"AXTitle") hasPrefix:name.stringByDeletingPathExtension];
    });
}

static void openEmptyDocument(NSString *name) {
    NSString *file = [NSTemporaryDirectory() stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"rtf"]];
    [@"{\\rtf1 }" writeToFile:file atomically:YES encoding:NSASCIIStringEncoding error:nil];
    openDocument(file, kTextEdit);
}

static void startNote(void) {
    openWith(kNotes, @[]);
    waitUntil(@"Notes has a window", ^BOOL { return valueOf(elementOf(kNotes), @"AXFocusedWindow") != nil; });
    // While it starts, Notes looks like an empty note and ignores the keyboard.
    waitUntil(@"a new note has its title", ^BOOL {
        pressButton(@"Continue", kNotes);
        press(@"cmd+n");
        if (!becomesTrue(kLongestWaitForAResult, ^BOOL { return note() && noteText().length == 0; })) return NO;
        type(@"Note\n");
        return becomesTrue(kLongestWaitForAResult, ^BOOL { return [noteText() isEqual:@"Note\n"]; });
    });
}

static void waitUntilTyped(NSString *text) {
    waitUntil([NSString stringWithFormat:@"the note holds what was typed: %@", text], ^BOOL { return [noteText() containsString:text]; });
}

static void typeListAndTextAfter(NSString *items) {
    type([items stringByAppendingString:@"\n\nafter"]);
    waitUntilTyped(@"after");
}

static void typeNestedListAndTextAfter(void) {
    NSArray<NSString *> *items = [kNestedItems componentsSeparatedByString:@"\n"];
    press(@"cmd+shift+9");
    type([NSString stringWithFormat:@"%@\n\t%@\n", items[0], items[1]]);
    press(@"shift+tab");
    typeListAndTextAfter(items[2]);
}

static void selectText(NSString *text) {
    __block NSRange range;
    waitUntil([NSString stringWithFormat:@"the note holds: %@", text], ^BOOL { return (range = [noteText() rangeOfString:text]).location != NSNotFound; });
    selectInNote(range);
}

static void dragAcrossCells(NSString *first, NSString *last, NSString *selected) {
    id table = elementsIn(note(), @"AXTable").firstObject;
    dragMouse(centerOf(elementTitled(first, @"AXCell", table)), centerOf(elementTitled(last, @"AXCell", table)));
    copyOnce();
    BOOL areCells = ![clipboard().types containsObject:NSPasteboardTypeRTF];
    if (!areCells || ![copiedText() isEqual:selected]) failCase([NSString stringWithFormat:@"  the drag selected: %@", copiedText()]);
}

static void pasteHTML(NSString *html) {
    [clipboard() clearContents];
    [clipboard() setString:html forType:NSPasteboardTypeHTML];
    press(@"cmd+v");
}

// Notes mixes up the letters when a cell is typed fast.
static void pasteTable(void) {
    pasteHTML(@"<table><tr><td>Name<td>Status<tr><td>Teh ofice<td>Ready for teh bank</table>");
    waitUntil(@"the note has a table", ^BOOL { return elementTitled(@"Ready for teh bank", @"AXCell", note()) != nil; });
}

static void pasteInNote(void) {
    press(@"cmd+v");
    waitUntil(@"Notes has pasted", ^BOOL { return selectionInNote().length == 0; });
}

static void proofreadNote(void) {
    proofread();
    pasteInNote();
}

static NSString *proofreadPageEndingWith(NSString *lineBreak) {
    NSString *text = @"The plan\n"
                     @"Send the report to the office today.\n"
                     @"• Book the room\n"
                     @"    ◦ Bring the keys\n"
                     @"• Call Ana\n"
                     @"1 Open the door\n"
                     @"2 Close it\n"
                     @"row 1, column 1: The name\n"
                     @"row 1, column 2: Status\n"
                     @"row 2, column 1: Rent\n"
                     @"row 2, column 2: Paid at the bank\n"
                     @"That is all.";
    NSString *styles = @"\nbold 24pt: The plan"
                       @"\nbold 12pt: the report"
                       @"\nlink to https://example.com/ana: the office";
    return [@[text, styles] componentsJoinedByString:lineBreak];
}

static void openWorkbook(NSString *workbook) {
    openWith(kExcel, @[workbook]);
    NSSet<NSString *> *answers = [NSSet setWithArray:@[
        @"Skip to read-only mode", @"Try later", @"Next", @"No, don't send optional data", @"Accept", @"Done",
    ]];
    waitUntil(@"the workbook is open", ^BOOL {
        id excel = elementOf(kExcel);
        for (id button in [elementsIn(excel, @"AXRadioButton") arrayByAddingObjectsFromArray:elementsIn(excel, @"AXButton")]) {
            BOOL isAnswer = [answers containsObject:valueOf(button, @"AXTitle") ?: @""] || [answers containsObject:valueOf(button, @"AXDescription") ?: @""];
            if (isAnswer) AXUIElementPerformAction((__bridge AXUIElementRef)button, kAXPressAction);
        }
        return [valueOf(valueOf(excel, @"AXFocusedWindow"), @"AXTitle") hasPrefix:@"workbook"];
    });
}

// While an app or a page loads, it ignores the keyboard.
static void selectAndCopy(NSString *shortcuts, NSString *text) {
    [clipboard() clearContents];
    // proofd would take the change above and the copy below for a double copy.
    [NSThread sleepForTimeInterval:kTooLongForADoubleCopy];
    waitUntil([NSString stringWithFormat:@"this is copied: %@", text], ^BOOL {
        for (NSString *shortcut in [shortcuts componentsSeparatedByString:@" "]) press(shortcut);
        press(@"cmd+c");
        return becomesTrue(1, ^BOOL { return [copiedText() isEqual:text]; });
    });
}

static void openInVSCode(NSString *name, NSString *text) {
    NSString *file = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
    [text writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
    openDocument(file, kVSCode);
}

static void checkMoreApps(NSString *workbook) {
    void (^checkExcel)(NSString *, NSString *, NSString *) = ^(NSString *selection, NSString *shortcuts, NSString *copied) {
        check([NSString stringWithFormat:@"Excel: %@ is refused, and the clipboard stays", selection], ^{
            openWorkbook(workbook);
            selectAndCopy([@"escape ctrl+home " stringByAppendingString:shortcuts], copied);
            expectProofdToRefuseTheCopy();
        });
    };
    checkExcel(@"range of cells", @"cmd+a", @"Teh name\tStatus\r\nteh ofice\tPaid at teh bank\r\n1200\tteh ofice is open");
    checkExcel(@"cell with a link", @"down", @"teh ofice");
    checkExcel(@"cell with a number", @"down down", @"1200");
    checkExcel(@"cell with a formula", @"down down right", @"teh ofice is open");
    checkExcel(@"text in a cell", @"down right f2 cmd+a", @"Paid at teh bank");

    NSString *text = @"Send teh report to teh ofice.\nCall teh bank.\n";
    NSString *markdown = @"# Teh plan\n\nSend **teh report** to [teh ofice](https://example.com/ana).\n\n- Book teh room\n- Call Ana\n";
    NSString *code = @"def go():\n    # Open teh door\n    return \"teh ofice\"\n";
    void (^checkVSCode)(NSString *, NSString *, NSString *, NSString *, NSString *) = ^(NSString *selection, NSString *file, NSString *content, NSString *shortcuts, NSString *copied) {
        check([NSString stringWithFormat:@"VS Code: %@ is refused, and the clipboard stays", selection], ^{
            openInVSCode(file, content);
            selectAndCopy([@"escape " stringByAppendingString:shortcuts], copied);
            expectProofdToRefuseTheCopy();
        });
    };
    checkVSCode(@"plain text", @"text.txt", text, @"cmd+a", text);
    checkVSCode(@"Markdown", @"markdown.md", markdown, @"cmd+a", markdown);
    checkVSCode(@"code", @"code.py", code, @"cmd+a", code);
    checkVSCode(@"line copied without a selection", @"text.txt", text, @"cmd+up", @"Send teh report to teh ofice.\n");
    checkVSCode(@"text copied with two cursors", @"text.txt", text, @"cmd+up shift+down shift+down shift+alt+i shift+home", @"Send teh report to teh ofice.\nCall teh bank.");

    check(@"Google Docs in Chrome: document is refused, and the clipboard stays", ^{
        openWith(kChrome, @[@"--args", @"--no-first-run", kGoogleDoc]);
        selectAndCopy(@"cmd+a", @"Sample doc\n");
        expectProofdToRefuseTheCopy();
    });
    check(@"Google Docs in Safari: document is refused, and the clipboard stays", ^{
        openWith(kSafari, @[kGoogleDoc]);
        selectAndCopy(@"cmd+a", @"Sample doc\n");
        expectProofdToRefuseTheCopy();
    });
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IOLBF, 0);
        screenshots = @(argv[1]);
        NSString *page = [@(argv[2]) stringByAppendingPathComponent:@"page.html"];
        if ([@(argv[3]) isEqual:@"more"]) {
            checkMoreApps([@(argv[2]) stringByAppendingPathComponent:@"workbook.xml"]);
            return failures == 0 ? 0 : 1;
        }
        check(@"Notes: opens past its welcome", ^{
            openWith(kNotes, @[]);
            answerFirstTimeQuestion(@"Continue", kNotes);
            answerFirstTimeQuestion(@"Cancel", kNotes);
        });

        for (NSString *lineBreak in @[@"", @"\n"]) {
            NSString *copied = lineBreak.length > 0 ? @"with the last line break" : @"without the last line break";
            check([@"Notes: bulleted list, " stringByAppendingString:copied], ^{
                startNote();
                press(@"cmd+shift+7");
                typeListAndTextAfter(kTwoItems);
                selectText([kTwoItems stringByAppendingString:lineBreak]);
                proofreadNote();
                expectNote(@"* Buy milk for the office\n* Call the bank\nafter\n");
            });
            check([@"Notes: nested numbered list, " stringByAppendingString:copied], ^{
                startNote();
                typeNestedListAndTextAfter();
                selectText([kNestedItems stringByAppendingString:lineBreak]);
                proofreadNote();
                expectNote(@"1. Open the door\n    1. Take the keys\n2. Close the door\nafter\n");
            });
            check([@"Notes: checklist, " stringByAppendingString:copied], ^{
                startNote();
                press(@"cmd+shift+l");
                typeListAndTextAfter(@"Water teh plants\nCall teh dentist");
                selectText(@"Water");
                press(@"cmd+shift+u");
                answerFirstTimeQuestion(@"Not Now", kNotes);
                selectText([@"Water teh plants\nCall teh dentist" stringByAppendingString:lineBreak]);
                proofreadNote();
                expectNote(@"- [x] Water the plants\n- [ ] Call the dentist\nafter\n");
            });
        }
        check(@"Notes: dashed list", ^{
            startNote();
            press(@"cmd+shift+8");
            typeListAndTextAfter(kTwoItems);
            selectText(kTwoItems);
            proofreadNote();
            expectNote(@"- Buy milk for the office\n- Call the bank\nafter\n");
        });
        check(@"Notes: selection that starts in the middle of an item", ^{
            startNote();
            press(@"cmd+shift+7");
            typeListAndTextAfter(kTwoItems);
            selectText(@"for teh ofice\nCall teh bank");
            proofreadNote();
            expectNote(@"* Buy milk for the office\n* Call the bank\nafter\n");
        });
        check(@"Notes: bold, link, emoji, heading and soft line break", ^{
            startNote();
            press(@"cmd+shift+h");
            type(@"Teh heading\n");
            press(@"cmd+shift+b");
            type(@"Send ");
            press(@"cmd+b");
            type(@"teh report");
            press(@"cmd+b");
            type(@" to teh ofice 🎉👍🏽\u2028on teh same day\nafter");
            waitUntilTyped(@"\u2028on teh same day\nafter");
            selectText(@"ofice");
            // Typing an address into the window for links can crash Notes 26.
            pasteHTML(@"<a href=\"https://example.com/ana\">ofice</a>");
            waitUntil(@"the link is added", ^BOOL { return selectionInNote().length == 0; });
            selectInNote(noteBelowItsTitle());
            proofreadNote();
            expectNote(@"The heading\nSend the report to the office 🎉👍🏽\u2028on the same day\nafter"
                       @"\nbold 16pt: The heading\nbold 13pt: the report\nlink to https://example.com/ana: office");
        });
        check(@"Notes: table selected as text", ^{
            startNote();
            pasteTable();
            selectText(kTable);
            proofreadNote();
            expectNote(@"Name\tStatus\nThe office\tReady for the bank\n");
        });
        check(@"Notes: all cells of a table", ^{
            startNote();
            pasteTable();
            dragAcrossCells(@"Name", @"Ready for teh bank", @"Name\tStatus\nTeh ofice\tReady for teh bank\n");
            proofreadNote();
            expectNote(@"Name\tStatus\nThe office\tReady for the bank\n");
        });
        check(@"Notes: one row of a table", ^{
            startNote();
            pasteTable();
            dragAcrossCells(@"Teh ofice", @"Ready for teh bank", @"Teh ofice\tReady for teh bank\n");
            proofreadNote();
            expectNote(@"Name\tStatus\nThe office\tReady for the bank\n");
        });
        check(@"Notes: text and a table", ^{
            startNote();
            type(@"Teh state of things\n");
            pasteTable();
            selectText([@"Teh state of things\n" stringByAppendingString:kTable]);
            proofreadNote();
            expectNote(@"The state of things\nName\tStatus\nThe office\tReady for the bank\n");
        });
        check(@"Notes: a list and a table are refused, and the clipboard stays", ^{
            startNote();
            press(@"cmd+shift+7");
            type(@"Buy milk for teh ofice\n\n");
            pasteTable();
            selectText([@"Buy milk for teh ofice\n" stringByAppendingString:kTable]);
            copyOnce();
            expectProofdToRefuseTheCopy();
            pasteInNote();
            expectNote(@"* Buy milk for teh ofice\nName\tStatus\nTeh ofice\tReady for teh bank\n");
        });
        check(@"TextEdit: heading, bold, link, nested lists and table", ^{
            NSString *document = [NSTemporaryDirectory() stringByAppendingPathComponent:@"document.rtf"];
            [[NSTask launchedTaskWithLaunchPath:@"/usr/bin/textutil" arguments:@[@"-convert", @"rtf", page, @"-output", document]] waitUntilExit];
            openDocument(document, kTextEdit);
            press(@"cmd+a");
            proofread();
            press(@"cmd+v");
            expectTextEdit(proofreadPageEndingWith(@"\n"));
        });
        check(@"Safari: page pasted into TextEdit", ^{
            openDocument(page, kSafari);
            press(@"cmd+a");
            proofread();
            openEmptyDocument(@"from Safari");
            press(@"cmd+v");
            expectTextEdit(proofreadPageEndingWith(@""));
        });
        check(@"Notes: list pasted into TextEdit", ^{
            startNote();
            typeNestedListAndTextAfter();
            selectText(kNestedItems);
            proofread();
            openEmptyDocument(@"from Notes");
            press(@"cmd+v");
            expectTextEdit(@"1. Open the door\n    1. Take the keys\n2. Close the door");
        });
        return failures == 0 ? 0 : 1;
    }
}
