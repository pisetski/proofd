#import "ProofreadService.h"
#import "BusyIndicator.h"
#import "ChromiumCustomData.h"
#import "PillReason.h"
#import "HtmlMessage.h"
#import "ProofdProcess.h"
#import "Restyle.h"
#import "RichMessage.h"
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

static void writeRevision(NSPasteboard *pasteboard, NSString *revised, NSAttributedString *styledOriginal) {
    NSData *restyledRTF = styledOriginal ? rtfOf(revisedTextStyledLike(styledOriginal, revised)) : nil;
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
    NSString *pattern = @"^(?!(public|com\\.apple(?!\\.iWork)|dyn|org\\.chromium|org\\.nspasteboard)\\.)[^ ]+\\.";
    for (NSPasteboardType type in clipboard.types) {
        if ([type rangeOfString:pattern options:NSRegularExpressionSearch].location != NSNotFound) return YES;
    }
    return NO;
}

// macOS brings proofd to the front for a service that returns nothing, so ⌘V would miss the app in use.
static void giveFocusBack(void) {
    [[[NSWorkspace sharedWorkspace] menuBarOwningApplication] activateWithOptions:0];
}

static BOOL rtfHasTag(NSString *tag, NSPasteboard *clipboard) {
    NSData *rtf = [clipboard dataForType:NSPasteboardTypeRTF] ?: [NSData data];
    NSString *source = [[NSString alloc] initWithData:rtf encoding:NSISOLatin1StringEncoding];
    // In text, a backslash is written twice.
    NSString *pattern = [NSString stringWithFormat:@"(?<!\\\\)\\\\(%@)(?![a-z])", tag];
    return [source rangeOfString:pattern options:NSRegularExpressionSearch].location != NSNotFound;
}

// Reading RTF skips the pictures in it without a word.
static BOOL rtfHoldsAPicture(NSPasteboard *clipboard) {
    return rtfHasTag(@"pict|object", clipboard);
}

// It skips these too, and keeps only the result of a field that isn't a link.
static BOOL rtfHoldsMoreThanText(NSPasteboard *clipboard) {
    NSString *fieldOtherThanALink = @"fldinst(?!([\\s{}]|\\\\[a-z]+-?\\d*)*HYPERLINK)";
    return rtfHasTag([@"footnote|annotation|bkmkstart|shp|shpgrp|do|" stringByAppendingString:fieldOtherThanALink], clipboard);
}

// The RTF that apps write next to an image leaves the image out, so only the RTFD tells there is one.
static BOOL rtfLeavesOutAnAttachment(NSPasteboard *clipboard) {
    NSData *rtfd = [clipboard dataForType:NSPasteboardTypeRTFD];
    if (!rtfd) return NO;
    NSAttributedString *rich = [[NSAttributedString alloc] initWithRTFD:rtfd documentAttributes:nil];
    if (!rich) return holdsAnyOf(@[NSPasteboardTypeRTF], clipboard);
    return [rich containsAttachmentsInRange:NSMakeRange(0, rich.length)];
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
    BOOL _isProofreading;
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
    BOOL wasProofreading = _isProofreading;
    _isProofreading = YES;
    [self proofreadSelectionOn:pasteboard error:error];
    _isProofreading = wasProofreading;
}

- (void)proofreadSelectionOn:(NSPasteboard *)pasteboard error:(NSString **)error {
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
    NSString *serviceError = [self proofreadClipboard];
    if (error && serviceError) *error = serviceError;
}

- (void)proofreadDoubleCopy {
    NSArray<NSPasteboardType> *types = _clipboard.types;
    BOOL holdsText = [types containsObject:NSPasteboardTypeString] && ![types containsObject:NSPasteboardTypeFileURL];
    if (holdsText && !_isProofreading) [self proofreadClipboard];
}

