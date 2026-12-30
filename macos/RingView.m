#import "RingView.h"
#import "Style.h"
#import <QuartzCore/QuartzCore.h>

static const CGFloat kRadius = 10;
static const CGFloat kLineWidth = 4.6;
static const CGFloat kHalfGap = 1.6;
static const CGFloat kHalfGapBeforeMeeting = 5;
static const CFTimeInterval kMeet = 0.09;
static const CFTimeInterval kPauseBeforeTurning = 0.11;
static const CFTimeInterval kFullTurn = 1.6;
static const CFTimeInterval kSlowFade = 0.8;
static const float kDimmest = 0.4;
static const CGFloat kSquashedWidth = 0.86;
static const CGFloat kSquashedHeight = 1.12;
static const CGFloat kFillRadius = 9;
static const CFTimeInterval kClose = 0.09;
static const CGFloat kHalfGapApart = 3.4;
static const CGFloat kTiltApart = 10 * M_PI / 180;
static const CGFloat kScaleApart = 0.82;
static const CGFloat kStiffness = 3900;
static const CGFloat kDamping = 56;

static CAShapeLayer *makeHalf(CGFloat side) {
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathAddArc(path, NULL, 0, 0, kRadius, -M_PI_2, M_PI_2, side < 0);
    CAShapeLayer *half = [CAShapeLayer layer];
    half.path = path;
    CGPathRelease(path);
    half.fillColor = NULL;
    half.lineWidth = kLineWidth;
    half.transform = CATransform3DMakeTranslation(side * kHalfGap, 0, 0);
    return half;
}

static CAAnimation *meeting(CGFloat side) {
    CABasicAnimation *meet = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
    meet.fromValue = @(side * kHalfGapBeforeMeeting);
    meet.duration = kMeet;
    meet.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
    return meet;
}

static CAAnimation *reboundFrom(CGFloat scale, NSString *keyPath, CFTimeInterval start) {
    CASpringAnimation *rebound = [CASpringAnimation animationWithKeyPath:keyPath];
    rebound.fromValue = @(scale);
    rebound.stiffness = kStiffness;
    rebound.damping = kDamping;
    rebound.duration = rebound.settlingDuration;
    rebound.beginTime = start;
    return rebound;
}

static CAAnimation *springTo(CATransform3D from) {
    CASpringAnimation *spring = [CASpringAnimation animationWithKeyPath:@"transform"];
    spring.fromValue = [NSValue valueWithCATransform3D:from];
    spring.stiffness = kStiffness;
    spring.damping = kDamping;
    spring.duration = spring.settlingDuration;
    return spring;
}

static CAAnimation *turningInQuarters(CFTimeInterval start) {
    CAMediaTimingFunction *pastAndBack = [CAMediaTimingFunction functionWithControlPoints:0.3 :1.5 :0.6 :1];
    CAMediaTimingFunction *still = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
    NSMutableArray *angles = [NSMutableArray arrayWithObject:@0], *pace = [NSMutableArray array];
    for (NSInteger quarter = 1; quarter <= 4; quarter++) {
        [angles addObjectsFromArray:@[@(-quarter * M_PI_2), @(-quarter * M_PI_2)]];
        [pace addObjectsFromArray:@[pastAndBack, still]];
    }
    CAKeyframeAnimation *turn = [CAKeyframeAnimation animationWithKeyPath:@"transform.rotation.z"];
    turn.values = angles;
    turn.timingFunctions = pace;
    turn.duration = kFullTurn;
    turn.repeatCount = HUGE_VALF;
    turn.beginTime = start;
    return turn;
}

static CAAnimation *fadingSlowly(void) {
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.toValue = @(kDimmest);
    fade.duration = kSlowFade;
    fade.autoreverses = YES;
    fade.repeatCount = HUGE_VALF;
    return fade;
}

@implementation RingView {
    CALayer *_ring;
    CAShapeLayer *_left;
    CAShapeLayer *_right;
}

