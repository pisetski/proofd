#import "BusyIndicator.h"
#import "KeyCounts.h"
#import "ReviewView.h"
#import "Style.h"
#import <QuartzCore/QuartzCore.h>

static const CGFloat kLegacyIndicatorSize = 30;
static const CGFloat kGlassIndicatorSize = 34;
static const NSInteger kGlassStyleRegular = 0;
static const NSInteger kGlassStyleClear = 1;
static const CGFloat kIndicatorCursorOffset = 14;
static const CGFloat kPillPadding = 12;
static const CGFloat kPillSymbolGap = 5;
static const CGFloat kBadgeRimWidth = 0.5;
static const CGFloat kRimWidthWithMoreContrast = 2;
static const CGFloat kOutcomeSymbolPointSize = 13;
static const CGFloat kReasonFontSize = 13;
static const NSTimeInterval kCursorPollInterval = 1.0 / 60;
static const NSTimeInterval kMovedOnPollInterval = 0.05;
static const NSTimeInterval kCrossfade = 0.06;
static const NSTimeInterval kFadeOut = 0.11;
static const NSTimeInterval kNoChangesHold = 1.5;
static const NSTimeInterval kFailureHold = 2.5;
static const NSTimeInterval kGrowIntoCard = 0.2;
static const CGFloat kCardOpacityOnGlass = 0.7;

static BOOL glassAvailable(void) {
    return NSClassFromString(@"NSGlassEffectView") != nil;
}

static CGFloat indicatorSize(void) {
    return glassAvailable() ? kGlassIndicatorSize : kLegacyIndicatorSize;
}

static NSPoint clampedIntoScreenUnderCursor(NSPoint origin, NSSize size, NSPoint cursor) {
    for (NSScreen *screen in [NSScreen screens]) {
        if (!NSMouseInRect(cursor, screen.frame, NO)) continue;
        NSRect bounds = screen.visibleFrame;
        if (origin.y < NSMinY(bounds)) origin.y = cursor.y + kIndicatorCursorOffset;
        origin.x = MIN(MAX(origin.x, NSMinX(bounds)), NSMaxX(bounds) - size.width);
        origin.y = MIN(MAX(origin.y, NSMinY(bounds)), NSMaxY(bounds) - size.height);
        break;
    }
    return origin;
}

static NSPoint indicatorOriginNearCursor(NSSize size) {
    NSPoint cursor = [NSEvent mouseLocation];
    NSPoint belowRightOfCursor = NSMakePoint(cursor.x + kIndicatorCursorOffset,
                                             cursor.y - kIndicatorCursorOffset - size.height);
    return clampedIntoScreenUnderCursor(belowRightOfCursor, size, cursor);
}

static NSRect rectBetween(NSRect from, NSRect to, CGFloat share) {
    CGFloat (^between)(CGFloat, CGFloat) = ^(CGFloat start, CGFloat end) { return start + (end - start) * share; };
    return NSMakeRect(between(NSMinX(from), NSMinX(to)), between(NSMinY(from), NSMinY(to)),
                      between(NSWidth(from), NSWidth(to)), between(NSHeight(from), NSHeight(to)));
}

static NSPanel *makeIndicatorPanel(void) {
    NSSize size = NSMakeSize(indicatorSize(), indicatorSize());
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:(NSRect){indicatorOriginNearCursor(size), size}
                                                styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
    panel.releasedWhenClosed = NO;
    panel.level = NSPopUpMenuWindowLevel;
    panel.opaque = NO;
    panel.backgroundColor = [NSColor clearColor];
    panel.hasShadow = YES;
    panel.ignoresMouseEvents = YES;
    panel.hidesOnDeactivate = NO;
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                               NSWindowCollectionBehaviorFullScreenAuxiliary |
                               NSWindowCollectionBehaviorStationary;
    return panel;
}

@interface BadgeView : NSView
@property (nonatomic) CGFloat backgroundOpacity;
@end

@implementation BadgeView

- (BOOL)isOpaque {
    return NO;
}

