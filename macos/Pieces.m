#import "Pieces.h"
#import "Restyle.h"

static NSAttributedStringKey const kPieceIndex = @"PieceIndex";

@implementation Piece

- (instancetype)initWithText:(NSString *)text locked:(BOOL)locked origin:(id)origin {
    if (!(self = [super init])) return nil;
    _text = [text copy];
    _locked = locked;
    _origin = origin;
    return self;
}

+ (instancetype)editable:(NSString *)text origin:(id)origin {
    return [[self alloc] initWithText:text locked:NO origin:origin];
}

+ (instancetype)locked:(NSString *)text origin:(id)origin {
    return [[self alloc] initWithText:text locked:YES origin:origin];
}

@end

NSString *textOfPieces(NSArray<Piece *> *pieces) {
    return [[pieces valueForKey:@"text"] componentsJoinedByString:@""];
}

NSArray<Piece *> *withEditablePiecesAroundLockedOnes(NSArray<Piece *> *pieces) {
    NSMutableArray<Piece *> *surrounded = [NSMutableArray array];
    for (Piece *piece in pieces) {
        BOOL followsEditable = surrounded.count > 0 && !surrounded.lastObject.locked;
        if (piece.locked && !followsEditable) [surrounded addObject:[Piece editable:@"" origin:nil]];
        [surrounded addObject:piece];
    }
    if (surrounded.lastObject.locked) [surrounded addObject:[Piece editable:@"" origin:nil]];
    return surrounded;
}

static NSArray<NSMutableString *> *splitByAlignment(NSArray<Piece *> *pieces, NSString *revised) {
    NSMutableAttributedString *original = [[NSMutableAttributedString alloc] init];
    NSMutableArray<NSMutableString *> *texts = [NSMutableArray array];
    [pieces enumerateObjectsUsingBlock:^(Piece *piece, NSUInteger index, BOOL *stop) {
        [original appendAttributedString:[[NSAttributedString alloc] initWithString:piece.text attributes:@{kPieceIndex: @(index)}]];
        [texts addObject:[NSMutableString string]];
    }];
    NSAttributedString *aligned = revisedTextStyledLike(original, revised);
    [aligned enumerateAttribute:kPieceIndex
                        inRange:NSMakeRange(0, aligned.length)
                        options:0
                     usingBlock:^(NSNumber *index, NSRange range, BOOL *stop) {
        [texts[index.unsignedIntegerValue] appendString:[revised substringWithRange:range]];
    }];
    return texts;
}

// Models drop a space before a line break. The original text is written back, so that changes nothing.
static NSRange rangeWithoutEdgeSpaces(NSString *lockedText, NSString *found) {
    NSString *trimmed = [lockedText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    return [found rangeOfString:trimmed options:NSLiteralSearch];
}

static NSRange rangeAsWholeWords(NSString *lockedText, NSString *found) {
    NSString *notInsideAWord = @"(?!(?<=\\w)\\w)";
    NSString *pattern = [NSString stringWithFormat:@"%@%@%@", notInsideAWord, [NSRegularExpression escapedPatternForString:lockedText], notInsideAWord];
    return [found rangeOfString:pattern options:NSRegularExpressionSearch];
}

static BOOL runsInto(NSString *text, NSString *next) {
    NSCharacterSet *lineBreaks = [NSCharacterSet newlineCharacterSet];
    return text.length > 0 && next.length > 0 && ![lineBreaks characterIsMember:[text characterAtIndex:text.length - 1]] &&
           ![lineBreaks characterIsMember:[next characterAtIndex:0]];
}

static BOOL putsASpaceBack(NSArray<Piece *> *pieces, NSUInteger index, NSArray<NSString *> *texts) {
    NSString *lockedText = pieces[index].text;
    return ([lockedText hasPrefix:@" "] && runsInto(texts[index - 1], lockedText)) ||
           ([lockedText hasSuffix:@" "] && runsInto(lockedText, texts[index + 1]));
}

// The alignment counts text added beside a locked piece as part of that piece.
NSArray<NSString *> *textsOfPiecesRevisedTo(NSArray<Piece *> *pieces, NSString *revised) {
    if (textOfPieces(pieces).length == 0) return nil;
    NSArray<NSMutableString *> *texts = splitByAlignment(pieces, revised);
    NSMutableIndexSet *withoutEdgeSpaces = [NSMutableIndexSet indexSet];
    for (NSUInteger i = 0; i < pieces.count; i++) {
        if (!pieces[i].locked) continue;
        NSString *lockedText = pieces[i].text, *found = [texts[i] copy];
        NSRange kept = rangeAsWholeWords(lockedText, found);
        if (kept.location == NSNotFound) kept = [found rangeOfString:lockedText options:NSLiteralSearch];
        if (kept.location == NSNotFound) {
            kept = rangeWithoutEdgeSpaces(lockedText, found);
            [withoutEdgeSpaces addIndex:i];
        }
        if (kept.location == NSNotFound) return nil;
        [texts[i - 1] appendString:[found substringToIndex:kept.location]];
        [texts[i + 1] insertString:[found substringFromIndex:NSMaxRange(kept)] atIndex:0];
        [texts[i] setString:lockedText];
    }
    NSUInteger spoiled = [withoutEdgeSpaces indexPassingTest:^BOOL(NSUInteger i, BOOL *stop) {
        return putsASpaceBack(pieces, i, texts);
    }];
    return spoiled == NSNotFound ? texts : nil;
}
