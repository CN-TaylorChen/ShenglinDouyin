//
//  SLFan.m
//  声临 · 抖音版 —— 长按浮球展开的五个功能球
//

#import "SLFan.h"
#import "SLGlass.h"
#import <math.h>
#import <string.h>

// 球径 44 是「跟主球 48 别差太远」的折中：44 放在 48 旁边还是一家人，38 就像别人的控件。
#define SLFanBallSide   44.0
#define SLFanBallR      22.0
#define SLFanRadius0    92.0
// 相邻夹角 = 2*72/4 = 36°，弦长 = 2R·sin18° = 0.618R，要 ≥44 就得 R ≥ 71.2，取 74 留余量。
#define SLFanRadiusMin  74.0
#define SLFanHalf       72.0
// 停住多久切成二级功能。和 Vcam 一致，太短会误触，太长手指会等。
#define SLFanArmDelay   0.55
// 命中半径比球半径大 6pt：手指压在球边上也算命中，滑动时不用瞄得那么准。
#define SLFanHitR       28.0
// 提示条：26pt 高、左右各 10 的内边距、8pt 圆角 —— 快手 toast 的缩小版
#define SLFanHintH      26.0
#define SLFanHintPad    10.0

static UIColor *SLFanAccent(void) {
    return [UIColor systemBlueColor];
}

// 弧上第 i 颗球的圆心。dirA 是扇口方向的绝对角度（度）；
// 贴右 / 下边时下标 0 要落在「上 / 右」那一侧，所以偏移取反。
// 夹角按「球数 - 1」均分，加减球都不用改公式（4 颗 = ±54，5 颗 = ±72，间距都是 36°）。
static CGPoint SLFanArcPoint(CGPoint c, CGFloat R, CGFloat half, CGFloat dirA, BOOL flip, int i) {
    CGFloat t = -half + 2.0 * half * (i / (CGFloat)(SLFanItemCount - 1));
    CGFloat off = flip ? -t : t;
    CGFloat a = (dirA + off) * M_PI / 180.0;
    return CGPointMake(c.x + R * cos(a), c.y + R * sin(a));
}

