#import "../BusyIndicator.h"
#import "../ChromiumCustomData.h"
#import "../CopiedMessage.h"
#import "../ProofreadService.h"
#import "../ServiceLog.h"
#import "Expect.h"
#import <objc/runtime.h>

static NSMutableString *logged;

void serviceLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    [logged appendFormat:@"%@\n", [[NSString alloc] initWithFormat:format arguments:args]];
    va_end(args);
}

static void expectNothingLogged(NSString *outcome) {
    expect(logged.length == 0, [NSString stringWithFormat:@"%@: logged %@", outcome, logged]);
}

static NSString *shownOutcome;

@implementation CursorBusyIndicator
- (void)finishWithSuccess {
    shownOutcome = @"checkmark";
}
- (void)finishWithNoChanges {
    shownOutcome = @"no changes";
}
- (void)finishWithFailure:(NSString *)reason {
    shownOutcome = reason;
}
- (void)finishWithReview:(NSArray<Stretch *> *)review {
    NSMutableString *marked = [NSMutableString string];
    for (Stretch *stretch in review) {
        [marked appendFormat:stretch.kind == StretchRemoved ? @"[-%@-]" : stretch.kind == StretchAdded ? @"{+%@+}" : @"%@", stretch.text];
    }
    shownOutcome = marked;
}
@end

@interface AppUsingTheService : NSObject
@property (copy) void (^whenActivated)(void);
@end

@implementation AppUsingTheService
- (BOOL)activateWithOptions:(NSApplicationActivationOptions)options {
    if (self.whenActivated) self.whenActivated();
    return YES;
}
@end

static AppUsingTheService *appUsingTheService;

static void takeThePlaceOfTheAppInUse(void) {
    appUsingTheService = [[AppUsingTheService alloc] init];
    Method method = class_getInstanceMethod([NSWorkspace class], @selector(menuBarOwningApplication));
    method_setImplementation(method, imp_implementationWithBlock(^id(NSWorkspace *workspace) {
        return appUsingTheService;
    }));
}

static NSString *bundledProofdPath(void) {
    return [[[NSBundle mainBundle] bundlePath] stringByAppendingPathComponent:@"proofd"];
}

static void installProofdRunning(NSString *command) {
    NSString *script = [NSString stringWithFormat:@"#!/bin/sh\n%@\n", command];
    [script writeToFile:bundledProofdPath() atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [[NSFileManager defaultManager] setAttributes:@{NSFilePosixPermissions: @0755} ofItemAtPath:bundledProofdPath() error:nil];
}

static BOOL isRunning(pid_t pid) {
    return kill(pid, 0) == 0;
}

static NSAttributedString *proofreadRichText(NSAttributedString *selection) {
    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithUniqueName];
    [pasteboard declareTypes:@[NSPasteboardTypeRTF, NSPasteboardTypeString] owner:nil];
    [pasteboard setData:[selection RTFFromRange:NSMakeRange(0, selection.length) documentAttributes:@{}] forType:NSPasteboardTypeRTF];
    [pasteboard setString:selection.string forType:NSPasteboardTypeString];
    [[[ProofreadService alloc] init] proofreadService:pasteboard userData:@"" error:nil];
    NSData *rtf = [pasteboard dataForType:NSPasteboardTypeRTF];
    [pasteboard releaseGlobally];
    return rtf ? [[NSAttributedString alloc] initWithRTF:rtf documentAttributes:nil] : nil;
}

static BOOL isBoldAt(NSAttributedString *text, NSUInteger index) {
    NSFont *font = [text attribute:NSFontAttributeName atIndex:index effectiveRange:nil];
    return (font.fontDescriptor.symbolicTraits & NSFontDescriptorTraitBold) != 0;
}

