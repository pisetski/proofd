#import "RichMessage.h"
#import "NotesText.h"
#import "Restyle.h"

static NSPasteboardType const kNotesType = @"com.apple.notes.richtext";
static const NSUInteger kSpacesPerIndentInNotes = 4;
static NSString *const kMarker = @"(?:[^\\s\\p{L}\\p{N}]|[\\p{L}\\p{N}]{1,5}[.)])";

@interface RichLine : NSObject
@property (nonatomic) NSRange range;
@property (nonatomic) NSRange plainRange;
@property (nonatomic) BOOL startsItem;
@end
@implementation RichLine
@end

static NSRange matchAtStart(NSString *pattern, NSString *text, NSUInteger start) {
    return [text rangeOfString:pattern options:NSRegularExpressionSearch | NSAnchoredSearch range:NSMakeRange(start, text.length - start)];
}

static NSParagraphStyle *paragraphAt(NSUInteger location, NSAttributedString *rich) {
    return location < rich.length ? [rich attribute:NSParagraphStyleAttributeName atIndex:location effectiveRange:nil] : nil;
}

static BOOL hasParagraph(NSAttributedString *rich, BOOL (^matches)(NSParagraphStyle *paragraph)) {
    __block BOOL found = NO;
    [rich enumerateAttribute:NSParagraphStyleAttributeName inRange:NSMakeRange(0, rich.length) options:0 usingBlock:^(NSParagraphStyle *paragraph, NSRange range, BOOL *stop) {
        if (matches(paragraph)) *stop = found = YES;
    }];
    return found;
}

static BOOL hasList(NSAttributedString *rich) {
    return hasParagraph(rich, ^BOOL(NSParagraphStyle *paragraph) { return paragraph.textLists.count > 0; });
}

static BOOL hasListOrTable(NSAttributedString *rich) {
    return hasList(rich) || hasParagraph(rich, ^BOOL(NSParagraphStyle *paragraph) { return paragraph.textBlocks.count > 0; });
}

// AppKit's RTF names the system font Helvetica Neue, so text without styles goes back plain and the app keeps its font.
static BOOL isWorthKeeping(NSAttributedString *rich) {
    if (rich.length == 0) return NO;
    NSRange first;
    NSDictionary *attributes = [rich attributesAtIndex:0 longestEffectiveRange:&first inRange:NSMakeRange(0, rich.length)];
    NSFontDescriptorSymbolicTraits traits = [attributes[NSFontAttributeName] fontDescriptor].symbolicTraits;
    BOOL isStyled = (traits & (NSFontDescriptorTraitBold | NSFontDescriptorTraitItalic)) || attributes[NSLinkAttributeName]
        || [attributes[NSUnderlineStyleAttributeName] integerValue] || [attributes[NSStrikethroughStyleAttributeName] integerValue];
    return first.length < rich.length || isStyled || hasListOrTable(rich);
}

static NSUInteger lengthOfMarkers(NSString *paragraph, BOOL isListItem) {
    NSString *first = isListItem ? @"[^\\t]+" : kMarker;
    NSRange markers = matchAtStart([NSString stringWithFormat:@"\\t%@\\t(?:\\t%@\\t)?", first, kMarker], paragraph, 0);
    return markers.location == NSNotFound ? 0 : markers.length;
}

static NSString *lastMarkerIn(NSString *markers) {
    NSArray<NSString *> *parts = [markers componentsSeparatedByString:@"\t"];
    return parts[parts.count - 2];
}

static NSTextList *listWithMarker(NSString *marker) {
    NSDictionary<NSString *, NSString *> *formats = @{
        @"•": NSTextListMarkerDisc, @"◦": NSTextListMarkerCircle, @"⁃": NSTextListMarkerHyphen, @"✓": NSTextListMarkerCheck,
    };
    BOOL isNumber = matchAtStart(@"\\d+[.)]", marker, 0).location != NSNotFound;
    NSString *format = isNumber ? [@"{decimal}" stringByAppendingString:[marker substringFromIndex:marker.length - 1]] : formats[marker];
    if (!format) return nil;
    NSTextList *list = [[NSTextList alloc] initWithMarkerFormat:format options:0];
    if (isNumber) list.startingItemNumber = marker.integerValue;
    return list;
}

