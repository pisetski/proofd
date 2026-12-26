#import "ProofreadService.h"
#import "BusyIndicator.h"
#import "PillReason.h"
#import "ProofdProcess.h"
#import "Restyle.h"
#import "Selection.h"
#import "ServiceLog.h"

static const NSTimeInterval kDefaultServicesTimeout = 30;
static const NSTimeInterval kServicesTimeoutMargin = 1;
static NSString *const kAttachmentPillReason = @"Contains an attachment";

static NSTimeInterval servicesTimeoutFromInfoPlist(void) {
    NSArray *services = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"NSServices"];
    id milliseconds = [services.firstObject objectForKey:@"NSTimeout"];
    return milliseconds ? [milliseconds doubleValue] / 1000 : kDefaultServicesTimeout;
}

static double millisecondsSince(NSDate *start) {
    return -[start timeIntervalSinceNow] * 1000;
}

@interface ProofreadFailure : NSObject
@property (readonly) NSString *pillReason;
@property (readonly) NSString *serviceError;
@end

@implementation ProofreadFailure

+ (instancetype)failureWithPillReason:(NSString *)pillReason serviceError:(NSString *)serviceError {
    ProofreadFailure *failure = [[self alloc] init];
    failure->_pillReason = pillReason;
    failure->_serviceError = serviceError;
    return failure;
}

@end

static NSString *revisedByBundledProofd(NSString *text, ProofreadFailure **failure) {
    NSString *proofdPath = [[NSBundle mainBundle] pathForAuxiliaryExecutable:@"proofd"];
    if (!proofdPath) {
        serviceLog(@"proofd binary missing from %@", [[NSBundle mainBundle] bundlePath]);
        *failure = [ProofreadFailure failureWithPillReason:@"Reinstall proofd"
                                       serviceError:@"proofd binary missing from proofd.app; reinstall it"];
        return nil;
    }

    ProofdProcess *proofd = [[ProofdProcess alloc] initWithExecutable:proofdPath];
    NSDate *started = [NSDate date];
    NSDate *deadline = [started dateByAddingTimeInterval:servicesTimeoutFromInfoPlist() - kServicesTimeoutMargin];
    NSError *launchError = nil;
    if (![proofd launchWithInput:text error:&launchError]) {
        serviceLog(@"proofd failed to launch: %@", launchError);
        NSString *serviceError = [NSString stringWithFormat:@"proofd failed to launch: %@", launchError.localizedDescription];
        *failure = [ProofreadFailure failureWithPillReason:@"Reinstall proofd" serviceError:serviceError];
        return nil;
    }

    if (![proofd spinRunLoopUntilExitOr:deadline]) {
        [proofd terminateThenKillAfterGrace];
        serviceLog(@"proofd stopped after %.0fms: the calling app stops waiting at the services timeout",
                   millisecondsSince(started));
        *failure = [ProofreadFailure failureWithPillReason:@"Timed out" serviceError:@"proofd took longer than the services timeout"];
        return nil;
    }
    serviceLog(@"proofd exited %ld after %.0fms", proofd.exitStatus, millisecondsSince(started));

    if (![proofd waitForOutputPipesToCloseBy:deadline]) {
        serviceLog(@"proofd exited but its output pipes stayed open");
        *failure = [ProofreadFailure failureWithPillReason:kGenericFailureReason serviceError:@"proofd output never finished"];
        return nil;
    }

    NSString *errorText = proofd.errorText;
    if (errorText.length > 0) serviceLog(@"proofd stderr:\n%@", errorText);
    if (proofd.exitStatus != 0) {
        NSString *detail = errorText.length > 0 ? errorText : @"unknown error";
        NSString *serviceError = [NSString stringWithFormat:@"proofd failed (exit %ld): %@", proofd.exitStatus, detail];
        *failure = [ProofreadFailure failureWithPillReason:pillReasonForExitStatus(proofd.exitStatus) serviceError:serviceError];
        return nil;
    }

    NSString *revised = proofd.outputText;
    if (!revised) {
        serviceLog(@"Failed to read proofd output");
        *failure = [ProofreadFailure failureWithPillReason:kGenericFailureReason serviceError:@"Failed to read proofd output"];
    }
    return revised;
}

