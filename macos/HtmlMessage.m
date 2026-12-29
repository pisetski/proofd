#import "HtmlMessage.h"
#import "ChromiumCustomData.h"
#import "Pieces.h"
#import "Restyle.h"

static NSAttributedStringKey const kUnitIndex = @"UnitIndex";

static NSSet<NSString *> *names(NSString *spaceSeparated) {
    static NSMutableDictionary<NSString *, NSSet<NSString *> *> *known;
    if (!known) known = [NSMutableDictionary dictionary];
    if (!known[spaceSeparated]) known[spaceSeparated] = [NSSet setWithArray:[spaceSeparated componentsSeparatedByString:@" "]];
    return known[spaceSeparated];
}

static BOOL isEditableInline(NSString *tag) {
    return [names(@"b big body del em font head html i ins mark s small span strike strong sub sup u") containsObject:tag];
}

static BOOL isBlock(NSString *tag) {
    return [names(@"address article aside blockquote caption center dd details div dl dt fieldset figcaption figure footer form "
                  @"h1 h2 h3 h4 h5 h6 header hr legend li main nav ol p pre section summary table tbody td tfoot th thead tr ul")
        containsObject:tag];
}

static BOOL isVoid(NSString *tag) {
    return [names(@"area base br col embed hr img input link meta source track wbr") containsObject:tag];
}

static BOOL isNeverShown(NSString *tag) {
    return [names(@"script style template title") containsObject:tag];
}

static BOOL isBlank(NSString *text) {
    return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length == 0;
}

static BOOL isPadding(NSString *text) {
    return isBlank(text) && [text rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"\t\n"]].location == NSNotFound;
}

static BOOL isInvisible(NSString *character) {
    return [@[@"\u200B", @"\u2060", @"\uFEFF"] containsObject:character];
}

static BOOL isCollapsibleSpace(NSString *character) {
    return [character rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@" \t\r\n\f"].invertedSet].location == NSNotFound;
}

static BOOL looksLikeAnEmoji(NSString *text) {
    BOOL asksForEmojiStyle = [text rangeOfString:@"\uFE0F" options:NSLiteralSearch].location != NSNotFound;
    BOOL isShortcode = [text rangeOfString:@"^:[\\w+-]+:$" options:NSRegularExpressionSearch].location != NSNotFound;
    return asksForEmojiStyle || isShortcode || [text rangeOfString:@"[\\p{L}\\p{N}]" options:NSRegularExpressionSearch].location == NSNotFound;
}

static BOOL startsWithWord(NSString *text) {
    return [[NSCharacterSet alphanumericCharacterSet] characterIsMember:[text characterAtIndex:0]];
}

static BOOL attachesToTheWordBefore(NSString *text) {
    return [@" ,.;:!?)…" containsString:[text substringToIndex:1]];
}

static BOOL endsWithWord(NSString *text) {
    return [[NSCharacterSet alphanumericCharacterSet] characterIsMember:[text characterAtIndex:text.length - 1]];
}

static NSString *escaped(NSString *text) {
    text = [text stringByReplacingOccurrencesOfString:@"&" withString:@"&amp;"];
    text = [text stringByReplacingOccurrencesOfString:@"<" withString:@"&lt;"];
    return [text stringByReplacingOccurrencesOfString:@">" withString:@"&gt;"];
}

static NSString *characterNamed(NSString *entity) {
    if (![entity hasPrefix:@"#"]) return @{@"amp": @"&", @"lt": @"<", @"gt": @">", @"quot": @"\"", @"apos": @"'", @"nbsp": @"\u00A0"}[entity];
    BOOL hex = [entity.lowercaseString hasPrefix:@"#x"];
    unsigned long code = strtoul([entity substringFromIndex:hex ? 2 : 1].UTF8String, NULL, hex ? 16 : 10);
    if (code == 0 || code > 0x10FFFF || (code >= 0xD800 && code <= 0xDFFF)) return nil;
    uint32_t littleEndian = CFSwapInt32HostToLittle((uint32_t)code);
    return [[NSString alloc] initWithBytes:&littleEndian length:sizeof littleEndian encoding:NSUTF32LittleEndianStringEncoding];
}

// A character as it reads, and the HTML that wrote it.
@interface HtmlUnit : NSObject
@property (nonatomic) NSString *text;
@property (nonatomic) NSString *html;
@end
@implementation HtmlUnit
@end

