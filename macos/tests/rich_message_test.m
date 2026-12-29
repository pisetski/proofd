#import "../RichMessage.h"
#import "Expect.h"

static NSPasteboardType const kNotes = @"com.apple.notes.richtext";

static NSDictionary *regular(void) {
    return @{NSFontAttributeName: [NSFont fontWithName:@"Helvetica" size:12]};
}

static NSMutableAttributedString *styled(NSString *text, NSString *bold) {
    NSMutableAttributedString *rich = [[NSMutableAttributedString alloc] initWithString:text attributes:regular()];
    if (bold) [rich addAttribute:NSFontAttributeName value:[NSFont fontWithName:@"Helvetica-Bold" size:12] range:[text rangeOfString:bold]];
    return rich;
}

static NSMutableAttributedString *list(NSString *text, NSString *bold, NSString *markerFormat, NSInteger firstNumber) {
    NSMutableAttributedString *rich = styled(text, bold);
    NSTextList *list = [[NSTextList alloc] initWithMarkerFormat:markerFormat options:0];
    list.startingItemNumber = firstNumber;
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.textLists = @[list];
    [rich addAttribute:NSParagraphStyleAttributeName value:paragraph range:NSMakeRange(0, rich.length)];
    return rich;
}

static NSAttributedString *table(NSArray<NSString *> *cells) {
    NSTextTable *table = [[NSTextTable alloc] init];
    table.numberOfColumns = 2;
    NSMutableAttributedString *rich = [[NSMutableAttributedString alloc] init];
    [cells enumerateObjectsUsingBlock:^(NSString *cell, NSUInteger i, BOOL *stop) {
        NSMutableAttributedString *text = styled([cell stringByAppendingString:@"\n"], nil);
        NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
        paragraph.textBlocks = @[[[NSTextTableBlock alloc] initWithTable:table startingRow:(NSInteger)i / 2 rowSpan:1 startingColumn:(NSInteger)i % 2 columnSpan:1]];
        [text addAttribute:NSParagraphStyleAttributeName value:paragraph range:NSMakeRange(0, text.length)];
        [rich appendAttributedString:text];
    }];
    return rich;
}

static NSData *rtfOfCopy(NSAttributedString *rich) {
    return [rich RTFFromRange:NSMakeRange(0, rich.length) documentAttributes:@{NSDocumentTypeDocumentAttribute: NSRTFTextDocumentType}];
}

static RichMessage *messageOf(NSDictionary<NSPasteboardType, NSData *> *copies) {
    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithUniqueName];
    [pasteboard clearContents];
    for (NSPasteboardType type in copies) [pasteboard setData:copies[type] forType:type];
    RichMessage *message = [RichMessage messageOnPasteboard:pasteboard];
    [pasteboard releaseGlobally];
    return message;
}

static RichMessage *copied(NSString *plain, NSAttributedString *rich) {
    return messageOf(@{NSPasteboardTypeString: [plain dataUsingEncoding:NSUTF8StringEncoding], NSPasteboardTypeRTF: rtfOfCopy(rich)});
}

static NSAttributedString *pastedIntoATextView(NSDictionary<NSPasteboardType, NSData *> *copies) {
    NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithUniqueName];
    [pasteboard declareTypes:copies.allKeys owner:nil];
    for (NSPasteboardType type in copies) [pasteboard setData:copies[type] forType:type];
    [view readSelectionFromPasteboard:pasteboard];
    [pasteboard releaseGlobally];
    return [view.textStorage copy];
}

// Since macOS 26, reading a list leaves its markers out of the text.
static NSString *asRead(NSString *listItems) {
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.textLists = @[[[NSTextList alloc] initWithMarkerFormat:NSTextListMarkerDisc options:0]];
    NSAttributedString *item = [[NSAttributedString alloc] initWithString:@"\t•\titem" attributes:@{NSParagraphStyleAttributeName: paragraph}];
    BOOL leavesMarkersOut = [[[NSAttributedString alloc] initWithRTF:rtfOfCopy(item) documentAttributes:nil].string isEqualToString:@"item"];
    if (!leavesMarkersOut) return listItems;
    return [listItems stringByReplacingOccurrencesOfString:@"(?m)^\t[^\t\n]+\t" withString:@"" options:NSRegularExpressionSearch range:NSMakeRange(0, listItems.length)];
}