static Selection *selectionOnPasteboard(NSPasteboard *pasteboard) {
    NSData *rtf = [pasteboard dataForType:NSPasteboardTypeRTF];
    NSAttributedString *richCopy = rtf ? [[NSAttributedString alloc] initWithRTF:rtf documentAttributes:nil] : nil;
    Selection *selection = [Selection selectionWithPlainCopy:[pasteboard stringForType:NSPasteboardTypeString]
                                                    richCopy:richCopy];
    if (selection.text.length == 0) return nil;
    serviceLog(@"Got %@ text (%lu chars, %lu list bullets left out)", selection.styledText ? @"rich" : @"plain",
               (unsigned long)selection.text.length, (unsigned long)selection.bulletsLeftOut);
    if (richCopy && !selection.styledText) serviceLog(@"Rich copy differs from the selection; proofreading it as plain text");
    return selection;
}

static NSData *rtfOfRevisionStyledLike(NSAttributedString *styledOriginal, NSString *revised) {
    NSAttributedString *restyled = revisedTextStyledLike(styledOriginal, revised);
    return [restyled RTFFromRange:NSMakeRange(0, restyled.length)
               documentAttributes:@{NSDocumentTypeDocumentAttribute: NSRTFTextDocumentType}];
}

static void writeRevision(NSPasteboard *pasteboard, NSString *revised, NSAttributedString *styledOriginal) {
    NSData *restyledRTF = styledOriginal ? rtfOfRevisionStyledLike(styledOriginal, revised) : nil;
    if (restyledRTF) {
        [pasteboard declareTypes:@[NSPasteboardTypeRTF, NSPasteboardTypeString] owner:nil];
        [pasteboard setData:restyledRTF forType:NSPasteboardTypeRTF];
    } else {
        [pasteboard declareTypes:@[NSPasteboardTypeString] owner:nil];
    }
    [pasteboard setString:revised forType:NSPasteboardTypeString];
}

// Even after an error the app pastes back what is on the pasteboard: its own copy, without images and some styles.
static void keepSelection(NSPasteboard *pasteboard, NSString **error, NSString *reason) {
    [pasteboard clearContents];
    if (error) *error = reason;
}

@implementation ProofreadService

- (void)proofreadService:(NSPasteboard *)pasteboard userData:(NSString *)userData error:(NSString **)error {
    serviceLog(@"Service invoked");

    Selection *selection = selectionOnPasteboard(pasteboard);
    if (!selection) {
        serviceLog(@"No text on pasteboard");
        if (error) *error = @"No text to proofread";
        return;
    }

    CursorBusyIndicator *busyIndicator = [[CursorBusyIndicator alloc] init];
    if (selection.containsAttachment) {
        serviceLog(@"Selection contains an image or file; leaving it as is");
        [busyIndicator finishWithFailure:kAttachmentPillReason];
        keepSelection(pasteboard, error, @"Selection contains an image or file, which proofreading would remove");
        return;
    }
    ProofreadFailure *failure = nil;
    NSString *revised = revisedByBundledProofd(selection.text, &failure);
    if (!revised) {
        [busyIndicator finishWithFailure:failure.pillReason];
        keepSelection(pasteboard, error, failure.serviceError);
        return;
    }
    serviceLog(@"Got result (%lu chars)", (unsigned long)revised.length);
    if ([revised isEqualToString:selection.text]) {
        serviceLog(@"Nothing to fix; leaving the selection as is");
        [busyIndicator finishWithNoChanges];
        keepSelection(pasteboard, error, @"Nothing to fix");
        return;
    }
    [busyIndicator finishWithSuccess];

    writeRevision(pasteboard, revised, selection.styledText);
    serviceLog(@"Wrote result back to pasteboard");
}

@end