static UIImage *SLFanSymbol(NSString *name, CGFloat pt) {
    UIImageSymbolConfiguration *cfg =
        [UIImageSymbolConfiguration configurationWithPointSize:pt weight:UIImageSymbolWeightMedium];
    UIImage *img = [UIImage systemImageNamed:name withConfiguration:cfg];
    return [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

@interface SLFanView () {
    CGSize _hostSize;
    CGPoint _center;        // 主球球心（调用方给的，不动）
    CGPoint _fanCenter;     // 扇心：贴角时被推进安全区，可能不等于 _center
    SLFanEdge _edge;
    CGFloat _radius;
    CGPoint _pts[5];

    UIView *_ball[5];
    UIView *_tintV[5];
    UIImageView *_iconV[5];
    CAShapeLayer *_hairL[5];
    CAShapeLayer *_ringL[5];
    CAShapeLayer *_glowL[5];
    CAShapeLayer *_progL[5];
    BOOL _on[5];

    UIVisualEffectView *_hintBg;   // v1.2.3：提示条底板 = 和浮球同一层毛玻璃
    UILabel *_hint;
    NSInteger _hover;
    // 已经切成二级功能的球，-1 = 没有
    NSInteger _armed;
    // 正在计时的那颗球。判重要看它：_armed 要 0.55s 之后才有值，
    // 只判 _armed 的话手指每抖 1px 都会「取消动画 + 重开」，进度环永远跑不满。
    NSInteger _armBall;
    NSInteger _armToken;
    BOOL _shown;
}

- (void)sl_layoutGeometry;
- (void)sl_buildBalls;
- (void)sl_buildHint;
- (void)sl_hideHint;
- (CGFloat)sl_dirAngle;
- (BOOL)sl_flip;
- (NSString *)sl_iconName:(NSInteger)item armed:(BOOL)armed;
- (NSString *)sl_caption:(NSInteger)item;
- (NSString *)sl_secondaryCaption:(NSInteger)item;
- (BOOL)sl_hasSecondary:(NSInteger)item;
- (void)sl_applyLook:(NSInteger)i;
- (void)sl_applyHover;
- (NSInteger)sl_hitAt:(CGPoint)p;
- (void)sl_cancelArm;
- (void)sl_startArm:(NSInteger)item;
- (void)sl_setArmed:(NSInteger)item;

@end

@implementation SLFanView

- (instancetype)initWithHostSize:(CGSize)hostSize
                      ballCenter:(CGPoint)center
                            edge:(SLFanEdge)edge {
    self = [super initWithFrame:CGRectMake(0, 0, hostSize.width, hostSize.height)];
    if (!self) return nil;
    _hostSize = hostSize;
    _center = center;
    _edge = edge;
    _hover = -1;
    // 必须显式置 -1：ivar 默认 0，而 0 正好是「引擎」—— 不置的话第一次停在引擎球上
    // 会被 sl_trackPoint: 里的判重直接挡掉，二级功能第一次永远不生效。
    _armed = -1;
    _armBall = -1;
    self.backgroundColor = [UIColor clearColor];
    self.userInteractionEnabled = NO;   // 触摸全部来自主球上的长按手势
    self.alpha = 0.0;

    [self sl_layoutGeometry];
    [self sl_buildBalls];
    [self sl_buildHint];
    for (int i = 0; i < SLFanItemCount; i++) [self sl_applyLook:i];
    return self;
}

#pragma mark 几何

- (CGFloat)sl_dirAngle {
    switch (_edge) {
        case SLFanEdgeLeft:   return 0.0;
        case SLFanEdgeRight:  return 180.0;
        case SLFanEdgeTop:    return 90.0;
        default:              return -90.0;
    }
}

- (BOOL)sl_flip {
    return (_edge == SLFanEdgeRight || _edge == SLFanEdgeBottom);
}

// 扇心内推：球心不动，把扇心沿「垂直于张开方向」的那一维推进安全区。
// 逐球夹取会把一侧两三颗球压到同一条线上（看着就是「展开后错位」），
// 收扇角又会把几颗球叠在一起 —— 平移整条弧是唯一不变形的解。
- (void)sl_layoutGeometry {
    CGFloat half = SLFanHalf;
    CGFloat R = SLFanRadius0;
    CGFloat dirA = [self sl_dirAngle];
    BOOL flip = [self sl_flip];

    CGRect safe = CGRectInset(CGRectMake(0, 0, _hostSize.width, _hostSize.height), 8.0, 8.0);
    CGRect ballSafe = CGRectInset(safe, SLFanBallR, SLFanBallR);
    CGPoint pts[SLFanItemCount];
    CGPoint c = _center;

    if (ballSafe.size.width > 0 && ballSafe.size.height > 0) {
        for (int pass = 0; pass < 4; pass++) {
            for (int i = 0; i < SLFanItemCount; i++) pts[i] = SLFanArcPoint(_center, R, half, dirA, flip, i);

            // 所有点相对球心的包围盒只跟 R 和 half 有关，跟球心落在哪无关
            CGFloat minDx = 0, maxDx = 0, minDy = 0, maxDy = 0;
            for (int i = 0; i < SLFanItemCount; i++) {
                CGFloat dx = pts[i].x - _center.x;
                CGFloat dy = pts[i].y - _center.y;
                minDx = MIN(minDx, dx); maxDx = MAX(maxDx, dx);
                minDy = MIN(minDy, dy); maxDy = MAX(maxDy, dy);
            }
            CGFloat spanW = maxDx - minDx;
            CGFloat spanH = maxDy - minDy;

            // 整扇比安全区还大 → 按比例缩，两方向取更狠的那个
            CGFloat k = 1.0;
            if (spanW > ballSafe.size.width && spanW > 0) k = MIN(k, ballSafe.size.width / spanW);
            if (spanH > ballSafe.size.height && spanH > 0) k = MIN(k, ballSafe.size.height / spanH);
            if (k < 1.0) {
                CGFloat next = R * k;
                if (next >= SLFanRadiusMin) { R = next; continue; }
                R = SLFanRadiusMin;
                break;   // 到底了，剩下的交给逐球兜底
            }

            CGFloat nx = MIN(MAX(_center.x, CGRectGetMinX(ballSafe) - minDx),
                             CGRectGetMaxX(ballSafe) - maxDx);
            CGFloat ny = MIN(MAX(_center.y, CGRectGetMinY(ballSafe) - minDy),
                             CGRectGetMaxY(ballSafe) - maxDy);
            c = CGPointMake(nx, ny);
            break;
        }
    }

    for (int i = 0; i < SLFanItemCount; i++) pts[i] = SLFanArcPoint(c, R, half, dirA, flip, i);

    // 兜底：只有「屏幕比下限半径的整扇还窄」这种极端情况会走到这里
    if (ballSafe.size.width > 0 && ballSafe.size.height > 0) {
        for (int i = 0; i < SLFanItemCount; i++) {
            pts[i].x = MIN(MAX(pts[i].x, CGRectGetMinX(ballSafe)), CGRectGetMaxX(ballSafe));
            pts[i].y = MIN(MAX(pts[i].y, CGRectGetMinY(ballSafe)), CGRectGetMaxY(ballSafe));
        }
    }
    memcpy(_pts, pts, sizeof(pts));
    _fanCenter = c;
    _radius = R;
}

#pragma mark 构建

- (void)sl_buildBalls {
    // 主球那圈 0.8pt 白色高光。小球没有它就会看着像一块平涂色。
    UIColor *hairColor = [UIColor colorWithWhite:1.0 alpha:0.62];

    for (int i = 0; i < SLFanItemCount; i++) {
        UIView *b = [[UIView alloc] initWithFrame:CGRectMake(_center.x - SLFanBallR,
                                                             _center.y - SLFanBallR,
                                                             SLFanBallSide, SLFanBallSide)];
        b.userInteractionEnabled = NO;
        b.alpha = 0.0;
        // 阴影参数参考主球。必须给 shadowPath —— 这一层没有背景色，
        // 光靠 shadowColor / shadowOpacity 画不出影子。
        b.layer.shadowColor = [UIColor blackColor].CGColor;
        b.layer.shadowOpacity = 0.18;
        b.layer.shadowRadius = 9.0;
        b.layer.shadowOffset = CGSizeMake(0, 3);
        b.layer.shadowPath = [UIBezierPath bezierPathWithOvalInRect:b.bounds].CGPath;

        UIVisualEffectView *blur = [[UIVisualEffectView alloc]
            initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]];
        blur.frame = b.bounds;
        blur.layer.cornerRadius = SLFanBallR;
        blur.layer.cornerCurve = kCACornerCurveContinuous;
        blur.clipsToBounds = YES;
        blur.userInteractionEnabled = NO;
        [b addSubview:blur];

        UIView *tint = [[UIView alloc] initWithFrame:b.bounds];
        tint.layer.cornerRadius = SLFanBallR;
        tint.layer.cornerCurve = kCACornerCurveContinuous;
        tint.userInteractionEnabled = NO;
        tint.alpha = 0.0;
        [b addSubview:tint];

        UIImageView *iv = [[UIImageView alloc] initWithFrame:b.bounds];
        iv.contentMode = UIViewContentModeCenter;
        iv.userInteractionEnabled = NO;
        [b addSubview:iv];

        UIBezierPath *outline = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(b.bounds, 0.4, 0.4)
                                                          cornerRadius:SLFanBallR - 0.4];

        CAShapeLayer *hair = [CAShapeLayer layer];
        hair.frame = b.bounds;
        hair.path = outline.CGPath;
        hair.fillColor = [UIColor clearColor].CGColor;
        hair.strokeColor = hairColor.CGColor;
        hair.lineWidth = 0.8;
        [b.layer addSublayer:hair];

        // 亮灯环：开着时压一层 accent 描边，关着不画（靠 hairline 勾边）
        CAShapeLayer *ring = [CAShapeLayer layer];
        ring.frame = b.bounds;
        ring.path = outline.CGPath;
        ring.fillColor = nil;
        ring.lineWidth = 1.8;
        ring.strokeColor = nil;
        [b.layer addSublayer:ring];

        // 选中光晕：向外扩一圈同色描边。不用 transform 放大 —— 那会让选中那颗
        // 看起来比别的球大一号，像尺寸没对齐。
        CAShapeLayer *glow = [CAShapeLayer layer];
        glow.frame = b.bounds;
        glow.path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(b.bounds, -4.0, -4.0)
                                               cornerRadius:SLFanBallR + 4.0].CGPath;
        glow.fillColor = nil;
        glow.lineWidth = 2.0;
        glow.strokeColor = SLFanAccent().CGColor;
        glow.opacity = 0.0;
        [b.layer addSublayer:glow];

        // 二级功能的「按住进度环」：只有引擎 / 语音包 / 生成 / 伪装主页会用到，其余常驻隐藏。
        CAShapeLayer *prog = [CAShapeLayer layer];
        prog.frame = b.bounds;
        prog.path = [UIBezierPath bezierPathWithArcCenter:CGPointMake(SLFanBallR, SLFanBallR)
                                                   radius:SLFanBallR + 2.0
                                               startAngle:-M_PI_2
                                                 endAngle:M_PI_2 * 3.0
                                                clockwise:YES].CGPath;
        prog.fillColor = nil;
        prog.strokeColor = SLFanAccent().CGColor;
        prog.lineWidth = 2.5;
        prog.lineCap = kCALineCapRound;
        prog.strokeEnd = 0.0;
        prog.hidden = YES;
        [b.layer addSublayer:prog];

        [self addSubview:b];
        _ball[i] = b;
        _tintV[i] = tint;
        _iconV[i] = iv;
        _hairL[i] = hair;
        _ringL[i] = ring;
        _glowL[i] = glow;
        _progL[i] = prog;
    }
}

