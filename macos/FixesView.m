#import "FixesView.h"
#import "Style.h"
#import <QuartzCore/QuartzCore.h>

static const CGFloat kFontSize = 15;
static const CGFloat kOldFontSize = 13;
static const CGFloat kLineSpacing = 3;
static const CGFloat kMarkOutset = 2;
static const CGFloat kBlockAboveBaseline = 15.5;
static const CGFloat kBlockBelowBaseline = 5.5;
static const CGFloat kBlockHeight = kBlockAboveBaseline + kBlockBelowBaseline;
static const CGFloat kBlockRadius = 6;
static const CGFloat kUnderlineHeight = 3;
static const CGFloat kUnderlineRadius = 1;
static const CGFloat kRoomForLastUnderline = 3;
static const CGFloat kNotchWidth = 6;
static const CGFloat kNotchHeight = 15;
static const CGFloat kRoomBesideNotch = 5;
static const CGFloat kOldBaselineAboveBaseline = 17.5;
static const CGFloat kRoomForOldWords = 27;
static const CGFloat kRoomForOldWordsOnFirstLine = 13;
static const CGFloat kGapBetweenOldWords = 8;
static const CGFloat kWidestOldWordShare = 0.5;

static const NSTimeInterval kLead = 0.06;
static const NSTimeInterval kLongestGap = 0.07;
static const NSTimeInterval kLongestCascade = 0.28;
static const NSTimeInterval kRise = 0.05;
static const NSTimeInterval kStop = 0.033;
static const NSTimeInterval kLand = 0.11;
static const NSTimeInterval kBounce = 0.17;
static const NSTimeInterval kPauseBeforeSettling = 0.06;
static const NSTimeInterval kSettle = 0.14;
static const NSUInteger kLandingSamples = 20;
static const CGFloat kPixelsPerPoint = 3;

static NSString *const kNotch = @"\u00A0";
static NSString *const kNothingBefore = @"+";

static NSColor *settledLineColor(void) {
    if (shouldIncreaseContrast()) return [NSColor labelColor];
    return appearanceColor([NSColor colorWithSRGBRed:0.725 green:0.5 blue:0 alpha:1], brightYellow());
}

static NSColor *oldWordColor(void) {
    if (shouldIncreaseContrast()) return [NSColor labelColor];
    return appearanceColor([NSColor colorWithSRGBRed:0.2 green:0.19 blue:0.165 alpha:1], [NSColor colorWithSRGBRed:0.9 green:0.886 blue:0.84 alpha:1]);
}

static NSRange rangeWithoutEdgeSpaces(NSString *text) {
    NSCharacterSet *visible = [NSCharacterSet whitespaceCharacterSet].invertedSet;
    NSRange first = [text rangeOfCharacterFromSet:visible];
    NSRange last = [text rangeOfCharacterFromSet:visible options:NSBackwardsSearch];
    return first.location == NSNotFound ? NSMakeRange(0, text.length) : NSUnionRange(first, last);
}

static NSString *visibleOldText(NSString *text) {
    NSString *trimmed = [text substringWithRange:rangeWithoutEdgeSpaces(text)];
    BOOL isOnlySpaces = [trimmed stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]].length == 0;
    if (isOnlySpaces) return [@"" stringByPaddingToLength:trimmed.length withString:@"␣" startingAtIndex:0];
    NSString *withSingleBreaks = [trimmed stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    return [[withSingleBreaks componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]] componentsJoinedByString:@"↵"];
}

@interface Fix : NSObject
@property (nonatomic) NSString *old;
@property (nonatomic) NSRange fresh;
@property (nonatomic) BOOL leavesNotch;
@property (nonatomic) BOOL isAddition;
@property (nonatomic) BOOL keepsOldInLine;
@property (nonatomic) NSRect oldFrame;
@property (nonatomic) NSArray<NSValue *> *blocks;
@end

@implementation Fix
@end

@interface FixesView () <NSLayoutManagerDelegate>
@end