static NSUInteger listDepthOfLastLine(NSString *plain) {
    NSString *last = [plain componentsSeparatedByString:@"\n"].lastObject;
    return matchAtStart(@" *", last, 0).length / kSpacesPerIndentInNotes + 1;
}

static NSParagraphStyle *styleOfItem(NSString *marker, NSUInteger depth, NSParagraphStyle *paragraph, NSArray<NSParagraphStyle *> *itemsBefore) {
    for (NSParagraphStyle *item in itemsBefore.reverseObjectEnumerator) {
        BOOL isSameList = [[item.textLists.lastObject markerForItemNumber:marker.integerValue] isEqualToString:marker];
        if (item.textLists.count == depth && isSameList) return item;
    }
    NSTextList *list = listWithMarker(marker);
    NSMutableParagraphStyle *item = [paragraph ?: [NSParagraphStyle defaultParagraphStyle] mutableCopy];
    if (list) item.textLists = @[list];
    return item;
}

// Notes writes the last item of a list as text with two markers, of which the second is right.
static NSAttributedString *withOneMarkerPerItem(NSAttributedString *rich, NSString *plain) {
    NSMutableAttributedString *tidy = [rich mutableCopy];
    NSUInteger start = 0;
    NSMutableArray<NSParagraphStyle *> *items = [NSMutableArray array];
    for (NSString *line in [rich.string componentsSeparatedByString:@"\n"]) {
        NSParagraphStyle *paragraph = paragraphAt(start, tidy);
        BOOL isListItem = paragraph.textLists.count > 0;
        NSString *markers = [line substringToIndex:lengthOfMarkers(line, isListItem)];
        NSString *marker = markers.length > 0 ? lastMarkerIn(markers) : nil;
        NSUInteger extra = marker ? markers.length - marker.length - 2 : 0;
        [tidy deleteCharactersInRange:NSMakeRange(start, extra)];
        NSUInteger next = start + line.length - extra + 1;
        if (extra > 0 && !isListItem) {
            paragraph = styleOfItem(marker, listDepthOfLastLine(plain), paragraph, items);
            [tidy addAttribute:NSParagraphStyleAttributeName value:paragraph range:NSMakeRange(start, MIN(next, tidy.length) - start)];
        }
        if (paragraph.textLists.count > 0) [items addObject:paragraph];
        start = next;
    }
    return tidy;
}

static NSArray<RichLine *> *linesOf(NSAttributedString *rich) {
    NSMutableArray<RichLine *> *lines = [NSMutableArray array];
    NSUInteger start = 0;
    for (NSString *paragraph in [rich.string componentsSeparatedByString:@"\n"]) {
        BOOL isListItem = paragraphAt(start, rich).textLists.count > 0;
        NSString *markers = [paragraph substringToIndex:lengthOfMarkers(paragraph, isListItem)];
        start += markers.length;
        // Since macOS 26, the marker of an item is only in its style.
        BOOL startsItem = isListItem || markers.length > 0;
        for (NSString *text in [[paragraph substringFromIndex:markers.length] componentsSeparatedByString:@"\u2028"]) {
            RichLine *line = [[RichLine alloc] init];
            line.range = NSMakeRange(start, text.length);
            line.startsItem = startsItem;
            [lines addObject:line];
            start += text.length + 1;
        }
    }
    return lines;
}

static NSUInteger skipSpaces(NSString *text, NSUInteger start) {
    NSCharacterSet *spaces = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    while (start < text.length && [spaces characterIsMember:[text characterAtIndex:start]]) start++;
    return start;
}

static NSRange rangeOfSameText(NSString *text, NSString *plain, NSUInteger start) {
    start = skipSpaces(plain, start);
    NSUInteger end = start, next = start;
    for (NSUInteger i = skipSpaces(text, 0); i < text.length; i = skipSpaces(text, i + 1)) {
        if (next == plain.length || [plain characterAtIndex:next] != [text characterAtIndex:i]) return NSMakeRange(NSNotFound, 0);
        end = next + 1;
        next = skipSpaces(plain, end);
    }
    return NSMakeRange(start, end - start);
}

