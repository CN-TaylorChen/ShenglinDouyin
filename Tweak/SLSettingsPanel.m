// 声临·抖音版 设置面板
// 复用声临的 TTS 引擎设置（火山/Fish）、音色库、情绪标签、API 凭证页
// 「聊天记录 / 虚拟定位」两组在抖音无对应场景，已移除；
// 语音包下沉到「本地」组，与本地音频并列。
//
// v0.4.52 排版规则（解决长文案被截断）：
//   R1 单元格右侧只放状态词（≤8 字），解释性长句一律下沉到分组 footer
//   R2 footer 全部用自定义视图（UILabel numberOfLines = 0），不再用系统 titleForFooterInSection
//   R3 折叠/跳转统一用系统 chevron，箭头不写进标题文字
// v0.4.52 顺带删除「语音格式 AMR / 原始音频」开关（已是死代码）

#import "SLSettingsPanel.h"
#import "AWECATTSManager.h"
#import "AWECARecordEnhance.h"
#import "AWECAUtils.h"
#import "AWECATOSUploader.h"
#import "AWECAAPISettingsController.h"
#import "AWECATTSVoiceListController.h"
#import "SLLogViewController.h"
#import "SLEntry.h"
#import "SLVoicePack.h"
#import "SLVoicePackController.h"
#import "SLAlignBox.h"
#import "SLGlass.h"
#import "AWECAAudioReplacer.h"
#import "AWECADownloadManager.h"
#import "SLTTSComposeController.h"
#import "SLWatchOnce.h"
#import "SLBackupPanelController.h"
#import "SLProfile.h"

// v0.4.71：语速/音量改用右侧「数值 + 细轨滑块」，行高仍 44pt、跟开关同一列。
// v0.4.72：系统 thumb 是 30pt 白圆，配 3pt 细轨太重、看着像浮在线上；
// 换成自绘 22pt 白圆（0.5pt 发丝描边），轨道照旧压成 3pt。

#pragma mark - 页脚：GitHub 入口

// 照声临·虚拟摄像头（ShenglinVcam）那套：GitHub 官方 24×16 的 mark 矢量轮廓，
// 按目标边长渲染成模板图，颜色跟 tintColor 走，浅色/深色都不用另留资源。
static UIBezierPath *SLGitHubMarkPath(void) {
    UIBezierPath *p = [UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(8, 0)];
    [p addCurveToPoint:CGPointMake(0, 8) controlPoint1:CGPointMake(3.58, 0) controlPoint2:CGPointMake(0, 3.58)];
    [p addCurveToPoint:CGPointMake(5.47, 15.59) controlPoint1:CGPointMake(0, 11.54) controlPoint2:CGPointMake(2.29, 14.53)];
    [p addCurveToPoint:CGPointMake(6.02, 15.21) controlPoint1:CGPointMake(5.87, 15.66) controlPoint2:CGPointMake(6.02, 15.42)];
    [p addCurveToPoint:CGPointMake(6.01, 13.72) controlPoint1:CGPointMake(6.02, 15.02) controlPoint2:CGPointMake(6.01, 14.39)];
    [p addCurveToPoint:CGPointMake(3.32, 12.78) controlPoint1:CGPointMake(4, 14.09) controlPoint2:CGPointMake(3.48, 13.23)];
    [p addCurveToPoint:CGPointMake(2.5, 11.65) controlPoint1:CGPointMake(3.23, 12.55) controlPoint2:CGPointMake(2.84, 11.84)];
    [p addCurveToPoint:CGPointMake(2.49, 11.12) controlPoint1:CGPointMake(2.22, 11.5) controlPoint2:CGPointMake(1.82, 11.13)];
    [p addCurveToPoint:CGPointMake(3.72, 11.94) controlPoint1:CGPointMake(3.12, 11.11) controlPoint2:CGPointMake(3.57, 11.7)];
    [p addCurveToPoint:CGPointMake(6.05, 12.6) controlPoint1:CGPointMake(4.44, 13.15) controlPoint2:CGPointMake(5.59, 12.81)];
    [p addCurveToPoint:CGPointMake(6.56, 11.53) controlPoint1:CGPointMake(6.12, 12.08) controlPoint2:CGPointMake(6.33, 11.73)];
    [p addCurveToPoint:CGPointMake(2.92, 7.58) controlPoint1:CGPointMake(4.78, 11.33) controlPoint2:CGPointMake(2.92, 10.64)];
    [p addCurveToPoint:CGPointMake(3.74, 5.43) controlPoint1:CGPointMake(2.92, 6.71) controlPoint2:CGPointMake(3.23, 5.99)];
    [p addCurveToPoint:CGPointMake(3.82, 3.31) controlPoint1:CGPointMake(3.66, 5.23) controlPoint2:CGPointMake(3.38, 4.41)];
    [p addCurveToPoint:CGPointMake(6.02, 4.13) controlPoint1:CGPointMake(3.82, 3.31) controlPoint2:CGPointMake(4.49, 3.1)];
    [p addCurveToPoint:CGPointMake(8.02, 3.86) controlPoint1:CGPointMake(6.66, 3.95) controlPoint2:CGPointMake(7.34, 3.86)];
    [p addCurveToPoint:CGPointMake(10.02, 4.13) controlPoint1:CGPointMake(8.02, 3.86) controlPoint2:CGPointMake(9.38, 3.95)];
    [p addCurveToPoint:CGPointMake(12.22, 3.31) controlPoint1:CGPointMake(11.55, 3.09) controlPoint2:CGPointMake(12.22, 3.31)];
    [p addCurveToPoint:CGPointMake(12.3, 5.43) controlPoint1:CGPointMake(12.66, 4.41) controlPoint2:CGPointMake(12.38, 5.23)];
    [p addCurveToPoint:CGPointMake(13.12, 7.58) controlPoint1:CGPointMake(12.81, 5.99) controlPoint2:CGPointMake(13.12, 6.7)];
    [p addCurveToPoint:CGPointMake(9.47, 11.53) controlPoint1:CGPointMake(13.12, 10.65) controlPoint2:CGPointMake(11.25, 11.33)];
    [p addCurveToPoint:CGPointMake(10.01, 13.01) controlPoint1:CGPointMake(9.76, 11.78) controlPoint2:CGPointMake(10.01, 12.26)];
    [p addCurveToPoint:CGPointMake(10, 15.21) controlPoint1:CGPointMake(10.01, 14.08) controlPoint2:CGPointMake(10, 14.94)];
    [p addCurveToPoint:CGPointMake(10.55, 15.59) controlPoint1:CGPointMake(10, 15.42) controlPoint2:CGPointMake(10.15, 15.67)];
    [p addCurveToPoint:CGPointMake(16, 8) controlPoint1:CGPointMake(13.807, 14.491) controlPoint2:CGPointMake(16, 11.437)];
    [p addCurveToPoint:CGPointMake(8, 0) controlPoint1:CGPointMake(16, 3.58) controlPoint2:CGPointMake(12.42, 0)];
    [p closePath];
    return p;
}