@implementation FixesView {
    NSTextStorage *_storage;
    NSLayoutManager *_layout;
    NSTextContainer *_container;
    NSArray<Fix *> *_fixes;
    NSSet<Fix *> *_playing;
    BOOL _crossesOutOldWords;
}

- (instancetype)initWithReview:(NSArray<Stretch *> *)review widest:(CGFloat)widest tallest:(CGFloat)tallest {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    _crossesOutOldWords = !shouldAnimateMotion();
    NSMutableIndexSet *keptInLine = [NSMutableIndexSet indexSet];
    NSUInteger before;
    do {
        before = keptInLine.count;
        [self layOutReview:review widest:widest keepingInLine:keptInLine];
        [self placeOldWordsWithin:widest];
        [keptInLine addIndexes:[self fixesToKeepInLineWithin:widest]];
    } while (keptInLine.count > before);

    NSSize used = [_layout usedRectForTextContainer:_container].size;
    for (Fix *fix in _fixes) used.width = MAX(used.width, NSMaxX(fix.oldFrame));
    _fits = used.height <= tallest;
    [self setFrameSize:NSMakeSize(ceil(used.width), MIN(ceil(used.height), tallest) + kRoomForLastUnderline)];
    return self;
}

- (NSString *)text {
    return _storage.string;
}

- (NSArray<Fix *> *)fixesWithOldWordAbove {
    return [_fixes filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(Fix *fix, NSDictionary *bindings) {
        return !fix.keepsOldInLine;
    }]];
}

- (NSArray<NSString *> *)wordsAbove {
    return [[self fixesWithOldWordAbove] valueForKey:@"old"];
}

- (NSArray<NSValue *> *)framesOfWordsAbove {
    return [[self fixesWithOldWordAbove] valueForKey:@"oldFrame"];
}

#pragma mark - Layout

- (NSDictionary *)plainStyle {
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.lineSpacing = kLineSpacing;
    return @{
        NSFontAttributeName: roundedFont(kFontSize, NSFontWeightRegular),
        NSForegroundColorAttributeName: [NSColor labelColor],
        NSParagraphStyleAttributeName: paragraph,
    };
}

- (NSDictionary *)oldStyle {
    NSMutableDictionary *style = [@{
        NSFontAttributeName: roundedFont(kOldFontSize, NSFontWeightSemibold),
        NSForegroundColorAttributeName: oldWordColor(),
    } mutableCopy];
    if (_crossesOutOldWords) style[NSStrikethroughStyleAttributeName] = @(NSUnderlineStyleSingle);
    return style;
}

- (NSAttributedString *)oldWordOf:(Fix *)fix {
    NSMutableDictionary *style = [[self oldStyle] mutableCopy];
    if (fix.isAddition) [style removeObjectForKey:NSStrikethroughStyleAttributeName];
    return [[NSAttributedString alloc] initWithString:fix.old attributes:style];
}

