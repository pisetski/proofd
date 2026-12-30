#import "Review.h"
#import "Restyle.h"

static const NSUInteger kLongestWholeText = 240;
static const NSUInteger kLongestWholeChange = 120;
static const NSUInteger kMostWholeLineBreaks = 5;
static const NSUInteger kMostLineBreaksBesideAChange = 2;

@implementation Stretch

+ (instancetype)stretchOf:(StretchKind)kind text:(NSString *)text {
    Stretch *stretch = [[self alloc] init];
    stretch->_kind = kind;
    stretch->_text = [text copy];
    return stretch;
}

@end

typedef struct {
    NSRange original;
    NSRange revised;
} Change;

static BOOL isPartOfAWord(NSString *text, NSUInteger index) {
    if (index >= text.length) return NO;
    unichar character = [text characterAtIndex:index];
    return character == '\'' || character == 0x2019 || [[NSCharacterSet alphanumericCharacterSet] characterIsMember:character];
}

static BOOL splitsAWordAt(NSUInteger index, NSString *text) {
    return index > 0 && isPartOfAWord(text, index - 1) && isPartOfAWord(text, index);
}

static NSRange grownToWordStart(NSRange range, NSString *text) {
    NSUInteger start = range.location;
    while (start > 0 && isPartOfAWord(text, start - 1)) start--;
    return NSMakeRange(start, NSMaxRange(range) - start);
}

static NSRange grownToWordEnd(NSRange range, NSString *text) {
    NSUInteger end = NSMaxRange(range);
    while (isPartOfAWord(text, end)) end++;
    return NSMakeRange(range.location, end - range.location);
}

static BOOL isPunctuation(NSString *text) {
    NSString *visible = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    return [visible stringByTrimmingCharactersInSet:[NSCharacterSet punctuationCharacterSet]].length == 0;
}

static BOOL changesOnlyPunctuation(Change change, NSString *original, NSString *revised) {
    NSString *was = [original substringWithRange:change.original], *is = [revised substringWithRange:change.revised];
    BOOL changesOnlySpaces = [[was stringByAppendingString:is] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]].length == 0;
    return isPunctuation(was) && isPunctuation(is) && !changesOnlySpaces;
}

static Change grownToWholeWords(Change change, NSString *original, NSString *revised) {
    if (changesOnlyPunctuation(change, original, revised)) {
        return (Change){
            grownToWordEnd(grownToWordStart(change.original, original), original),
            grownToWordEnd(grownToWordStart(change.revised, revised), revised),
        };
    }
    BOOL splitsStart = splitsAWordAt(change.original.location, original) || splitsAWordAt(change.revised.location, revised);
    BOOL splitsEnd = splitsAWordAt(NSMaxRange(change.original), original) || splitsAWordAt(NSMaxRange(change.revised), revised);
    if (splitsStart) change = (Change){grownToWordStart(change.original, original), grownToWordStart(change.revised, revised)};
    if (splitsEnd) change = (Change){grownToWordEnd(change.original, original), grownToWordEnd(change.revised, revised)};
    return change;
}

static NSData *changesBetween(NSString *original, NSString *revised) {
    NSMutableData *changes = [NSMutableData data];
    enumerateDifferences(original, revised, ^(NSRange was, NSRange is) {
        Change change = grownToWholeWords((Change){was, is}, original, revised);
        NSUInteger count = changes.length / sizeof change;
        Change *last = count > 0 ? (Change *)changes.mutableBytes + count - 1 : NULL;
        if (last && NSMaxRange(last->original) >= change.original.location) {
            last->original = NSUnionRange(last->original, change.original);
            last->revised = NSUnionRange(last->revised, change.revised);
        } else {
            [changes appendBytes:&change length:sizeof change];
        }
    });
    return changes;
}

static void addStretch(NSMutableArray<Stretch *> *stretches, StretchKind kind, NSString *text) {
    if (text.length > 0) [stretches addObject:[Stretch stretchOf:kind text:text]];
}

NSArray<Stretch *> *stretchesBetween(NSString *original, NSString *revised) {
    NSData *changesData = changesBetween(original, revised);
    const Change *changes = changesData.bytes;
    NSMutableArray<Stretch *> *stretches = [NSMutableArray array];
    NSUInteger shown = 0;
    for (NSUInteger i = 0; i < changesData.length / sizeof(Change); i++) {
        addStretch(stretches, StretchKept, [revised substringWithRange:NSMakeRange(shown, changes[i].revised.location - shown)]);
        addStretch(stretches, StretchRemoved, [original substringWithRange:changes[i].original]);
        addStretch(stretches, StretchAdded, [revised substringWithRange:changes[i].revised]);
        shown = NSMaxRange(changes[i].revised);
    }
    addStretch(stretches, StretchKept, [revised substringFromIndex:shown]);
    return stretches;
}

static NSString *trimmed(NSString *text) {
    return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSUInteger numberOfLineBreaks(NSString *text) {
    return [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]].count - 1;
}