static NSString *visible(NSString *text) {
    return [[text ?: @"(nothing)" stringByReplacingOccurrencesOfString:@"\n" withString:@"\\n"] stringByReplacingOccurrencesOfString:@"\t" withString:@"\\t"];
}

static void expectText(NSString *got, NSString *wanted, NSString *what) {
    expect([got isEqualToString:wanted], [NSString stringWithFormat:@"%@: got \"%@\", wanted \"%@\"", what, visible(got), visible(wanted)]);
}

static void expectPlain(RichMessage *message, NSString *revised, NSString *plain, NSString *what) {
    NSData *copy = [message pasteboardDataRevisedTo:revised][NSPasteboardTypeString];
    expectText([[NSString alloc] initWithData:copy ?: [NSData data] encoding:NSUTF8StringEncoding], plain, [what stringByAppendingString:@", as plain text"]);
}

// The card has to show what a text view pastes.
static NSAttributedString *expectPasted(RichMessage *message, NSString *revised, NSString *pasted, NSString *what) {
    NSDictionary<NSPasteboardType, NSData *> *copies = [message pasteboardDataRevisedTo:revised];
    NSAttributedString *left = pastedIntoATextView(copies);
    expectText(left.string, pasted, [what stringByAppendingString:@", pasted"]);
    expectText([message textRevisedTo:revised], pasted, [what stringByAppendingString:@", on the card"]);
    return left;
}

static NSString *textWith(NSAttributedString *rich, BOOL (^matches)(NSDictionary *attributes)) {
    NSMutableString *found = [NSMutableString string];
    [rich enumerateAttributesInRange:NSMakeRange(0, rich.length) options:0 usingBlock:^(NSDictionary *attributes, NSRange range, BOOL *stop) {
        if (matches(attributes)) [found appendString:[rich.string substringWithRange:range]];
    }];
    return found;
}

static NSString *boldOf(NSAttributedString *rich) {
    return textWith(rich, ^BOOL(NSDictionary *attributes) {
        return ([attributes[NSFontAttributeName] fontDescriptor].symbolicTraits & NSFontDescriptorTraitBold) != 0;
    });
}

static NSString *linkedOf(NSAttributedString *rich) {
    return textWith(rich, ^BOOL(NSDictionary *attributes) {
        return attributes[NSLinkAttributeName] != nil;
    });
}

static void addLink(NSMutableAttributedString *rich, NSString *text) {
    [rich addAttribute:NSLinkAttributeName value:[NSURL URLWithString:@"https://example.com/"] range:[rich.string rangeOfString:text]];
}

static void expectBoldAndLinksToStay(void) {
    NSMutableAttributedString *rich = styled(@"unbelievable helo docs", @"believa");
    addLink(rich, @"docs");
    RichMessage *message = copied(rich.string, rich);
    expectText(message.text, @"unbelievable helo docs", @"the model gets the text");
    NSAttributedString *left = expectPasted(message, @"unbelievable hello docs", @"unbelievable hello docs", @"a fix");
    expectText(boldOf(left), @"believa", @"bold inside a word stays");
    expectText(linkedOf(left), @"docs", @"the link stays");
}

