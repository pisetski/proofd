#import "SlackMessage.h"
#import "ChromiumCustomData.h"
#import "Pieces.h"

static NSString *const kSlackEntry = @"slack/texty";
static NSString *const kPlainTextEntry = @"public.utf8-plain-text";
static NSString *const kUnknownObject = @"\uFFFC";

// Slack keeps a message as a Quill Delta, a list of inserts ("ops"), where a line's style is on its line break.
// The origin of a piece is the ops it came from, or nil for text the message didn't have.
@implementation SlackMessage {
    NSArray<Piece *> *_pieces;
    NSDictionary *_delta;
    NSDictionary<NSPasteboardType, NSData *> *_chromiumMetadata;
}

static NSString *slackEntryOn(NSPasteboard *pasteboard) {
    NSData *customData = [pasteboard dataForType:kChromiumCustomDataType];
    return customData ? decodedChromiumCustomData(customData)[kSlackEntry] : nil;
}

static BOOL hasOnly(NSDictionary *attributes, NSArray<NSString *> *names) {
    return [[NSSet setWithArray:attributes.allKeys] isSubsetOfSet:[NSSet setWithArray:names]];
}

static BOOL isEditableStyle(NSDictionary *attributes) {
    return hasOnly(attributes, @[@"bold", @"italic", @"strike", @"underline"]);
}

static BOOL isEditableLineStyle(NSDictionary *attributes) {
    return hasOnly(attributes, @[@"list", @"indent"]);
}

static BOOL isLineBreak(NSDictionary *op) {
    return [op[@"insert"] isEqual:@"\n"];
}

static BOOL endsCodeOrQuoteLine(NSDictionary *op) {
    return isLineBreak(op) && (op[@"attributes"][@"code-block"] || op[@"attributes"][@"blockquote"]);
}

static NSString *textOfOp(NSDictionary *op) {
    id insert = op[@"insert"];
    if ([insert isKindOfClass:[NSString class]]) return insert;
    id emoji = insert[@"slackemoji"];
    id name = [emoji isKindOfClass:[NSDictionary class]] ? emoji[@"text"] : nil;
    BOOL isNamed = [name isKindOfClass:[NSString class]] && [name length] > 0;
    return isNamed ? name : kUnknownObject;
}

static NSString *textOfOps(NSArray<NSDictionary *> *ops) {
    NSMutableString *text = [NSMutableString string];
    for (NSDictionary *op in ops) [text appendString:textOfOp(op)];
    return text;
}

static NSDictionary *withInsert(NSDictionary *op, NSString *text) {
    NSMutableDictionary *changed = op ? [op mutableCopy] : [NSMutableDictionary dictionary];
    changed[@"insert"] = text;
    return changed;
}

static BOOL isPlainLineBreak(NSDictionary *op) {
    return isLineBreak(op) && [op[@"attributes"] count] == 0;
}

static BOOL holdsCodeOrQuote(Piece *piece) {
    for (NSDictionary *op in piece.origin) {
        if (endsCodeOrQuoteLine(op)) return YES;
    }
    return NO;
}

// The model gets one blank line in place of code or a quote and the blank lines around it, so it can't change them.
static void addToHiddenBlock(NSArray<NSDictionary *> *line, NSMutableArray<Piece *> *pieces) {
    if (holdsCodeOrQuote(pieces.lastObject)) {
        Piece *block = pieces.lastObject;
        pieces[pieces.count - 1] = [Piece locked:block.text origin:[block.origin arrayByAddingObjectsFromArray:line]];
        return;
    }
    NSMutableArray<NSDictionary *> *ops = [line mutableCopy];
    BOOL endsLineBefore = isPlainLineBreak([pieces.lastObject.origin firstObject]);
    while (isPlainLineBreak([pieces.lastObject.origin firstObject])) {
        [ops replaceObjectsInRange:NSMakeRange(0, 0) withObjectsFromArray:pieces.lastObject.origin];
        [pieces removeLastObject];
    }
    BOOL needsLineBreakBefore = endsLineBefore && ![pieces.lastObject.text hasSuffix:@"\n"];
    [pieces addObject:[Piece locked:needsLineBreakBefore ? @"\n\n" : @"\n" origin:ops]];
}