static void expectRichTextKeepsItsBoldAndLink(void) {
    installProofdRunning(@"sed s/helo/hello/");
    NSURL *url = [NSURL URLWithString:@"https://example.com/"];
    NSMutableAttributedString *selection = [[NSMutableAttributedString alloc]
        initWithString:@"helo there docs" attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:12]}];
    [selection addAttribute:NSFontAttributeName value:[NSFont boldSystemFontOfSize:12] range:NSMakeRange(0, 4)];
    [selection addAttribute:NSLinkAttributeName value:url range:NSMakeRange(11, 4)];

    NSAttributedString *left = proofreadRichText(selection);

    expect([left.string isEqualToString:@"hello there docs"], [NSString stringWithFormat:@"rich text is fixed, got %@", left]);
    if (left.length != 16) return;
    expect(isBoldAt(left, 0) && isBoldAt(left, 4) && !isBoldAt(left, 6), [NSString stringWithFormat:@"only the first word is bold: %@", left]);
    NSRange linked;
    id link = [left attribute:NSLinkAttributeName atIndex:12 effectiveRange:&linked];
    expect([link isEqual:url] && NSEqualRanges(linked, NSMakeRange(12, 4)), [NSString stringWithFormat:@"the link stays: %@", left]);
}

static NSString *textLeftToPasteAfterProofreading(NSString *selection, NSString **error) {
    shownOutcome = nil;
    logged = [NSMutableString string];
    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithUniqueName];
    [pasteboard declareTypes:@[NSPasteboardTypeString] owner:nil];
    [pasteboard setString:selection forType:NSPasteboardTypeString];
    [[[ProofreadService alloc] init] proofreadService:pasteboard userData:@"" error:error];
    NSString *left = [pasteboard stringForType:NSPasteboardTypeString];
    [pasteboard releaseGlobally];
    return left;
}

static void expectSelectionKept(NSString *selection, NSString *outcome) {
    NSString *error = nil;
    NSString *left = textLeftToPasteAfterProofreading(selection, &error);
    expect(left == nil, [NSString stringWithFormat:@"%@: the app would paste \"%@\" over the selection", outcome, left]);
    expect(error.length > 0, [NSString stringWithFormat:@"%@: no service error", outcome]);
    expect([shownOutcome isEqualToString:outcome], [NSString stringWithFormat:@"%@: showed %@", outcome, shownOutcome]);
}

static void expectAStuckProofdIsStopped(void) {
    NSString *pidPath = [bundledProofdPath() stringByAppendingString:@".pid"];
    installProofdRunning([NSString stringWithFormat:@"trap '' TERM; echo $$ > '%@'; exec sleep 20", pidPath]);
    expectSelectionKept(@"helo there", @"Timed out");
    pid_t pid = [NSString stringWithContentsOfFile:pidPath encoding:NSUTF8StringEncoding error:nil].intValue;
    expect(pid > 0, @"the stuck proofd started");
    if (pid <= 0) return;
    expect(!isRunning(pid), @"a proofd that ignores SIGTERM is killed");
    kill(pid, SIGKILL);
}

static void expectServiceAnswersTheMenuItemsOf(NSString *infoPlistPath) {
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:infoPlistPath];
    NSArray<NSString *> *messages = [info[@"NSServices"] valueForKey:@"NSMessage"];
    expect(messages.count == 2, @"Info.plist names two services");
    for (NSString *message in messages) {
        SEL selector = NSSelectorFromString([message stringByAppendingString:@":userData:error:"]);
        expect([ProofreadService instancesRespondToSelector:selector],
               [NSString stringWithFormat:@"the service has no method for the NSMessage %@", message]);
    }
}

static void expectAFixIsPasted(void) {
    unsetenv("RUST_LOG");
    installProofdRunning(@"[ -z \"$RUST_LOG\" ] || echo \"logging at $RUST_LOG\" >&2; sed s/helo/hello/");
    NSString *error = nil;
    NSString *left = textLeftToPasteAfterProofreading(@"helo there", &error);
    expect([left isEqualToString:@"hello there"], [NSString stringWithFormat:@"a fix is pasted, got %@", left]);
    expect(error == nil, @"a fix is not an error");
    expect([shownOutcome isEqualToString:@"checkmark"], [NSString stringWithFormat:@"a fix shows a checkmark, got %@", shownOutcome]);
    expectNothingLogged(@"a fix");
}