static void expectTextInOneStyleToGoBackPlain(void) {
    RichMessage *message = copied(@"helo\n\nthere", styled(@"helo\nthere", nil));
    expectText(message.text, @"helo\n\nthere", @"one style reads as the plain copy");
    expect([message pasteboardDataRevisedTo:@"hello\n\nthere"][NSPasteboardTypeRTF] == nil, @"one style goes back plain, so the app keeps its font");
    expectText(boldOf(expectPasted(copied(@"helo", styled(@"helo", @"helo")), @"hello", @"hello", @"bold alone")), @"hello", @"text that is all bold stays bold");
    NSMutableAttributedString *struck = styled(@"helo", nil);
    [struck addAttribute:NSStrikethroughStyleAttributeName value:@(NSUnderlineStyleSingle) range:NSMakeRange(0, 4)];
    expect([copied(@"helo", struck) pasteboardDataRevisedTo:@"hello"][NSPasteboardTypeRTF] != nil, @"text that is all struck through stays so");
    NSMutableAttributedString *underlined = styled(@"helo", nil);
    [underlined addAttribute:NSUnderlineStyleAttributeName value:@(NSUnderlineStyleSingle) range:NSMakeRange(0, 4)];
    expect([copied(@"helo", underlined) pasteboardDataRevisedTo:@"hello"][NSPasteboardTypeRTF] != nil, @"text that is all underlined stays so");
    NSAttributedString *italic = [[NSAttributedString alloc] initWithString:@"helo" attributes:@{NSFontAttributeName: [NSFont fontWithName:@"Helvetica-Oblique" size:12]}];
    expect([copied(@"helo", italic) pasteboardDataRevisedTo:@"hello"][NSPasteboardTypeRTF] != nil, @"text that is all italic stays so");
    expectPasted(message, @"hello\n\nthere", @"hello\n\nthere", @"one style");

    NSMutableAttributedString *linked = styled(@"helo docs", nil);
    addLink(linked, @"helo docs");
    expectText(linkedOf(expectPasted(copied(@"helo docs", linked), @"hello docs", @"hello docs", @"a link alone")), @"hello docs", @"a link alone stays a link");
    message = messageOf(@{NSPasteboardTypeRTF: rtfOfCopy(linked)});
    expectText(message.text, @"helo docs", @"the text comes from the RTF when nothing else is copied");
    expectText(linkedOf(expectPasted(message, @"hello docs", @"hello docs", @"a link without a plain copy")), @"hello docs", @"a link without a plain copy stays a link");

    expectPasted(copied(@"helo", styled(@"", nil)), @"hello", @"hello", @"RTF without text");
}

static void expectParagraphsOfAWebPageToKeepTheirStyles(void) {
    NSMutableAttributedString *rich = styled(@"helo there docs\nsecond\n", @"there");
    addLink(rich, @"docs");
    RichMessage *message = copied(@"helo there docs\n\nsecond", rich);
    NSAttributedString *left = expectPasted(message, @"hello there docs\nsecond", @"hello there docs\nsecond", @"paragraphs");
    expectPlain(message, @"hello there docs\nsecond", @"hello there docs\n\nsecond", @"a blank line only the plain copy has");
    expectPlain(message, @"Hi, hello there the docs.\nThe second!", @"Hi, hello there the docs.\n\nThe second!", @"words added at the edges of paragraphs");
    expectPlain(message, @"hello there docs second", @"hello there docs second", @"joined paragraphs");
    expectPlain(copied(@"  helo there\nnon\u00A0breaking", styled(@"  helo there\nnon breaking", @"there")), @"  hello there\nnon breaking", @"  hello there\nnon\u00A0breaking", @"spaces only the plain copy has");
    expectText(boldOf(left), @"there", @"bold in a paragraph stays");
    expectText(linkedOf(left), @"docs", @"a link in a paragraph stays");

    left = expectPasted(message, @"hello there docs second", @"hello there docs second", @"joined lines");
    expectText(boldOf(left), @"there", @"bold stays when lines are joined");
}

static void expectAListToKeepItsMarkers(void) {
    NSString *text = @"\t•\thelo one\n\t•\t\n\t•\ttwo";
    RichMessage *message = copied(text, list(text, @"helo", NSTextListMarkerDisc, 1));
    expectText(message.text, @"helo one\n\ntwo", @"the model gets no bullets, because it breaks them");
    expectText(message.originalText, asRead(text), @"the card shows the bullets");
    NSAttributedString *left = expectPasted(message, @"hello one\n\ntwo", asRead(@"\t•\thello one\n\t•\t\n\t•\ttwo"), @"a list");
    expectText(boldOf(left), @"hello", @"only the word is bold, not its bullet");

    expect([message textRevisedTo:@"helo one\nnew\ntwo"] == nil, @"text added to an empty item is refused");

    NSString *bare = @"\t1\thelo\n\t2\ttwo";
    message = copied(@"1 helo\n2 two", list(bare, nil, @"{decimal}", 1));
    expectText(message.text, @"helo\ntwo", @"numbers without a dot stay out of the text");
    expectPlain(message, @"hello\ntwo", @"1 hello\n2 two", @"numbers without a dot");

    NSString *numbered = @"\t3.\tthre\n\t4.\tfour";
    expectPasted(copied(numbered, list(numbered, @"four", @"{decimal}.", 3)), @"three\nfour", asRead(@"\t3.\tthree\n\t4.\tfour"), @"a list that starts at 3");

    NSString *wholeLines = @"\t•\thelo one\n\t•\ttwo\n";
    expectPasted(copied(wholeLines, list(wholeLines, nil, NSTextListMarkerDisc, 1)), @"hello one\ntwo\n", asRead(@"\t•\thello one\n\t•\ttwo\n"), @"whole list items");

    NSString *columns = @"helo\t-\tthere";
    expectText(copied(columns, styled(columns, @"helo")).text, columns, @"a dash between tabs is text");
    NSString *indented = @"\t1\thelo";
    expectText(copied(indented, styled(indented, @"helo")).text, indented, @"tabs outside a list are text");

    message = copied(@"helo one\ntwo", list(@"\t•\thelo one\n\t•\ttwo", nil, NSTextListMarkerDisc, 1));
    left = expectPasted(message, @"hello one\ntwo", asRead(@"\t•\thello one\n\t•\ttwo"), @"a list in one style, as Mail copies it");
    expect([[left attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:nil] textLists].count == 1, @"it is still a list");
    expect([message textRevisedTo:@"hello one two"] == nil && [message pasteboardDataRevisedTo:@"hello one two"] == nil, @"joined list items are refused");
}