static Piece *pieceOfOp(NSDictionary *op) {
    NSDictionary *attributes = op[@"attributes"];
    BOOL isText = [op[@"insert"] isKindOfClass:[NSString class]];
    BOOL isInlineCode = isText && attributes[@"code"] && !isLineBreak(op);
    NSString *text = isInlineCode ? [NSString stringWithFormat:@"`%@`", textOfOp(op)] : textOfOp(op);
    BOOL isEditable = isText && (isLineBreak(op) ? attributes.count == 0 : isEditableStyle(attributes));
    return isEditable ? [Piece editable:text origin:@[op]] : [Piece locked:text origin:@[op]];
}

// Without its line break, the line before would take the style of the line after.
static void lockLineBreakBefore(NSMutableArray<Piece *> *pieces) {
    Piece *last = pieces.lastObject;
    if (last) pieces[pieces.count - 1] = [Piece locked:last.text origin:last.origin];
}

// Models shorten longer runs of blank lines.
static void addToBlankLines(NSDictionary *lineBreak, NSMutableArray<Piece *> *pieces) {
    NSArray<NSDictionary *> *ops = @[lineBreak];
    if (isPlainLineBreak([pieces.lastObject.origin firstObject])) {
        ops = [pieces.lastObject.origin arrayByAddingObject:lineBreak];
        [pieces removeLastObject];
    }
    [pieces addObject:[Piece locked:[pieces.lastObject.text hasSuffix:@"\n"] ? @"\n" : @"\n\n" origin:ops]];
}

static void addLine(NSArray<NSDictionary *> *line, NSMutableArray<Piece *> *pieces) {
    NSDictionary *style = isLineBreak(line.lastObject) ? line.lastObject[@"attributes"] : nil;
    BOOL isBlank = line.count == 1 && isPlainLineBreak(line.lastObject);
    if (endsCodeOrQuoteLine(line.lastObject) || (isBlank && holdsCodeOrQuote(pieces.lastObject))) {
        addToHiddenBlock(line, pieces);
        return;
    }
    if (isBlank && pieces.count > 0) {
        addToBlankLines(line.lastObject, pieces);
        return;
    }
    if (style.count > 0) lockLineBreakBefore(pieces);
    if (isEditableStyle(style) || isEditableLineStyle(style)) {
        for (NSDictionary *op in line) [pieces addObject:pieceOfOp(op)];
    } else {
        [pieces addObject:[Piece locked:textOfOps(line) origin:line]];
    }
}

static BOOL isInsert(id op) {
    if (![op isKindOfClass:[NSDictionary class]]) return NO;
    id insert = op[@"insert"], attributes = op[@"attributes"];
    BOOL insertsContent = [insert isKindOfClass:[NSString class]] || [insert isKindOfClass:[NSDictionary class]];
    return insertsContent && (!attributes || [attributes isKindOfClass:[NSDictionary class]]);
}

static NSArray<NSDictionary *> *splitAtLineBreaks(NSDictionary *op) {
    if (![op[@"insert"] isKindOfClass:[NSString class]]) return @[op];
    NSMutableArray<NSDictionary *> *parts = [NSMutableArray array];
    [[op[@"insert"] componentsSeparatedByString:@"\n"] enumerateObjectsUsingBlock:^(NSString *text, NSUInteger i, BOOL *stop) {
        if (i > 0) [parts addObject:withInsert(op, @"\n")];
        if (text.length > 0) [parts addObject:withInsert(op, text)];
    }];
    return parts;
}

static NSArray<Piece *> *piecesOfOps(id ops) {
    if (![ops isKindOfClass:[NSArray class]]) return nil;
    NSMutableArray<Piece *> *pieces = [NSMutableArray array];
    NSMutableArray<NSDictionary *> *line = [NSMutableArray array];
    for (id op in ops) {
        if (!isInsert(op)) return nil;
        for (NSDictionary *part in splitAtLineBreaks(op)) {
            [line addObject:part];
            if (!isLineBreak(part)) continue;
            addLine([line copy], pieces);
            [line removeAllObjects];
        }
    }
    if (line.count > 0) addLine(line, pieces);
    return withEditablePiecesAroundLockedOnes(pieces);
}

