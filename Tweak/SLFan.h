//
//  SLFan.h
//  声临 · 抖音版 —— 长按浮球展开的五个功能球
//
//  几何照 ShenglinVcam 的 SLFan：球贴在哪条边，扇口就朝屏幕内侧张开，
//  五个球排在 ±72° 的弧上（间距 36°），半径 92pt、球径 44pt；球贴角落时把扇心内推，
//  主球跟着滑过去，收起时再滑回原位。
//
//  交互：按下不动 → 滑到某颗球 → 松手执行；
//        在「引擎 / 语音包 / 生成 / 伪装主页」上停住 0.55s，球会切成二级功能（图标一起换），
//        松手执行二级功能。只有「设置」没有二级。
//
//  球序：引擎 · 语音包 · 生成 · 伪装主页 · 设置（从上到下）。
//  抖音版没有虚拟定位那一组，第五颗换成「伪装主页」。
//
//  v1.2.1：功能名提示不再跟着手指跑，固定锚在弧上中间那颗球的外侧，
//  带一个 26pt 高的圆角底板（快手 toast 的缩小版），贴边也不会压到球。
//

#import <UIKit/UIKit.h>

/// 球贴在哪条边 —— 决定扇口朝哪开
typedef NS_ENUM(NSInteger, SLFanEdge) {
    SLFanEdgeLeft = 0,
    SLFanEdgeRight,
    SLFanEdgeTop,
    SLFanEdgeBottom,
};

/// 球序，和 SLFanView 内部数组下标一致
typedef NS_ENUM(NSInteger, SLFanItem) {
    SLFanItemEngine   = 0,   // 合成引擎（短按切换 / 长按音色库）
    SLFanItemPack     = 1,   // 语音包（短按装填卸载 / 长按选包）
    SLFanItemCompose  = 2,   // 生成语音（短按装填卸载 / 长按合成面板）
    SLFanItemProfile  = 3,   // 伪装主页（短按开关 / 长按编辑页）
    SLFanItemSettings = 4,   // 设置
    SLFanItemCount    = 5,
};

@interface SLFanView : UIView

/// hostSize 传**屏幕尺寸**；center 是主球在 host 里的中心；edge 决定扇口方向。
- (instancetype)initWithHostSize:(CGSize)hostSize
                      ballCenter:(CGPoint)center
                            edge:(SLFanEdge)edge;

- (void)sl_show;
- (void)sl_hide;

/// 手指位置（host 坐标）。内部负责 hover 高亮、二级功能的按住计时。
- (void)sl_trackPoint:(CGPoint)p;

/// 扇心（host 坐标）。球贴角时会被推进安全区，和主球球心可能不同。
@property (nonatomic, readonly) CGPoint slFanCenter;

/// 松手时的结果：选中的球，-1 = 没选。**必须在 sl_hide 之前读**。
@property (nonatomic, readonly) NSInteger slPicked;
/// 松手时是否停在二级功能上（只有引擎 / 语音包 / 定位会有 YES）。同样先读再 hide。
@property (nonatomic, readonly) BOOL slPickedSecondary;

/// 亮灯：语音包（是否已装填）、生成语音（槽里是不是 AI 那条）、伪装主页（总开关是否开着）。
- (void)sl_setOn:(BOOL)on forItem:(SLFanItem)item;

@end