@interface HtmlSpan : NSObject
@property (nonatomic) NSRange range;
@property (nonatomic) NSArray<HtmlUnit *> *units;
@end
@implementation HtmlSpan
@end

static Piece *lockedPiece(NSString *text, NSRange range) {
    HtmlSpan *span = [[HtmlSpan alloc] init];
    span.range = range;
    return [Piece locked:text origin:span];
}

static Piece *editablePiece(NSUInteger start, NSArray<HtmlUnit *> *units) {
    HtmlSpan *span = [[HtmlSpan alloc] init];
    span.units = [units copy];
    span.range = NSMakeRange(start, [[units valueForKey:@"html"] componentsJoinedByString:@""].length);
    return [Piece editable:[[units valueForKey:@"text"] componentsJoinedByString:@""] origin:span];
}

@interface HtmlTag : NSObject
@property (nonatomic) NSString *name;
@property (nonatomic) NSString *source;
@property (nonatomic) BOOL closes;
@end

@implementation HtmlTag

- (NSString *)attribute:(NSString *)name {
    if ([self.source rangeOfString:name options:NSCaseInsensitiveSearch].location == NSNotFound) return nil;
    NSString *pattern = [NSString stringWithFormat:@"\\s%@\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s\"'>]+))", name];
    NSRegularExpression *expression = [NSRegularExpression regularExpressionWithPattern:pattern
                                                                               options:NSRegularExpressionCaseInsensitive
                                                                                 error:nil];
    NSTextCheckingResult *match = [expression firstMatchInString:self.source options:0 range:NSMakeRange(0, self.source.length)];
    for (NSUInteger group = 1; group < match.numberOfRanges; group++) {
        NSRange value = [match rangeAtIndex:group];
        if (value.location != NSNotFound) return [self.source substringWithRange:value];
    }
    return nil;
}

- (NSString *)emoji {
    for (NSString *name in @[@"itemscope", @"alt"]) {
        NSString *value = [self attribute:name];
        if (value && !isBlank(value) && looksLikeAnEmoji(value)) return value;
    }
    return nil;
}

- (BOOL)keepsLineBreaksInside:(BOOL)outside {
    NSString *style = [self attribute:@"style"] ?: @"";
    NSString *pattern = @"white-space(?:-collapse)?\\s*:\\s*([a-z-]+)";
    NSRegularExpression *expression = [NSRegularExpression regularExpressionWithPattern:pattern
                                                                               options:NSRegularExpressionCaseInsensitive
                                                                                 error:nil];
    NSTextCheckingResult *match = [expression firstMatchInString:style options:0 range:NSMakeRange(0, style.length)];
    if (!match) return outside || [self.name isEqualToString:@"pre"];
    NSString *value = [style substringWithRange:[match rangeAtIndex:1]].lowercaseString;
    if ([names(@"inherit unset") containsObject:value]) return outside;
    return [value hasPrefix:@"pre"] || [value isEqualToString:@"break-spaces"];
}