static UIImage *SLGitHubMarkImage(CGFloat side) {
    static NSMutableDictionary<NSNumber *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });
    NSNumber *key = @(side);
    UIImage *hit = cache[key];
    if (hit) return hit;

    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.opaque = NO;
    UIGraphicsImageRenderer *renderer =
        [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side) format:fmt];
    UIImage *img = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        (void)ctx;
        UIBezierPath *path = SLGitHubMarkPath();
        [path applyTransform:CGAffineTransformMakeScale(side / 16.0, side / 16.0)];
        [[UIColor whiteColor] setFill];
        [path fill];
    }];
    img = [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    if (img) cache[key] = img;
    return img;
}

// 表尾那一行：图标 + 「GitHub」，整行可点。不用 UIButton ——
// 它的 imageEdgeInsets 各版本对标题的摆放不一致，13pt 小字下容易偏半像素。
@interface SLFooterLink : UIControl
@end

@implementation SLFooterLink {
    UIImageView *_icon;
    UILabel *_text;
}

- (instancetype)initWithTarget:(id)target action:(SEL)action {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;

    self.backgroundColor = [UIColor clearColor];

    CGFloat side = 16.0;
    _icon = [[UIImageView alloc] initWithImage:SLGitHubMarkImage(side)];
    _icon.frame = CGRectMake(0, 0, side, side);
    _icon.contentMode = UIViewContentModeScaleAspectFit;
    _icon.tintColor = [UIColor secondaryLabelColor];
    _icon.userInteractionEnabled = NO;
    [self addSubview:_icon];

    _text = [[UILabel alloc] initWithFrame:CGRectZero];
    _text.text = @"GitHub";
    _text.font = [UIFont systemFontOfSize:13];
    _text.textColor = [UIColor secondaryLabelColor];
    _text.userInteractionEnabled = NO;
    [_text sizeToFit];
    [self addSubview:_text];

    [self addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    [self addTarget:self action:@selector(sl_dim)
   forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
    [self addTarget:self action:@selector(sl_undim)
   forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside
                  | UIControlEventTouchCancel | UIControlEventTouchDragExit];

    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton | UIAccessibilityTraitLink;
    self.accessibilityLabel = @"GitHub";
    self.accessibilityHint = @"在浏览器中打开作者主页";
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat gap = 6.0;
    CGFloat iconW = CGRectGetWidth(_icon.frame);
    CGFloat textW = CGRectGetWidth(_text.frame);
    CGFloat total = iconW + gap + textW;
    CGFloat x = floor((CGRectGetWidth(self.bounds) - total) / 2.0);
    CGFloat cy = CGRectGetHeight(self.bounds) / 2.0;
    _icon.center = CGPointMake(x + iconW / 2.0, cy);
    _text.center = CGPointMake(x + iconW + gap + textW / 2.0, cy);
}

- (void)sl_dim   { self.alpha = 0.45; }
- (void)sl_undim { self.alpha = 1.0; }

@end

static UIImage *SLThinSliderThumb(void) {
    static UIImage *img = nil;
    if (img) return img;
    CGFloat d = 22.0;
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(d, d)];
    img = [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextRef c = ctx.CGContext;
        [[UIColor whiteColor] setFill];
        CGContextFillEllipseInRect(c, CGRectMake(0.5, 0.5, d - 1.0, d - 1.0));
        [[UIColor colorWithWhite:0.0 alpha:0.12] setStroke];
        CGContextSetLineWidth(c, 0.5);
        CGContextStrokeEllipseInRect(c, CGRectMake(0.25, 0.25, d - 0.5, d - 0.5));
    }];
    return img;
}