- (void)layOutReview:(NSArray<Stretch *> *)review widest:(CGFloat)widest keepingInLine:(NSIndexSet *)keptInLine {
    NSDictionary *plain = [self plainStyle];
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] init];
    NSMutableArray<Fix *> *fixes = [NSMutableArray array];
    void (^append)(NSString *) = ^(NSString *string) {
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:string attributes:plain]];
    };
    for (NSUInteger i = 0; i < review.count; i++) {
        NSString *shown = [review[i].text stringByReplacingOccurrencesOfString:@"\uFFFC" withString:@"▫︎"];
        if (review[i].kind == StretchKept) {
            append(shown);
            continue;
        }
        Fix *fix = [[Fix alloc] init];
        BOOL isRemoval = review[i].kind == StretchRemoved;
        BOOL isReplaced = isRemoval && i + 1 < review.count && review[i + 1].kind == StretchAdded;
        fix.isAddition = !isRemoval;
        fix.leavesNotch = isRemoval && !isReplaced;
        fix.keepsOldInLine = [keptInLine containsIndex:fixes.count];
        fix.old = isRemoval ? visibleOldText(shown) : kNothingBefore;
        if (fix.keepsOldInLine && isRemoval) {
            NSRange visible = rangeWithoutEdgeSpaces(shown);
            append([shown substringToIndex:visible.location]);
            NSRange old = NSMakeRange(text.length, fix.old.length);
            append(fix.old);
            append([shown substringFromIndex:NSMaxRange(visible)]);
            [text addAttributes:@{
                NSStrikethroughStyleAttributeName: @(NSUnderlineStyleThick),
                NSStrikethroughColorAttributeName: settledLineColor(),
                NSForegroundColorAttributeName: oldWordColor(),
            } range:old];
            BOOL touchesFresh = isReplaced && ![text.string hasSuffix:@" "] && ![review[i + 1].text hasPrefix:@" "];
            if (touchesFresh) append(@" ");
        }
        if (isReplaced) shown = [review[++i].text stringByReplacingOccurrencesOfString:@"\uFFFC" withString:@"▫︎"];
        if (!fix.leavesNotch) {
            NSRange fresh = rangeWithoutEdgeSpaces(shown);
            fresh.location += text.length;
            append(shown);
            [text addAttribute:NSFontAttributeName value:roundedFont(kFontSize, NSFontWeightSemibold) range:fresh];
            fix.fresh = fresh;
        } else if (!fix.keepsOldInLine) {
            fix.fresh = NSMakeRange(text.length, kNotch.length);
            append(kNotch);
        }
        [fixes addObject:fix];
    }
    while ([text.string hasSuffix:@"\n"]) [text deleteCharactersInRange:NSMakeRange(text.length - 1, 1)];
    for (Fix *fix in fixes) fix.fresh = NSIntersectionRange(fix.fresh, NSMakeRange(0, text.length));
    [self makeRoomForBlocksOf:fixes in:text];

    _fixes = fixes;
    _storage = [[NSTextStorage alloc] initWithAttributedString:text];
    _layout = [[NSLayoutManager alloc] init];
    _layout.delegate = self;
    _container = [[NSTextContainer alloc] initWithSize:NSMakeSize(widest, CGFLOAT_MAX)];
    _container.lineFragmentPadding = kMarkOutset;
    [_layout addTextContainer:_container];
    [_storage addLayoutManager:_layout];
    [_layout ensureLayoutForTextContainer:_container];
    for (Fix *fix in _fixes) fix.blocks = [self blocksBehind:fix];
}

- (void)makeRoomForBlocksOf:(NSArray<Fix *> *)fixes in:(NSMutableAttributedString *)text {
    for (Fix *fix in fixes) {
        NSUInteger end = NSMaxRange(fix.fresh);
        BOOL isBeforeSpace = end < text.length && [text.string characterAtIndex:end] == ' ';
        if (fix.fresh.location > 0) {
            NSRange before = [text.string rangeOfComposedCharacterSequenceAtIndex:fix.fresh.location - 1];
            [text addAttribute:NSKernAttributeName value:@(kMarkOutset) range:before];
        }
        if (fix.leavesNotch && fix.fresh.length > 0) [text addAttribute:NSKernAttributeName value:@(kRoomBesideNotch) range:fix.fresh];
        if (isBeforeSpace) [text addAttribute:NSKernAttributeName value:@(kMarkOutset) range:NSMakeRange(end, 1)];
    }
}

- (BOOL)layoutManager:(NSLayoutManager *)layoutManager
    shouldSetLineFragmentRect:(inout NSRect *)line
         lineFragmentUsedRect:(inout NSRect *)used
               baselineOffset:(inout CGFloat *)baseline
              inTextContainer:(NSTextContainer *)container
                forGlyphRange:(NSRange)glyphs {
    NSRange characters = [layoutManager characterRangeForGlyphRange:glyphs actualGlyphRange:NULL];
    BOOL hasOldWordsAbove = NO;
    for (Fix *fix in _fixes) hasOldWordsAbove |= !fix.keepsOldInLine && NSLocationInRange(fix.fresh.location, characters);
    if (!hasOldWordsAbove) return NO;
    CGFloat room = NSMinY(*line) == 0 ? kRoomForOldWordsOnFirstLine : kRoomForOldWords;
    line->size.height += room;
    used->size.height += room;
    *baseline += room;
    return YES;
}