- (void)drawRect:(NSRect)dirtyRect {
    if (self.backgroundOpacity == 0) return;
    BOOL hasSolidRim = shouldIncreaseContrast();
    CGFloat rim = hasSolidRim ? kRimWidthWithMoreContrast : kBadgeRimWidth;
    NSRect shape = NSInsetRect(self.bounds, rim / 2, rim / 2);
    CGFloat radius = indicatorSize() / 2 - rim / 2;
    NSBezierPath *capsule = [NSBezierPath bezierPathWithRoundedRect:shape xRadius:radius yRadius:radius];
    CGFloat opacity = hasSolidRim ? 1 : self.backgroundOpacity;
    [appearanceColor([NSColor colorWithWhite:1 alpha:opacity], [NSColor colorWithWhite:0.17 alpha:opacity]) setFill];
    [capsule fill];
    if (opacity < 1) return;
    capsule.lineWidth = rim;
    NSColor *faintRim = appearanceColor([NSColor colorWithWhite:0 alpha:0.12], [NSColor colorWithWhite:1 alpha:0.16]);
    [hasSolidRim ? [NSColor labelColor] : faintRim setStroke];
    [capsule stroke];
}

@end

static void setGlassStyle(NSView *glass, NSInteger style) {
    [glass setValue:@(style) forKey:@"style"];
}

// Looked up by name so the host still builds with SDKs older than macOS 26.
static NSView *makeGlassHosting(NSView *content) {
    Class glassClass = NSClassFromString(@"NSGlassEffectView");
    if (!glassClass) return nil;
    NSView *glass = [[glassClass alloc] initWithFrame:content.frame];
    [glass setValue:@(indicatorSize() / 2) forKey:@"cornerRadius"];
    [glass setValue:content forKey:@"contentView"];
    setGlassStyle(glass, kGlassStyleClear);
    return glass;
}

static void centerInLeadingSquare(NSView *view) {
    NSSize size = view.frame.size;
    [view setFrameOrigin:NSMakePoint((indicatorSize() - size.width) / 2, (indicatorSize() - size.height) / 2)];
}

static NSProgressIndicator *makeSpinner(void) {
    NSProgressIndicator *spinner = [[NSProgressIndicator alloc] init];
    spinner.style = NSProgressIndicatorStyleSpinning;
    spinner.controlSize = NSControlSizeSmall;
    spinner.usesThreadedAnimation = YES;
    [spinner sizeToFit];
    centerInLeadingSquare(spinner);
    return spinner;
}

static NSImageView *makeOutcomeSymbol(BOOL success) {
    NSString *name = success ? @"checkmark" : @"exclamationmark.triangle.fill";
    NSString *description = success ? @"Proofread" : @"Proofreading failed";
    NSImageView *symbol = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:name accessibilityDescription:description]];
    symbol.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:kOutcomeSymbolPointSize weight:NSFontWeightSemibold];
    symbol.contentTintColor = success ? [NSColor systemGreenColor] : [NSColor systemOrangeColor];
    [symbol sizeToFit];
    centerInLeadingSquare(symbol);
    return symbol;
}

static NSTextField *makeReasonLabel(NSString *reason) {
    NSTextField *label = [NSTextField labelWithString:reason];
    label.font = [NSFont systemFontOfSize:kReasonFontSize weight:NSFontWeightMedium];
    label.textColor = [NSColor labelColor];
    [label sizeToFit];
    return label;
}

static NSSize layOutPill(NSImageView *symbol, NSTextField *label) {
    CGFloat labelTextInset = (NSWidth(label.frame) - ceil(label.attributedStringValue.size.width)) / 2;
    [symbol setFrameOrigin:NSMakePoint(kPillPadding, NSMinY(symbol.frame))];
    [label setFrameOrigin:NSMakePoint(NSMaxX(symbol.frame) + kPillSymbolGap - labelTextInset, (indicatorSize() - NSHeight(label.frame)) / 2)];
    return NSMakeSize(NSMaxX(label.frame) - labelTextInset + kPillPadding, indicatorSize());
}

// proofd is never the active app, and an announcement is all that VoiceOver gets from it.
static void announce(NSString *text) {
    NSDictionary *announcement = @{
        NSAccessibilityAnnouncementKey: text,
        NSAccessibilityPriorityKey: @(NSAccessibilityPriorityHigh),
    };
    NSAccessibilityPostNotificationWithUserInfo(NSApp, NSAccessibilityAnnouncementRequestedNotification, announcement);
}