static void expectTextWithNothingToFixIsKept(void) {
    installProofdRunning(@"cat");
    expectSelectionKept(@"nothing to fix", @"no changes");
    expectNothingLogged(@"no changes");
}

static void expectAnAttachmentIsKept(void) {
    installProofdRunning(@"sed s/helo/hello/");
    expectSelectionKept([NSString stringWithFormat:@"helo %C", (unichar)NSAttachmentCharacter], @"Contains an image or emoji");
    expectNothingLogged(@"an attachment");
}

static void expectAFailureIsLogged(void) {
    installProofdRunning(@"cat >/dev/null; echo 'proofd: provider error: provider failed: boom' >&2; exit 86");
    expectSelectionKept(@"helo there", @"Provider error");
    expect([logged containsString:@"exited 86"] && [logged containsString:@"provider failed: boom"],
           [NSString stringWithFormat:@"a failure logs its status and reason, got %@", logged]);
}

static void expectOutputThatNeverEndsIsAFailure(void) {
    installProofdRunning(@"cat >/dev/null; sleep 10 & echo hello");
    expectSelectionKept(@"helo", @"Proofread failed");
}

static void expectAMissingProofdIsAFailure(void) {
    [[NSFileManager defaultManager] removeItemAtPath:bundledProofdPath() error:nil];
    expectSelectionKept(@"helo there", @"Reinstall proofd");
}

static NSPasteboard *clipboardWith(NSDictionary<NSPasteboardType, id> *copies) {
    NSPasteboard *clipboard = [NSPasteboard pasteboardWithUniqueName];
    [clipboard clearContents];
    [copies enumerateKeysAndObjectsUsingBlock:^(NSPasteboardType type, id copy, BOOL *stop) {
        if ([copy isKindOfClass:[NSData class]]) [clipboard setData:copy forType:type];
        else [clipboard setString:copy forType:type];
    }];
    return clipboard;
}

static NSDictionary<NSPasteboardType, id> *slackCopy(NSString *ops) {
    NSString *texty = [NSString stringWithFormat:@"{\"ops\":%@}", ops];
    return @{NSPasteboardTypeString: @"helo @Ann", @"com.example.old-copy": @"helo @Ann", kChromiumCustomDataType: encodedChromiumCustomData(@{@"slack/texty": texty})};
}

static NSString *const kMessageToAnn = @"[{\"insert\":\"helo \"},{\"insert\":\"@Ann\",\"attributes\":{\"slackmention\":{\"id\":\"U1\"}}}]";

static NSString *proofreadClipboard(NSPasteboard *clipboard) {
    shownOutcome = nil;
    logged = [NSMutableString string];
    NSString *error = nil;
    [[[ProofreadService alloc] initWithClipboard:clipboard] proofreadClipboardService:[NSPasteboard pasteboardWithUniqueName]
                                                                             userData:@""
                                                                                error:&error];
    return error;
}

static void expectClipboardKept(NSDictionary<NSPasteboardType, id> *copies, NSString *outcome) {
    NSPasteboard *clipboard = clipboardWith(copies);
    NSInteger copied = clipboard.changeCount;
    NSString *error = proofreadClipboard(clipboard);
    expect(clipboard.changeCount == copied, [NSString stringWithFormat:@"%@: the clipboard was changed", outcome]);
    expect(error.length > 0, [NSString stringWithFormat:@"%@: no service error for the clipboard", outcome]);
    expect([shownOutcome isEqualToString:outcome], [NSString stringWithFormat:@"clipboard %@: showed %@", outcome, shownOutcome]);
    [clipboard releaseGlobally];
}

static void expectCopiedTextToBeFixedOnTheClipboard(void) {
    installProofdRunning(@"sed s/helo/hello/");
    NSPasteboard *clipboard = clipboardWith(@{
        NSPasteboardTypeString: @"helo there",
        NSPasteboardTypeURL: @"https://a.com",
        @"com.apple.is-remote-clipboard": @"",
        @"org.chromium.source-url": @"https://a.com",
        @"org.nspasteboard.source": @"com.example.app",
        @"dyn.ah62d4rv4gk8y": @"x",
    });
    NSString *error = proofreadClipboard(clipboard);
    NSString *left = [clipboard stringForType:NSPasteboardTypeString];
    expect([left isEqualToString:@"hello there"], [NSString stringWithFormat:@"the copied text is fixed, got %@", left]);
    expect(error == nil && [shownOutcome isEqualToString:@"[-helo-]{+hello+} there"], [NSString stringWithFormat:@"shows what changed, showed %@", shownOutcome]);
    [clipboard releaseGlobally];
}