// One for each line that the fix is on.
- (NSArray<NSValue *> *)blocksBehind:(Fix *)fix {
    NSMutableArray<NSValue *> *blocks = [NSMutableArray array];
    if (fix.fresh.length == 0) return blocks;
    NSUInteger end = NSMaxRange(fix.fresh);
    NSCharacterSet *spaces = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    BOOL touchesNext = !fix.leavesNotch && end < _storage.length && ![spaces characterIsMember:[_storage.string characterAtIndex:end]];
    CGFloat outsetAtEnd = touchesNext ? 0 : kMarkOutset;
    NSRange glyphs = [_layout glyphRangeForCharacterRange:fix.fresh actualCharacterRange:NULL];
    [_layout enumerateLineFragmentsForGlyphRange:glyphs usingBlock:^(NSRect line, NSRect used, NSTextContainer *container, NSRange lineGlyphs, BOOL *stop) {
        NSRange marked = NSIntersectionRange(glyphs, lineGlyphs);
        NSRect word = NSIntersectionRect([self->_layout boundingRectForGlyphRange:marked inTextContainer:container], used);
        CGFloat baseline = NSMinY(line) + [self->_layout locationForGlyphAtIndex:marked.location].y;
        NSRect block = NSMakeRect(NSMinX(word) - kMarkOutset, baseline - kBlockAboveBaseline, kMarkOutset + NSWidth(word) + outsetAtEnd, kBlockHeight);
        [blocks addObject:[NSValue valueWithRect:block]];
    }];
    return blocks;
}

- (void)placeOldWordsWithin:(CGFloat)widest {
    NSArray<Fix *> *fixes = [self fixesWithOldWordAbove];
    CGFloat line = -1, freeFrom = 0;
    for (Fix *fix in fixes) {
        NSRect block = fix.blocks.firstObject.rectValue;
        NSAttributedString *old = [self oldWordOf:fix];
        NSSize size = old.size;
        CGFloat ascender = [[self oldStyle][NSFontAttributeName] ascender];
        if (NSMinY(block) != line) freeFrom = 0;
        line = NSMinY(block);
        CGFloat x = MAX(NSMidX(block) - size.width / 2, freeFrom);
        CGFloat baseline = NSMinY(block) + kBlockAboveBaseline - kOldBaselineAboveBaseline;
        fix.oldFrame = NSMakeRect(x, baseline - ascender, size.width, size.height);
        freeFrom = NSMaxX(fix.oldFrame) + kGapBetweenOldWords;
    }
    line = -1;
    CGFloat freeUntil = widest;
    for (Fix *fix in fixes.reverseObjectEnumerator) {
        NSRect block = fix.blocks.firstObject.rectValue, old = fix.oldFrame;
        if (NSMinY(block) != line) freeUntil = widest;
        line = NSMinY(block);
        old.origin.x = MIN(NSMinX(old), freeUntil - NSWidth(old));
        fix.oldFrame = old;
        freeUntil = NSMinX(old) - kGapBetweenOldWords;
    }
}