// As Notes on macOS 15 copies a list: the last item is no list item, and has a second marker.
static NSAttributedString *listOfNotes(NSArray<NSString *> *items, NSString *markerFormat, NSString *lastMarkers) {
    NSString *text = [[items subarrayWithRange:NSMakeRange(0, items.count - 1)] componentsJoinedByString:@"\n"];
    NSMutableAttributedString *rich = list([text stringByAppendingString:items.count > 1 ? @"\n" : @""], nil, markerFormat, 1);
    [rich appendAttributedString:styled([NSString stringWithFormat:@"%@%@\n", lastMarkers, items.lastObject], nil)];
    return rich;
}

static NSUInteger listItemsIn(NSAttributedString *rich) {
    __block NSUInteger items = 0;
    [rich.string enumerateSubstringsInRange:NSMakeRange(0, rich.length) options:NSStringEnumerationByParagraphs usingBlock:^(NSString *line, NSRange range, NSRange enclosing, BOOL *stop) {
        items += [[rich attribute:NSParagraphStyleAttributeName atIndex:range.location effectiveRange:nil] textLists].count > 0;
    }];
    return items;
}

static NSTextList *listAt(NSAttributedString *rich, NSString *text) {
    NSRange range = [rich.string rangeOfString:text];
    return range.location == NSNotFound ? nil : [[rich attribute:NSParagraphStyleAttributeName atIndex:range.location effectiveRange:nil] textLists].lastObject;
}