static void expectTheAppToGetTheFocusBackBeforeProofreading(void) {
    installProofdRunning(@"sed s/helo/late/");
    appUsingTheService.whenActivated = ^{
        installProofdRunning(@"sed s/helo/hello/");
    };
    NSPasteboard *clipboard = clipboardWith(@{NSPasteboardTypeString: @"helo there"});
    proofreadClipboard(clipboard);
    appUsingTheService.whenActivated = nil;
    NSString *left = [clipboard stringForType:NSPasteboardTypeString];
    expect([left isEqualToString:@"hello there"], [NSString stringWithFormat:@"the app gets the focus back before proofd runs, got %@", left]);
    [clipboard releaseGlobally];
}

static void expectACopiedSlackMessageToKeepItsMention(void) {
    installProofdRunning(@"sed s/helo/hello/");
    NSPasteboard *clipboard = clipboardWith(slackCopy(kMessageToAnn));
    proofreadClipboard(clipboard);
    NSString *texty = decodedChromiumCustomData([clipboard dataForType:kChromiumCustomDataType])[@"slack/texty"];
    expect([texty containsString:@"hello "] && [texty containsString:@"slackmention"], [NSString stringWithFormat:@"Slack's copy is fixed, got %@", texty]);
    expect([[clipboard stringForType:NSPasteboardTypeString] isEqualToString:@"hello @Ann"], @"the plain copy is fixed");
    expect([clipboard dataForType:@"com.example.old-copy"] == nil, @"no copy keeps the old text");
    expect([shownOutcome isEqualToString:@"[-helo-]{+hello+} @Ann"], [NSString stringWithFormat:@"shows what changed in Slack, showed %@", shownOutcome]);
    [clipboard releaseGlobally];

    installProofdRunning(@"sed s/@Ann/@Bob/");
    expectClipboardKept(slackCopy(kMessageToAnn), @"Unexpected reply");
    expectClipboardKept(slackCopy(@"[{\"insert\":3}]"), @"Unsupported format");
}

static void expectACopiedTeamsMessageToKeepItsLink(void) {
    installProofdRunning(@"sed s/helo/hello/");
    NSPasteboard *clipboard = clipboardWith(@{NSPasteboardTypeString: @"helo docs", NSPasteboardTypeHTML: @"<p>helo <a href=\"x\">docs</a></p>"});
    proofreadClipboard(clipboard);
    NSString *html = [clipboard stringForType:NSPasteboardTypeHTML];
    expect([html isEqualToString:@"<p>hello <a href=\"x\">docs</a></p>"], [NSString stringWithFormat:@"the HTML copy is fixed, got %@", html]);
    expect([[clipboard stringForType:NSPasteboardTypeString] isEqualToString:@"hello docs"], @"the plain copy of HTML is fixed");
    expect([shownOutcome isEqualToString:@"[-helo-]{+hello+} docs"], [NSString stringWithFormat:@"shows what changed in HTML, showed %@", shownOutcome]);
    [clipboard releaseGlobally];
}

static void expectTheClipboardToBeKeptWithoutAFix(void) {
    installProofdRunning(@"cat");
    expectClipboardKept(@{NSPasteboardTypeString: @"nothing to fix"}, @"no changes");
    installProofdRunning(@"cat >/dev/null; exit 86");
    expectClipboardKept(@{NSPasteboardTypeString: @"helo there"}, @"Provider error");
}