- (void)sl_buildHint {
    // v1.2.1：原来「滑到哪颗球就把字浮在哪颗球外侧」，贴边时会被屏幕夹回来正好压住球，
    // 而且手指一动位置就跳。改成锚死在弧上中间那颗球的外侧 —— 那条射线永远指向弧外空白区，
    // 几颗球都排在弧上，谁也挡不住它。位置定了，hover 只换文字。
    // v1.2.3：底板不再用半透明黑 —— 跟主球同一套 UIBlurEffectStyleSystemUltraThinMaterial，
    // 圆角 8、发丝边，压在聊天页上只糊一层，不挖一块黑。
    _hintBg = [[UIVisualEffectView alloc] initWithEffect:
                  [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]];
    _hintBg.frame = CGRectZero;
    _hintBg.layer.cornerRadius = 8.0;
    _hintBg.layer.cornerCurve = kCACornerCurveContinuous;
    _hintBg.clipsToBounds = YES;
    _hintBg.layer.borderWidth = 0.8;
    _hintBg.layer.borderColor = SLGlassHairlineColor().CGColor;
    _hintBg.userInteractionEnabled = NO;
    _hintBg.hidden = YES;
    [self addSubview:_hintBg];

    // 字色 / 字号 / 圆角照快手 toast（AWECAUtils showToast），只是收窄了内边距：
    // 这里是「标签」不是「弹窗」，26pt 高、左右各 10 刚好。
    _hint = [[UILabel alloc] initWithFrame:CGRectZero];
    _hint.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    _hint.textColor = [UIColor labelColor];   // 底板是浅玻璃，白字会看不见
    _hint.textAlignment = NSTextAlignmentCenter;
    _hint.userInteractionEnabled = NO;
    [_hintBg.contentView addSubview:_hint];
}