static NSUInteger endOfFirstLines(NSString *text) {
    NSUInteger lineBreaks = 0;
    for (NSUInteger i = 0; i < text.length; i++) {
        BOOL isLineBreak = [[NSCharacterSet newlineCharacterSet] characterIsMember:[text characterAtIndex:i]];
        if (isLineBreak && ++lineBreaks > kMostLineBreaksBesideAChange) return i;
    }
    return text.length;
}

static NSUInteger startOfLastLines(NSString *text) {
    NSUInteger lineBreaks = 0;
    for (NSUInteger i = text.length; i > 0; i--) {
        BOOL isLineBreak = [[NSCharacterSet newlineCharacterSet] characterIsMember:[text characterAtIndex:i - 1]];
        if (isLineBreak && ++lineBreaks > kMostLineBreaksBesideAChange) return i;
    }
    return 0;
}

static NSUInteger endOfFirstWords(NSString *text, NSUInteger most) {
    if (text.length <= most) return text.length;
    NSRange start = [text rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, most)];
    NSRange space = [text rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet] options:NSBackwardsSearch range:start];
    return space.location == NSNotFound || space.location == 0 ? start.length : space.location;
}

static NSUInteger startOfLastWords(NSString *text, NSUInteger most) {
    if (text.length <= most) return 0;
    NSUInteger characterBefore = text.length - most - 1;
    NSRange end = [text rangeOfComposedCharacterSequencesForRange:NSMakeRange(characterBefore, text.length - characterBefore)];
    NSRange space = [text rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet] options:0 range:end];
    BOOL hasWordAfter = space.location != NSNotFound && NSMaxRange(space) < text.length;
    return hasWordAfter ? NSMaxRange(space) : end.location;
}

static NSString *withoutTheMiddle(NSString *text, BOOL followsChange, BOOL precedesChange, NSUInteger mostBesideAChange) {
    NSUInteger from = followsChange ? MIN(endOfFirstWords(text, mostBesideAChange), endOfFirstLines(text)) : 0;
    NSUInteger to = precedesChange ? MAX(startOfLastWords(text, mostBesideAChange), startOfLastLines(text)) : text.length;
    if (to <= from) return text;
    NSString *leftOut = [text substringWithRange:NSMakeRange(from, to - from)];
    BOOL leavesOutALineBreak = [leftOut rangeOfCharacterFromSet:[NSCharacterSet newlineCharacterSet]].location != NSNotFound;
    NSString *cut = !followsChange ? @"… " : !precedesChange ? @" …" : leavesOutALineBreak ? @" …\n… " : @" … ";
    if (trimmed(leftOut).length == 0 && leftOut.length <= cut.length) return text;
    return [NSString stringWithFormat:@"%@%@%@", [text substringToIndex:from], cut, [text substringFromIndex:to]];
}

NSArray<Stretch *> *withoutTextFarFromChanges(NSArray<Stretch *> *stretches, NSUInteger mostBesideAChange) {
    NSString *all = [[stretches valueForKey:@"text"] componentsJoinedByString:@""];
    if (all.length <= kLongestWholeText && numberOfLineBreaks(all) <= kMostWholeLineBreaks) return stretches;
    NSMutableArray<Stretch *> *shortened = [NSMutableArray array];
    [stretches enumerateObjectsUsingBlock:^(Stretch *stretch, NSUInteger i, BOOL *stop) {
        BOOL followsChange = i > 0, precedesChange = i + 1 < stretches.count;
        if (stretch.kind != StretchKept) followsChange = precedesChange = YES;
        NSUInteger longest = stretch.kind == StretchKept ? mostBesideAChange * (followsChange + precedesChange) : kLongestWholeChange;
        BOOL isLong = stretch.text.length > longest || numberOfLineBreaks(stretch.text) > kMostLineBreaksBesideAChange;
        BOOL canBeCut = isLong && (followsChange || precedesChange);
        [shortened addObject:canBeCut ? [Stretch stretchOf:stretch.kind text:withoutTheMiddle(stretch.text, followsChange, precedesChange, mostBesideAChange)] : stretch];
    }];
    return shortened;
}

static BOOL startsAChange(NSArray<Stretch *> *stretches, NSUInteger index) {
    StretchKind kind = stretches[index].kind;
    BOOL replaces = kind == StretchAdded && index > 0 && stretches[index - 1].kind == StretchRemoved;
    return kind != StretchKept && !replaces;
}

NSUInteger numberOfChanges(NSArray<Stretch *> *stretches) {
    NSUInteger count = 0;
    for (NSUInteger i = 0; i < stretches.count; i++) count += startsAChange(stretches, i);
    return count;
}

NSArray<Stretch *> *upToChange(NSUInteger last, NSArray<Stretch *> *stretches) {
    NSUInteger count = 0;
    for (NSUInteger i = 0; i < stretches.count; i++) {
        count += startsAChange(stretches, i);
        if (count <= last) continue;
        NSArray<Stretch *> *before = [stretches subarrayWithRange:NSMakeRange(0, i)];
        return [before arrayByAddingObject:[Stretch stretchOf:StretchKept text:@"…"]];
    }
    return stretches;
}