static void expectUnsuitableCopiesToStayOnTheMac(void) {
    NSString *sent = [bundledProofdPath() stringByAppendingString:@".sent"];
    installProofdRunning([NSString stringWithFormat:@"touch '%@'; sed s/helo/hello/", sent]);
    expectClipboardKept(@{}, @"No text copied");
    expectClipboardKept(@{NSPasteboardTypeString: @"helo.txt", NSPasteboardTypeFileURL: @"file:///helo.txt"}, @"No text copied");
    expectClipboardKept(@{NSPasteboardTypeString: @"helo", @"org.nspasteboard.ConcealedType": @""}, @"Contains a password");
    expectClipboardKept(@{NSPasteboardTypeString: @" \n"}, @"No text copied");
    expectClipboardKept(@{NSPasteboardTypeString: @"helo", NSPasteboardTypeHTML: @"<a href=x>helo"}, @"Unsupported format");
    expectClipboardKept(@{NSPasteboardTypeString: @"helo", NSPasteboardTypeHTML: @"<b>helo</b>", NSPasteboardTypeRTF: @"{\\rtf1 helo}"},
                        @"Unsupported format");
    for (NSPasteboardType rich in @[NSPasteboardTypeRTF, NSPasteboardTypeRTFD]) {
        expectClipboardKept(@{NSPasteboardTypeString: @"helo", rich: @"{\\rtf1 helo}"}, @"Unsupported format");
    }
    NSPasteboard *unreadable = clipboardWith(@{});
    [unreadable declareTypes:@[NSPasteboardTypeString] owner:nil];
    proofreadClipboard(unreadable);
    expect([shownOutcome isEqualToString:@"Can't read clipboard"], [NSString stringWithFormat:@"a denied read shows %@", shownOutcome]);
    [unreadable releaseGlobally];
    for (NSPasteboardType browserFormat in @[@"com.apple.WebKit.custom-pasteboard-data", @"org.mozilla.custom-clipdata"]) {
        expectClipboardKept(@{NSPasteboardTypeString: @"helo", browserFormat: @"slack/texty"}, @"Unsupported format");
        expectClipboardKept(@{NSPasteboardTypeString: @"helo", NSPasteboardTypeHTML: @"helo", browserFormat: @"x"}, @"Unsupported format");
    }
    expectClipboardKept(@{NSPasteboardTypeString: @"helo", @"org.w3.web-custom-format.map": @"{}"}, @"Unsupported format");
    expectClipboardKept(@{NSPasteboardTypeString: @"helo", NSPasteboardTypeHTML: @"helo", @"org.w3.web-custom-format.map": @"{}"}, @"Unsupported format");
    expectClipboardKept(@{NSPasteboardTypeString: @"helo", @"com.trolltech.anymime.application--x-td-field-tags": @"x"}, @"Unsupported format");
    expectClipboardKept(@{@"com.example.drawing": @"x"}, @"No text copied");
    NSString *longText = [@"" stringByPaddingToLength:kMostCharacters + 1 withString:@"helo " startingAtIndex:0];
    expectClipboardKept(@{NSPasteboardTypeString: longText}, @"Selection too long");
    NSData *privateFormat = encodedChromiumCustomData(@{@"other/app": @"helo"});
    expectClipboardKept(@{NSPasteboardTypeString: @"helo", kChromiumCustomDataType: privateFormat}, @"Unsupported format");
    expectClipboardKept(@{NSPasteboardTypeString: [NSString stringWithFormat:@"helo %C", (unichar)NSAttachmentCharacter]},
                        @"Contains an image or emoji");
    expect(![[NSFileManager defaultManager] fileExistsAtPath:sent], @"proofd never got the text");
}

static void expectTheCardToShowOnlyWhatIsPasted(void) {
    NSString *spaceAfterMention = @"[{\"insert\":\"helo \"},{\"insert\":\"@Ann \",\"attributes\":{\"slackmention\":{\"id\":\"U1\"}}}]";
    installProofdRunning(@"sed 's/helo/hello/; s/ $//'");
    NSPasteboard *clipboard = clipboardWith(slackCopy(spaceAfterMention));
    proofreadClipboard(clipboard);
    expect([shownOutcome isEqualToString:@"[-helo-]{+hello+} @Ann "], [NSString stringWithFormat:@"a space that is put back is no change, showed %@", shownOutcome]);
    [clipboard releaseGlobally];

    installProofdRunning(@"sed 's/ $//'");
    expectClipboardKept(slackCopy(spaceAfterMention), @"no changes");
}