- (void)sl_hideHint {
    if (_hintBg.hidden) return;
    [UIView animateWithDuration:0.12 delay:0
                        options:UIViewAnimationOptionBeginFromCurrentState
                     animations:^{ self->_hintBg.alpha = 0.0; }
                     completion:^(BOOL finished) {
        if (self->_hintBg.alpha < 0.01) self->_hintBg.hidden = YES;
    }];
}

#pragma mark 图标与文案

- (NSString *)sl_iconName:(NSInteger)item armed:(BOOL)armed {
    if (armed) {
        switch (item) {
            case SLFanItemEngine: return @"music.note.list";
            case SLFanItemPack:   return @"list.bullet";
            case SLFanItemCompose:return @"mic.fill";
            case SLFanItemProfile:return @"person.crop.circle.badge.checkmark";
            default:              return @"questionmark";
        }
    }
    switch (item) {
        case SLFanItemEngine: return @"waveform";
        case SLFanItemPack:   return (_on[SLFanItemPack] ? @"shippingbox.fill" : @"shippingbox");
        case SLFanItemCompose:return (_on[SLFanItemCompose] ? @"text.bubble.fill" : @"text.bubble");
        case SLFanItemProfile:return (_on[SLFanItemProfile] ? @"person.crop.circle.fill" : @"person.crop.circle");
        default:              return @"gearshape";
    }
}