+ (instancetype)messageOnPasteboard:(NSPasteboard *)pasteboard {
    NSData *json = [slackEntryOn(pasteboard) dataUsingEncoding:NSUTF8StringEncoding];
    id delta = json ? [NSJSONSerialization JSONObjectWithData:json options:0 error:nil] : nil;
    if (![delta isKindOfClass:[NSDictionary class]]) return nil;
    NSArray<Piece *> *pieces = piecesOfOps(delta[@"ops"]);
    if (!pieces) return nil;
    SlackMessage *message = [[self alloc] init];
    message->_pieces = pieces;
    message->_delta = delta;
    message->_chromiumMetadata = chromiumMetadataOn(pasteboard);
    return message;
}

- (NSString *)originalText {
    return self.text;
}

- (NSString *)text {
    return textOfPieces(_pieces);
}

- (NSArray<NSDictionary *> *)opsWithTexts:(NSArray<NSString *> *)texts {
    NSMutableArray<NSDictionary *> *ops = [NSMutableArray array];
    [_pieces enumerateObjectsUsingBlock:^(Piece *piece, NSUInteger i, BOOL *stop) {
        if (piece.locked) [ops addObjectsFromArray:piece.origin];
        else if (texts[i].length > 0) [ops addObject:withInsert([piece.origin firstObject], texts[i])];
    }];
    return ops;
}

static BOOL areTextInOneStyle(NSDictionary *op, NSDictionary *next) {
    BOOL areText = [op[@"insert"] isKindOfClass:[NSString class]] && [next[@"insert"] isKindOfClass:[NSString class]];
    NSDictionary *style = op[@"attributes"] ?: @{}, *nextStyle = next[@"attributes"] ?: @{};
    return areText && isEditableStyle(style) && [style isEqual:nextStyle];
}

static NSArray<NSDictionary *> *joinedWhereTheStyleIsTheSame(NSArray<NSDictionary *> *ops) {
    NSMutableArray<NSDictionary *> *joined = [NSMutableArray array];
    for (NSDictionary *op in ops) {
        NSDictionary *last = joined.lastObject;
        if (areTextInOneStyle(last, op)) {
            joined[joined.count - 1] = withInsert(last, [last[@"insert"] stringByAppendingString:op[@"insert"]]);
        } else {
            [joined addObject:op];
        }
    }
    return joined;
}

static NSString *plainTextOfOps(NSArray<NSDictionary *> *ops) {
    NSMutableString *plain = [NSMutableString string];
    NSString *lastUrl = nil;
    for (NSDictionary *op in ops) {
        id link = op[@"attributes"][@"slackslug"];
        id url = [link isKindOfClass:[NSDictionary class]] ? link[@"url"] : nil;
        NSString *text = [url isKindOfClass:[NSString class]] ? url : textOfOp(op);
        if (!url || ![url isEqual:lastUrl]) [plain appendString:text];
        lastUrl = url;
    }
    return [plain stringByReplacingOccurrencesOfString:kUnknownObject withString:@""];
}

- (NSString *)textRevisedTo:(NSString *)revised {
    return [textsOfPiecesRevisedTo(_pieces, revised) componentsJoinedByString:@""];
}

- (NSDictionary<NSPasteboardType, NSData *> *)pasteboardDataRevisedTo:(NSString *)revised {
    NSArray<NSString *> *texts = textsOfPiecesRevisedTo(_pieces, revised);
    if (!texts) return nil;
    NSArray<NSDictionary *> *ops = [self opsWithTexts:texts];
    NSMutableDictionary *delta = [_delta mutableCopy];
    delta[@"ops"] = joinedWhereTheStyleIsTheSame(ops);
    NSData *json = [NSJSONSerialization dataWithJSONObject:delta options:NSJSONWritingWithoutEscapingSlashes error:nil];
    NSString *plain = plainTextOfOps(ops);

    NSMutableDictionary<NSPasteboardType, NSData *> *data = [_chromiumMetadata mutableCopy];
    data[NSPasteboardTypeString] = [plain dataUsingEncoding:NSUTF8StringEncoding];
    data[kChromiumCustomDataType] = encodedChromiumCustomData(@{
        kSlackEntry: [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding],
        kPlainTextEntry: plain,
    });
    return data;
}

@end