static void expectTheFixToOutliveProofd(void) {
    installProofdRunning(@"sed s/helo/hello/");
    NSPasteboard *clipboard = clipboardWith(@{NSPasteboardTypeString: @"helo docs", NSPasteboardTypeHTML: @"<p>helo docs</p>"});
    proofreadClipboard(clipboard);
    // Blocks this process, so only what is already on the clipboard can be read.
    NSString *command = [NSString stringWithFormat:@"'%@' --read '%@'", [NSBundle mainBundle].executablePath, clipboard.name];
    FILE *reader = popen(command.UTF8String, "r");
    char read[64] = {0};
    fread(read, 1, sizeof read - 1, reader);
    pclose(reader);
    expect(strcmp(read, "<p>hello docs</p>") == 0, [NSString stringWithFormat:@"the fix is on the clipboard at once, got %s", read]);
    [clipboard releaseGlobally];
}

static NSString *leftAfterDoubleCopy(ProofreadService *service, NSPasteboard *clipboard) {
    shownOutcome = nil;
    [service proofreadDoubleCopy];
    return [clipboard stringForType:NSPasteboardTypeString];
}

static void expectADoubleCopyToBeFixedWithoutMovingTheFocus(void) {
    installProofdRunning(@"sed s/helo/hello/");
    __block BOOL focusMoved = NO;
    appUsingTheService.whenActivated = ^{ focusMoved = YES; };
    NSPasteboard *clipboard = clipboardWith(@{NSPasteboardTypeString: @"helo there"});
    ProofreadService *service = [[ProofreadService alloc] initWithClipboard:clipboard];
    NSString *left = leftAfterDoubleCopy(service, clipboard);
    appUsingTheService.whenActivated = nil;
    expect([left isEqualToString:@"hello there"], [NSString stringWithFormat:@"a double copy is fixed, got %@", left]);
    expect([shownOutcome isEqualToString:@"[-helo-]{+hello+} there"], [NSString stringWithFormat:@"a double copy shows %@", shownOutcome]);
    expect(!focusMoved, @"the app in use has the focus already");
    expect(service.changeCountOfRevision == clipboard.changeCount, @"proofd tells its own copy from the user's");
    [clipboard releaseGlobally];
}

static void expectADoubleCopyWithoutTextToShowNothing(void) {
    installProofdRunning(@"sed s/helo/hello/");
    for (NSDictionary *copies in @[@{}, @{@"com.example.drawing": @"x"}, @{NSPasteboardTypeString: @"helo.txt", NSPasteboardTypeFileURL: @"file:///helo.txt"}]) {
        NSPasteboard *clipboard = clipboardWith(copies);
        leftAfterDoubleCopy([[ProofreadService alloc] initWithClipboard:clipboard], clipboard);
        expect(shownOutcome == nil, [NSString stringWithFormat:@"a double copy of %@ showed %@", copies.allKeys, shownOutcome]);
        [clipboard releaseGlobally];
    }
}

static void expectOneDoubleCopyAtATime(void) {
    NSString *runs = [bundledProofdPath() stringByAppendingString:@".runs"];
    installProofdRunning([NSString stringWithFormat:@"echo run >> '%@'; sleep 0.6; sed s/helo/hello/", runs]);
    NSPasteboard *clipboard = clipboardWith(@{NSPasteboardTypeString: @"helo there"});
    ProofreadService *service = [[ProofreadService alloc] initWithClipboard:clipboard];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 5), dispatch_get_main_queue(), ^{
        [service proofreadDoubleCopy];
    });
    leftAfterDoubleCopy(service, clipboard);
    NSString *log = [NSString stringWithContentsOfFile:runs encoding:NSUTF8StringEncoding error:nil];
    expect([log isEqualToString:@"run\n"], [NSString stringWithFormat:@"a second double copy waits its turn, ran %@", log]);

    [clipboard clearContents];
    [clipboard setString:@"helo again" forType:NSPasteboardTypeString];
    expect([leftAfterDoubleCopy(service, clipboard) isEqualToString:@"hello again"], @"the next double copy is fixed too");
    [clipboard releaseGlobally];
}