@interface SLThinSlider : UISlider
@end
@implementation SLThinSlider
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        UIImage *thumb = SLThinSliderThumb();
        [self setThumbImage:thumb forState:UIControlStateNormal];
        [self setThumbImage:thumb forState:UIControlStateHighlighted];
    }
    return self;
}
- (CGRect)trackRectForBounds:(CGRect)bounds {
    CGRect r = [super trackRectForBounds:bounds];
    r.origin.y = (bounds.size.height - 3.0) / 2.0;
    r.size.height = 3.0;
    return r;
}
@end

#define kSLEnabledKey @"SLEnhanceEnabled"
// 与 control 的 Version 保持一致（0.5.0）。原来写死 1.0.0，设置页标题栏一直显示旧号。
#define SLVersion @"0.10.8"

// v0.4.52：单元格玻璃色搬到 SLGlass（全站二级页共用同一个数），这里不再重复定义。

#pragma mark - 语速 / 音量 / 音调

typedef NS_ENUM(NSInteger, SLRatioKind) {
    SLRatioKindSpeed = 0,
    SLRatioKindVolume = 1,
    SLRatioKindPitch = 2,
};

static NSString *SLRatioTitle(NSInteger kind) {
    switch (kind) {
        case SLRatioKindVolume: return @"音量";
        case SLRatioKindPitch:  return @"音调";
        default:                return @"语速";
    }
}

// 音调单位是「倍率」，火山侧映射成 ±12 半音（aweca_mapPitchToV3），1.00x = 原调
static float SLRatioGet(SLRatioKind kind) {
    AWECATTSManager *m = [AWECATTSManager shared];
    switch (kind) {
        case SLRatioKindVolume: return m.volumeRatio;
        case SLRatioKindPitch:  return m.pitchRatio;
        default:                return m.speedRatio;
    }
}

static void SLRatioSet(SLRatioKind kind, float v) {
    AWECATTSManager *m = [AWECATTSManager shared];
    switch (kind) {
        case SLRatioKindVolume: m.volumeRatio = v; break;
        case SLRatioKindPitch:  m.pitchRatio  = v; break;
        default:                m.speedRatio  = v; break;
    }
}

#pragma mark - 分组标题 / 多行 footer：统一左基线

// v0.4.52.6：以前 header 贴白卡片左缘、footer 固定 16pt、单元格文字又是第三个数，
// 三者永远差几像素。现在只认一个基准：单元格文字的真实左边缘（表格坐标系）。
// 首帧 cell 还没生成时用卡片左缘 + 内边距兜底，值恒定，不再逐帧校正。
// v0.4.52.7：只读已存在的 cell，不再调 rectForRowAtIndexPath。
// 那个 API 内部要算分区总高 → 回调 heightForFooterInSection → 又要这个值，会无限递归。
static CGFloat SLMeasureLeading(UITableView *tv) {
    for (UITableViewCell *c in tv.visibleCells) {
        UILabel *lab = c.textLabel;
        if (!lab || lab.hidden || !lab.text.length) continue;
        if (c.imageView.image) continue;     // 带图标的行文字被推右，不能当基准
        CGFloat x = CGRectGetMinX(c.frame) + CGRectGetMinX(lab.frame);
        if (x > 0) return x;
    }
    return 36;   // 卡片左缘 20 + 内边距 16
}

// 系统 footer 在 tableView 里会被算成单行并右侧截断，
// 所以自己撑一个多行 label；左基线交给 SLAlignBox 自校正（见 SLAlignBox.h 里的说明）。
static UIView *SLMakeFooter(NSString *text, CGFloat x, CGFloat width) {
    return SLAlignFooter(text, x, width);
}

// v0.4.52.2：系统分区头（titleForHeaderInSection）自带大留白，且会把英文强制全大写。
// v0.4.52.9：不再把「表格坐标系的 x」当盒子内偏移用，改由 SLAlignBox 按盒子真实位置反推。
static UIView *SLMakeHeader(NSString *text, CGFloat x, CGFloat width) {
    return SLAlignHeader(text, x, width);
}

@interface SLSettingsPanel ()
@property (nonatomic, strong) UISegmentedControl *engineSeg;
@property (nonatomic, assign) CGFloat slLeading;

// 前置声明：这些方法定义在 didSelect 之后，先声明免得 -Werror 因「方法未找到」中断构建
@end

