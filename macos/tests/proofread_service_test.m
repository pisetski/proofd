#import "../BusyIndicator.h"
#import "../ProofreadService.h"
#import "../ServiceLog.h"

static int failures = 0;

static void expect(BOOL ok, NSString *what) {
    if (ok) return;
    failures++;
    fprintf(stderr, "FAIL %s\n", what.UTF8String);
}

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

static void expectServiceAnswersTheMenuItemOf(NSString *infoPlistPath) {
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:infoPlistPath];
    NSString *message = info[@"NSServices"][0][@"NSMessage"];
    expect(message.length > 0, @"Info.plist names no NSMessage");
    SEL selector = NSSelectorFromString([message stringByAppendingString:@":userData:error:"]);
    expect([ProofreadService instancesRespondToSelector:selector],
           [NSString stringWithFormat:@"the service has no method for the NSMessage %@", message]);
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        expectServiceAnswersTheMenuItemOf(@(argv[1]));

        unsetenv("RUST_LOG");
        installProofdRunning(@"[ -z \"$RUST_LOG\" ] || echo \"logging at $RUST_LOG\" >&2; sed s/helo/hello/");
        NSString *error = nil;
        NSString *left = textLeftToPasteAfterProofreading(@"helo there", &error);
        expect([left isEqualToString:@"hello there"], [NSString stringWithFormat:@"a fix is pasted, got %@", left]);
        expect(error == nil, @"a fix is not an error");
        expect([shownOutcome isEqualToString:@"checkmark"], [NSString stringWithFormat:@"a fix shows a checkmark, got %@", shownOutcome]);
        expectNothingLogged(@"a fix");

        expectSelectionKept(@"nothing to fix", @"no changes");
        expectNothingLogged(@"no changes");
        expectSelectionKept([NSString stringWithFormat:@"helo %C", (unichar)NSAttachmentCharacter], @"Contains an attachment");
        expectNothingLogged(@"an attachment");

        installProofdRunning(@"cat >/dev/null; echo 'proofd: provider error: provider failed: boom' >&2; exit 86");
        expectSelectionKept(@"helo there", @"Provider error");
        expect([logged containsString:@"exited 86"] && [logged containsString:@"provider failed: boom"],
               [NSString stringWithFormat:@"a failure logs its status and reason, got %@", logged]);

        if (failures == 0) printf("ok\n");
        return failures == 0 ? 0 : 1;
    }
}
