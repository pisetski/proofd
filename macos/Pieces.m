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

// Models drop repeated and non-breaking spaces. The original text is written back, so that changes nothing.
static NSString *withSingleSpaces(NSString *text) {
    return [text stringByReplacingOccurrencesOfString:@"[ \u00A0]+" withString:@" " options:NSRegularExpressionSearch range:NSMakeRange(0, text.length)];
}

NSArray<Piece *> *withEditablePiecesAroundLockedOnes(NSArray<Piece *> *pieces) {
    NSMutableArray<Piece *> *surrounded = [NSMutableArray array];
    for (Piece *piece in pieces) {
        BOOL followsEditable = surrounded.count > 0 && !surrounded.lastObject.locked;
        if (piece.locked && !followsEditable) [surrounded addObject:[Piece editable:@"" origin:nil]];
        [surrounded addObject:piece.locked ? [Piece locked:withSingleSpaces(piece.text) origin:piece.origin] : piece];
    }
    if (surrounded.lastObject.locked) [surrounded addObject:[Piece editable:@"" origin:nil]];
    return surrounded;
}

static NSUInteger lengthOfMatch(NSString *pattern, NSString *text) {
    return [text rangeOfString:pattern options:NSRegularExpressionSearch].length;
}

static BOOL shareAWord(Piece *piece, Piece *next, NSUInteger wordLength) {
    NSUInteger ending = lengthOfMatch(@"[\\p{L}\\p{M}\\p{N}]+['’._,]?$", piece.text);
    NSUInteger starting = lengthOfMatch(@"^['’._,]?[\\p{L}\\p{M}\\p{N}]+", next.text);
    return ending > 0 && starting > 0 && wordLength > MAX(ending, starting);
}

// The alignment spreads a corrected word evenly over what it replaces, which can be the end of one piece and the start of the next.
static NSAttributedString *withWholeWords(NSAttributedString *aligned, NSArray<Piece *> *pieces) {
    NSMutableAttributedString *whole = [aligned mutableCopy];
    [aligned.string enumerateSubstringsInRange:NSMakeRange(0, aligned.length)
                                       options:NSStringEnumerationByWords
                                    usingBlock:^(NSString *text, NSRange word, NSRange enclosing, BOOL *stopWords) {
        __block NSNumber *longest = nil, *previous = nil;
        __block NSUInteger longestLength = 0;
        __block BOOL staysSplit = NO;
        [aligned enumerateAttribute:kPieceIndex inRange:word options:0 usingBlock:^(NSNumber *index, NSRange part, BOOL *stop) {
            Piece *before = previous ? pieces[previous.unsignedIntegerValue] : nil;
            staysSplit = staysSplit || (before && shareAWord(before, pieces[index.unsignedIntegerValue], word.length));
            if (part.length > longestLength) {
                longest = index;
                longestLength = part.length;
            }
            previous = index;
        }];
        if (!staysSplit && longest) [whole addAttribute:kPieceIndex value:longest range:word];
    }];
    return whole;
}

static NSArray<NSMutableString *> *splitByAlignment(NSArray<Piece *> *pieces, NSString *revised) {
    NSMutableAttributedString *original = [[NSMutableAttributedString alloc] init];
    NSMutableArray<NSMutableString *> *texts = [NSMutableArray array];
    [pieces enumerateObjectsUsingBlock:^(Piece *piece, NSUInteger index, BOOL *stop) {
        [original appendAttributedString:[[NSAttributedString alloc] initWithString:piece.text attributes:@{kPieceIndex: @(index)}]];
        [texts addObject:[NSMutableString string]];
    }];
    NSAttributedString *aligned = withWholeWords(revisedTextStyledLike(original, revised), pieces);
    [aligned enumerateAttribute:kPieceIndex
                        inRange:NSMakeRange(0, aligned.length)
                        options:0
                     usingBlock:^(NSNumber *index, NSRange range, BOOL *stop) {
        [texts[index.unsignedIntegerValue] appendString:[revised substringWithRange:range]];
    }];
    return texts;
}