- (NSString *)proofreadClipboard {
    BOOL wasProofreading = _isProofreading;
    _isProofreading = YES;
    CursorBusyIndicator *busyIndicator = [[CursorBusyIndicator alloc] init];
    ProofreadFailure *failure = nil;
    NSArray<Stretch *> *review = nil;
    NSDictionary<NSPasteboardType, NSData *> *fixed = [self fixedClipboardWithReview:&review orFailure:&failure];
    _isProofreading = wasProofreading;
    if (fixed) {
        [_clipboard clearContents];
        [fixed enumerateKeysAndObjectsUsingBlock:^(NSPasteboardType type, NSData *data, BOOL *stop) {
            [self->_clipboard setData:data forType:type];
        }];
        _changeCountOfRevision = _clipboard.changeCount;
        [busyIndicator finishWithReview:review];
        return nil;
    }
    if (failure) [busyIndicator finishWithFailure:failure.pillReason];
    else [busyIndicator finishWithNoChanges];
    return failure ? failure.serviceError : @"Nothing to fix";
}

- (NSDictionary<NSPasteboardType, NSData *> *)fixedClipboardWithReview:(NSArray<Stretch *> **)review
                                                             orFailure:(ProofreadFailure **)failure {
    NSInteger copied = _clipboard.changeCount;
    if ((*failure = refusalToRead(_clipboard))) return nil;

    // Apps that write RTF also read it, and with the other formats gone they paste it. Slack and Teams write none.
    BOOL isRich = holdsAnyOf(@[NSPasteboardTypeRTF, NSPasteboardTypeRTFD], _clipboard);
    BOOL isUnsupported = isRich || holdsAnyOf(@[kSafariCustomDataType, kFirefoxCustomDataType, kWebCustomFormatsType], _clipboard);
    Selection *copiedText = [Selection selectionWithPlainCopy:[_clipboard stringForType:NSPasteboardTypeString] richCopy:nil];
    BOOL holdsAPicture = isRich && (copiedText.containsAttachment || rtfHoldsAPicture(_clipboard) || rtfLeavesOutAnAttachment(_clipboard));
    id<CopiedMessage> message = isRich ? [RichMessage messageOnPasteboard:_clipboard] : isUnsupported ? nil : copiedMessageOn(_clipboard);
    BOOL holdsText = [_clipboard.types containsObject:NSPasteboardTypeString];
    BOOL holdsAnotherFormat = holdsText && holdsAnotherAppsFormat(_clipboard);
    BOOL holdsMore = holdsAnyOf(@[NSPasteboardTypeHTML, kChromiumCustomDataType], _clipboard) || holdsAnotherFormat;
    if (!holdsAPicture && ((isRich && (holdsAnotherFormat || rtfHoldsMoreThanText(_clipboard))) || (!message && (isUnsupported || holdsMore)))) {
        serviceLog(@"Unsupported clipboard format: %@", [_clipboard.types componentsJoinedByString:@", "]);
        *failure = [ProofreadFailure failureWithPillReason:@"Unsupported format" serviceError:@"proofd can't keep the formatting"];
        return nil;
    }
    if (holdsAPicture || (!message && copiedText.containsAttachment)) {
        *failure = [ProofreadFailure failureWithPillReason:kAttachmentPillReason serviceError:@"The clipboard holds an image"];
        return nil;
    }
    NSString *text = message ? message.text : copiedText.text;
    if ([text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length == 0) {
        *failure = [ProofreadFailure failureWithPillReason:@"No text copied" serviceError:@"No text to proofread"];
        return nil;
    }

    if (text.length > kMostCharacters) {
        *failure = [ProofreadFailure failureWithPillReason:pillReasonForExitStatus(81) serviceError:@"The clipboard holds too much text"];
        return nil;
    }

    NSString *reply = revisedByBundledProofd(text, failure);
    if (!reply) return nil;
    NSString *revised = message ? [message textRevisedTo:reply] : reply;
    if (!revised) {
        serviceLog(@"The reply changed a link, a mention, an emoji, or code");
        *failure = [ProofreadFailure failureWithPillReason:@"Unexpected reply" serviceError:@"The reply changed more than text"];
        return nil;
    }
    NSString *original = message ? message.originalText : text;
    if ([revised isEqualToString:original]) return nil;
    if (_clipboard.changeCount != copied) {
        *failure = [ProofreadFailure failureWithPillReason:@"Clipboard changed" serviceError:@"Something else was copied"];
        return nil;
    }
    *review = stretchesBetween(original, revised);
    return message ? [message pasteboardDataRevisedTo:reply]
                   : @{NSPasteboardTypeString: [revised dataUsingEncoding:NSUTF8StringEncoding]};
}

@end