- (NSString *)sl_caption:(NSInteger)item {
    switch (item) {
        case SLFanItemEngine:  return @"引擎";
        case SLFanItemPack:    return @"语音包";
        case SLFanItemCompose: return @"生成语音";
        case SLFanItemProfile: return @"伪装主页";
        default:               return @"设置";
    }
}

- (NSString *)sl_secondaryCaption:(NSInteger)item {
    switch (item) {
        case SLFanItemEngine:  return @"音色库";
        case SLFanItemPack:    return @"语音包库";
        case SLFanItemCompose: return @"合成面板";
        case SLFanItemProfile: return @"伪装设置";
        default:               return @"";
    }
}

- (BOOL)sl_hasSecondary:(NSInteger)item {
    // 除「设置」以外四颗都有二级功能（合成球长按 = 进合成面板）
    return (item >= SLFanItemEngine && item <= SLFanItemProfile);
}

- (void)sl_applyLook:(NSInteger)i {
    if (i < 0 || i >= SLFanItemCount) return;
    BOOL on = _on[i];
    UIColor *accent = SLFanAccent();
    _tintV[i].backgroundColor = accent;
    _tintV[i].alpha = on ? 0.20 : 0.0;
    _iconV[i].tintColor = on ? accent : [UIColor colorWithWhite:0.55 alpha:1.0];
    _ringL[i].strokeColor = on ? [accent colorWithAlphaComponent:0.9].CGColor : nil;
    _iconV[i].image = SLFanSymbol([self sl_iconName:i armed:(_armed == i)], 18.0);
}

- (void)sl_setOn:(BOOL)on forItem:(SLFanItem)item {
    if (item < 0 || item >= SLFanItemCount) return;
    _on[item] = on;
    [self sl_applyLook:item];
}

#pragma mark 展开 / 收起

- (void)sl_show {
    _shown = YES;
    self.alpha = 1.0;
    for (int i = 0; i < SLFanItemCount; i++) {
        UIView *b = _ball[i];
        b.center = _center;
        b.alpha = 0.0;
        b.transform = CGAffineTransformMakeScale(0.45, 0.45);
        [UIView animateWithDuration:0.44
                              delay:0.055 * i
             usingSpringWithDamping:0.74
              initialSpringVelocity:0.5
                            options:UIViewAnimationOptionBeginFromCurrentState
                         animations:^{
            b.center = self->_pts[i];
            b.alpha = 1.0;
            b.transform = CGAffineTransformIdentity;
        } completion:nil];
    }
}

- (void)sl_hide {
    _shown = NO;
    _hover = -1;
    // 收起时直接落定，别让淡出动画挂在一个马上要被摘掉的视图上
    [_hintBg.layer removeAllAnimations];
    _hintBg.alpha = 1.0;
    _hintBg.hidden = YES;
    [self sl_cancelArm];
    for (int i = 0; i < SLFanItemCount; i++) {
        UIView *b = _ball[i];
        [UIView animateWithDuration:0.22 delay:0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseIn
                         animations:^{
            b.center = self->_center;
            b.alpha = 0.0;
            b.transform = CGAffineTransformMakeScale(0.5, 0.5);
        } completion:nil];
    }
    [UIView animateWithDuration:0.24 animations:^{ self.alpha = 0.0; }];
}