// A long old text pushes its neighbors away, so they are judged once it is out of the way.
- (NSIndexSet *)fixesToKeepInLineWithin:(CGFloat)widest {
    NSIndexSet *(^aboveThat)(BOOL (^)(Fix *)) = ^(BOOL (^matches)(Fix *)) {
        return [self->_fixes indexesOfObjectsPassingTest:^BOOL(Fix *fix, NSUInteger i, BOOL *stop) {
            return !fix.keepsOldInLine && matches(fix);
        }];
    };
    NSIndexSet *tooLong = aboveThat(^BOOL(Fix *fix) { return NSWidth(fix.oldFrame) > widest * kWidestOldWordShare; });
    if (tooLong.count > 0) return tooLong;
    return aboveThat(^BOOL(Fix *fix) {
        NSRect block = fix.blocks.firstObject.rectValue, old = fix.oldFrame;
        BOOL isOverItsFix = NSMinX(old) < NSMaxX(block) && NSMaxX(old) > NSMinX(block);
        return !isOverItsFix || NSMinX(old) < 0;
    });
}

#pragma mark - Drawing

- (BOOL)isFlipped {
    return YES;
}

- (BOOL)clipsToBounds {
    return !_fits;
}

static NSRect notchIn(NSRect block) {
    return NSMakeRect(NSMidX(block) - kNotchWidth / 2, NSMaxY(block) - kBlockBelowBaseline - 12, kNotchWidth, kNotchHeight);
}

static NSRect underlineOf(NSRect block) {
    return NSMakeRect(NSMinX(block), NSMaxY(block) - kUnderlineHeight, NSWidth(block), kUnderlineHeight);
}

- (void)drawRect:(NSRect)dirtyRect {
    for (Fix *fix in _fixes) {
        if ([_playing containsObject:fix]) continue;
        [settledLineColor() setFill];
        for (NSValue *block in fix.blocks) {
            NSRect mark = fix.leavesNotch ? notchIn(block.rectValue) : underlineOf(block.rectValue);
            CGFloat radius = fix.leavesNotch ? kNotchWidth / 3 : kUnderlineRadius;
            [[NSBezierPath bezierPathWithRoundedRect:mark xRadius:radius yRadius:radius] fill];
        }
        if (!fix.keepsOldInLine) [[self oldWordOf:fix] drawAtPoint:fix.oldFrame.origin];
    }
    [_layout drawGlyphsForGlyphRange:[_layout glyphRangeForTextContainer:_container] atPoint:NSZeroPoint];
}

#pragma mark - Playing

typedef struct {
    CGFloat x, y, width, height;
} Pose;

static NSValue *transformFor(Pose pose) {
    CATransform3D moved = CATransform3DMakeTranslation(pose.x, pose.y, 0);
    return [NSValue valueWithCATransform3D:CATransform3DScale(moved, pose.width, pose.height, 1)];
}

static Pose between(Pose from, Pose to, CGFloat share) {
    return (Pose){
        from.x + (to.x - from.x) * share,
        from.y + (to.y - from.y) * share,
        from.width + (to.width - from.width) * share,
        from.height + (to.height - from.height) * share,
    };
}

static CGFloat landed(CGFloat time) {
    return 1 - (1 + 9 * time) * exp(-9 * time);
}

static CGFloat bounced(CGFloat time) {
    const CGFloat damping = 0.45, speed = 15, ringing = speed * sqrt(1 - damping * damping);
    return 1 - exp(-damping * speed * time) * (cos(ringing * time) + damping * speed / ringing * sin(ringing * time));
}

// Up to the hit, a stop of two frames, and the way to rest.
static CAKeyframeAnimation *hitAnimation(Pose start, Pose hit, BOOL jumpsToHit, BOOL bounces) {
    const Pose rest = {0, 0, 1, 1};
    NSTimeInterval settling = bounces ? kBounce : kLand, total = kRise + kStop + settling;
    NSMutableArray *values = [@[transformFor(start), transformFor(jumpsToHit ? start : hit), transformFor(hit), transformFor(hit)] mutableCopy];
    NSMutableArray *times = [@[@0, @(kRise / total), @(kRise / total), @((kRise + kStop) / total)] mutableCopy];
    for (NSUInteger i = 1; i <= kLandingSamples; i++) {
        CGFloat time = (CGFloat)i / kLandingSamples;
        [values addObject:transformFor(i == kLandingSamples ? rest : between(hit, rest, bounces ? bounced(time) : landed(time)))];
        [times addObject:@((kRise + kStop + settling * time) / total)];
    }
    CAKeyframeAnimation *animation = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
    animation.values = values;
    animation.keyTimes = times;
    animation.duration = total;
    return animation;
}

