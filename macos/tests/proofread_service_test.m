#import "../BusyIndicator.h"
#import "../ProofreadService.h"
#import "../ServiceLog.h"
#import "Expect.h"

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
@end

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

static void expectServiceAnswersTheMenuItemOf(NSString *infoPlistPath) {
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:infoPlistPath];
    NSString *message = info[@"NSServices"][0][@"NSMessage"];
    expect(message.length > 0, @"Info.plist names no NSMessage");
    SEL selector = NSSelectorFromString([message stringByAppendingString:@":userData:error:"]);
    expect([ProofreadService instancesRespondToSelector:selector],
           [NSString stringWithFormat:@"the service has no method for the NSMessage %@", message]);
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
    expectSelectionKept([NSString stringWithFormat:@"helo %C", (unichar)NSAttachmentCharacter], @"Contains an attachment");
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

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        BOOL onlyTimeouts = argc == 3 && strcmp(argv[2], "--timeouts") == 0;
        if (onlyTimeouts) {
            expectAStuckProofdIsStopped();
            expectOutputThatNeverEndsIsAFailure();
            return failures == 0 ? 0 : 1;
        }
        expectServiceAnswersTheMenuItemOf(@(argv[1]));
        expectAFixIsPasted();
        expectRichTextKeepsItsBoldAndLink();
        expectTextWithNothingToFixIsKept();
        expectAnAttachmentIsKept();
        expectAFailureIsLogged();
        expectAMissingProofdIsAFailure();
        return failures == 0 ? 0 : 1;
    }
}