#pragma mark 手指追踪

- (NSInteger)sl_hitAt:(CGPoint)p {
    NSInteger best = -1;
    CGFloat bestD = SLFanHitR;
    for (int i = 0; i < SLFanItemCount; i++) {
        CGFloat d = hypot(p.x - _pts[i].x, p.y - _pts[i].y);
        if (d <= bestD) { bestD = d; best = i; }
    }
    return best;
}

- (void)sl_trackPoint:(CGPoint)p {
    if (!_shown) return;

    NSInteger hit = [self sl_hitAt:p];
    if (hit != _hover) {
        _hover = hit;
        [self sl_applyHover];
        if (hit >= 0) {
            UISelectionFeedbackGenerator *sel = [[UISelectionFeedbackGenerator alloc] init];
            [sel prepare];
            [sel selectionChanged];
        }
    }

    // 只有「有二级功能」的球参与按住计时；滑到别的球上立刻把进度收掉。
    if (hit < 0 || ![self sl_hasSecondary:hit]) {
        [self sl_cancelArm];
        return;
    }
    if (_armed == hit || _armBall == hit) return;   // 已经在计时，别重开

    [self sl_cancelArm];
    [self sl_startArm:hit];
    NSInteger token = _armToken;
    __weak typeof(self) ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(SLFanArmDelay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        SLFanView *ss = ws;
        if (!ss || ss->_armToken != token) return;
        // 松手后 _hover 会被 sl_hide 清成 -1，这里能顺带挡掉「刚滑过去就松手」
        if (ss->_hover == hit) [ss sl_setArmed:hit];
    });
}

- (void)sl_startArm:(NSInteger)item {
    if (item < 0 || item >= SLFanItemCount) return;
    CAShapeLayer *p = _progL[item];
    if (!p) return;

    _armBall = item;
    p.hidden = NO;
    p.strokeEnd = 1.0;   // 模型值直接落终态，动画只负责过程
    CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"strokeEnd"];
    a.fromValue = @0.0;
    a.toValue = @1.0;
    a.duration = SLFanArmDelay;
    a.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
    [p addAnimation:a forKey:@"slArm"];

    // 落球给一次 Medium：告诉手指「已经在计时，再按住不动就能换功能」。
    UIImpactFeedbackGenerator *h =
        [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [h prepare];
    [h impactOccurred];
}

- (void)sl_cancelArm {
    _armToken++;      // 旧回调看到令牌对不上就自己退出
    _armBall = -1;
    for (int i = 0; i < SLFanItemCount; i++) {
        CAShapeLayer *p = _progL[i];
        if (!p) continue;
        [p removeAnimationForKey:@"slArm"];
        p.strokeEnd = 0.0;
        p.hidden = YES;
    }
    [self sl_setArmed:-1];
}

// 切成二级功能时图标和光晕一起变 —— 保证「看到的」和「松手会执行的」永远同一个功能。
- (void)sl_setArmed:(NSInteger)item {
    if (_armed == item) return;
    NSInteger old = _armed;
    _armed = item;

    if (old >= 0 && old < SLFanItemCount) [self sl_applyLook:old];
    if (item >= 0 && item < SLFanItemCount) {
        [self sl_applyLook:item];

        // 环满换功能：Heavy 打底、60ms 后补一发 Rigid，两下叠起来是 UIKit 能给的最强手感。
        UIImpactFeedbackGenerator *heavy =
            [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleHeavy];
        [heavy prepare];
        [heavy impactOccurred];

        UIImpactFeedbackGenerator *rigid =
            [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleRigid];
        [rigid prepare];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [rigid impactOccurred];   // block 持有它，不会提前释放
        });

        // 图标弹一下：光换图不弹，眼睛容易漏掉。
        UIImageView *iv = _iconV[item];
        iv.transform = CGAffineTransformMakeScale(0.78, 0.78);
        [UIView animateWithDuration:0.34 delay:0
             usingSpringWithDamping:0.48 initialSpringVelocity:0.7
                            options:UIViewAnimationOptionBeginFromCurrentState
                         animations:^{ iv.transform = CGAffineTransformIdentity; }
                         completion:nil];
    }
    [self sl_applyHover];
}