@implementation SLSettingsPanel

// v0.4.52：改成 insetGrouped —— UITableViewController 默认走 Plain，行直通屏幕两边、方角，
// 看着像草稿。insetGrouped 自带 16pt 边距 + 每组首尾行圆角，等于系统原生「设置卡片」。
- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    return self;
}

// v0.4.52：标题栏 = 品牌图标 + 「声临 · 抖音版」+ 缩小版版本号。
// 版本号不再跟名字挤在同一句里，改成 11pt 灰字贴在名字右下角，只做标注不抢视线。
- (UIView *)sl_titleView {
    // v0.4.53：24 → 32，跟右边「完成」胶囊等高（原来标题那枚明显矮一截，两个胶囊不齐）
    CGFloat H = 32.0;
    UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 100, H)];

    // v0.4.95：22 → 24。22pt 里四根条只剩 2.2pt 宽，配 32 高的胶囊也偏矮一截；
    // 24 上下各留 4，和右边「完成」胶囊视觉齐平。
    UIImageView *icon = [[UIImageView alloc] initWithImage:SLBrandIconImage(44)];
    icon.frame = CGRectMake(0, (H - 24) / 2.0, 24, 24);
    icon.contentMode = UIViewContentModeScaleAspectFit;
    [box addSubview:icon];

    UILabel *name = [[UILabel alloc] initWithFrame:CGRectZero];
    name.text = @"声临 · 抖音版";
    name.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    name.textColor = [UIColor labelColor];
    [name sizeToFit];

    UILabel *ver = [[UILabel alloc] initWithFrame:CGRectZero];
    ver.text = [NSString stringWithFormat:@"v%@", SLVersion];
    ver.font = [UIFont systemFontOfSize:11];
    ver.textColor = [UIColor secondaryLabelColor];
    [ver sizeToFit];

    // v0.4.52：标题文字套毛玻璃胶囊（超薄材质 + 发丝高光），和浮窗 / 下拉列表统一语言
    CGFloat padX = 10.0, gap = 5.0;
    CGFloat innerW = name.frame.size.width + gap + ver.frame.size.width;
    CGFloat pillW = innerW + padX * 2.0;
    CGFloat pillX = 30.0;   // v0.4.95：图标 24 + 6pt 间隙
    UIVisualEffectView *pill = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]];
    pill.frame = CGRectMake(pillX, 0, pillW, H);
    pill.layer.cornerRadius = H / 2.0;
    pill.layer.cornerCurve = kCACornerCurveContinuous;
    pill.layer.masksToBounds = YES;
    pill.layer.borderWidth = 0.8;
    pill.layer.borderColor = SLGlassHairlineColor().CGColor;
    [box addSubview:pill];

    name.frame = CGRectMake(padX, (H - name.frame.size.height) / 2.0, name.frame.size.width, name.frame.size.height);
    [pill.contentView addSubview:name];
    ver.frame = CGRectMake(padX + name.frame.size.width + gap, (H - ver.frame.size.height) / 2.0, ver.frame.size.width, ver.frame.size.height);
    [pill.contentView addSubview:ver];

    box.frame = CGRectMake(0, 0, pillX + pillW, H);
    return box;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    // title 只给返回按钮用（子页左上角显示「设置」），标题栏本身走 titleView
    self.title = @"设置";
    self.navigationItem.titleView = [self sl_titleView];
    self.navigationItem.rightBarButtonItem = SLPillBarItem(@"完成", self, @selector(sl_close));
    // 表格自身透明，让浮窗底层的毛玻璃透上来
    SLApplyGlassTable(self.tableView);
    [self sl_installFooter];
    self.tableView.estimatedSectionFooterHeight = 28;
    self.tableView.estimatedSectionHeaderHeight = 26;
    // v0.4.52.2：删掉顶部说明（tableHeaderView），首个分组直接跟标题栏
}

- (CGFloat)sl_leadingForTableView:(UITableView *)tv {
    if (self.slLeading <= 0) self.slLeading = SLMeasureLeading(tv);
    return self.slLeading;
}

// v0.4.52.7：删掉布局回调里的 reloadData（布局中重建表格会反复触发自身布局）

- (void)sl_close {
    // v0.4.52：设置页跑在浮窗里（子控制器），直接 dismiss 自己不会关窗
    SLCloseHostingPanel(self);
}

// 表尾 = 一整块可点的 GitHub 入口，高度 60（上留 20、图标 16、下留 24）
- (void)sl_installFooter {
    SLFooterLink *link = [[SLFooterLink alloc] initWithTarget:self action:@selector(sl_openGitHubProfile)];
    link.frame = CGRectMake(0, 0, CGRectGetWidth(self.tableView.bounds), 60.0);
    link.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.tableView.tableFooterView = link;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    // 横屏 / 分栏时表格变宽，表尾不会自己跟，手动补宽
    UIView *footer = self.tableView.tableFooterView;
    CGFloat w = CGRectGetWidth(self.tableView.bounds);
    if (footer && fabs(CGRectGetWidth(footer.frame) - w) > 0.5) {
        CGRect r = footer.frame;
        r.size.width = w;
        footer.frame = r;
        [footer setNeedsLayout];
    }
}

