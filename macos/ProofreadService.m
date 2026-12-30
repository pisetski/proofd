#import "ProofreadService.h"
#import "BusyIndicator.h"
#import "ChromiumCustomData.h"
#import "PillReason.h"
#import "HtmlMessage.h"
#import "ProofdProcess.h"
#import "RichMessage.h"
#import "ServiceLog.h"
#import "SlackMessage.h"

static NSPasteboardType const kSafariCustomDataType = @"com.apple.WebKit.custom-pasteboard-data";
static NSPasteboardType const kFirefoxCustomDataType = @"org.mozilla.custom-clipdata";
static NSPasteboardType const kWebCustomFormatsType = @"org.w3.web-custom-format.map";
// The convention password managers follow: https://nspasteboard.org
static NSPasteboardType const kConcealedType = @"org.nspasteboard.ConcealedType";

static const NSTimeInterval kLongestRun = 30;

static double millisecondsSince(NSDate *start) {
    return -[start timeIntervalSinceNow] * 1000;
}

static NSString *revisedByBundledProofd(NSString *text, NSTimeInterval longestRun, NSString **failure) {
    NSString *proofdPath = [[NSBundle mainBundle] pathForAuxiliaryExecutable:@"proofd"];
    if (!proofdPath) {
        serviceLog(@"proofd binary missing from %@", [[NSBundle mainBundle] bundlePath]);
        *failure = @"Reinstall proofd";
        return nil;
    }

    ProofdProcess *proofd = [[ProofdProcess alloc] initWithExecutable:proofdPath];
    NSDate *started = [NSDate date];
    NSDate *deadline = [started dateByAddingTimeInterval:longestRun];
    NSError *launchError = nil;
    if (![proofd launchWithInput:text error:&launchError]) {
        serviceLog(@"proofd failed to launch: %@", launchError);
        *failure = @"Reinstall proofd";
        return nil;
    }

    if (![proofd spinRunLoopUntilExitOr:deadline]) {
        [proofd terminateThenKillAfterGrace];
        serviceLog(@"proofd took too long and was stopped after %.0fms", millisecondsSince(started));
        *failure = @"Timed out";
        return nil;
    }
    if (proofd.exitStatus != 0) serviceLog(@"proofd exited %ld after %.0fms", proofd.exitStatus, millisecondsSince(started));

    if (![proofd waitForOutputPipesToCloseBy:deadline]) {
        serviceLog(@"proofd exited but its output pipes stayed open");
        *failure = kGenericFailureReason;
        return nil;
    }

    NSString *errorText = proofd.errorText;
    if (errorText.length > 0) serviceLog(@"proofd stderr:\n%@", errorText);
    if (proofd.exitStatus != 0) {
        *failure = pillReasonForExitStatus(proofd.exitStatus);
        return nil;
    }

    NSString *revised = proofd.outputText;
    if (!revised) {
        serviceLog(@"Failed to read proofd output");
        *failure = kGenericFailureReason;
    }
    return revised;
}

static BOOL holdsAnyOf(NSArray<NSPasteboardType> *types, NSPasteboard *clipboard) {
    return [clipboard availableTypeFromArray:types] != nil;
}

static BOOL marksAnAttachment(NSString *text) {
    return [text containsString:[NSString stringWithFormat:@"%C", (unichar)NSAttachmentCharacter]];
}