static BOOL findLinesInPlainCopy(NSArray<RichLine *> *lines, NSString *text, NSString *plain) {
    NSUInteger end = 0;
    for (RichLine *line in lines) {
        NSString *content = [text substringWithRange:line.range];
        NSRange found = NSMakeRange(NSNotFound, 0);
        if (line.startsItem) {
            NSString *pattern = [NSString stringWithFormat:@"(?:- \\[[ xX]\\]|%@|\\d+)", kMarker];
            NSRange marker = matchAtStart(pattern, plain, skipSpaces(plain, end));
            if (marker.location != NSNotFound) found = rangeOfSameText(content, plain, NSMaxRange(marker));
        }
        if (found.location == NSNotFound) found = rangeOfSameText(content, plain, end);
        if (found.location == NSNotFound) return NO;
        line.plainRange = found;
        end = NSMaxRange(found);
    }
    return skipSpaces(plain, end) == plain.length;
}

static NSString *textOfLines(NSArray<RichLine *> *lines, NSAttributedString *rich) {
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    for (RichLine *line in lines) [texts addObject:[rich.string substringWithRange:line.range]];
    return [texts componentsJoinedByString:@"\n"];
}

static NSAttributedString *withLinesReplaced(NSAttributedString *rich, NSArray<RichLine *> *lines, NSArray<NSString *> *texts) {
    NSMutableAttributedString *revised = [rich mutableCopy];
    [lines enumerateObjectsWithOptions:NSEnumerationReverse usingBlock:^(RichLine *line, NSUInteger i, BOOL *stop) {
        NSAttributedString *text = revisedTextStyledLike([rich attributedSubstringFromRange:line.range], texts[i]);
        [revised replaceCharactersInRange:line.range withAttributedString:text];
    }];
    return revised;
}

@implementation RichMessage {
    NSAttributedString *_styled;
    NSString *_plain;
    NSArray<RichLine *> *_lines;
    NSData *_notesCopy;
    NSAttributedString *_notesText;
}

@synthesize text = _text;

+ (instancetype)messageOnPasteboard:(NSPasteboard *)pasteboard {
    NSData *rtf = [pasteboard dataForType:NSPasteboardTypeRTF];
    NSAttributedString *rich = rtf ? [[NSAttributedString alloc] initWithRTF:rtf documentAttributes:nil] : nil;
    // Notes copies the cells of a table without RTF.
    NSData *rtfd = rtf ? nil : [pasteboard dataForType:NSPasteboardTypeRTFD];
    if (rtfd) rich = [[NSAttributedString alloc] initWithRTFD:rtfd documentAttributes:nil];
    BOOL isAlsoAPicture = [pasteboard availableTypeFromArray:@[NSPasteboardTypeTIFF, NSPasteboardTypePDF]] != nil;
    // The pasteboard makes a plain copy of the RTF when the app wrote none.
    NSString *plain = [pasteboard stringForType:NSPasteboardTypeString];
    if (!rich || !plain || isAlsoAPicture || pasteboard.pasteboardItems.count > 1) return nil;

    RichMessage *message = [[self alloc] init];
    NSAttributedString *styled = withOneMarkerPerItem(rich, plain);
    if (!isWorthKeeping(styled)) {
        message->_text = plain;
        [message readNotesCopyOn:pasteboard];
        return message;
    }
    BOOL onlyRichEndsTheLine = [styled.string hasSuffix:@"\n"] && ![plain hasSuffix:@"\n"];
    if (onlyRichEndsTheLine) styled = [styled attributedSubstringFromRange:NSMakeRange(0, styled.length - 1)];

    message->_styled = styled;
    message->_plain = plain;
    message->_lines = linesOf(styled);
    if (!findLinesInPlainCopy(message->_lines, styled.string, plain)) return nil;
    message->_text = textOfLines(message->_lines, styled);
    [message readNotesCopyOn:pasteboard];
    // Notes reads ticks and bullets wrong from RTF, even from its own.
    BOOL wouldLoseTicks = !message->_notesText && hasList(styled) && [pasteboard.types containsObject:kNotesType];
    return wouldLoseTicks ? nil : message;
}