@implementation CursorBusyIndicator {
    NSPanel *_panel;
    NSView *_glass;
    BadgeView *_badge;
    NSProgressIndicator *_spinner;
    NSTimer *_cursorPoll;
    id _clickMonitor;
    NSArray *_workspaceObservers;
    NSTimer *_movedOnPoll;
    NSTimer *_optionPoll;
    BOOL _closed;
}

static __weak CursorBusyIndicator *visibleIndicator;

- (instancetype)init {
    if (!(self = [super init])) return nil;
    [visibleIndicator close];
    visibleIndicator = self;
    _panel = makeIndicatorPanel();
    _badge = [[BadgeView alloc] initWithFrame:NSMakeRect(0, 0, indicatorSize(), indicatorSize())];
    _badge.wantsLayer = YES;
    _spinner = makeSpinner();
    [_badge addSubview:_spinner];
    _glass = makeGlassHosting(_badge);
    _badge.backgroundOpacity = _glass ? 0 : 1;
    _panel.contentView = _glass ?: _badge;
    [_spinner startAnimation:nil];
    [self redisplayAndRecomputeShadow];
    [_panel orderFrontRegardless];
    [self startFollowingCursor];
    return self;
}

// Polled because while proofd runs the run loop spins but never dispatches mouse-moved events.
- (void)startFollowingCursor {
    NSPanel *panel = _panel;
    _cursorPoll = [NSTimer scheduledTimerWithTimeInterval:kCursorPollInterval
                                                  repeats:YES
                                                    block:^(NSTimer *timer) {
        NSPoint origin = indicatorOriginNearCursor(panel.frame.size);
        if (!NSEqualPoints(origin, panel.frame.origin)) [panel setFrameOrigin:origin];
    }];
}

- (void)redisplayAndRecomputeShadow {
    [_panel display];
    [_panel invalidateShadow];
}

- (void)finishWithNoChanges {
    [self showOutcome:makeOutcomeSymbol(YES) reason:@"No changes" holdFor:kNoChangesHold];
}

- (void)finishWithFailure:(NSString *)reason {
    [self showOutcome:makeOutcomeSymbol(NO) reason:reason holdFor:kFailureHold];
}

- (void)finishWithReview:(NSArray<Stretch *> *)review {
    if (_closed) return;
    uint32_t presses = keyCounts().presses;
    [_cursorPoll invalidate];
    if (_glass) {
        setGlassStyle(_glass, kGlassStyleRegular);
        _badge.backgroundOpacity = kCardOpacityOnGlass;
    }
    ReviewView *card = [[ReviewView alloc] initWithReview:review];
    [self growIntoCardHolding:card];
    [self showOriginalWhileOptionIsHeldIn:card];
    [self closeWhenTheUserMovesOnFrom:presses];
    announce(card.spokenReview);
}

- (void)growIntoCardHolding:(ReviewView *)card {
    [card setFrameOrigin:NSMakePoint(0, NSHeight(_badge.frame) - NSHeight(card.frame))];
    card.autoresizingMask = _spinner.autoresizingMask = NSViewMaxXMargin | NSViewMinYMargin;
    card.alphaValue = 0;
    [_badge addSubview:card];
    [self crossfadeSpinnerInto:@[card]];
    if (shouldAnimateMotion()) [self growBesideCursorTo:card.frame.size];
    else [self settleAt:card.frame.size];
}

- (void)growBesideCursorTo:(NSSize)size {
    NSRect badge = _panel.frame;
    NSPoint start = [NSEvent mouseLocation];
    __block CFTimeInterval began = 0;
    _cursorPoll = [NSTimer scheduledTimerWithTimeInterval:kCursorPollInterval repeats:YES block:^(NSTimer *timer) {
        if (began == 0) began = CACurrentMediaTime();
        CGFloat time = (CACurrentMediaTime() - began) / kGrowIntoCard;
        if (time >= 1) {
            [timer invalidate];
            [self settleAt:size];
            return;
        }
        NSPoint cursor = [NSEvent mouseLocation];
        NSRect small = NSOffsetRect(badge, cursor.x - start.x, cursor.y - start.y);
        [self->_panel setFrame:rectBetween(small, (NSRect){indicatorOriginNearCursor(size), size}, 1 - pow(1 - time, 4)) display:YES];
    }];
}