static void expectNotesListsToKeepOneMarkerEach(void) {
    RichMessage *message = copied(@"* helo one\n* two\n* three", listOfNotes(@[@"\t•\thelo one", @"\t•\ttwo", @"three"], NSTextListMarkerDisc, @"\t•\t\t•\t"));
    expectText(message.text, @"helo one\ntwo\nthree", @"Notes' bullets stay out of the text");
    expectText(message.originalText, asRead(@"\t•\thelo one\n\t•\ttwo\n\t•\tthree"), @"the card shows one bullet each");
    NSAttributedString *left = expectPasted(message, @"hello one\ntwo\nthe three", asRead(@"\t•\thello one\n\t•\ttwo\n\t•\tthe three"), @"a list of Notes");
    expect(listItemsIn(left) == 3, @"every line of Notes' list is a list item");
    expectPlain(message, @"hello one\ntwo\nthe three", @"* hello one\n* two\n* the three", @"a list of Notes");

    message = copied(@"1. helo\n2. two", listOfNotes(@[@"\t1.\thelo", @"two"], @"{decimal}.", @"\t•\t\t2.\t"));
    left = expectPasted(message, @"hello\ntwo", asRead(@"\t1.\thello\n\t2.\ttwo"), @"a numbered list of Notes");
    expect(listItemsIn(left) == 2, @"every line of Notes' numbered list is a list item");
    expect(listAt(left, @"hello") == listAt(left, @"two"), @"the last item is in the same list");

    NSMutableAttributedString *twoLists = list(@"\t1.\tfirst\n", nil, @"{decimal}.", 1);
    [twoLists appendAttributedString:listOfNotes(@[@"\t1.\thelo", @"two"], @"{decimal}.", @"\t•\t\t2.\t")];
    left = expectPasted(copied(@"1. first\n1. helo\n2. two", twoLists), @"first\nhello\ntwo", asRead(@"\t1.\tfirst\n\t1.\thello\n\t2.\ttwo"), @"two lists of Notes");
    expect(listAt(left, @"two") == listAt(left, @"hello") && listAt(left, @"two") != listAt(left, @"first"), @"the last item is in the list right before it");

    message = copied(@"* helo\n* two", listOfNotes(@[@"\t•\thelo", @"two"], NSTextListMarkerDisc, @"\t•\t\t◦\t"));
    left = expectPasted(message, @"hello\ntwo", asRead(@"\t•\thello\n\t◦\ttwo"), @"a last item with its own bullet");
    expectText(listAt(left, @"two").markerFormat, NSTextListMarkerCircle, @"a last item with its own bullet is in its own list");

    NSMutableAttributedString *nested = list(@"\t◦\t\t◦\thelo\n", nil, NSTextListMarkerCircle, 1);
    NSMutableParagraphStyle *deep = [[NSMutableParagraphStyle alloc] init];
    deep.textLists = @[[[NSTextList alloc] initWithMarkerFormat:NSTextListMarkerDisc options:0], [[NSTextList alloc] initWithMarkerFormat:NSTextListMarkerCircle options:0]];
    [nested addAttribute:NSParagraphStyleAttributeName value:deep range:NSMakeRange(0, nested.length)];
    left = expectPasted(copied(@"* helo", nested), @"hello", asRead(@"\t◦\thello"), @"a nested item with two bullets");
    expect([[left attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:nil] textLists].count == 2, @"a nested item stays nested");

    left = expectPasted(copied(@"▪ helo", styled(@"\t•\t\t▪\thelo", @"helo")), @"hello", @"\t▪\thello", @"an unknown bullet");
    expect(listItemsIn(left) == 0, @"an unknown bullet stays text");
    left = expectPasted(copied(@"4. helo", styled(@"\t•\t\t4.\thelo", nil)), @"hello", asRead(@"\t4.\thello"), @"an item without a line end");
    expect(listAt(left, @"hello").startingItemNumber == 4, @"a list that starts at 4 still does");

    NSDictionary *singles = @{@"✓": @"- [x]", @"•": @"*", @"◦": @"*", @"⁃": @"-", @"3.": @"3."};
    for (NSString *marker in singles) {
        message = copied([singles[marker] stringByAppendingString:@" helo"], listOfNotes(@[@"helo"], NSTextListMarkerDisc, [NSString stringWithFormat:@"\t•\t\t%@\t", marker]));
        left = expectPasted(message, @"hello", asRead([NSString stringWithFormat:@"\t%@\thello", marker]), @"one item of Notes");
        expect(listItemsIn(left) == 1, [NSString stringWithFormat:@"one item with %@ is a list item", marker]);
    }

    NSMutableAttributedString *checklist = list(@"\t✓\thelo\n", nil, @"{check}", 1);
    [checklist appendAttributedString:list(@"\t◦\ttwo\n", nil, NSTextListMarkerCircle, 1)];
    message = copied(@"- [x] helo\n- [ ] two", checklist);
    expectPasted(message, @"hello\ntwo", asRead(@"\t✓\thello\n\t◦\ttwo"), @"a checklist of Notes");
    expectPlain(message, @"hello\ntwo", @"- [x] hello\n- [ ] two", @"a checklist of Notes");

    message = copied(@"* helo one\n* two", styled(@"\t•\thelo one\n\t•\ttwo\n", @"helo"));
    expectPasted(message, @"hello one\ntwo", @"\t•\thello one\n\t•\ttwo", @"bullets that are only text");
    expect(listItemsIn(pastedIntoATextView([message pasteboardDataRevisedTo:@"hello one\ntwo"])) == 0, @"bullets that are only text stay text");
}

// Copied from Notes on macOS 15, with the corrected format that Notes pasted back as it should.
static NSDictionary<NSPasteboardType, NSData *> *copyOfNotes(NSString *name) {
    NSString *folder = [[@__FILE__ stringByDeletingLastPathComponent] stringByAppendingFormat:@"/notes/%@", name];
    NSMutableDictionary *copies = [NSMutableDictionary dictionary];
    for (NSPasteboardType type in @[kNotes, NSPasteboardTypeRTF, NSPasteboardTypeRTFD, NSPasteboardTypeString]) {
        copies[type] = [NSData dataWithContentsOfFile:[folder stringByAppendingPathComponent:type]];
    }
    return copies;
}