static BOOL holdsAnotherAppsFormat(NSPasteboard *clipboard) {
    NSString *pattern = @"^(?!(public|com\\.apple(?!\\.iWork)|dyn|org\\.chromium|org\\.nspasteboard)\\.)[^ ]+\\.";
    for (NSPasteboardType type in clipboard.types) {
        if ([type rangeOfString:pattern options:NSRegularExpressionSearch].location != NSNotFound) return YES;
    }
    return NO;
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

static NSString *refusalToRead(NSPasteboard *clipboard) {
    if ([clipboard.types containsObject:kConcealedType]) return @"Contains a password";
    // macOS 15.4 and later can let an app see what types were copied but not read them.
    if (![clipboard dataForType:NSPasteboardTypeString]) return @"Can't read clipboard";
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
    _longestRun = kLongestRun;
    return self;
}

- (void)proofreadDoubleCopy {
    NSArray<NSPasteboardType> *types = _clipboard.types;
    BOOL holdsText = [types containsObject:NSPasteboardTypeString] && ![types containsObject:NSPasteboardTypeFileURL];
    if (!holdsText || _isProofreading) return;

    _isProofreading = YES;
    CursorBusyIndicator *busyIndicator = [[CursorBusyIndicator alloc] init];
    NSString *failure = nil;
    NSArray<Stretch *> *review = nil;
    NSDictionary<NSPasteboardType, NSData *> *fixed = [self fixedClipboardWithReview:&review orFailure:&failure];
    _isProofreading = NO;
    if (fixed) {
        [_clipboard clearContents];
        [fixed enumerateKeysAndObjectsUsingBlock:^(NSPasteboardType type, NSData *data, BOOL *stop) {
            [self->_clipboard setData:data forType:type];
        }];
        _changeCountOfRevision = _clipboard.changeCount;
        [busyIndicator finishWithReview:review];
    } else if (failure) {
        [busyIndicator finishWithFailure:failure];
    } else {
        [busyIndicator finishWithNoChanges];
    }
}

- (NSDictionary<NSPasteboardType, NSData *> *)fixedClipboardWithReview:(NSArray<Stretch *> **)review
                                                             orFailure:(NSString **)failure {
    NSInteger copied = _clipboard.changeCount;
    if ((*failure = refusalToRead(_clipboard))) return nil;

    // Apps that write RTF also read it, and with the other formats gone they paste it. Slack and Teams write none.
    BOOL isRich = holdsAnyOf(@[NSPasteboardTypeRTF, NSPasteboardTypeRTFD], _clipboard);
    BOOL isUnsupported = isRich || holdsAnyOf(@[kSafariCustomDataType, kFirefoxCustomDataType, kWebCustomFormatsType], _clipboard);
    NSString *plain = [_clipboard stringForType:NSPasteboardTypeString];
    BOOL holdsAPicture = isRich && (marksAnAttachment(plain) || rtfHoldsAPicture(_clipboard) || rtfLeavesOutAnAttachment(_clipboard));
    id<CopiedMessage> message = isRich ? [RichMessage messageOnPasteboard:_clipboard] : isUnsupported ? nil : copiedMessageOn(_clipboard);
    BOOL holdsAnotherFormat = holdsAnotherAppsFormat(_clipboard);
    BOOL holdsMore = holdsAnyOf(@[NSPasteboardTypeHTML, kChromiumCustomDataType], _clipboard) || holdsAnotherFormat;
    if (!holdsAPicture && ((isRich && (holdsAnotherFormat || rtfHoldsMoreThanText(_clipboard))) || (!message && (isUnsupported || holdsMore)))) {
        serviceLog(@"Unsupported clipboard format: %@", [_clipboard.types componentsJoinedByString:@", "]);
        *failure = @"Unsupported format";
        return nil;
    }
    if (holdsAPicture || (!message && marksAnAttachment(plain))) {
        *failure = @"Contains an image or emoji";
        return nil;
    }
    NSString *text = message ? message.text : plain;
    if ([text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length == 0) {
        *failure = @"No text copied";
        return nil;
    }

    if (text.length > kMostCharacters) {
        *failure = pillReasonForExitStatus(81);
        return nil;
    }

    NSString *reply = revisedByBundledProofd(text, _longestRun, failure);
    if (!reply) return nil;
    NSString *revised = message ? [message textRevisedTo:reply] : reply;
    if (!revised) {
        serviceLog(@"The reply changed a link, a mention, an emoji, or code");
        *failure = @"Unexpected reply";
        return nil;
    }
    NSString *original = message ? message.originalText : text;
    if ([revised isEqualToString:original]) return nil;
    if (_clipboard.changeCount != copied) {
        *failure = @"Clipboard changed";
        return nil;
    }
    *review = stretchesBetween(original, revised);
    return message ? [message pasteboardDataRevisedTo:reply]
                   : @{NSPasteboardTypeString: [revised dataUsingEncoding:NSUTF8StringEncoding]};
}

@end