- (void)sl_openGitHubProfile {
    NSURL *url = [NSURL URLWithString:@"https://github.com/CN-TaylorChen"];
    if (!url) return;
    [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv {
    (void)tv;
    // 抖音版：音色与合成 / 主页外观 / 其它。运行日志固定在最后一组最后一行。
    return 3;
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section {
    (void)tv;
    // 音色与合成：评论开关 + 私聊开关 + 引擎 + 音色 + 情绪 + 语速 + 音量 + 音调 + 文本转语音 + 语音包
    if (section == 0) return 10;
    if (section == 1) return 1;   // 主页外观：主页伪装
    if (section == 2) return 4;   // 其它：悬浮球图标 + API 凭证 + 全量备份 + 运行日志
    return 0;
}

- (NSString *)sl_headerForSection:(NSInteger)section {
    if (section < 0 || section > 2) return @"";
    return @[@"音色与合成", @"主页外观", @"其它"][section];
}

- (UIView *)tableView:(UITableView *)tv viewForHeaderInSection:(NSInteger)section {
    return SLMakeHeader([self sl_headerForSection:section], [self sl_leadingForTableView:tv], tv.bounds.size.width);
}

// 中文一行 12pt 足够；首个分组离标题栏留 10pt，其余分组靠上一个 footer 自然撑开
- (CGFloat)tableView:(UITableView *)tv heightForHeaderInSection:(NSInteger)section {
    (void)tv;
    return section == 0 ? 26 : 22;
}

- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)section {
    (void)tv;
    (void)section;
    return nil;   // 全部改走 viewForFooterInSection
}

// footer 文案集中在一处，view 和高度用同一份，保证不压字
// v0.4.52：一条都不留了（连「凭证」那句也删）。这些开关的语义一看就懂，
// 旁白纯占地方；分组间距改由固定的 footer 高度撑开。
- (NSString *)sl_footerForSection:(NSInteger)section {
    (void)section;
    return nil;
}

- (UIView *)tableView:(UITableView *)tv viewForFooterInSection:(NSInteger)section {
    NSString *text = [self sl_footerForSection:section];
    if (!text.length) return nil;
    return SLMakeFooter(text, [self sl_leadingForTableView:tv], tv.bounds.size.width);
}

// 高度按文本实算（宽 = 表宽 - 左基线 - 右 16），不依赖自动布局估算，避免出现压字 / 半行
- (CGFloat)tableView:(UITableView *)tv heightForFooterInSection:(NSInteger)section {
    NSString *text = [self sl_footerForSection:section];
    // 没有文案时这段高度纯粹当分组间距用：返回 0 会让相邻两组贴在一起
    if (!text.length) return 16.0;
    CGFloat w = tv.bounds.size.width - 68;   // 左基线 36 + 右 16 + 余量，不在此处调测量（会递归）
    if (w <= 0) return UITableViewAutomaticDimension;
    CGRect r = [text boundingRectWithSize:CGSizeMake(w, CGFLOAT_MAX)
                                  options:NSStringDrawingUsesLineFragmentOrigin
                               attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:12]}
                                  context:nil];
    return ceil(r.size.height) + 14;   // 上 5 + 下 7 + 2pt 余量
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    static NSString *rid = @"slcell";
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:rid];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:rid];
    cell.backgroundColor = SLGlassCellColor();
    // Value1：标题左、状态右、同一条基线（Subtitle 会把状态压到第二行左对齐，看着就错位）
    cell.detailTextLabel.textAlignment = NSTextAlignmentRight;
    cell.detailTextLabel.font = [UIFont systemFontOfSize:15];
    cell.detailTextLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;

    cell.accessoryView = nil;
    cell.imageView.image = nil;   // GitHub 行设过图标，复用前必须清掉
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.detailTextLabel.text = nil;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    // 复用池里上一行可能把颜色改过（比如「清除位置」置灰），这里必须复位
    cell.textLabel.textColor = [UIColor labelColor];
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];

    AWECATTSManager *mgr = [AWECATTSManager shared];

    if (ip.section == 0) {                     // 音色与合成
        if (ip.row == 0) {
            // 评论区：关掉就发原声
            cell.textLabel.text = @"评论录音转音色";
            UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectZero];
            NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
            sw.on = [d objectForKey:kSLEnabledKey] ? [d boolForKey:kSLEnabledKey] : YES;
            [sw addTarget:self action:@selector(sl_powerChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else if (ip.row == 1) {
            // 私聊：关掉就发自己的原声（gate 直接放行，不跑识别合成）
            cell.textLabel.text = @"私聊录音转音色";
            UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectZero];
            NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
            BOOL def = [d objectForKey:kAWECAPrivateEnhanceEnabled]
                ? [d boolForKey:kAWECAPrivateEnhanceEnabled]
                : ([d objectForKey:kSLEnabledKey] ? [d boolForKey:kSLEnabledKey] : YES);
            sw.on = def;
            [sw addTarget:self action:@selector(sl_privatePowerChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else if (ip.row == 2) {
            cell.textLabel.text = @"合成引擎";
            UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"火山引擎", @"Fish Audio"]];
            seg.frame = CGRectMake(0, 0, 186, 30);
            seg.selectedSegmentIndex = mgr.fishEngine ? 1 : 0;
            [seg addTarget:self action:@selector(sl_engineChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = seg;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else if (ip.row == 3) {
            NSString *voice = mgr.fishEngine
                ? (mgr.fishVoiceName.length ? mgr.fishVoiceName : @"未选择，点这里添加")
                : (mgr.voiceName.length ? mgr.voiceName : @"未选择");
            cell.textLabel.text = @"音色";
            cell.detailTextLabel.text = voice;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (ip.row == 4) {
            cell.textLabel.text = @"情绪";
            cell.detailTextLabel.text = mgr.fishEmotionSel.count
                ? [NSString stringWithFormat:@"已选 %lu 个", (unsigned long)mgr.fishEmotionSel.count]
                : @"未启用";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (ip.row >= 5 && ip.row <= 7) {
            NSInteger kind = ip.row - 5;                 // 5 语速 · 6 音量 · 7 音调
            cell.textLabel.text = SLRatioTitle(kind);
            if (kind == SLRatioKindPitch && mgr.fishEngine) {
                // FishAudio 的 prosody 只有 speed/volume，没有音高；置灰而不是给个滑不动的假滑块
                cell.textLabel.textColor = [UIColor tertiaryLabelColor];
                cell.detailTextLabel.text = @"仅火山";
                cell.detailTextLabel.textColor = [UIColor tertiaryLabelColor];
                cell.selectionStyle = UITableViewCellSelectionStyleNone;
            } else {
                cell.accessoryView = [self sl_ratioAccessory:kind];
            }
        } else if (ip.row == 8) {
            // 音频来源并入本组；文字用系统默认色，不再着蓝。
            cell.textLabel.text = @"文本转语音";
            cell.detailTextLabel.text = @"输入文字";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (ip.row == 9) {
            cell.textLabel.text = @"语音包";
            if (![SLVoicePack isOneShotPending]) {
                cell.detailTextLabel.text = @"原声";
            } else if ([SLVoicePack armedSource] == SLArmedSourceAI) {
                cell.detailTextLabel.text = @"AI 语音";   // 槽位里是现场合成的，别谎报成包名
            } else {
                NSDictionary *active = [SLVoicePack activePack];
                cell.detailTextLabel.text = active ? (active[@"name"] ?: @"已装填") : @"原声";
            }
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
        return cell;
    }

    if (ip.section == 1) {                     // 主页外观
        cell.textLabel.text = @"主页伪装";
        NSInteger filled = SLProfileFilledCount();
        if (!SLProfileEnabled()) {
            cell.detailTextLabel.text = @"关闭";
        } else {
            cell.detailTextLabel.text = filled
                ? [NSString stringWithFormat:@"已开 · %ld 项", (long)filled]
                : @"已开 · 未填";
        }
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }

    if (ip.section == 2) {                     // 其它
        if (ip.row == 0) {
            cell.textLabel.text = @"悬浮球图标";
            cell.detailTextLabel.text = SLFloatIconSummary();
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            return cell;
        }
        if (ip.row == 1) {
            cell.textLabel.text = @"API 凭证";
            cell.detailTextLabel.text = mgr.fishEngine
                ? (mgr.fishAPIKey.length ? @"Fish Audio 已配置" : @"未配置 Fish Audio")
                : (mgr.appID.length ? @"火山已配置" : @"未配置火山");
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            return cell;
        }
        if (ip.row == 2) {
            cell.textLabel.text = @"全量备份";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            return cell;
        }
        cell.textLabel.text = @"运行日志";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }

    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];

    // 2 段结构 —— 音色与合成（含音频来源）/ 其它
    if (ip.section == 0) {                                  // 音色与合成
        if (ip.row == 3) {                                  // 音色
            AWECATTSVoiceListController *vc = [[AWECATTSVoiceListController alloc] init];
            vc.fishMode = [AWECATTSManager shared].fishEngine;   // 跟着引擎走，否则只能看到火山音色
            [self.navigationController pushViewController:vc animated:YES];
            return;
        }
        if (ip.row == 4) {                                  // 情绪
            AWECATTSVoiceListController *vc = [[AWECATTSVoiceListController alloc] init];
            vc.emotionMode = YES;
            [self.navigationController pushViewController:vc animated:YES];
            return;
        }
        if (ip.row >= 5 && ip.row <= 7) {                        // 语速 / 音量 / 音调
            NSInteger kind = ip.row - 5;
            if (kind == SLRatioKindPitch && [AWECATTSManager shared].fishEngine) {
                [AWECAUtils showToast:@"FishAudio 没有音调参数，切回火山引擎可用" duration:2.0];
                return;
            }
            [self sl_editRatio:kind];
            return;
        }
        if (ip.row == 8) {                                  // 文本转语音
            [self.navigationController pushViewController:[[SLTTSComposeController alloc] init] animated:YES];
            return;
        }
        if (ip.row == 9) {                                  // 语音包
            [self.navigationController pushViewController:[[SLVoicePackController alloc] init] animated:YES];
            return;
        }
        return;                                                  // 0/1 是两个开关，2 是分段控件
    }

    if (ip.section == 1) {                                  // 主页外观
        [self.navigationController pushViewController:[[SLProfileEditorController alloc] init] animated:YES];
        return;
    }

    if (ip.section == 2) {                                  // 其它
        if (ip.row == 0) {                                  // 悬浮球图标
            [self.navigationController pushViewController:[[SLFloatIconController alloc] init] animated:YES];
            return;
        }
        if (ip.row == 1) {                                  // API 凭证
            AWECAAPISettingsController *vc = [[AWECAAPISettingsController alloc] init];
            [self.navigationController pushViewController:vc animated:YES];
            return;
        }
        if (ip.row == 2) {                                  // 全量备份
            [self.navigationController pushViewController:[[SLBackupPanelController alloc] init] animated:YES];
            return;
        }
        SLLogViewController *vc = [[SLLogViewController alloc] init];   // 运行日志
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }
}





#pragma mark - 虚拟定位





#pragma mark - Actions

// 语速/音量：0.5~2.0 倍，1.0 = 原声。
// 火山走 speech_rate/loudness_rate（已在 AWECATTSManager 映射），Fish 走 prosody.speed/volume
- (void)sl_editRatio:(NSInteger)kindRaw {
    SLRatioKind kind = (SLRatioKind)kindRaw;
    NSString *title = SLRatioTitle(kind);
    AWECATTSManager *mgr = [AWECATTSManager shared];
    float cur = SLRatioGet(kind);
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                               message:@"范围 0.5 ~ 2.0，填 1.0 恢复原声"
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = [NSString stringWithFormat:@"%.2f", cur];
        tf.keyboardType = UIKeyboardTypeDecimalPad;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *t = [ac.textFields.firstObject.text stringByReplacingOccurrencesOfString:@"x" withString:@""];
        float v = t.floatValue;
        if (v < 0.01f) v = 1.0f;   // 空输入 / 0 回默认
        if (v < 0.5f) v = 0.5f;
        if (v > 2.0f) v = 2.0f;
        SLRatioSet(kind, v);
        [mgr saveConfig];
        [weakSelf.tableView reloadData];
        [AWECAUtils showToast:[NSString stringWithFormat:@"%@已改为 %.2fx", title, v] duration:1.5];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

// v0.4.71：语速/音量 → 右侧「数值 + 细轨滑块」；点整行仍走 sl_editRatio 精修（要填 1.37 这种值时用）
- (UIView *)sl_ratioAccessory:(NSInteger)kindRaw {
    SLRatioKind kind = (SLRatioKind)kindRaw;
    // v0.4.72：宽度 188→192，是为了让轨道右端离卡片右缘多留 4pt（对齐其它行的右缘 16pt）。
    UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 192, 32)];

    UILabel *val = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 52, 32)];
    val.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
    val.textColor = [UIColor secondaryLabelColor];
    val.textAlignment = NSTextAlignmentRight;
    val.tag = 99201 + kind;
    val.userInteractionEnabled = YES;
    [val addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(sl_ratioReset:)]];
    [box addSubview:val];

    // 滑块内部只走 0..1 的「位置」，倍率由 sl_ratioValueForPos: 对数换算（见下）。
    SLThinSlider *sl = [[SLThinSlider alloc] initWithFrame:CGRectMake(62, 0, 126, 32)];
    sl.minimumValue = 0.0f;
    sl.maximumValue = 1.0f;
    sl.tag = 99211 + kind;
    sl.minimumTrackTintColor = [UIColor labelColor];
    sl.maximumTrackTintColor = [UIColor tertiaryLabelColor];
    [sl addTarget:self action:@selector(sl_ratioSliding:) forControlEvents:UIControlEventValueChanged];
    [sl addTarget:self action:@selector(sl_ratioSettled:) forControlEvents:UIControlEventTouchUpInside |
                                                                  UIControlEventTouchUpOutside |
                                                                  UIControlEventTouchCancel];
    [box addSubview:sl];

    float cur = SLRatioGet(kind);
    if (cur < 0.5f) cur = 0.5f;
    if (cur > 2.0f) cur = 2.0f;
    sl.value = [self sl_ratioPosForValue:cur];   // 1.00x → 位置 0.5，正好落在轨道正中
    val.text = [NSString stringWithFormat:@"%.2fx", cur];
    return box;
}

- (float)sl_ratioSnap:(float)v {
    v = roundf(v * 20.0f) / 20.0f;          // 0.05 一档，130pt 轨道约 4pt 一档
    if (v < 0.5f) v = 0.5f;
    if (v > 2.0f) v = 2.0f;
    return v;
}

- (void)sl_ratioShowValue:(UISlider *)sl value:(float)v {
    UILabel *val = [sl.superview viewWithTag:(sl.tag - 99211 + 99201)];
    val.text = [NSString stringWithFormat:@"%.2fx", v];
}

// v0.4.72：位置 p(0..1) 与倍率 v(0.5~2.0) 之间走对数映射 v = 2^(2p-1)。
// 线性刻度下 1.00x 只占全长 1/3，手柄永远偏左；对数刻度让 1.00x 正好落在 p=0.5，
// 且 0.5→1.0 与 1.0→2.0 的手感幅度对称（各一个八度）。
- (float)sl_ratioValueForPos:(float)p {
    if (p < 0.0f) p = 0.0f;
    if (p > 1.0f) p = 1.0f;
    return powf(2.0f, 2.0f * p - 1.0f);
}

- (float)sl_ratioPosForValue:(float)v {
    if (v < 0.5f) v = 0.5f;
    if (v > 2.0f) v = 2.0f;
    return (log2f(v) + 1.0f) / 2.0f;
}

- (void)sl_ratioSliding:(UISlider *)sl {
    SLRatioKind kind = (SLRatioKind)(sl.tag - 99211);
    float v = [self sl_ratioValueForPos:sl.value];   // 拖动中不吸附档位，保证跟手顺滑
    SLRatioSet(kind, v);                             // 只改内存，不写盘
    [self sl_ratioShowValue:sl value:v];
}

- (void)sl_ratioSettled:(UISlider *)sl {
    SLRatioKind kind = (SLRatioKind)(sl.tag - 99211);
    float raw = [self sl_ratioValueForPos:sl.value];
    BOOL hitCenter = (fabsf(raw - 1.0f) < 0.06f);   // 靠近原声就吸回 1.00x
    float v = hitCenter ? 1.0f : [self sl_ratioSnap:raw];
    sl.value = [self sl_ratioPosForValue:v];        // 手柄落到吸附后的档位上
    AWECATTSManager *mgr = [AWECATTSManager shared];
    SLRatioSet(kind, v);
    [mgr saveConfig];
    [self sl_ratioShowValue:sl value:v];
    if (hitCenter) {   // 只有吸附回 1.00x 才轻震一次，普通松手不震
        UIImpactFeedbackGenerator *fb = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [fb impactOccurred];
    }
}

- (void)sl_ratioReset:(UITapGestureRecognizer *)g {
    SLRatioKind kind = (SLRatioKind)(g.view.tag - 99201);
    AWECATTSManager *mgr = [AWECATTSManager shared];
    SLRatioSet(kind, 1.0f);
    [mgr saveConfig];
    [self.tableView reloadData];
    [AWECAUtils showToast:[NSString stringWithFormat:@"%@已回到 1.00x", SLRatioTitle(kind)] duration:1.4];
}

- (void)sl_powerChanged:(UISwitch *)sw {
    [[NSUserDefaults standardUserDefaults] setBool:sw.on forKey:kSLEnabledKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [AWECARecordEnhance shared].enhanceEnabled = sw.on;   // 立刻生效，不用重启抖音
    [AWECAUtils showToast:sw.on ? @"评论语音已转成音色" : @"评论发自己的原声" duration:1.5];
}

// 私聊开关：写 UserDefaults + 同步到单例，关掉后 gate 直接放行原声。
// 单例是 dispatch_once 缓存的，只写 plist 不会更新内存里的值 —— 必须显式 set。
- (void)sl_privatePowerChanged:(UISwitch *)sw {
    [[NSUserDefaults standardUserDefaults] setBool:sw.on forKey:kAWECAPrivateEnhanceEnabled];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [AWECARecordEnhance shared].privateEnhanceEnabled = sw.on;
    [AWECAUtils showToast:sw.on ? @"私聊语音已转成音色" : @"私聊发自己的原声" duration:1.5];
}

// v0.6.0：闪图两项。钩子在启动时就装好了，这里只改开关值 —— 立刻生效，不用重开抖音。
// v0.6.1：设置页入口先撤掉（钩子没人调用，UI 放着是误导），方法留着，定到真入口再接回。
- (void)sl_watchOnceEntryChanged:(UISwitch *)sw {
    SLWatchOnceSetEntry(sw.on);
    [AWECAUtils showToast:sw.on ? @"相册里可以发闪图了" : @"相册闪图入口已关" duration:1.5];
}

- (void)sl_watchOnceForceChanged:(UISwitch *)sw {
    SLWatchOnceSetForce(sw.on);
    [AWECAUtils showToast:sw.on ? @"相册选图后直接发闪图" : @"相册选图恢复为普通图" duration:1.5];
}

- (void)sl_engineChanged:(UISegmentedControl *)seg {
    AWECATTSManager *mgr = [AWECATTSManager shared];
    mgr.fishEngine = (seg.selectedSegmentIndex == 1);
    [mgr saveConfig];
    [self.tableView reloadData];
}

@end