static void expectNoDoubleCopyDuringASelection(void) {
    NSString *runs = [bundledProofdPath() stringByAppendingString:@".selection-runs"];
    installProofdRunning([NSString stringWithFormat:@"echo run >> '%@'; sleep 0.6; sed s/helo/hello/", runs]);
    NSPasteboard *clipboard = clipboardWith(@{NSPasteboardTypeString: @"helo there"}), *selection = clipboardWith(@{NSPasteboardTypeString: @"helo you"});
    ProofreadService *service = [[ProofreadService alloc] initWithClipboard:clipboard];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 5), dispatch_get_main_queue(), ^{
        [service proofreadDoubleCopy];
    });
    [service proofreadService:selection userData:@"" error:nil];
    NSString *log = [NSString stringWithContentsOfFile:runs encoding:NSUTF8StringEncoding error:nil];
    expect([log isEqualToString:@"run\n"], [NSString stringWithFormat:@"a double copy doesn't hold up the selection, ran %@", log]);
    leftAfterDoubleCopy(service, clipboard);
    expect([[clipboard stringForType:NSPasteboardTypeString] isEqualToString:@"hello there"], @"a double copy works again after the selection");
    [clipboard releaseGlobally];
    [selection releaseGlobally];
}

static void expectANewerCopyToWin(void) {
    installProofdRunning(@"sleep 0.6; sed s/helo/hello/");
    NSPasteboard *clipboard = clipboardWith(@{NSPasteboardTypeString: @"helo there"});
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 5), dispatch_get_main_queue(), ^{
        [clipboard clearContents];
        [clipboard setString:@"copied since" forType:NSPasteboardTypeString];
    });
    proofreadClipboard(clipboard);
    NSString *left = [clipboard stringForType:NSPasteboardTypeString];
    expect([left isEqualToString:@"copied since"], [NSString stringWithFormat:@"a newer copy stays, got %@", left]);
    expect([shownOutcome isEqualToString:@"Clipboard changed"], [NSString stringWithFormat:@"a newer copy shows %@", shownOutcome]);
    [clipboard releaseGlobally];
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc == 3 && strcmp(argv[1], "--read") == 0) {
            printf("%s", [[NSPasteboard pasteboardWithName:@(argv[2])] stringForType:NSPasteboardTypeHTML].UTF8String ?: "");
            return 0;
        }
        takeThePlaceOfTheAppInUse();
        BOOL onlyTimeouts = argc == 3 && strcmp(argv[2], "--timeouts") == 0;
        if (onlyTimeouts) {
            expectAStuckProofdIsStopped();
            expectOutputThatNeverEndsIsAFailure();
            return failures == 0 ? 0 : 1;
        }
        expectServiceAnswersTheMenuItemsOf(@(argv[1]));
        expectAFixIsPasted();
        expectRichTextKeepsItsBoldAndLink();
        expectTextWithNothingToFixIsKept();
        expectAnAttachmentIsKept();
        expectAFailureIsLogged();
        expectCopiedTextToBeFixedOnTheClipboard();
        expectTheAppToGetTheFocusBackBeforeProofreading();
        expectACopiedSlackMessageToKeepItsMention();
        expectACopiedTeamsMessageToKeepItsLink();
        expectTheClipboardToBeKeptWithoutAFix();
        expectUnsuitableCopiesToStayOnTheMac();
        expectTheCardToShowOnlyWhatIsPasted();
        expectTheFixToOutliveProofd();
        expectADoubleCopyToBeFixedWithoutMovingTheFocus();
        expectADoubleCopyWithoutTextToShowNothing();
        expectOneDoubleCopyAtATime();
        expectNoDoubleCopyDuringASelection();
        expectANewerCopyToWin();
        expectAMissingProofdIsAFailure();
        return failures == 0 ? 0 : 1;
    }
}