static CABasicAnimation *change(NSString *keyPath, id from, id to, NSTimeInterval duration) {
    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:keyPath];
    animation.fromValue = from;
    animation.toValue = to;
    animation.duration = duration;
    return animation;
}

static void play(CALayer *layer, CAAnimation *animation, NSString *name, CFTimeInterval start) {
    animation.beginTime = start;
    animation.fillMode = kCAFillModeBoth;
    animation.removedOnCompletion = NO;
    [layer addAnimation:animation forKey:name];
}

static id imageOf(NSAttributedString *text, NSSize size, CGFloat x, CGFloat baselineFromBottom) {
    NSBitmapImageRep *image = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)ceil(size.width * kPixelsPerPoint) pixelsHigh:(NSInteger)ceil(size.height * kPixelsPerPoint)
                                                                   bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    image.size = size;
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:image];
    [text drawWithRect:NSMakeRect(x, baselineFromBottom, CGFLOAT_MAX, 0) options:0 context:nil];
    [NSGraphicsContext restoreGraphicsState];
    return (__bridge id)image.CGImage;
}

static NSAttributedString *recolored(NSAttributedString *text, NSColor *color) {
    NSMutableAttributedString *copy = [text mutableCopy];
    [copy addAttribute:NSForegroundColorAttributeName value:color range:NSMakeRange(0, copy.length)];
    return copy;
}

- (void)play {
    NSMutableSet<Fix *> *playing = [NSMutableSet set];
    for (Fix *fix in _fixes) {
        if (!fix.keepsOldInLine && fix.blocks.count == 1) [playing addObject:fix];
    }
    if (playing.count == 0) return;
    _playing = playing;
    for (Fix *fix in playing) [_layout addTemporaryAttribute:NSForegroundColorAttributeName value:[NSColor clearColor] forCharacterRange:fix.fresh];
    self.needsDisplay = YES;

    NSView *stage = [[NSView alloc] initWithFrame:self.bounds];
    stage.wantsLayer = YES;
    [self addSubview:stage];
    NSTimeInterval gap = MIN(kLongestGap, kLongestCascade / MAX(1, _fixes.count - 1));
    NSTimeInterval lastHit = kLead + (_fixes.count - 1) * gap, settling = lastHit + kRise + kStop + kPauseBeforeSettling;
    CFTimeInterval now = [stage.layer convertTime:CACurrentMediaTime() fromLayer:nil];
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        [self->_fixes enumerateObjectsUsingBlock:^(Fix *fix, NSUInteger i, BOOL *stop) {
            if (![playing containsObject:fix]) return;
            BOOL isLast = i == self->_fixes.count - 1;
            [self playFix:fix on:stage.layer from:now + kLead + i * gap settlingFrom:now + settling bounces:isLast];
        }];
    }];

    NSTimeInterval end = MAX(settling + kSettle, lastHit + kRise + kStop + kBounce);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(end * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self stopPlayingOn:stage];
    });
}

- (void)stopPlayingOn:(NSView *)stage {
    for (Fix *fix in _playing) [_layout removeTemporaryAttribute:NSForegroundColorAttributeName forCharacterRange:fix.fresh];
    _playing = nil;
    [stage removeFromSuperview];
    [self display];
}