- (void)settleAt:(NSSize)size {
    [_panel setFrame:(NSRect){indicatorOriginNearCursor(size), size} display:YES];
    [self redisplayAndRecomputeShadow];
    [self startFollowingCursor];
}

// Polled because macOS reports modifier keys pressed in other apps only with a permission.
- (void)showOriginalWhileOptionIsHeldIn:(ReviewView *)card {
    _optionPoll = [NSTimer scheduledTimerWithTimeInterval:kCursorPollInterval repeats:YES block:^(NSTimer *timer) {
        BOOL isHeld = ([NSEvent modifierFlags] & NSEventModifierFlagOption) != 0;
        if (card.showsOriginal != isHeld) card.showsOriginal = isHeld;
    }];
}

// macOS reports clicks in other apps without a permission, but only the number of key presses, like the ⌘V that pastes.
// Nothing else holds the indicator once the service is done, so these hold it until it closes.
- (void)closeWhenTheUserMovesOnFrom:(uint32_t)presses {
    NSInteger changeCount = [NSPasteboard generalPasteboard].changeCount;
    _movedOnPoll = [NSTimer scheduledTimerWithTimeInterval:kMovedOnPollInterval repeats:YES block:^(NSTimer *timer) {
        if (keyCounts().presses == presses && [NSPasteboard generalPasteboard].changeCount == changeCount) return;
        [timer invalidate];
        [self close];
    }];
    _clickMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown
                                                           handler:^(NSEvent *event) {
        [self close];
    }];
    NSNotificationCenter *workspace = [[NSWorkspace sharedWorkspace] notificationCenter];
    NSMutableArray *observers = [NSMutableArray array];
    for (NSNotificationName movedOn in @[NSWorkspaceDidActivateApplicationNotification, NSWorkspaceScreensDidSleepNotification]) {
        [observers addObject:[workspace addObserverForName:movedOn object:nil queue:nil usingBlock:^(NSNotification *notification) {
            [self close];
        }]];
    }
    _workspaceObservers = observers;
}

- (void)showOutcome:(NSImageView *)symbol reason:(NSString *)reason holdFor:(NSTimeInterval)hold {
    if (_closed) return;
    announce(reason);
    if (_glass) setGlassStyle(_glass, kGlassStyleRegular);
    NSTextField *label = makeReasonLabel(reason);
    NSSize pill = layOutPill(symbol, label);
    [_panel setFrame:(NSRect){indicatorOriginNearCursor(pill), pill} display:NO];
    for (NSView *view in @[symbol, label]) {
        view.alphaValue = 0;
        [_badge addSubview:view];
    }
    [self redisplayAndRecomputeShadow];
    [self crossfadeSpinnerInto:@[symbol, label]];
    [self fadeOutAfter:hold];
}

- (void)fadeOutAfter:(NSTimeInterval)hold {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(hold * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self fadeOutAndClose];
    });
}

- (void)crossfadeSpinnerInto:(NSArray<NSView *> *)incoming {
    NSProgressIndicator *spinner = _spinner;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = kCrossfade;
        spinner.animator.alphaValue = 0;
        for (NSView *view in incoming) view.animator.alphaValue = 1;
    } completionHandler:^{
        [spinner stopAnimation:nil];
        [spinner removeFromSuperview];
    }];
}

- (void)fadeOutAndClose {
    if (_closed) return;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = kFadeOut;
        self->_panel.animator.alphaValue = 0;
    } completionHandler:^{
        [self close];
    }];
}

- (void)close {
    _closed = YES;
    [_cursorPoll invalidate];
    [_panel close];
    if (_clickMonitor) [NSEvent removeMonitor:_clickMonitor];
    for (id observer in _workspaceObservers) [[[NSWorkspace sharedWorkspace] notificationCenter] removeObserver:observer];
    _clickMonitor = nil;
    _workspaceObservers = nil;
    [_movedOnPoll invalidate];
    [_optionPoll invalidate];
}

@end
