#import "ProofreadService.h"
#import "BusyIndicator.h"
#import "ChromiumCustomData.h"
#import "PillReason.h"
#import "HtmlMessage.h"
#import "ProofdProcess.h"
#import "Restyle.h"
#import "Selection.h"
#import "ServiceLog.h"
#import "SlackMessage.h"

static const NSTimeInterval kDefaultServicesTimeout = 30;
static const NSTimeInterval kServicesTimeoutMargin = 1;
static NSString *const kAttachmentPillReason = @"Contains an image or emoji";
static NSPasteboardType const kSafariCustomDataType = @"com.apple.WebKit.custom-pasteboard-data";
static NSPasteboardType const kFirefoxCustomDataType = @"org.mozilla.custom-clipdata";
static NSPasteboardType const kWebCustomFormatsType = @"org.w3.web-custom-format.map";
// The convention password managers follow: https://nspasteboard.org
static NSPasteboardType const kConcealedType = @"org.nspasteboard.ConcealedType";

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
    if (proofd.exitStatus != 0) serviceLog(@"proofd exited %ld after %.0fms", proofd.exitStatus, millisecondsSince(started));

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
    return selection.text.length > 0 ? selection : nil;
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

static BOOL holdsAnyOf(NSArray<NSPasteboardType> *types, NSPasteboard *clipboard) {
    return [clipboard availableTypeFromArray:types] != nil;
}

static BOOL holdsAnotherAppsFormat(NSPasteboard *clipboard) {
    NSString *pattern = @"^(?!(public|com\\.apple|dyn|org\\.chromium|org\\.nspasteboard)\\.)[^ ]+\\.";
    for (NSPasteboardType type in clipboard.types) {
        if ([type rangeOfString:pattern options:NSRegularExpressionSearch].location != NSNotFound) return YES;
    }
    return NO;
}

// macOS brings proofd to the front for a service that returns nothing, so ⌘V would miss the app in use.
static void giveFocusBack(void) {
    [[[NSWorkspace sharedWorkspace] menuBarOwningApplication] activateWithOptions:0];
}

static id<CopiedMessage> copiedMessageOn(NSPasteboard *clipboard) {
    return [SlackMessage messageOnPasteboard:clipboard] ?: [HtmlMessage messageOnPasteboard:clipboard];
}

static ProofreadFailure *refusalToRead(NSPasteboard *clipboard) {
    if ([clipboard.types containsObject:kConcealedType]) {
        return [ProofreadFailure failureWithPillReason:@"Contains a password"
                                          serviceError:@"The clipboard holds text its app marked as secret"];
    }
    if ([clipboard.types containsObject:NSPasteboardTypeFileURL]) {
        return [ProofreadFailure failureWithPillReason:@"No text copied" serviceError:@"The clipboard holds a file"];
    }
    // macOS 15.4 and later can let an app see what types were copied but not read them.
    if ([clipboard.types containsObject:NSPasteboardTypeString] && ![clipboard dataForType:NSPasteboardTypeString]) {
        return [ProofreadFailure failureWithPillReason:@"Can't read clipboard" serviceError:@"macOS denied access to the clipboard"];
    }
    return nil;
}

@implementation ProofreadService {
    NSPasteboard *_clipboard;
}

- (instancetype)init {
    return [self initWithClipboard:[NSPasteboard generalPasteboard]];
}

- (instancetype)initWithClipboard:(NSPasteboard *)clipboard {
    if (!(self = [super init])) return nil;
    _clipboard = clipboard;
    return self;
}