- (void)playFix:(Fix *)fix on:(CALayer *)stage from:(CFTimeInterval)start settlingFrom:(CFTimeInterval)settling bounces:(BOOL)bounces {
    CGFloat height = NSHeight(self.bounds);
    NSRect block = fix.blocks.firstObject.rectValue, old = fix.oldFrame;
    block.origin.y = height - NSMaxY(block);
    old.origin.y = height - NSMaxY(old);

    CALayer *fresh = [CALayer layer];
    fresh.frame = block;
    [stage addSublayer:fresh];
    play(fresh, hitAnimation((Pose){0, -18, 0.8, 0.7}, (Pose){0, -5, 1.12, 0.84}, NO, bounces), @"hit", start);
    play(fresh, change(@"opacity", @0, @1, kRise), @"appear", start);
    [self addBarFor:fix to:fresh settlingFrom:settling];

    CALayer *word = [CALayer layer];
    NSAttributedString *oldWord = [self oldWordOf:fix];
    NSFont *font = [self oldStyle][NSFontAttributeName];
    word.frame = old;
    word.contents = imageOf(oldWord, old.size, 0, NSHeight(old) - font.ascender);
    word.contentsGravity = kCAGravityResizeAspect;
    [stage addSublayer:word];
    if (fix.isAddition) {
        play(word, hitAnimation((Pose){0, -12, 1, 1}, (Pose){0, -12, 1, 1}, YES, bounces), @"hit", start);
        play(word, change(@"opacity", @0, @1, kRise + kStop), @"appear", start);
        return;
    }
    CGFloat enlarged = kFontSize / kOldFontSize;
    Pose inLine = {NSMidX(block) - NSMidX(old), NSMidY(block) - NSMidY(old), enlarged, enlarged};
    Pose pressed = {inLine.x, inLine.y + 3, enlarged * 1.14, enlarged * 0.73};
    play(word, hitAnimation(inLine, pressed, YES, bounces), @"hit", start);
}

- (void)addBarFor:(Fix *)fix to:(CALayer *)fresh settlingFrom:(CFTimeInterval)settling {
    NSRect block = fresh.bounds;
    CALayer *bar = [CALayer layer];
    CGColorRef settled = settledLineColor().CGColor;
    [fresh addSublayer:bar];
    if (fix.leavesNotch) {
        bar.frame = NSMakeRect(NSMidX(block) - kNotchWidth / 2, kBlockBelowBaseline + 12 - kNotchHeight, kNotchWidth, kNotchHeight);
        bar.cornerRadius = kNotchWidth / 3;
        bar.backgroundColor = settled;
        play(bar, change(@"backgroundColor", (__bridge id)brightYellow().CGColor, (__bridge id)settled, kSettle), @"settle", settling);
        return;
    }
    bar.anchorPoint = CGPointMake(0.5, 0);
    bar.position = CGPointMake(NSMidX(block), 0);
    bar.bounds = NSMakeRect(0, 0, NSWidth(block), kUnderlineHeight);
    bar.cornerRadius = kUnderlineRadius;
    bar.backgroundColor = settled;
    CAAnimationGroup *shrink = [CAAnimationGroup animation];
    shrink.animations = @[
        change(@"bounds.size.height", @(kBlockHeight), @(kUnderlineHeight), kSettle),
        change(@"cornerRadius", @(kBlockRadius), @(kUnderlineRadius), kSettle),
        change(@"backgroundColor", (__bridge id)brightYellow().CGColor, (__bridge id)settled, kSettle),
    ];
    shrink.duration = kSettle;
    shrink.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.5 :0 :0.2 :1];
    play(bar, shrink, @"settle", settling);

    CALayer *word = [CALayer layer];
    NSAttributedString *text = [_storage attributedSubstringFromRange:fix.fresh];
    NSColor *onYellow = [NSColor colorWithSRGBRed:0.114 green:0.11 blue:0.094 alpha:1];
    id dark = imageOf(recolored(text, onYellow), block.size, kMarkOutset, kBlockBelowBaseline);
    id settledWord = imageOf(text, block.size, kMarkOutset, kBlockBelowBaseline);
    word.frame = block;
    word.contents = settledWord;
    [fresh addSublayer:word];
    play(word, change(@"contents", dark, settledWord, kSettle), @"settle", settling);
}

@end