- (BOOL)isDisplayedAs:(NSString *)valuePattern {
    NSString *pattern = [NSString stringWithFormat:@"display\\s*:\\s*(%@)(?![\\w-])", valuePattern];
    NSString *style = [self attribute:@"style"];
    return style && [style rangeOfString:pattern options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound;
}

- (BOOL)isShownAsBlock {
    if (isBlock(self.name)) return ![self isDisplayedAs:@"inline|inline-[a-z]+|contents"];
    return [self isDisplayedAs:@"block|flex|flow-root|grid|list-item|table"];
}

- (BOOL)isHidden {
    if ([self isDisplayedAs:@"none"]) return YES;
    if ([self.source rangeOfString:@"hidden" options:NSCaseInsensitiveSearch].location == NSNotFound) return NO;
    NSString *withoutValues = [self.source stringByReplacingOccurrencesOfString:@"\"[^\"]*\"|'[^']*'"
                                                                     withString:@""
                                                                        options:NSRegularExpressionSearch
                                                                          range:NSMakeRange(0, self.source.length)];
    return [withoutValues rangeOfString:@"\\shidden[\\s=/>]" options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound;
}

- (BOOL)isEditable {
    BOOL isTeamsObject = [[self attribute:@"itemtype"] containsString:@"schema.skype.com"];
    BOOL isReadOnly = [[self attribute:@"contenteditable"].lowercaseString isEqualToString:@"false"];
    return (isEditableInline(self.name) || (isBlock(self.name) && ![names(@"blockquote pre") containsObject:self.name])) && !isTeamsObject && !isReadOnly;
}

@end

typedef NS_ENUM(NSInteger, Reading) {
    ReadingForModel,
    ReadingForPlainCopy,
};

@interface HtmlReader : NSObject
@property (readonly) NSArray<Piece *> *pieces;
@end

@implementation HtmlReader {
    NSString *_html;
    Reading _reading;
    BOOL _keepsLineBreaks;
    BOOL _continuesLine;
    BOOL _startsWithLineBreak;
    BOOL _followsImage;
    NSMutableArray<HtmlTag *> *_openElements;
    NSMutableArray<NSNumber *> *_keptLineBreaksOutside;
    NSUInteger _position;
    NSMutableArray<Piece *> *_pieces;
    NSMutableArray<HtmlUnit *> *_units;
    NSUInteger _unitsStart;
    NSUInteger _lineBreaks;
    BOOL _lineHasContent;
    NSUInteger _length;
    BOOL _rowHasCell;
    NSUInteger _piecesBeforeRow;
    NSUInteger _lineBreaksBeforeRow;
}

- (instancetype)initWithHtml:(NSString *)html reading:(Reading)reading {
    if (!(self = [super init])) return nil;
    _html = html;
    _reading = reading;
    _openElements = [NSMutableArray array];
    _keptLineBreaksOutside = [NSMutableArray array];
    _pieces = [NSMutableArray array];
    _units = [NSMutableArray array];
    return self;
}

- (NSArray<Piece *> *)pieces {
    return _pieces;
}

- (BOOL)readAll {
    while (_position < _html.length && (_length <= kMostCharacters || _reading == ReadingForPlainCopy)) {
        if (![self readNext]) return NO;
    }
    [self endText];
    return YES;
}

- (BOOL)readNext {
    if ([_html characterAtIndex:_position] != '<') return [self readCharacter];
    if ([self isAt:@"<!--"]) {
        [self endText];
        return [self skipPast:@"-->"];
    }
    if ([self isAt:@"<!"] || [self isAt:@"<?"]) {
        [self endText];
        return [self skipPast:@">"];
    }
    if ([self isAtTag]) {
        [self endText];
        NSUInteger start = _position;
        HtmlTag *tag = [self readTag];
        return tag && [self readElementOf:tag from:start];
    }
    return [self readCharacter];
}

- (BOOL)isAt:(NSString *)text {
    NSRange rest = NSMakeRange(_position, _html.length - _position);
    return [_html rangeOfString:text options:NSLiteralSearch | NSAnchoredSearch | NSCaseInsensitiveSearch range:rest].location != NSNotFound;
}

- (BOOL)skipPast:(NSString *)text {
    NSRange rest = NSMakeRange(_position, _html.length - _position);
    NSRange found = [_html rangeOfString:text options:NSLiteralSearch | NSCaseInsensitiveSearch range:rest];
    if (found.location == NSNotFound) return NO;
    _position = NSMaxRange(found);
    return YES;
}

- (NSString *)matchHere:(NSString *)pattern {
    NSRange rest = NSMakeRange(_position, _html.length - _position);
    NSRange found = [_html rangeOfString:pattern options:NSRegularExpressionSearch | NSAnchoredSearch range:rest];
    return found.location == NSNotFound ? nil : [_html substringWithRange:found];
}

- (BOOL)isAtTag {
    return [_html characterAtIndex:_position] == '<' && [self matchHere:@"</?[A-Za-z]"];
}

- (HtmlTag *)readTag {
    NSString *source = [self matchHere:@"</?[A-Za-z](?:[^>\"']|\"[^\"]*\"|'[^']*')*+>"];
    if (!source) return nil;
    _position += source.length;
    HtmlTag *tag = [[HtmlTag alloc] init];
    tag.source = source;
    tag.closes = [source hasPrefix:@"</"];
    NSString *fromName = [source substringFromIndex:tag.closes ? 2 : 1];
    NSUInteger end = [fromName rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@" \t\r\n\f/>"]].location;
    tag.name = [fromName substringToIndex:end].lowercaseString;
    return tag;
}

- (BOOL)readElementOf:(HtmlTag *)tag from:(NSUInteger)start {
    if ([tag.name isEqualToString:@"br"]) {
        [self endLine];
        _lineBreaks++;
        _lineHasContent = NO;
        return YES;
    }
    if (tag.closes) {
        [self leaveElement:tag.name];
        if (_reading == ReadingForPlainCopy) [self separateCellsAt:tag];
        return YES;
    }
    if (isNeverShown(tag.name)) return [self skipPast:[@"</" stringByAppendingString:tag.name]] && [self skipPast:@">"];
    if (tag.isHidden) return isVoid(tag.name) || [self readToEndOf:tag];
    BOOL isShownAsBlock = tag.isShownAsBlock;
    if (isShownAsBlock) [self endBlock];
    if (_reading == ReadingForPlainCopy) [self separateCellsAt:tag];
    if (isVoid(tag.name) && !tag.emoji) {
        if ([tag.name isEqualToString:@"img"]) _lineHasContent = _followsImage = YES;
        return YES;
    }
    if (tag.isEditable) {
        [self enterElementOf:tag];
        return YES;
    }
    if (isBlock(tag.name) && isShownAsBlock) return [self lockBlockOf:tag from:start];
    if (![self lockElementOf:tag from:start]) return NO;
    if (isShownAsBlock) [self endBlock];
    return YES;
}

- (void)separateCellsAt:(HtmlTag *)tag {
    BOOL isRow = [tag.name isEqualToString:@"tr"];
    BOOL startsCell = !tag.closes && [names(@"td th") containsObject:tag.name];
    if (!isRow && !startsCell) return;
    BOOL rowHasText = _rowHasCell && _pieces.count > _piecesBeforeRow;
    if (isRow) {
        if (rowHasText) _lineBreaks = MAX(_lineBreaks, 1);
        _rowHasCell = NO;
    } else if (_rowHasCell) {
        _lineBreaks = rowHasText ? 0 : _lineBreaksBeforeRow;
        [self addPiece:lockedPiece(@"\t", NSMakeRange(_position, 0))];
    } else {
        _rowHasCell = YES;
        _piecesBeforeRow = _pieces.count;
        _lineBreaksBeforeRow = _lineBreaks;
    }
}

- (void)enterElementOf:(HtmlTag *)tag {
    [_openElements addObject:tag];
    [_keptLineBreaksOutside addObject:@(_keepsLineBreaks)];
    _keepsLineBreaks = [tag keepsLineBreaksInside:_keepsLineBreaks];
}

- (void)leaveElement:(NSString *)name {
    NSUInteger index = [_openElements indexOfObjectWithOptions:NSEnumerationReverse
                                                   passingTest:^BOOL(HtmlTag *open, NSUInteger i, BOOL *stop) {
        return [open.name isEqualToString:name];
    }];
    if (index == NSNotFound) return;
    if (_openElements[index].isShownAsBlock) [self endBlock];
    _keepsLineBreaks = _keptLineBreaksOutside[index].boolValue;
    NSRange left = NSMakeRange(index, _openElements.count - index);
    [_openElements removeObjectsInRange:left];
    [_keptLineBreaksOutside removeObjectsInRange:left];
}

// A code block or a quoted message reads as a blank line to the model, so it can't change it.
- (BOOL)lockBlockOf:(HtmlTag *)tag from:(NSUInteger)start {
    NSString *inside = [self readToEndOf:tag];
    if (!inside) return NO;
    if (_reading == ReadingForPlainCopy) {
        HtmlReader *reader = [self readerOf:inside in:tag];
        if (![reader readAll]) return NO;
        NSString *text = textOfPieces(reader.pieces);
        if (!isBlank(text)) [self addPiece:lockedPiece(text, NSMakeRange(start, _position - start))];
    }
    _lineHasContent = YES;
    [self endBlock];
    return YES;
}

- (BOOL)lockElementOf:(HtmlTag *)tag from:(NSUInteger)start {
    NSString *inside = isVoid(tag.name) ? @"" : [self readToEndOf:tag];
    if (!inside) return NO;
    HtmlReader *reader = [self readerOf:inside in:tag];
    if (![reader readAll]) return NO;
    NSString *text = tag.emoji ?: textOfPieces(reader.pieces);
    BOOL isInlineCode = [tag.name isEqualToString:@"code"] && !isBlank(text) && ![text containsString:@"\n"];
    if (isInlineCode && _reading == ReadingForModel) text = [NSString stringWithFormat:@"`%@`", text];

    if (reader->_startsWithLineBreak) [self endBlock];
    if (text.length > 0) [self addPiece:lockedPiece(text, NSMakeRange(start, _position - start))];
    _lineHasContent = _lineHasContent || text.length > 0 || reader->_lineHasContent || reader->_lineBreaks > 0;
    _followsImage = _followsImage || reader->_followsImage;
    if (reader->_lineBreaks > 0) [self endBlock];
    return YES;
}

- (HtmlReader *)readerOf:(NSString *)inside in:(HtmlTag *)tag {
    HtmlReader *reader = [[HtmlReader alloc] initWithHtml:inside reading:_reading];
    reader->_keepsLineBreaks = [tag keepsLineBreaksInside:_keepsLineBreaks];
    reader->_continuesLine = reader->_lineHasContent = _lineHasContent && ![self endsWithSpace];
    return reader;
}

- (BOOL)endsWithSpace {
    return _lineBreaks == 0 && [_pieces.lastObject.text hasSuffix:@" "];
}

- (NSString *)readToEndOf:(HtmlTag *)opening {
    NSUInteger start = _position;
    for (NSUInteger depth = 1; _position < _html.length;) {
        NSRange rest = NSMakeRange(_position, _html.length - _position);
        NSUInteger next = [_html rangeOfString:@"<" options:NSLiteralSearch range:rest].location;
        if (next == NSNotFound) return nil;
        _position = next;
        if ([self isAt:@"<!--"]) {
            if (![self skipPast:@"-->"]) return nil;
            continue;
        }
        if (![self isAtTag]) {
            _position++;
            continue;
        }
        NSUInteger tagStart = _position;
        HtmlTag *tag = [self readTag];
        if (!tag) return nil;
        if (![tag.name isEqualToString:opening.name]) continue;
        depth = tag.closes ? depth - 1 : depth + 1;
        if (depth == 0) return [_html substringWithRange:NSMakeRange(start, tagStart - start)];
    }
    return nil;
}

- (BOOL)readCharacter {
    // A composed character can start with the end of the tag or the entity before it.
    BOOL isWindowsLineBreak = [_html characterAtIndex:_position] == '\r' && [self isAt:@"\r\n"];
    NSUInteger end = isWindowsLineBreak ? _position + 2 : NSMaxRange([_html rangeOfComposedCharacterSequenceAtIndex:_position]);
    NSRange range = NSMakeRange(_position, end - _position);
    NSString *text = [_html substringWithRange:range];
    NSString *entity = [text isEqualToString:@"&"] ? [self matchHere:@"&(?:#[0-9]+|#[xX][0-9a-fA-F]+|[A-Za-z][A-Za-z0-9]*);"] : nil;
    if (entity) {
        range.length = entity.length;
        text = characterNamed([entity substringWithRange:NSMakeRange(1, entity.length - 2)]);
        if (!text) return NO;
    }
    _position = NSMaxRange(range);
    [self addCharacter:text writtenAt:range];
    return YES;
}

- (void)addCharacter:(NSString *)text writtenAt:(NSRange)range {
    if (isInvisible(text)) {
        [self endText];
        _lineHasContent = YES;
        return;
    }
    if (isCollapsibleSpace(text)) {
        if (_keepsLineBreaks && [text rangeOfCharacterFromSet:[NSCharacterSet newlineCharacterSet]].location != NSNotFound) {
            [self endLine];
            _lineBreaks++;
            _lineHasContent = NO;
            return;
        }
        HtmlUnit *last = _units.lastObject;
        BOOL followsSpace = last ? isCollapsibleSpace(last.html) : !_followsImage && [self endsWithSpace];
        if (!_keepsLineBreaks && (!_lineHasContent || followsSpace)) {
            last.html = [last.html stringByAppendingString:[_html substringWithRange:range]];
            return;
        }
        if (!_keepsLineBreaks || _reading == ReadingForModel) text = @" ";
    }
    if (_units.count == 0) _unitsStart = range.location;
    HtmlUnit *unit = [[HtmlUnit alloc] init];
    unit.text = [text isEqualToString:@"\u00A0"] ? @" " : text;
    unit.html = [_html substringWithRange:range];
    [_units addObject:unit];
    _lineHasContent = YES;
}

- (void)endBlock {
    [self endLine];
    if (_lineHasContent) _lineBreaks++;
    _lineHasContent = NO;
}

- (void)endLine {
    [self endText];
    [self hideTrailingPadding];
}

- (void)hideTrailingPadding {
    while (_pieces.count > 0 && isPadding(_pieces.lastObject.text)) [_pieces removeLastObject];
    Piece *last = _pieces.lastObject;
    if (!last || last.locked) return;
    NSMutableArray<HtmlUnit *> *units = [[last.origin units] mutableCopy];
    while (units.count > 0 && isPadding(units.lastObject.text)) [units removeLastObject];
    [_pieces removeLastObject];
    [_pieces addObject:editablePiece([last.origin range].location, units)];
}

- (void)hideLeadingPadding {
    while (_units.count > 0 && isPadding(_units[0].text)) {
        _unitsStart += _units[0].html.length;
        [_units removeObjectAtIndex:0];
    }
}

- (void)endText {
    BOOL startsLine = _lineBreaks > 0 || (_pieces.count == 0 && !_continuesLine);
    BOOL repeatsLockedSpace = _pieces.lastObject.locked && [self endsWithSpace];
    BOOL startsWithHiddenSpace = startsLine && _reading == ReadingForModel && (_followsImage || !_keepsLineBreaks);
    if (repeatsLockedSpace || startsWithHiddenSpace) [self hideLeadingPadding];
    if (_units.count == 0) return;
    Piece *piece = editablePiece(_unitsStart, _units);
    [_units removeAllObjects];
    BOOL isIndentation = _keepsLineBreaks && _reading == ReadingForPlainCopy;
    if (!startsLine || isIndentation || !isBlank(piece.text)) [self addPiece:piece];
}

- (void)addPiece:(Piece *)piece {
    NSRange beforePiece = NSMakeRange([piece.origin range].location, 0);
    NSString *textBefore = _pieces.lastObject.text;
    if (!textBefore) {
        _startsWithLineBreak = _lineBreaks > 0;
    } else if (_lineBreaks > 0) {
        // Models shorten longer runs of blank lines.
        NSUInteger shown = _reading == ReadingForModel ? MIN(_lineBreaks, 2) : _lineBreaks;
        [_pieces addObject:lockedPiece([@"" stringByPaddingToLength:shown withString:@"\n" startingAtIndex:0], beforePiece)];
    } else if (_followsImage && attachesToTheWordBefore(piece.text)) {
        [self hideTrailingPadding];
    } else if (_followsImage && endsWithWord(textBefore) && startsWithWord(piece.text)) {
        [_pieces addObject:lockedPiece(@" ", beforePiece)];
    }
    _lineBreaks = 0;
    _followsImage = NO;
    [_pieces addObject:piece];
    _length += piece.text.length;
}

@end

@implementation HtmlMessage {
    NSString *_html;
    NSArray<Piece *> *_pieces;
    NSDictionary<NSPasteboardType, NSData *> *_chromiumMetadata;
}

static NSArray<Piece *> *piecesOf(NSString *html, Reading reading) {
    HtmlReader *reader = [[HtmlReader alloc] initWithHtml:html reading:reading];
    return [reader readAll] ? reader.pieces : nil;
}

static BOOL holdsAPrivateFormat(NSPasteboard *pasteboard) {
    NSData *customData = [pasteboard dataForType:kChromiumCustomDataType];
    if (!customData) return NO;
    NSArray<NSString *> *entries = decodedChromiumCustomData(customData).allKeys;
    return !entries || ![[NSSet setWithArray:entries] isSubsetOfSet:names(@"public.utf8-plain-text public.html text/plain text/html")];
}

+ (instancetype)messageOnPasteboard:(NSPasteboard *)pasteboard {
    if (holdsAPrivateFormat(pasteboard) || pasteboard.pasteboardItems.count > 1) return nil;
    NSData *data = [pasteboard dataForType:NSPasteboardTypeHTML];
    NSString *html = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
    if (!html) return nil;
    NSArray<Piece *> *pieces = piecesOf(html, ReadingForModel);
    if (!pieces || !piecesOf(html, ReadingForPlainCopy)) return nil;

    HtmlMessage *message = [[self alloc] init];
    message->_html = html;
    message->_pieces = withEditablePiecesAroundLockedOnes(pieces);
    message->_chromiumMetadata = chromiumMetadataOn(pasteboard);
    return message;
}

- (NSString *)originalText {
    return self.text;
}

- (NSString *)text {
    return textOfPieces(_pieces);
}

static NSString *htmlOfUnitsRevisedTo(NSArray<HtmlUnit *> *units, NSString *revised) {
    NSMutableAttributedString *original = [[NSMutableAttributedString alloc] init];
    [units enumerateObjectsUsingBlock:^(HtmlUnit *unit, NSUInteger index, BOOL *stop) {
        [original appendAttributedString:[[NSAttributedString alloc] initWithString:unit.text attributes:@{kUnitIndex: @(index)}]];
    }];
    NSAttributedString *aligned = revisedTextStyledLike(original, revised);
    NSMutableString *html = [NSMutableString string];
    [revised enumerateSubstringsInRange:NSMakeRange(0, revised.length)
                                options:NSStringEnumerationByComposedCharacterSequences
                             usingBlock:^(NSString *character, NSRange range, NSRange enclosing, BOOL *stop) {
        HtmlUnit *unit = units[[[aligned attribute:kUnitIndex atIndex:range.location effectiveRange:nil] unsignedIntegerValue]];
        BOOL isUnescaped = [unit.html isEqualToString:unit.text];
        [html appendString:[unit.text isEqualToString:character] && !isUnescaped ? unit.html : escaped(character)];
    }];
    return html;
}

static NSString *withoutSpacesBetweenTags(NSString *html) {
    NSString *pattern = @"(<!--[\\s\\S]*?-->|</?[A-Za-z](?:[^>\"']|\"[^\"]*\"|'[^']*')*+>)|\\s+";
    return [html stringByReplacingOccurrencesOfString:pattern withString:@"$1" options:NSRegularExpressionSearch range:NSMakeRange(0, html.length)];
}

static NSUInteger spacesAtTheEndOf(NSString *text) {
    return [text rangeOfString:@" *$" options:NSRegularExpressionSearch].length;
}

- (NSString *)htmlWithTexts:(NSArray<NSString *> *)texts {
    NSMutableString *html = [NSMutableString string];
    __block NSUInteger copied = 0;
    __block BOOL lostASpace = NO;
    void (^copyUpTo)(NSUInteger) = ^(NSUInteger end) {
        [html appendString:[self->_html substringWithRange:NSMakeRange(copied, end - copied)]];
        copied = end;
    };
    [_pieces enumerateObjectsUsingBlock:^(Piece *piece, NSUInteger i, BOOL *stop) {
        HtmlSpan *span = piece.origin;
        if (!span) {
            BOOL isFirst = i == 0 && self->_pieces.count > 1;
            if (isFirst) copyUpTo([self->_pieces[1].origin range].location);
            [html appendString:escaped(texts[i])];
            return;
        }
        NSUInteger gapStart = html.length;
        copyUpTo(span.range.location);
        // A browser hides these spaces only while there is one before them.
        if (lostASpace) [html setString:[[html substringToIndex:gapStart] stringByAppendingString:withoutSpacesBetweenTags([html substringFromIndex:gapStart])]];
        lostASpace = spacesAtTheEndOf(texts[i]) < spacesAtTheEndOf(piece.text);
        if (piece.locked) {
            copyUpTo(NSMaxRange(span.range));
        } else {
            [html appendString:htmlOfUnitsRevisedTo(span.units, texts[i])];
            copied = NSMaxRange(span.range);
        }
    }];
    copyUpTo(_html.length);
    return html;
}

- (NSString *)textRevisedTo:(NSString *)revised {
    return [textsOfPiecesRevisedTo(_pieces, revised) componentsJoinedByString:@""];
}

- (NSDictionary<NSPasteboardType, NSData *> *)pasteboardDataRevisedTo:(NSString *)revised {
    NSArray<NSString *> *texts = textsOfPiecesRevisedTo(_pieces, revised);
    if (!texts) return nil;
    NSMutableDictionary<NSPasteboardType, NSData *> *data = [_chromiumMetadata mutableCopy];
    NSString *html = [self htmlWithTexts:texts];
    data[NSPasteboardTypeHTML] = [html dataUsingEncoding:NSUTF8StringEncoding];
    data[NSPasteboardTypeString] = [textOfPieces(piecesOf(html, ReadingForPlainCopy)) dataUsingEncoding:NSUTF8StringEncoding];
    return data;
}

@end