static NSRange rangeAsWholeWords(NSString *lockedText, NSString *found, NSStringCompareOptions options) {
    NSString *notInsideAWord = @"(?!(?<=\\w)\\w)";
    NSString *pattern = [NSString stringWithFormat:@"%@%@%@", notInsideAWord, [NSRegularExpression escapedPatternForString:lockedText], notInsideAWord];
    return [found rangeOfString:pattern options:NSRegularExpressionSearch | options];
}

// Models drop a space before a line break and lowercase titles. The original text is written back, so that changes nothing.
static NSRange rangeWithoutEdgeSpaces(NSString *lockedText, NSString *found) {
    NSString *trimmed = [lockedText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSRange exact = [found rangeOfString:trimmed options:NSLiteralSearch];
    if (exact.location != NSNotFound || trimmed.length == 0) return exact;
    NSRange withItsSpaces = rangeAsWholeWords(lockedText, found, NSCaseInsensitiveSearch);
    return withItsSpaces.location != NSNotFound ? withItsSpaces : rangeAsWholeWords(trimmed, found, NSCaseInsensitiveSearch);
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
static NSArray<NSString *> *textsByAlignment(NSArray<Piece *> *pieces, NSString *revised) {
    NSArray<NSMutableString *> *texts = splitByAlignment(pieces, revised);
    NSMutableIndexSet *withoutEdgeSpaces = [NSMutableIndexSet indexSet];
    for (NSUInteger i = 0; i < pieces.count; i++) {
        if (!pieces[i].locked) continue;
        NSString *lockedText = pieces[i].text, *found = [texts[i] copy];
        NSRange kept = rangeAsWholeWords(lockedText, found, 0);
        if (kept.location == NSNotFound) kept = [found rangeOfString:lockedText options:NSLiteralSearch];
        if (kept.location == NSNotFound) {
            kept = rangeWithoutEdgeSpaces(lockedText, found);
            if (kept.length < lockedText.length) [withoutEdgeSpaces addIndex:i];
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

static NSArray<NSNumber *> *placesOf(NSString *text, NSString *whole) {
    NSMutableArray<NSNumber *> *places = [NSMutableArray array];
    for (NSRange rest = NSMakeRange(0, whole.length), found; rest.length > 0; rest = NSMakeRange(NSMaxRange(found), whole.length - NSMaxRange(found))) {
        found = [whole rangeOfString:text options:NSLiteralSearch range:rest];
        if (found.location == NSNotFound) break;
        [places addObject:@(found.location)];
    }
    return places;
}

// The alignment compares whole words, so it can't split "docsfor" into a locked "docs" and " for".
static NSArray<NSString *> *textsByPlace(NSArray<Piece *> *pieces, NSString *revised) {
    NSString *original = textOfPieces(pieces);
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    NSMutableArray<Piece *> *editable = [NSMutableArray array];
    NSUInteger originalEnd = 0, revisedEnd = 0;
    for (Piece *piece in pieces) {
        if (piece.locked) {
            NSArray<NSNumber *> *before = placesOf(piece.text, original), *after = placesOf(piece.text, revised);
            NSUInteger nth = [before indexOfObject:@(originalEnd)];
            if (nth == NSNotFound || before.count != after.count || after[nth].unsignedIntegerValue < revisedEnd) return nil;
            NSUInteger start = after[nth].unsignedIntegerValue;
            [texts addObjectsFromArray:splitByAlignment(editable, [revised substringWithRange:NSMakeRange(revisedEnd, start - revisedEnd)])];
            [texts addObject:piece.text];
            [editable removeAllObjects];
            revisedEnd = start + piece.text.length;
        } else {
            [editable addObject:piece];
        }
        originalEnd += piece.text.length;
    }
    [texts addObjectsFromArray:splitByAlignment(editable, [revised substringFromIndex:revisedEnd])];
    return texts;
}

NSArray<NSString *> *textsOfPiecesRevisedTo(NSArray<Piece *> *pieces, NSString *revised) {
    if (textOfPieces(pieces).length == 0) return nil;
    return textsByAlignment(pieces, revised) ?: textsByPlace(pieces, revised);
}