- (void)sl_applyHover {
    NSInteger h = _hover;
    BOOL sec = (h >= 0 && _armed == h);

    [UIView animateWithDuration:0.16 delay:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseOut
                     animations:^{
        for (int i = 0; i < SLFanItemCount; i++) {
            self->_ball[i].alpha = (h < 0 || h == i) ? 1.0 : 0.62;
        }
    } completion:nil];

    for (int i = 0; i < SLFanItemCount; i++) {
        _glowL[i].opacity = (h == i) ? 1.0 : 0.0;
    }

    if (h < 0) { [self sl_hideHint]; return; }

    NSString *text = sec ? [self sl_secondaryCaption:h] : [self sl_caption:h];
    if (text.length == 0) { [self sl_hideHint]; return; }
    _hint.text = text;
    // 二级功能用 accent 蓝 + 一圈同色描边：一眼看出「松手执行的是第二个功能」
    _hint.textColor = sec ? SLFanAccent() : [UIColor labelColor];
    // 底板始终留一圈 0.8pt：常态是发丝白，二级功能换成 accent 蓝
    _hintBg.layer.borderWidth = 0.8;
    _hintBg.layer.borderColor = (sec ? SLFanAccent() : SLGlassHairlineColor()).CGColor;
    [_hint sizeToFit];

    CGFloat tw = CGRectGetWidth(_hint.bounds);
    CGFloat th = CGRectGetHeight(_hint.bounds);
    CGFloat bw = tw + SLFanHintPad * 2.0;
    CGFloat bh = SLFanHintH;
    _hint.frame = CGRectMake(SLFanHintPad, (bh - th) / 2.0, tw, th);

    // 锚点固定成弧上中间那颗球（下标 SLFanItemCount/2，别写死 2 —— 以后加球不会错位）
    NSInteger mid = SLFanItemCount / 2;
    CGPoint p = _pts[mid];
    CGFloat dx = p.x - _fanCenter.x;
    CGFloat dy = p.y - _fanCenter.y;
    CGFloat len = hypot(dx, dy);
    if (len < 0.001) { dx = 0.0; dy = -1.0; len = 1.0; }
    dx /= len; dy /= len;
    // 沿方向的半尺寸投影：横着排就按半宽算，竖着排就按半高算，两种朝向都不会骑到球上
    CGFloat halfAlong = (fabs(dx) * bw + fabs(dy) * bh) / 2.0;
    CGFloat off = SLFanBallR + 14.0 + halfAlong;
    CGPoint c = CGPointMake(p.x + dx * off, p.y + dy * off);

    CGFloat x = MIN(MAX(c.x - bw / 2.0, 8.0), MAX(8.0, _hostSize.width - 8.0 - bw));
    CGFloat y = MIN(MAX(c.y - bh / 2.0, 8.0), MAX(8.0, _hostSize.height - 8.0 - bh));
    _hintBg.frame = CGRectMake(x, y, bw, bh);

    if (_hintBg.hidden) {
        _hintBg.hidden = NO;
        _hintBg.alpha = 0.0;
        [UIView animateWithDuration:0.12 delay:0
                            options:UIViewAnimationOptionBeginFromCurrentState
                         animations:^{ self->_hintBg.alpha = 1.0; }
                         completion:nil];
    }
}

#pragma mark 结果

- (CGPoint)slFanCenter {
    return _fanCenter;
}

- (NSInteger)slPicked {
    return _hover;
}

- (BOOL)slPickedSecondary {
    return (_hover >= 0 && _armed == _hover);
}

@end