- (void)proofreadService:(NSPasteboard *)pasteboard userData:(NSString *)userData error:(NSString **)error {
    Selection *selection = selectionOnPasteboard(pasteboard);
    if (!selection) {
        serviceLog(@"No text on pasteboard");
        if (error) *error = @"No text to proofread";
        return;
    }

    CursorBusyIndicator *busyIndicator = [[CursorBusyIndicator alloc] init];
    if (selection.containsAttachment) {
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
    if ([revised isEqualToString:selection.text]) {
        [busyIndicator finishWithNoChanges];
        keepSelection(pasteboard, error, @"Nothing to fix");
        return;
    }
    [busyIndicator finishWithSuccess];

    writeRevision(pasteboard, revised, selection.styledText);
}

- (void)proofreadClipboardService:(NSPasteboard *)pasteboard userData:(NSString *)userData error:(NSString **)error {
    giveFocusBack();
    CursorBusyIndicator *busyIndicator = [[CursorBusyIndicator alloc] init];
    ProofreadFailure *failure = nil;
    if ([self fixClipboardOrFail:&failure]) {
        [busyIndicator finishWithPasteReminder];
        return;
    }
    if (failure) [busyIndicator finishWithFailure:failure.pillReason];
    else [busyIndicator finishWithNoChanges];
    if (error) *error = failure ? failure.serviceError : @"Nothing to fix";
}

- (BOOL)fixClipboardOrFail:(ProofreadFailure **)failure {
    NSInteger copied = _clipboard.changeCount;
    if ((*failure = refusalToRead(_clipboard))) return NO;

    BOOL isUnsupported = holdsAnyOf(@[NSPasteboardTypeRTF, NSPasteboardTypeRTFD, kSafariCustomDataType, kFirefoxCustomDataType, kWebCustomFormatsType], _clipboard);
    id<CopiedMessage> message = isUnsupported ? nil : copiedMessageOn(_clipboard);
    BOOL holdsText = [_clipboard.types containsObject:NSPasteboardTypeString];
    BOOL holdsMore = holdsAnyOf(@[NSPasteboardTypeHTML, kChromiumCustomDataType], _clipboard) || (holdsText && holdsAnotherAppsFormat(_clipboard));
    if (!message && (isUnsupported || holdsMore)) {
        serviceLog(@"Unsupported clipboard format: %@", [_clipboard.types componentsJoinedByString:@", "]);
        *failure = [ProofreadFailure failureWithPillReason:@"Unsupported format" serviceError:@"proofd can't keep the formatting"];
        return NO;
    }
    Selection *copiedText = [Selection selectionWithPlainCopy:[_clipboard stringForType:NSPasteboardTypeString] richCopy:nil];
    if (!message && copiedText.containsAttachment) {
        *failure = [ProofreadFailure failureWithPillReason:kAttachmentPillReason serviceError:@"The clipboard holds an image"];
        return NO;
    }
    NSString *text = message ? message.text : copiedText.text;
    if ([text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length == 0) {
        *failure = [ProofreadFailure failureWithPillReason:@"No text copied" serviceError:@"No text to proofread"];
        return NO;
    }

    if (text.length > kMostCharacters) {
        *failure = [ProofreadFailure failureWithPillReason:pillReasonForExitStatus(81) serviceError:@"The clipboard holds too much text"];
        return NO;
    }

    NSString *revised = revisedByBundledProofd(text, failure);
    if (!revised || [revised isEqualToString:text]) return NO;
    NSDictionary<NSPasteboardType, NSData *> *messageData = [message pasteboardDataRevisedTo:revised];
    if (message && !messageData) {
        serviceLog(@"The reply changed a link, a mention, an emoji, or code");
        *failure = [ProofreadFailure failureWithPillReason:@"Unexpected reply" serviceError:@"The reply changed more than text"];
        return NO;
    }
    if (_clipboard.changeCount != copied) {
        *failure = [ProofreadFailure failureWithPillReason:@"Clipboard changed" serviceError:@"Something else was copied"];
        return NO;
    }
    if (messageData) {
        [_clipboard clearContents];
        [messageData enumerateKeysAndObjectsUsingBlock:^(NSPasteboardType type, NSData *data, BOOL *stop) {
            [self->_clipboard setData:data forType:type];
        }];
    } else {
        writeRevision(_clipboard, revised, nil);
    }
    return YES;
}

@end