static NSData *textInNotesFormat(NSData *archive) {
    NSDictionary *plist = archive ? [NSPropertyListSerialization propertyListWithData:archive options:0 format:nil error:nil] : nil;
    for (id object in plist[@"$objects"]) {
        if ([object isKindOfClass:[NSDictionary class]] && object[@"NS.data"]) return object[@"NS.data"];
    }
    return nil;
}

static NSData *archiveWith(NSData *text) {
    NSMutableDictionary *archive = [NSPropertyListSerialization propertyListWithData:copyOfNotes(@"checklist")[kNotes] options:NSPropertyListMutableContainers format:nil error:nil];
    for (NSMutableDictionary *object in archive[@"$objects"]) {
        if ([object isKindOfClass:[NSDictionary class]] && object[@"NS.data"]) object[@"NS.data"] = text;
    }
    return [NSPropertyListSerialization dataWithPropertyList:archive format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
}

static NSString *corrected(NSString *text) {
    NSArray *fixes = @[@"ofice office", @"teh the", @"Teh The", @"reort report", @"Fiday Friday", @"Oen Open", @"Choe Choose", @"Retart Restart", @"tomorow tomorrow", @"helo hello"];
    for (NSString *fix in fixes) {
        NSArray<NSString *> *words = [fix componentsSeparatedByString:@" "];
        text = [text stringByReplacingOccurrencesOfString:words[0] withString:words[1]];
    }
    return text;
}

static void expectNotesToGetItsOwnFormatBack(void) {
    for (NSString *name in @[@"bullets", @"nested", @"checklist", @"styles"]) {
        NSDictionary<NSPasteboardType, NSData *> *copies = copyOfNotes(name);
        RichMessage *message = messageOf(copies);
        NSDictionary<NSPasteboardType, NSData *> *fixed = [message pasteboardDataRevisedTo:corrected(message.text)];
        NSString *folder = [[@__FILE__ stringByDeletingLastPathComponent] stringByAppendingFormat:@"/notes/%@", name];
        NSData *wanted = [NSData dataWithContentsOfFile:[folder stringByAppendingPathComponent:@"corrected"]];
        expect(wanted && [textInNotesFormat(fixed[kNotes]) isEqual:wanted], [NSString stringWithFormat:@"%@: Notes gets its ticks, indents, and styles back", name]);
        NSString *plain = [[NSString alloc] initWithData:copies[NSPasteboardTypeString] encoding:NSUTF8StringEncoding];
        expectPlain(message, corrected(message.text), corrected(plain), name);
        expect(fixed[NSPasteboardTypeRTF] != nil, [NSString stringWithFormat:@"%@: other apps get RTF", name]);
    }
    RichMessage *styles = messageOf(copyOfNotes(@"styles"));
    NSString *filled = [styles.text stringByReplacingOccurrencesOfString:@"line\n\n" withString:@"line\nnew\n"];
    expectText(messageOf([styles pasteboardDataRevisedTo:filled]).text, filled, @"text added to an empty line");
    NSString *longText = [styles.text stringByReplacingOccurrencesOfString:@"heading" withString:[@"" stringByPaddingToLength:300 withString:@"long " startingAtIndex:0]];
    RichMessage *again = messageOf([styles pasteboardDataRevisedTo:longText]);
    expect([again.text isEqualToString:longText] && [again pasteboardDataRevisedTo:longText][kNotes], @"long text can be read again");

    NSData *inOneStyle = archiveWith([NSData dataWithBytes:"\x12\x04helo\x2a\x02\x08\x04" length:10]);
    RichMessage *message = messageOf(@{kNotes: inOneStyle, NSPasteboardTypeRTF: rtfOfCopy(styled(@"helo", nil)), NSPasteboardTypeString: [@"helo" dataUsingEncoding:NSUTF8StringEncoding]});
    NSData *hello = [NSData dataWithBytes:"\x12\x05hello\x2a\x02\x08\x05" length:11];
    expect([textInNotesFormat([message pasteboardDataRevisedTo:@"hello"][kNotes]) isEqual:hello], @"Notes gets text in one style in its own format too");

    RichMessage *nested = messageOf(copyOfNotes(@"nested"));
    NSAttributedString *left = expectPasted(nested, corrected(nested.text), asRead(@"\t1.\tOpen the settings page\n\t1.\tChoose a model\n\t2.\tRestart the app"), @"a nested list of Notes");
    NSParagraphStyle *last = [left attribute:NSParagraphStyleAttributeName atIndex:left.length - 1 effectiveRange:nil];
    expect(last.textLists.count == 1, @"the last item isn't nested like the one before it");
}

static void expectNotesFormatThatCannotBeEditedToBeLeftOut(void) {
    NSMutableDictionary<NSPasteboardType, NSData *> *checklist = [copyOfNotes(@"checklist") mutableCopy];
    NSData *otherText = copyOfNotes(@"bullets")[kNotes];
    NSMutableDictionary *withAnAttachment = [NSPropertyListSerialization propertyListWithData:checklist[kNotes] options:NSPropertyListMutableContainers format:nil error:nil];
    [withAnAttachment[@"$objects"] insertObject:@{@"NS.data": otherText} atIndex:0];
    NSMutableArray<NSData *> *unreadable = [NSMutableArray arrayWithObjects:otherText, [@"x" dataUsingEncoding:NSUTF8StringEncoding],
        [NSPropertyListSerialization dataWithPropertyList:withAnAttachment format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil], nil];
    NSData *text = textInNotesFormat(checklist[kNotes]);
    NSData *withoutStyles = [text subdataWithRange:NSMakeRange(0, 2 + ((const uint8_t *)text.bytes)[1])];
    NSMutableData *longer = [text mutableCopy], *unknown = [text mutableCopy], *renamed = [text mutableCopy];
    [renamed replaceBytesInRange:NSMakeRange(0, 1) withBytes:"\x1a"];
    [longer appendBytes:"\x2a\x02\x08\x05" length:4];
    [unknown appendBytes:"\x32\x02\x08\x00" length:4];
    for (NSData *changed in @[longer, unknown, renamed, withoutStyles, [text subdataWithRange:NSMakeRange(0, text.length - 1)], [text subdataWithRange:NSMakeRange(0, 60)], [NSData data]]) {
        [unreadable addObject:archiveWith(changed)];
    }
    [unreadable enumerateObjectsUsingBlock:^(NSData *data, NSUInteger i, BOOL *stop) {
        checklist[kNotes] = data;
        expect(messageOf(checklist) == nil, [NSString stringWithFormat:@"a list is refused when Notes would lose its ticks: %lu", i]);
        NSMutableDictionary *styles = [copyOfNotes(@"styles") mutableCopy];
        styles[kNotes] = data;
        RichMessage *message = messageOf(styles);
        NSDictionary *fixed = [message pasteboardDataRevisedTo:corrected(message.text)];
        expect(fixed[NSPasteboardTypeRTF] && !fixed[kNotes], [NSString stringWithFormat:@"text without lists goes back as RTF: %lu", i]);
    }];
}

static void expectSelectedCellsToGoBackAsATable(void) {
    RichMessage *message = messageOf(copyOfNotes(@"cells"));
    expectText(message.text, @"Name\nStatus\nTeh repor\nAlmost ready\n", @"the cells of Notes");
    NSString *revised = @"Name\nStatus\nThe report\nAlmost ready\n";
    NSAttributedString *left = expectPasted(message, revised, revised, @"the cells of Notes");
    expect([[left attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:nil] textBlocks].count == 1, @"the cells are still a table");
    expectPlain(message, revised, @"Name\tStatus\nThe report\tAlmost ready\n", @"the cells of Notes");
}

static void expectTextToStayInItsItemOrCell(void) {
    RichMessage *message = copied(@"• helo\nlast\n• next", list(@"\t•\thelo\u2028last\n\t•\tnext", nil, NSTextListMarkerDisc, 1));
    expectText(message.text, @"helo\nlast\nnext", @"the model sees a line break inside an item");
    expectPasted(message, @"hello\nlast\nnext", asRead(@"\t•\thello\u2028last\n\t•\tnext"), @"a line break inside an item");
    expect([message textRevisedTo:@"helo\nlast next"] == nil, @"an item joined with the next is refused");
    expect([message textRevisedTo:@"helo last\nnext"] == nil, @"lines joined inside an item are refused");
    expect([message textRevisedTo:@"helo last\nnext\nmore"] == nil, @"lines that moved are refused though their number is the same");
}

static void expectCopiesThatDisagreeToBeRefused(void) {
    expect(copied(@"helo bold after", styled(@"helo bold hidden after", @"bold")) == nil, @"text only the RTF has is refused");
    expect(copied(@"helo bold after more", styled(@"helo bold after", @"bold")) == nil, @"text only the plain copy has is refused");
    expect(copied(@"helo bold", styled(@"helo bold after", @"bold")) == nil, @"text at the end that only the RTF has is refused");
    expect(copied(@"helo\nbold", styled(@"helo more\nbold", @"bold")) == nil, @"a line that only the RTF has in full is refused");
    expect(copied(@"- helo bold", styled(@"helo bold", @"bold")) == nil, @"a dash that only the plain copy has is refused outside a list");
    expect(copied(@"helo • bold", styled(@"helo bold", @"bold")) == nil, @"a bullet inside a line is text");
    expect(copied(@"helo\u00A0bold\u200B", styled(@"helo bold", @"bold")) != nil, @"different spaces are no disagreement");
}

static void expectATableToKeepItsCells(void) {
    RichMessage *message = copied(@"name\tcat\na\tb", table(@[@"name", @"cat", @"a", @"b"]));
    NSAttributedString *left = expectPasted(message, @"name\nThe cat\na\nb", @"name\nThe cat\na\nb\n", @"a table");
    expectPlain(message, @"name\nThe cat\na\nb", @"name\tThe cat\na\tb", @"a table");
    for (NSArray *cell in @[@[@"name", @0, @0], @[@"The cat", @0, @1], @[@"a\n", @1, @0]]) {
        NSRange range = [left.string rangeOfString:cell[0]];
        if (range.location == NSNotFound) continue;
        NSTextTableBlock *block = (NSTextTableBlock *)[[left attribute:NSParagraphStyleAttributeName atIndex:range.location effectiveRange:nil] textBlocks].firstObject;
        expect(block && block.startingRow == [cell[1] integerValue] && block.startingColumn == [cell[2] integerValue],
               [NSString stringWithFormat:@"%@ is in row %ld, column %ld", cell[0], block.startingRow, block.startingColumn]);
    }
    expect([message textRevisedTo:@"name The cat\na\nb"] == nil, @"joined cells are refused");
    expect([message textRevisedTo:@"name\ncat\na\nb\nmore"] == nil, @"a new line in a cell is refused");
}

static void expectWhatCannotBeWrittenBackToBeRefused(void) {
    NSData *plain = [@"helo there" dataUsingEncoding:NSUTF8StringEncoding], *rtf = rtfOfCopy(styled(@"helo there", @"helo"));
    expect(messageOf(@{NSPasteboardTypeString: plain}) == nil, @"a copy without RTF is not a rich message");
    expect(messageOf(@{NSPasteboardTypeString: plain, NSPasteboardTypeRTF: [NSData data]}) == nil, @"RTF that can't be read is refused");
    expect(messageOf(@{NSPasteboardTypeRTF: rtf}) != nil, @"RTF needs no plain copy");
    for (NSPasteboardType picture in @[NSPasteboardTypeTIFF, NSPasteboardTypePNG, NSPasteboardTypePDF]) {
        expect(messageOf(@{NSPasteboardTypeString: plain, NSPasteboardTypeRTF: rtf, picture: plain}) == nil,
               [NSString stringWithFormat:@"a copy that is also a picture is refused: %@", picture]);
    }
    NSPasteboard *twoItems = [NSPasteboard pasteboardWithUniqueName];
    [twoItems clearContents];
    [twoItems writeObjects:@[styled(@"helo", @"he"), styled(@"there", @"the")]];
    expect([RichMessage messageOnPasteboard:twoItems] == nil, @"several copied items are refused");
    [twoItems releaseGlobally];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        expectBoldAndLinksToStay();
        expectTextInOneStyleToGoBackPlain();
        expectParagraphsOfAWebPageToKeepTheirStyles();
        expectAListToKeepItsMarkers();
        expectNotesListsToKeepOneMarkerEach();
        expectNotesToGetItsOwnFormatBack();
        expectNotesFormatThatCannotBeEditedToBeLeftOut();
        expectSelectedCellsToGoBackAsATable();
        expectTextToStayInItsItemOrCell();
        expectCopiesThatDisagreeToBeRefused();
        expectATableToKeepItsCells();
        expectWhatCannotBeWrittenBackToBeRefused();
        return failures == 0 ? 0 : 1;
    }
}