- (instancetype)initWithSize:(CGFloat)size {
    if (!(self = [super initWithFrame:NSMakeRect(0, 0, size, size)])) return nil;
    self.wantsLayer = YES;
    self.layer.cornerRadius = size / 2;
    self.layer.masksToBounds = YES;
    _ring = [CALayer layer];
    _ring.position = CGPointMake(size / 2, size / 2);
    _left = makeHalf(-1);
    _right = makeHalf(1);
    [_ring addSublayer:_left];
    [_ring addSublayer:_right];
    [self.layer addSublayer:_ring];
    [self animate];
    return self;
}

- (void)animate {
    if (!shouldAnimateMotion()) {
        [_ring addAnimation:fadingSlowly() forKey:@"fade"];
        return;
    }
    CFTimeInterval met = [_ring convertTime:CACurrentMediaTime() fromLayer:nil] + kMeet;
    [_left addAnimation:meeting(-1) forKey:@"meet"];
    [_right addAnimation:meeting(1) forKey:@"meet"];
    [_ring addAnimation:reboundFrom(kSquashedWidth, @"transform.scale.x", met) forKey:@"reboundWidth"];
    [_ring addAnimation:reboundFrom(kSquashedHeight, @"transform.scale.y", met) forKey:@"reboundHeight"];
    [_ring addAnimation:turningInQuarters(met + kPauseBeforeTurning) forKey:@"turn"];
}

- (void)move:(CALayer *)layer to:(CATransform3D)transform with:(CAAnimation *(^)(CATransform3D from))animation {
    CATransform3D from = layer.transform;
    [CATransaction begin];
    CATransaction.disableActions = YES;
    layer.transform = transform;
    [CATransaction commit];
    if (shouldAnimateMotion()) [layer addAnimation:animation(from) forKey:@"outcome"];
}

- (void)close {
    [_ring removeAllAnimations];
    CAShapeLayer *fill = [CAShapeLayer layer];
    CGPathRef circle = CGPathCreateWithEllipseInRect(CGRectMake(-kFillRadius, -kFillRadius, 2 * kFillRadius, 2 * kFillRadius), NULL);
    fill.path = circle;
    CGPathRelease(circle);
    fill.fillColor = brightYellow().CGColor;
    [_ring insertSublayer:fill atIndex:0];
    for (CALayer *half in @[_left, _right]) {
        [self move:half to:CATransform3DIdentity with:^CAAnimation *(CATransform3D from) {
            CABasicAnimation *closing = [CABasicAnimation animationWithKeyPath:@"transform"];
            closing.fromValue = [NSValue valueWithCATransform3D:from];
            closing.duration = kClose;
            closing.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
            return closing;
        }];
    }
    if (!shouldAnimateMotion()) return;
    CFTimeInterval closed = [_ring convertTime:CACurrentMediaTime() fromLayer:nil] + kClose;
    CAAnimation *pop = springTo(CATransform3DMakeScale(0.01, 0.01, 1));
    pop.beginTime = closed;
    pop.fillMode = kCAFillModeBackwards;
    [fill addAnimation:pop forKey:@"pop"];
    [_ring addAnimation:reboundFrom(kSquashedHeight, @"transform.scale.x", closed) forKey:@"reboundWidth"];
    [_ring addAnimation:reboundFrom(kSquashedWidth, @"transform.scale.y", closed) forKey:@"reboundHeight"];
}

- (void)comeApart {
    [_ring removeAllAnimations];
    [self move:_ring to:CATransform3DMakeScale(kScaleApart, kScaleApart, 1) with:^CAAnimation *(CATransform3D from) { return springTo(from); }];
    for (CALayer *half in @[_left, _right]) {
        CGFloat side = half == _left ? -1 : 1;
        CATransform3D apart = CATransform3DRotate(CATransform3DMakeTranslation(side * kHalfGapApart, 0, 0), -side * kTiltApart, 0, 0, 1);
        [self move:half to:apart with:^CAAnimation *(CATransform3D from) { return springTo(from); }];
    }
}

- (BOOL)wantsUpdateLayer {
    return YES;
}

- (void)updateLayer {
    _left.strokeColor = _right.strokeColor = [NSColor labelColor].CGColor;
}

- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    _left.contentsScale = _right.contentsScale = self.window.backingScaleFactor;
}

@end