- (void)readNotesCopyOn:(NSPasteboard *)pasteboard {
    _notesCopy = [pasteboard dataForType:kNotesType];
    NSAttributedString *text = _notesCopy ? textOfNotesCopy(_notesCopy) : nil;
    if ([textOfLines(linesOf(text), text) isEqualToString:_text]) _notesText = text;
}

- (NSString *)originalText {
    return [self textRevisedTo:_text];
}

// Nothing when the reply may have moved text from one line to another.
- (NSArray<NSString *> *)linesRevisedTo:(NSString *)revised {
    __block BOOL keepsLines = YES;
    enumerateDifferences(_text, revised, ^(NSRange was, NSRange is) {
        if ([[self->_text substringWithRange:was] containsString:@"\n"] || [[revised substringWithRange:is] containsString:@"\n"]) keepsLines = NO;
    });
    if (!keepsLines) return nil;
    NSArray<NSString *> *lines = [_text componentsSeparatedByString:@"\n"], *revisedLines = [revised componentsSeparatedByString:@"\n"];
    for (NSUInteger i = 0; i < lines.count; i++) {
        if (lines[i].length == 0 && revisedLines[i].length > 0) return nil;
    }
    return revisedLines;
}

- (NSAttributedString *)styledTextRevisedTo:(NSString *)revised {
    NSArray<NSString *> *texts = [self linesRevisedTo:revised];
    if (!texts) return hasListOrTable(_styled) ? nil : revisedTextStyledLike(_styled, revised);
    return withLinesReplaced(_styled, _lines, texts);
}

- (NSString *)plainCopyRevisedTo:(NSString *)revised {
    NSArray<NSString *> *texts = [self linesRevisedTo:revised];
    if (!texts) return nil;
    NSMutableString *plain = [_plain mutableCopy];
    for (NSUInteger i = _lines.count; i-- > 0;) {
        RichLine *line = _lines[i];
        if ([texts[i] isEqualToString:[_styled.string substringWithRange:line.range]]) continue;
        [plain replaceCharactersInRange:line.plainRange withString:[texts[i] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]];
    }
    return plain;
}

- (NSData *)notesCopyRevisedTo:(NSString *)revised {
    NSArray<NSString *> *texts = [self linesRevisedTo:revised];
    return notesCopyWithText(_notesCopy, texts ? withLinesReplaced(_notesText, linesOf(_notesText), texts) : revisedTextStyledLike(_notesText, revised));
}

- (NSString *)textRevisedTo:(NSString *)revised {
    if (!_styled) return revised;
    NSData *rtf = [self pasteboardDataRevisedTo:revised][NSPasteboardTypeRTF];
    // Writing RTF can add bullets, so only reading it again tells what is pasted.
    return rtf ? [[NSAttributedString alloc] initWithRTF:rtf documentAttributes:nil].string : nil;
}

- (NSDictionary<NSPasteboardType, NSData *> *)pasteboardDataRevisedTo:(NSString *)revised {
    NSMutableDictionary<NSPasteboardType, NSData *> *copies = [NSMutableDictionary dictionary];
    NSString *plain = revised;
    if (_styled) {
        NSAttributedString *restyled = [self styledTextRevisedTo:revised];
        NSData *rtf = restyled ? rtfOf(restyled) : nil;
        if (!rtf) return nil;
        copies[NSPasteboardTypeRTF] = rtf;
        plain = [self plainCopyRevisedTo:revised] ?: [[NSAttributedString alloc] initWithRTF:rtf documentAttributes:nil].string;
    }
    if (_notesText) copies[kNotesType] = [self notesCopyRevisedTo:revised];
    copies[NSPasteboardTypeString] = [plain dataUsingEncoding:NSUTF8StringEncoding];
    return copies;
}

@end
