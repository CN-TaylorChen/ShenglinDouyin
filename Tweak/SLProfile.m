//
//  SLProfile.m
//  声临 · 抖音版 —— 本机主页伪装
//
//  静态分析（抖音 39.9.0 脱壳包）确认的链路：
//    AWEProfileTabContainerViewController  -isCurrentUser / -setIsCurrentUser:
//    AWEUserModel  -nickname / -signature / -uniqueIDForShow
//                  -awemeCount / -followingCount / -followerCount / -followerCountStr
//  这些 getter 返回的都是 id（数字也是 NSNumber），所以钩子统一按对象转发。
//  只在「我」页可见期间生效，页面消失立刻还原，评论 / 私信 / 列表都不受影响。
//
//  v0.8.8：
//    · 背景图：39.9.0 实际走的是 -configWithCoverList:（不是 configWithURLList:），
//      改挂这个入口，别人主页把整组 coverList 模型对象留住，回我页原样喂回去
//    · 头像：我页读 avatarXxx 时直接返回对方 model 的那份对象（类型天然一致），
//      不生效时再把最大那颗方形头像贴成对方的图
//    · 作品：v0.8.7 拿 manager 自己的 uid 去比「想看谁」，永远不相等 —— 改成只看「想看谁」
//    · 换账号不再串：伪装绑定在开启时登录的那个账号上，换号自动收手并还原贴过的图
//    · 「伪装主页」点按反馈改成回弹 + 图标淡入绿对勾，不再硬切文字
//
//  v0.8.9：
//    · 预设按账号分家（SLProf.xxx.<我的uid>）：A 号伪装谁、B 号伪装谁互不影响，切号不清空
//    · 身份硬闸：model.userID 必须等于当前账号才替换 —— 修「进抖音第一个视频的 id 变伪装 id」
//    · 背景图找准真身：profileCover 本身就是 NSArray<AWEProfileCoverURLModel>，
//      之前按 coverList 多挖一层所以永远拿不到；现在 URL 落盘、重启也能重建
//    · 头像补齐 avatarLarger（39.9.0 就叫这个，avatarLarge 根本不存在），重启后用保存的 URL 重建
//    · 作品：换掉 dataSource 后不再只对 collectionView reloadData，
//      改为调作品页自己的 reloadDataWithDataSourceChanged，九宫格才会真的重建
//    · 新增专属会员 / 群聊 / 橱窗：抓对方 model 上的 hasMembership / canShowGroupCard /
//      withShopEntry 等开关，套用时打开
//    · 设置页去掉「从他人主页套用」列表（伪装主页按钮已经覆盖），新增三枚标识开关
//
//  v0.9.0：
//    · 作品改成「联网按对方的 id 拉」：把我的 AWEUserPostsDataManager 请求参数
//      （userID / secUserID / commonParams）换成对方的，服务器直接返回对方那一整套，
//      排序、分页、每条播放量都是原生的；重启也在（不再依赖内存里偷来的 dataSource）
//    · 背景图改成把对方的图直接喂给封面视图（-configWithImage:）。
//      0.8.9 自己 KVC 拼了一个 AWEProfileCoverURLModel 喂回去 —— 渲染链不认，所以看不见；
//      换号时它也是最容易炸的一处，已删掉
//    · 一块伪装：性别 / 年龄 / 城市 / 省份 / 区县 / IP 属地 / 认证信息 / 学校
//    · 删掉专属会员 / 群聊 / 橱窗：这三样交给抖音自己的设置，本插件不再插手
//    · 获赞经常失效：统计组件的门改成「我页出现就一直开着」的闩，不再被页面切换的 0.15s 缓存漏掉
//    · 换号闪退：所有视图树/窗口枚举都先 copy 一份（抖音换号时正在拆窗口，
//      边拆边遍历会抛「collection was mutated」），并加了未捕获异常落盘
//
//  v0.9.1：
//    · 背景图不稳：抖音自己那份封面图也是异步下的，谁后到谁说话 —— 它经常后到，
//      于是闪一下又变回自己的。现在图下完就进内存 + 磁盘缓存，封面视图每次
//      layoutSubviews 之后都再确认一次，不管它什么时候刷回去都能按住
//    · 作品不稳 / 重进就没了 / 播放量不同步：0.9.0 只从自己记的 manager 里挑，
//      而页面用的是 copy 出来的副本（没有 uid 标记），一个都挑不到，刷新压根没发出去。
//      改成直接找 AWEPostWorkViewControllerV2 调 refreshDataWithCompletion:，
//      请求参数在 commonParams 那层换成对方的；拉完再核对首条作者，不对就补一枪
//    · 性别 / 年龄 / 所在地：那一排是 header 的 AgeAndLocation cell 自己拼的标题，
//      不读 model getter。改成在它 configWithHeaderContext: 之后直接改按钮标题
//    · 新增「隐藏私密作品」开关：过滤 dataSource 里的私密条目，并收起「私密作品」入口
//    · 过亿的获赞：在 header 统计 cell 的 updateXxxCount: 再兜一层（最后一环）
//    · 换号后打一行「本账号预设」，一眼能看出这个号到底存了什么
//
//  v0.9.2：这一版只干一件事 —— 让「应用」这件事不依赖某个 callback 恰好触发
//
//    真机日志里最要命的一条：整场都没有 `PROF| 进入本人主页`。
//    也就是说 AWEProfileTabContainerViewController / Merged 的 viewDidAppear:
//    在 39.9.0 这次根本没被调到（页面早就在，或者换了容器），
//    于是挂在它后面的那串「0.55s / 1.45s / 2.35s 补三遍」一次都没跑：
//    背景图没人补、年龄地区没人改、私密入口没人收、作品也没人去踢。
//    v0.9.1 加的那些功能其实都挂上了，就是没人按开关。
//
//    · 新增 0.8s 的驻留巡检（只在「我」页且总开关打开时干活）：
//      封面复贴 / 年龄·地区·学校 / 私密入口 / 头像 / 作品重拉，按需补齐。
//      每条都有「已经对了就不再动」的短路，空转成本约等于一次 subviews 遍历
//    · 背景图改成按账号落一张原图（acct-cover-<我的uid>）：
//      抖音的封面 URL 带签名会过期，重启后旧 URL 下不动 → 背景就没了；
//      点「伪装主页」时就把原图存下来，之后永远从本地这张贴
//    · 年龄 / 地区：不再只认 genderAndAgeButton 这几个名字。
//      拿「我」自己的 model 读真实文本（男 / 女 / 22岁 / 广东 …），
//      在 cell 里按**文本内容**比对替换，改名了也照样对得上
//    · 过亿的获赞：displayCountForItem: 到一定量级返回的是富文本（NSAttributedString），
//      旧代码遇到非 NSString/NSNumber 一律原样放行 —— 所以一亿以上永远同步不过来。
//      现在按原富文本的字体颜色重建一份
//    · 隐藏私密作品：门从「必须正停在我页」放宽到「我页出现过」，
//      面板里一拨开关就立刻生效；「私密」那个小标签也一起收掉
//    · 换号：清掉上个号缓存的我 model / 封面图 / 已应用标记，
//      巡检下一拍就按新号的预设重来；作品那边也不再因为「已刷过」而跳过
//
//  v0.9.6：别再主动去踢作品刷新了
//
//    0.9.5 的日志：11:32:38 进「我」页，同一个 tick 里打完
//    `已让作品页按对方 id（…）重新拉取`，下一秒进程就没了（11:32:40 是新进程）。
//    同一份日志里还有一条更关键的：
//        WORKS| 作品请求改用对方 id 1638739731022221（联网拉取）
//    它出现在「重新拉取」**之前** —— 说明页面自己那次首刷已经把 id 换成对方的了，
//    我们再补一脚纯属多余，而且是「首刷还在飞的时候再来一次」：
//    两个请求回来各改一次同一个 dataSource，IGListKit / collectionView 对不上账，
//    直接硬崩（不是 ObjC 异常，所以连 CRASH| 都没留下）。
//
//    这一版：
//    · 不再「进页就踢」。先看列表：已经是对方的那份 → 什么都不做；
//      还是空的 → 说明首刷在路上，等 8 秒；只有「已经拉回来、但首条作者不是对方」
//      才补一次，且每代只补一次
//    · 补的时候先落一个面包屑文件（.prof_step）。硬崩没有异常栈，
//      下次启动读到它就知道「上一轮死在作品重拉之后」——这一轮干脆不再踢（参数替换照旧）
//    · 0.9.5 里「列表 0 条就 1.2 秒后再补一枪」已删：首刷没回来时那是最容易并发改表的一脚
//

#import "SLProfile.h"
#import "SLLog.h"
#import "SLGlass.h"
#import "AWECAUtils.h"
#import "SLPlayAPI.h"

#import <objc/runtime.h>
#import <objc/message.h>
#include <string.h>
#include <stdlib.h>

#define SLProfVersion      @"0.10.8"          // 与 control / SLSettingsPanel 同步
#define SLProfKeyEnabled   @"SLProf.enabled"
#define SLProfKeyNickname  @"SLProf.nickname"
#define SLProfKeyUID       @"SLProf.uid"
#define SLProfKeySignature @"SLProf.signature"
#define SLProfKeyAweme     @"SLProf.aweme"
#define SLProfKeyFollowing @"SLProf.following"
#define SLProfKeyFollower  @"SLProf.follower"
#define SLProfKeyLike      @"SLProf.like"       // 获赞
#define SLProfKeyFriend    @"SLProf.friend"     // 互关
#define SLProfKeyPlay      @"SLProf.play"       // 主页作品播放量（和作品数分开，别混用）
#define SLProfKeyPlayRate  @"SLProf.playrate"   // 封面播放量倍率（点赞 × 这个数），空=20
#define SLProfKeyRealNick  @"SLProf.realnick"   // 这个账号的**真名**（账号面板改名要用）
#define SLProfKeyCover     @"SLProf.coverURL"   // 主页背景图（封面）URL
#define SLProfKeyCoverLight @"SLProf.coverLight" // 封面浅色蒙层色（抖音自己算的，原样回传）
#define SLProfKeyCoverDark @"SLProf.coverDark"   // 封面深色蒙层色
#define SLProfKeyAvatar    @"SLProf.avatarURL"  // 头像 URL
#define SLProfKeyWant      @"SLProf.want"       // 这个账号要模拟谁（作品/封面/头像都照这个来）
#define SLProfKeySec       @"SLProf.sec"        // 对方的 sec_user_id（联网拉作品要用）
#define SLProfKeyExtra     @"SLProf.extra"      // 地区 / 认证 / 学校等一揽子文本字段
#define SLProfKeyWorks     @"SLProf.works"      // 模拟作品与播放量
#define SLProfKeyOwner     @"SLProf.ownerUid"   // 旧版单账号绑定，仅用于把老预设迁到分账号存储

static volatile BOOL sSLProfOnMePage = NO;   // 「我」页可见期间为 YES
static BOOL sSLProfStarted  = NO;
static int  sSLProfHits     = 0;
static int  sSLProfMissLogged = 0;  // 门未开的诊断日志，最多打几条

static id SLProfCallObj(id obj, NSString *selName);   // 定义在「页面判定」段，快照要用
static BOOL SLProfGate(void);                         // 定义在「页面判定」段，套用快照时要用
static void SLProfSpoofPlayInList(id ds);             // 定义在「封面播放量」段，列表回来时补挂
static BOOL SLProfPlaySpoofOn(void);                  // 同上，作品列表 getter 里要用
void SLProfPullNumbersFromAPI(NSString *sec, NSString *uid);   // 0.10.6 接口取真整数
static id SLProfFilterPostsFor(id ds, id mgr);        // 定义在「作品」段，剔掉切号残留
static void SLProfForceCover(void);                   // 定义在「封面」段，套用后用
static NSString *sSLWorkWant = nil;                   // 要模拟谁（每个账号各自一份，落盘）
static NSString *sSLMyRealNick = nil;                 // 当前登录号的真实昵称（面板改名要用）
static NSString *sSLProfMyUID = nil;                  // 当前登录账号的 uid（在「我」页读到）
static NSString *sSLCurAcct = nil;                    // 当前生效的账号 uid：所有预设键都按它分家
static NSMutableDictionary *sSLCoverObjs = nil;       // uid -> 对方真实 coverList（模型对象）
static NSMutableDictionary *sSLFakeUsers = nil;       // uid -> 对方真实 AWEUserModel（头像用）
static void SLProfResetPainted(void);                 // 还原被我们直接改过图的视图
static void SLProfRememberRealNick(NSString *uid, NSString *name);   // 记下某个号的真实昵称（落盘）
static void SLProfOnMasterOff(void);                  // 总开关关掉后清场（贴图 / 作品源 / 巡检状态）
static void SLProfPanelCacheDrop(void);               // 作废「当前在账号面板」的缓存（切页那一瞬不能留）
static void SLProfStatRemember(NSString *tag, id v);  // 门没开时被画上屏的真实数字，记一份
static void SLProfFixStatLabels(void);                // 巡检里把真实数字换回预设值
static void SLProfKickRefreshIfStale(void);           // 作品列表还是上一个号的，替用户拉一次
static void SLProfRestoreRealOnMe(void);              // 关掉总开关后把残留文字/图刷回真实值
static NSTimeInterval sSLRestoreUntil = 0;            // 关掉 / 换号后的几秒内才跑「刷回真实值」
static void SLApplySnapExtras(NSDictionary *snap);    // 定义在「认证 / 学校」段，套用快照时要用
static NSString *SLExtraStr(NSString *field);         // 同上，认证 / 学校要用
static void SLProfCoverPrefetch(void);                // 定义在「封面」段，套用后先把原图存一份
static int sSLWorksGen = 0;                           // 每次套用 +1（作品列表重拉用）
static int sSLPostsMgrLog = 0;                        // 作品管理器记录日志（限几条）
static NSString *sSLCoverWantURL = nil;               // 当前应该显示的封面 URL
static UIImage  *sSLCoverWantImg = nil;               // 下好之后的那张图
static NSString *sSLCoverAcctKey = nil;               // 本机原图对应的文件路径（按 want 分文件）
static UIImage  *sSLCoverAcctImg = nil;               // 本机原图（内存里留一份，别每拍都读盘）
static int sSLCoverMissLog = 0;                        // 「没找到封面视图」的日志上限
static __weak UIView *sSLCoverViewWeak = nil;           // 上次找到的封面视图（还在就复用，省一次全树递归）
static id sSLMyModel = nil;                            // 「我」页那个 model（读真实文本做比对）
static NSTimeInterval sSLOnMeSince = 0;                // 这一轮停在我页的起始时刻（别和首刷撞车）
static BOOL sSLWasOnMe = NO;                           // 上一拍是否停在「我」页
static int  sSLTickCount = 0;                          // 巡检计数
static int  sSLOffTicks = 0;                           // 连续几拍不在我页
static void SLProfTick(void);                          // 定义在「驻留巡检」段
static void SLProfCollectVCs(UIViewController *vc, NSMutableArray *out);   // 定义在「作品」段，header 扫描要用
static void SLProfStep(NSString *name);                // 定义在「面包屑」段，换号时先留记号
static void SLProfStepDone(NSString *name);

#pragma mark - 配置（按账号分家）
//
// v0.8.9 起所有预设都带账号后缀：SLProf.nickname.<我的uid>。
// 换号只是换一组键，A 号伪装成谁、B 号伪装成谁互不影响，也不会互相清空。
// 旧版只有一套全局键 + SLProf.ownerUid，启动时一次性迁到 owner 名下。

static NSString *SLProfRawStr(NSString *key) {
    NSString *v = [[NSUserDefaults standardUserDefaults] stringForKey:key];
    return v.length ? v : nil;
}

static NSString *SLProfScopedKey(NSString *key) {
    if (!sSLCurAcct.length) return key;
    return [NSString stringWithFormat:@"%@.%@", key, sSLCurAcct];
}

static NSString *SLProfStr(NSString *key) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if (sSLCurAcct.length) {
        // 0.9.17：认出账号之后**只认这个账号自己那一份**。
        // 原来这里空了还会回退到全局键（SLProf.like 那一套），而全局键是 0.8.x
        // 留下的、也可能是别的号写进去的 —— 于是「本号没填获赞」时会把另一个号的
        // 数字端上来。用户看到的「几百万的赞只有几千 / 干脆是粉丝数」就有这一条。
        NSString *v = [d stringForKey:SLProfScopedKey(key)];
        return v.length ? v : nil;
    }
    return SLProfRawStr(key);      // 还没认到账号：老数据兜底
}

static void SLProfSetStr(NSString *value, NSString *key) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSString *k = SLProfScopedKey(key);
    if (value.length) [d setObject:value forKey:k];
    else [d removeObjectForKey:k];
    if (sSLCurAcct.length) [d removeObjectForKey:key];   // 分账号后老的全局键作废，免得串号
    [d synchronize];
}

// 0.9.18：这个数字是谁写的 —— 设置页手填的，还是「套用别人主页」复制来的。
//
// 以前的规则是「换一个人就整体重写」，于是：你在设置页把获赞填成 1344000，
// 又去套了一个人的主页，预设就被冲成对方的 4099524 —— 用户看到的
// 「有的号复制来的点赞数不对」「点赞数完全乱了」有一半是这条。
// 现在给数字记来源：手填过的永远不覆盖；空的、或者上一轮本来就是复制来的，才跟随新目标。
static NSString *SLProfAutoKey(void) {
    if (!sSLCurAcct.length) return nil;
    return [NSString stringWithFormat:@"SLProf.auto.%@", sSLCurAcct];
}

static NSMutableSet *SLProfAutoSet(void) {
    NSString *k = SLProfAutoKey();
    if (!k) return [NSMutableSet set];
    id a = [[NSUserDefaults standardUserDefaults] arrayForKey:k];
    return [a isKindOfClass:[NSArray class]] ? [NSMutableSet setWithArray:a] : [NSMutableSet set];
}

static void SLProfSetAuto(NSString *key, BOOL on) {
    NSString *k = SLProfAutoKey();
    if (!k.length || !key.length) return;
    NSMutableSet *s = SLProfAutoSet();
    if (on) [s addObject:key]; else [s removeObject:key];
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setObject:[s allObjects] forKey:k];
    [d synchronize];
}

static BOOL SLProfIsAuto(NSString *key) {
    if (!key.length) return NO;
    return [SLProfAutoSet() containsObject:key];
}

// 按**指定账号**读预设，不切换「当前账号」。
// 用途：抖音的账号切换面板会同时渲染好几个号的 model，原来只有当前登录的那个有伪装，
// 其余的（没被切到的号）全还原成真名真头像 —— 用户截图里就是这个现象。
// 这里让每个号都用自己的那份预设，判断依据是「这个 uid 名下有没有存过伪装」。
static NSString *SLProfStrForUID(NSString *key, NSString *uid) {
    if (!key.length || !uid.length) return nil;
    NSString *v = [[NSUserDefaults standardUserDefaults]
                   stringForKey:[NSString stringWithFormat:@"%@.%@", key, uid]];
    return v.length ? v : nil;
}

// v0.9.14：总开关 / 模拟作品改成**全局**的，不再按账号分家。
// 用户的原话是「关了伪装，换个号还是伪装着」—— 因为开关是按账号存的，
// 这个号关了，另一个号名下自己也是开的，一切过去就又开始伪装。
// 老数据还在 SLProf.enabled.<uid> 里，第一次读的时候顺手迁到全局键上。
static BOOL SLProfBoolGlobal(NSString *key, BOOL def) {
    if (!key.length) return def;
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    id v = [d objectForKey:key];
    if (v) return [v boolValue];
    NSString *prefix = [key stringByAppendingString:@"."];
    NSDictionary *all = [d dictionaryRepresentation];
    for (NSString *k in all) {
        if (![k isKindOfClass:[NSString class]] || ![k hasPrefix:prefix]) continue;
        if (k.length <= prefix.length) continue;
        if ([all[k] boolValue]) { [d setObject:@(YES) forKey:key]; return YES; }
    }
    return def;
}

static void SLProfSetBoolGlobal(BOOL on, NSString *key) {
    if (!key.length) return;
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setObject:@(on) forKey:key];
    [d synchronize];
}

BOOL SLProfileEnabled(void) {
    return SLProfBoolGlobal(SLProfKeyEnabled, NO);
}

NSInteger SLProfileFilledCount(void) {
    NSArray *keys = @[SLProfKeyNickname, SLProfKeyUID, SLProfKeySignature,
                      SLProfKeyAweme, SLProfKeyFollowing, SLProfKeyFollower,
                      SLProfKeyLike, SLProfKeyFriend];
    NSInteger n = 0;
    for (NSString *k in keys) if (SLProfStr(k)) n++;
    return n;
}

void SLProfileClearAll(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSArray *keys = @[SLProfKeyNickname, SLProfKeyUID, SLProfKeySignature,
                      SLProfKeyAweme, SLProfKeyFollowing, SLProfKeyFollower,
                      SLProfKeyLike, SLProfKeyFriend, SLProfKeyCover, SLProfKeyCoverLight,
                      SLProfKeyCoverDark, SLProfKeyAvatar, SLProfKeyWant,
                      SLProfKeySec, SLProfKeyExtra, SLProfKeyWorks, SLProfKeyEnabled];
    for (NSString *k in keys) {
        [d removeObjectForKey:SLProfScopedKey(k)];
        [d removeObjectForKey:k];
    }
    [d synchronize];
    sSLWorkWant = nil;
    SLLog(@"PROF| 已清空账号 %@ 的全部预设值", sSLCurAcct ?: @"(未识别)");
}

// 旧版只有一套全局预设 + ownerUid。第一次跑新版时整体搬到 owner 名下，
// 之后每个账号只认自己那份，换号不会把数据带走，也不会清掉。
static void SLProfMigrateLegacy(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSString *owner = [d stringForKey:SLProfKeyOwner];
    if (!owner.length) return;
    NSString *guard = [NSString stringWithFormat:@"SLProf.migrated.%@", owner];
    if ([d boolForKey:guard]) return;
    [d setBool:YES forKey:guard];

    NSArray *keys = @[SLProfKeyNickname, SLProfKeyUID, SLProfKeySignature,
                      SLProfKeyAweme, SLProfKeyFollowing, SLProfKeyFollower,
                      SLProfKeyLike, SLProfKeyFriend, SLProfKeyCover, SLProfKeyAvatar,
                      SLProfKeyEnabled, SLProfKeyWorks];
    NSUInteger n = 0;
    for (NSString *k in keys) {
        id v = [d objectForKey:k];
        if (!v) continue;
        [d setObject:v forKey:[NSString stringWithFormat:@"%@.%@", k, owner]];
        [d removeObjectForKey:k];
        n++;
    }
    [d synchronize];
    if (n) SLLog(@"PROF| 已把 %lu 项旧预设迁到账号 %@ 名下", (unsigned long)n, owner);
}

// 抖音自己会把数字排成「1.2万」，这里只在它的 Str 字段上补一份同样的格式
static NSString *SLProfFormatCount(long long n) {
    if (n >= 100000000) return [NSString stringWithFormat:@"%.1f亿", n / 100000000.0];
    if (n >= 10000)     return [NSString stringWithFormat:@"%.1f万", n / 10000.0];
    return [NSString stringWithFormat:@"%lld", n];
}

// 有的账号（尤其是过亿的大号）的获赞不是 NSString / NSNumber，而是富文本：
// 数字和「亿」用不同字号拼出来的。以前认不出的类型一律原样放行，
// 结果就是「有的人的主页不能伪装他的获赞数」—— 值根本进不来，也记不下来。
static NSString *SLProfCountText(id v) {
    if ([v isKindOfClass:[NSString class]]) return v;
    if ([v isKindOfClass:[NSAttributedString class]]) return [(NSAttributedString *)v string];
    if ([v isKindOfClass:[NSNumber class]]) return [(NSNumber *)v stringValue];
    return nil;
}

// 把一个统计值换成预设数字，尽量保持原来的类型 / 富文本样式
static id SLProfCountReplace(id v, long long n) {
    NSString *fake = SLProfFormatCount(n);
    if ([v isKindOfClass:[NSNumber class]]) return @(n);
    if ([v isKindOfClass:[NSString class]] || !v) return fake;
    if ([v isKindOfClass:[NSAttributedString class]]) {
        NSAttributedString *a = (NSAttributedString *)v;
        NSMutableAttributedString *m = [[NSMutableAttributedString alloc] initWithString:fake];
        if (a.length) {
            NSDictionary *attrs = [a attributesAtIndex:0 effectiveRange:NULL];
            if (attrs.count) [m addAttributes:attrs range:NSMakeRange(0, m.length)];
        }
        return m;
    }
    return nil;      // 认不出的类型交给调用方原样放行
}

// 「1.2万粉丝」这种带后缀的文本：换数字，把后面的字留下
static NSString *SLProfCountWithSuffix(NSString *orig, long long n) {
    NSString *fake = SLProfFormatCount(n);
    if (![orig isKindOfClass:[NSString class]] || !orig.length) return fake;
    for (NSString *suf in @[@"粉丝", @"获赞", @"关注", @"作品", @"个"]) {
        if ([orig hasSuffix:suf]) return [fake stringByAppendingString:suf];
    }
    return fake;
}

static BOOL SLProfNumber(NSString *key, long long *out) {
    NSString *s = SLProfStr(key);
    if (!s.length) return NO;
    // 允许输入「12.5万」这种，按万换算，避免用户还得自己数零
    if ([s hasSuffix:@"万"] || [s hasSuffix:@"w"] || [s hasSuffix:@"W"]) {
        double v = [[s substringToIndex:s.length - 1] doubleValue];
        *out = (long long)(v * 10000);
        return YES;
    }
    if ([s hasSuffix:@"亿"]) {
        double v = [[s substringToIndex:s.length - 1] doubleValue];
        *out = (long long)(v * 100000000);
        return YES;
    }
    NSString *digits = [[s componentsSeparatedByCharactersInSet:
        [[NSCharacterSet decimalDigitCharacterSet] invertedSet]] componentsJoinedByString:@""];
    if (!digits.length) return NO;
    *out = [digits longLongValue];
    return YES;
}

#pragma mark - 他人主页快照（A 方案）
//
// 走不了「解析链接去联网抓」这条路（那需要 X-Gorgon 签名 / 自建服务端），
// 但完全可以换个方向：你点开谁的主页，谁的资料就已经完整躺在内存里了。
// 所以在别人主页（kind == -1）期间，顺手把字段读取下来落盘成「快照」，
// 设置页点一下、或者在对方主页按「伪装主页」，就能整套套到自己头上。
//
// v0.8.6 修的四个坑：
//   1) 同一字段原来「只记第一次读到的值」。而列表页传进详情页的 model 数字全是 0，
//      详情接口回来再读也不覆盖 —— 所以套用后粉丝/关注全是 0。改成「非 0 覆盖 0」。
//   2) 获赞 / 互关 / 朋友这些数字不走 AWEUserModel，走统计组件的 displayCountForItem:，
//      只抓 model 永远抓不到。现在组件层也记账（SLCapNoteValue）。
//   3) 落盘原来把可变字典直接塞 NSUserDefaults 且从不同步，重装杀进程就丢。
//      现在 copy 一份 + 主动 synchronize。
//   4) userID 返回 "0" 的空 model 也被当人存下来（日志里的 `?（0）`）。现在直接丢。
//   另外同一 uid 改成「逐字段合并」，残片不会再覆盖掉完整记录。

#define SLProfKeySnaps @"SLProf.snaps"
// SLProfKeyCover 定义在文件顶部（清空逻辑要用）

static BOOL sSLCapOn  = NO;
static NSMutableDictionary *sSLCapCur   = nil;   // 正在看的这个人的字段
static NSMutableDictionary *sSLCapStore = nil;   // uid -> dict，持久化
static NSMutableDictionary *sSLCapPend  = nil;   // 还不知道是谁的字段（组件先于 model 跑到）
static NSString *sSLCapLastKey = nil;            // 最近一次落盘的 uid
static NSTimeInterval sSLCapLastLogAt = 0;

static NSMutableDictionary *SLCapStore(void) {
    if (sSLCapStore) return sSLCapStore;
    NSDictionary *d = [[NSUserDefaults standardUserDefaults] dictionaryForKey:SLProfKeySnaps];
    sSLCapStore = d ? [d mutableCopy] : [NSMutableDictionary dictionary];
    return sSLCapStore;
}

static void SLCapPersist(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setObject:[SLCapStore() copy] forKey:SLProfKeySnaps];   // 传不可变副本
    [d synchronize];   // 这个进程随时会被重装杀掉，不主动落盘就会丢
}

// 把任意值按「1.2万 / 1.3亿 / 纯数字」解析成整数；解析不出（昵称这种）返回 NO
static BOOL SLProfNumberFromValue(id v, long long *out) {
    if ([v isKindOfClass:[NSNumber class]]) { *out = [v longLongValue]; return YES; }
    if (![v isKindOfClass:[NSString class]]) return NO;
    NSString *s = [(NSString *)v stringByTrimmingCharactersInSet:
                   [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!s.length) return NO;
    if ([s hasSuffix:@"万"] || [s hasSuffix:@"w"] || [s hasSuffix:@"W"]) {
        *out = (long long)([[s substringToIndex:s.length - 1] doubleValue] * 10000.0);
        return YES;
    }
    if ([s hasSuffix:@"亿"]) {
        *out = (long long)([[s substringToIndex:s.length - 1] doubleValue] * 100000000.0);
        return YES;
    }
    NSString *digits = [[s componentsSeparatedByCharactersInSet:
        [[NSCharacterSet decimalDigitCharacterSet] invertedSet]] componentsJoinedByString:@""];
    if (!digits.length) return NO;
    *out = [digits longLongValue];
    return YES;
}

// 新值是不是比旧值更值得留：数字只认「大于 0 且变了」，字符串不许用 0/空把好值顶掉
static BOOL SLCapBetter(id oldV, id newV) {
    if (!newV) return NO;
    if (!oldV) return YES;
    NSString *os = [oldV description] ?: @"";
    NSString *ns = [newV description] ?: @"";
    if (!ns.length) return NO;
    long long on = 0, nn = 0;
    BOOL oldNum = SLProfNumberFromValue(oldV, &on);
    BOOL newNum = SLProfNumberFromValue(newV, &nn);
    if (oldNum && newNum) return nn > 0 && nn != on;
    if ([ns isEqualToString:os]) return NO;
    if ([ns isEqualToString:@"0"] && ![os isEqualToString:@"0"]) return NO;   // 别拿 0 覆盖真值
    return YES;
}

// 把「还没认领」的字段并进当前这条记录
static void SLCapAbsorbPend(void) {
    if (!sSLCapPend || !sSLCapCur) return;
    for (NSString *k in sSLCapPend) {
        id nv = sSLCapPend[k];
        id ov = sSLCapCur[k];
        if (!ov || SLCapBetter(ov, nv)) sSLCapCur[k] = nv;
    }
    sSLCapPend = nil;
}

static void SLCapBegin(void) {
    sSLCapOn = YES;
    sSLCapCur = nil;
    sSLCapPend = nil;      // 换人，上一屏挂起的作废
}

// 把手上这份合并进 store（不改变 sSLCapOn）
static void SLCapFlush(void) {
    SLCapAbsorbPend();
    NSMutableDictionary *cap = sSLCapCur;
    sSLCapCur = nil;
    if (!cap) return;

    id keyObj = cap[@"uid"];
    if (![keyObj isKindOfClass:[NSString class]] || ![(NSString *)keyObj length]) keyObj = cap[@"sec"];
    if (![keyObj isKindOfClass:[NSString class]] || ![(NSString *)keyObj length]) return;
    NSString *key = keyObj;
    // 空 model：userID 是 "0"、或者根本没有资料字段，都不该占一个位置
    if ([key isEqualToString:@"0"] || [key isEqualToString:@"(null)"]) return;
    if (cap.count < 3) return;      // 只有 uid + 一个字段的残片

    NSMutableDictionary *store = SLCapStore();
    NSMutableDictionary *merged = store[key] ? [store[key] mutableCopy] : [NSMutableDictionary dictionary];
    for (NSString *k in cap) {
        if ([k isEqualToString:@"ts"]) continue;
        id nv = cap[k];
        id ov = merged[k];
        if (!ov || SLCapBetter(ov, nv)) merged[k] = nv;
    }
    merged[@"ts"] = @([[NSDate date] timeIntervalSince1970]);
    store[key] = merged;
    sSLCapLastKey = key;

    // 最多留 30 个，超了按时间丢最旧的
    if (store.count > 30) {
        NSArray *sorted = [store.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
            double ta = [store[a][@"ts"] doubleValue];
            double tb = [store[b][@"ts"] doubleValue];
            return ta < tb ? NSOrderedAscending : (ta > tb ? NSOrderedDescending : NSOrderedSame);
        }];
        for (NSUInteger i = 0; i + 30 < sorted.count; i++) [store removeObjectForKey:sorted[i]];
    }
    SLCapPersist();

    // 同一个人的字段是慢慢补全的，刷屏没意义：每次落盘最多 1 行，2 秒内不重复
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;
    if (now - sSLCapLastLogAt > 2.0) {
        sSLCapLastLogAt = now;
        id nickObj = merged[@"nickname"];
        NSString *nick = [nickObj isKindOfClass:[NSString class]] ? nickObj : nil;
        SLLog(@"SNAP| 已抓取 %@（%@）· 字段 %lu", nick.length ? nick : @"?", key,
              (unsigned long)merged.count);
    }
}

static void SLCapFinish(void) {
    sSLCapOn = NO;
    SLCapFlush();
}

// 组件层（获赞 / 互关 / 封面…）没有 model 可问，直接往当前这条记录里追加。
// 组件往往比 model 的 getter 先跑到，这时还不知道这一屏是谁的 —— 先挂起（sSLCapPend），
// 等 SLCapNote 拿到 uid 再整包认领。v0.8.6 之前是「接着上一条记录补」，
// 结果封面被记到了上一个人的名下，套用时就永远拿不到背景图。
static void SLCapNoteValue(NSString *field, id value) {
    if (!sSLCapOn || !field || !value) return;
    if (![value isKindOfClass:[NSString class]] && ![value isKindOfClass:[NSNumber class]]) return;
    if (![value description].length) return;

    if (sSLCapCur) {
        id ov = sSLCapCur[field];
        if (!ov || SLCapBetter(ov, value)) sSLCapCur[field] = value;
        return;
    }
    if (!sSLCapPend) sSLCapPend = [NSMutableDictionary dictionary];
    id ov = sSLCapPend[field];
    if (!ov || SLCapBetter(ov, value)) sSLCapPend[field] = value;
}

// 只在别人主页那几秒记账；用 model 的 uid 建条目
// 连续滑到另一个人时（kind 一直是 -1）会先把手上的存掉再开新的
static void SLCapNote(id model, NSString *field, id value) {
    if (!sSLCapOn || !field || !value) return;
    if (![value isKindOfClass:[NSString class]] && ![value isKindOfClass:[NSNumber class]]) return;

    id uidObj = SLProfCallObj(model, @"userID");
    id secObj = SLProfCallObj(model, @"secUserID");
    NSString *uid = [uidObj isKindOfClass:[NSString class]] ? uidObj : nil;
    NSString *sec = [secObj isKindOfClass:[NSString class]] ? secObj : nil;
    if (!uid.length && !sec.length) return;
    if ([uid isEqualToString:@"0"]) uid = nil;      // 空 model，等真身
    if (!uid.length && !sec.length) return;
    NSString *newKey = uid.length ? uid : sec;

    if (sSLCapCur) {
        id curObj = sSLCapCur[@"uid"] ?: sSLCapCur[@"sec"];
        if ([curObj isKindOfClass:[NSString class]] && ![curObj isEqualToString:newKey]) SLCapFlush();
    }
    if (!sSLCapCur) {
        sSLCapCur = [NSMutableDictionary dictionary];
        if (uid.length) sSLCapCur[@"uid"] = uid;
        if (sec.length) sSLCapCur[@"sec"] = sec;
        SLCapAbsorbPend();       // 这一屏的封面 / 数字终于知道是谁的了
    }
    id ov = sSLCapCur[field];
    if (!ov || SLCapBetter(ov, value)) sSLCapCur[field] = value;
}

// 快照按时间倒序，给设置页用
static NSArray<NSDictionary *> *SLSnapList(void) {
    NSMutableDictionary *store = SLCapStore();
    [(NSMutableDictionary *)store removeObjectForKey:@"0"];   // 老版本留下的空条目
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *s in store.allValues) {
        if (![s isKindOfClass:[NSDictionary class]]) continue;
        if (s.count < 3) continue;
        [out addObject:s];
    }
    return [out sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        double ta = [a[@"ts"] doubleValue], tb = [b[@"ts"] doubleValue];
        return ta > tb ? NSOrderedAscending : (ta < tb ? NSOrderedDescending : NSOrderedSame);
    }];
}

static NSString *SLSnapText(NSDictionary *s, NSString *k) {
    id v = s[k];
    if (![v isKindOfClass:[NSString class]] && ![v isKindOfClass:[NSNumber class]]) return nil;
    NSString *str = [v description];
    return str.length ? str : nil;
}

// 把一份快照整套写进**当前账号**的预设。
//
// 规则（0.9.19 定稿）：**套用别人主页的优先级最高**，设置页手填只是兜底。
//
// v0.9.14 之前是每进一次对方主页就把预设整体重写一遍，用户手填的获赞
// （4070361）会被冲成对方的实时值（817736）—— 「点赞数有的时候会失效」。
// v0.9.18 又反过来改成「手填优先」，结果老数据全被当成手填 —— 用户日志里
// 一串 `SNAP| 保留手填的 SLProf.like（4354258）`：套谁的主页数字都不动，
// 「点赞 / 关注 / 粉丝全是固定的」。用户明确要求：**伪装主页 > 设置里的自定义**。
// 现在只要这次真的抓到非 0 值就写进去，抓不到（0 / 空）才保留原来的。
static void SLApplySnap(NSDictionary *s) {
    NSString *newWant = SLSnapText(s, @"uid");
    BOOL same = newWant.length && sSLWorkWant.length && [newWant isEqualToString:sSLWorkWant];

    // 文字字段（昵称/抖音号/简介）跟着新目标走；数字单独按来源判（见 putNum）
    void (^put)(NSString *, NSString *) = ^(NSString *v, NSString *k) {
        if (!v.length || !k.length) return;
        SLProfSetStr(v, k);
    };
    // 数字字段专用：抓到的 0 一律不写。写进去就变成「预设 0」，
    // 页面上既不是对方的值也不是自己的值，看起来就是「伪装不了获赞」。
    //
    // 0.9.19：**套用的优先级高于设置页手填**（用户明确要求）。
    // 0.9.18 那条「手填优先」把老数据全当成手填，日志里只剩
    // `SNAP| 保留手填的 SLProf.like（4354258）` —— 数字永远不动。
    // 现在只有「这次真的抓到非 0 值」才写；抓不到（0 / 空）才保留原来的。
    void (^putNum)(NSString *, NSString *) = ^(NSString *v, NSString *k) {
        long long n = 0;
        if (!SLProfNumberFromValue(v, &n) || n <= 0) return;
        // 接口取回的整数比界面文本精确：抓到的是「1.2万 / 1.3亿」这种近似值时不许覆盖
        NSString *src = SLProfStr([k stringByAppendingString:@".src"]);
        if ([src isEqualToString:@"api"]) {
            // 0.10.8：接口给的是原始整数，页面文本永远不如它 —— 不再只保 10 分钟，
            // 有接口值就一直保，免得一次巡检把真数顶成「71」这种短数字。
            SLLog(@"SNAP| 保留接口整数 %@ = %@（忽略快照 %@）", k, SLProfStr(k), v);
            return;
        }
        // 0.10.8：短数字兜底校验。快照是从整页文本里猜的，偶尔会把粉丝数、评论数
        // 甚至一个 71 塞进「获赞」（日志里就出现过 873056 → 71）。量级掉一个数量级
        // 一律当抓错，宁可留着旧值。
        long long hadN = 0;
        if (SLProfNumberFromValue(SLProfStr(k), &hadN) && hadN >= 1000 && n * 9 < hadN) {
            SLLog(@"SNAP| 拒绝可疑小数字 %@（%@ → %@，量级差太多）", k, SLProfStr(k), v);
            return;
        }
        NSString *had = SLProfStr(k);
        BOOL wasAuto = SLProfIsAuto(k);
        if (had.length && ![had isEqualToString:v]) {
            static int sOverN = 0;
            if (sOverN < 6) {
                sOverN++;
                SLLog(@"SNAP| 套用覆盖 %@（%@ → %@）%@", k, had, v,
                      wasAuto ? @"" : @"· 原来是手填，按新目标走");
            }
        }
        SLProfSetStr(v, k);
        SLProfSetAuto(k, YES);      // 记成「复制来的」，方便诊断
    };
    put(SLSnapText(s, @"nickname"),  SLProfKeyNickname);
    put(SLSnapText(s, @"uniqueID"),  SLProfKeyUID);
    put(SLSnapText(s, @"signature"), SLProfKeySignature);
    putNum(SLSnapText(s, @"aweme"),     SLProfKeyAweme);
    putNum(SLSnapText(s, @"following"), SLProfKeyFollowing);
    putNum(SLSnapText(s, @"follower"),  SLProfKeyFollower);
    putNum(SLSnapText(s, @"like"),      SLProfKeyLike);
    putNum(SLSnapText(s, @"friend"),    SLProfKeyFriend);
    putNum(SLSnapText(s, @"play"),      SLProfKeyPlay);

    // 封面 / 头像 / sec 每次都刷新：这些是对方的实时资源，URL 会过期，留着旧的反而贴不上图
    SLProfSetStr(SLSnapText(s, @"cover"),      SLProfKeyCover);
    SLProfSetStr(SLSnapText(s, @"coverLight"), SLProfKeyCoverLight);
    SLProfSetStr(SLSnapText(s, @"coverDark"),  SLProfKeyCoverDark);
    SLProfSetStr(SLSnapText(s, @"avatar"),     SLProfKeyAvatar);
    SLProfSetStr(SLSnapText(s, @"sec"),        SLProfKeySec);      // 联网拉作品要用

    SLApplySnapExtras(s);                                       // 认证 / 学校（只补空）
    NSString *uid = SLSnapText(s, @"uid");
    if (uid.length) SLProfSetStr(uid, SLProfKeyWant);   // 作品/封面/头像都照这个人的来
    sSLWorkWant = uid;

    SLProfSetBoolGlobal(YES, SLProfKeyEnabled);

    sSLWorksGen++;
    SLLog(@"SNAP| 套用 %@ 的整套资料（账号 %@）%@", SLSnapText(s, @"nickname") ?: @"?",
          sSLCurAcct ?: @"?", same ? @"· 同一个人" : @"");
    if (SLProfGate()) SLProfForceCover();               // 若此刻正停在「我」页，立刻换背景
    SLProfCoverPrefetch();                              // 顺手把原图存到本机（封面的 URL 会过期）
}

#pragma mark - 钩子基座

// 只取本类 method list：class_getInstanceMethod 会顺父类找，
// method_setImplementation 改的是父类那份，会扩散到一堆子类。
static Method SLProfExact(Class cls, SEL sel) {
    if (!cls || !sel) return NULL;
    unsigned int n = 0;
    Method *list = class_copyMethodList(cls, &n);
    Method found = NULL;
    for (unsigned int i = 0; i < n; i++) {
        if (method_getName(list[i]) == sel) { found = list[i]; break; }
    }
    if (list) free(list);
    return found;
}

// 返回对象、无参数
static void SLProfHookGetter(Class cls, SEL sel, IMP imp, IMP *slot, NSString *tag) {
    if (!cls) { SLLog(@"PROF| 跳过 %@：类不存在", tag); return; }
    Method m = SLProfExact(cls, sel);
    if (!m) { SLLog(@"PROF| 跳过 %@：%@ 未实现该 selector", tag, NSStringFromClass(cls)); return; }
    char *ret = method_copyReturnType(m);
    BOOL isObj = (ret && ret[0] == '@');
    if (ret) free(ret);
    if (!isObj) { SLLog(@"PROF| 跳过 %@：返回值不是对象", tag); return; }
    if (method_getNumberOfArguments(m) != 2) {
        SLLog(@"PROF| 跳过 %@：参数个数不是 0", tag);
        return;
    }
    *slot = method_getImplementation(m);
    method_setImplementation(m, imp);
    SLLog(@"PROF| 已挂 %@ @ %@", tag, NSStringFromClass(cls));
}

// 返回对象、一个对象参数
static void SLProfHookOneObj(Class cls, SEL sel, IMP imp, IMP *slot, NSString *tag) {
    if (!cls) { SLLog(@"PROF| 跳过 %@：类不存在", tag); return; }
    Method m = SLProfExact(cls, sel);
    if (!m) { SLLog(@"PROF| 跳过 %@：%@ 未实现该 selector", tag, NSStringFromClass(cls)); return; }
    char *ret = method_copyReturnType(m);
    BOOL isObj = (ret && ret[0] == '@');
    if (ret) free(ret);
    if (!isObj) { SLLog(@"PROF| 跳过 %@：返回值不是对象", tag); return; }
    if (method_getNumberOfArguments(m) != 3) {
        SLLog(@"PROF| 跳过 %@：参数个数不是 1", tag);
        return;
    }
    char at[8] = {0};
    method_getArgumentType(m, 2, at, sizeof(at));
    if (at[0] != '@') { SLLog(@"PROF| 跳过 %@：参数不是对象", tag); return; }
    *slot = method_getImplementation(m);
    method_setImplementation(m, imp);
    SLLog(@"PROF| 已挂 %@ @ %@", tag, NSStringFromClass(cls));
}

// 返回 BOOL、无参数
static void SLProfHookBoolGetter(Class cls, SEL sel, IMP imp, IMP *slot, NSString *tag) {
    if (!cls) { SLLog(@"PROF| 跳过 %@：类不存在", tag); return; }
    Method m = SLProfExact(cls, sel);
    if (!m) { SLLog(@"PROF| 跳过 %@：%@ 未实现该 selector", tag, NSStringFromClass(cls)); return; }
    char *ret = method_copyReturnType(m);
    BOOL isBool = (ret && (ret[0] == 'B' || ret[0] == 'c'));
    if (ret) free(ret);
    if (!isBool) { SLLog(@"PROF| 跳过 %@：返回值不是 BOOL", tag); return; }
    if (method_getNumberOfArguments(m) != 2) {
        SLLog(@"PROF| 跳过 %@：参数个数不是 0", tag);
        return;
    }
    *slot = method_getImplementation(m);
    method_setImplementation(m, imp);
    SLLog(@"PROF| 已挂 %@ @ %@", tag, NSStringFromClass(cls));
}

#pragma mark - 页面判定
//
// 39.9.0 真机日志证实两件事：
//   1) -setIsCurrentUser: / -isCurrentUserProfilePage 在进「我」页时都没被调用，
//      挂它们的 setter/getter 等不到，不代表方法不存在；
//   2) 「我」页和别人的主页共用同一个 AWEUserHomeViewControllerV2，
//      单看类名区分不了（v0.8.2 把 UserHome 一律判成他人主页，正好把「我」页排除了）。
// 所以改成：找到当前页面，主动调它自己的 isCurrentUserProfilePage / isCurrentUser 来问。

// 从 keyWindow 一路下沉：presented > nav.top > tab.selected
// 走 UIWindowScene（部署目标 15.0），避免 -windows / -keyWindow 的弃用警告
static UIViewController *SLProfTopVC(void) {
    UIWindow *win = nil;
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)s;
        BOOL active = (s.activationState == UISceneActivationStateForegroundActive);
        UIWindow *cand = nil;
        for (UIWindow *w in [ws.windows copy]) {
            if (w.isKeyWindow) { cand = w; break; }
        }
        if (!cand) {
            for (UIWindow *w in [ws.windows copy]) {
                if (!w.isHidden) { cand = w; break; }
            }
        }
        if (cand) {
            win = cand;
            if (active) break;          // 前台那个优先，别被后台窗口盖掉
        }
    }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    if (!win) {                          // 极早期 scene 还没 active 时的兜底
        for (UIWindow *w in [UIApplication sharedApplication].windows) {
            if (w.isKeyWindow) { win = w; break; }
        }
        if (!win) {
            for (UIWindow *w in [UIApplication sharedApplication].windows) {
                if (!w.isHidden) { win = w; break; }
            }
        }
    }
#pragma clang diagnostic pop
    if (!win) return nil;

    UIViewController *vc = win.rootViewController;
    for (int i = 0; i < 16 && vc; i++) {
        UIViewController *next = nil;
        if (vc.presentedViewController) next = vc.presentedViewController;
        else if ([vc isKindOfClass:[UINavigationController class]])
            next = [(UINavigationController *)vc topViewController];
        else if ([vc isKindOfClass:[UITabBarController class]])
            next = [(UITabBarController *)vc selectedViewController];
        if (!next || next == vc) break;
        vc = next;
    }
    return vc;
}

// 顺着 parent 链往上找，直接问页面自己「你是不是本人主页」：
//   AWEUserHomeViewControllerV2  -isCurrentUserProfilePage   （我页与别人主页共用这个 VC）
//   AWEProfileTabContainerViewController / Merged  -isCurrentUser
// 这两个方法在 39.9.0 都存在（已从脱壳包方法表确认），主动调比猜类名可靠得多。
// 用 IMP 调用而不是 objc_msgSend：ARC 下把 objc_msgSend 转成自定义签名会被编译器拦。
// class_getInstanceMethod 会沿父类找，这里只是读取，不会改到父类实现。
static BOOL SLProfCallBool(id obj, NSString *selName) {
    SEL sel = NSSelectorFromString(selName);
    if (!obj || !sel || ![obj respondsToSelector:sel]) return NO;
    Method m = class_getInstanceMethod(object_getClass(obj), sel);
    if (!m) return NO;
    return ((BOOL (*)(id, SEL))method_getImplementation(m))(obj, sel);
}

static id SLProfCallObj(id obj, NSString *selName) {
    SEL sel = NSSelectorFromString(selName);
    if (!obj || !sel || ![obj respondsToSelector:sel]) return nil;
    Method m = class_getInstanceMethod(object_getClass(obj), sel);
    if (!m) return nil;
    return ((id (*)(id, SEL))method_getImplementation(m))(obj, sel);
}

// 读一个返回 NSInteger 的 getter（性别 / 年龄都是这种）
// 名字不确定的 getter 只能这么问：先看返回类型是不是对象。
// 直接当 id 调一个返回 long long 的方法，那个数字会被当成指针，后面 isKindOfClass 就崩。
static id SLProfCallObjSafe(id obj, NSString *selName) {
    SEL sel = NSSelectorFromString(selName);
    if (!obj || !sel || ![obj respondsToSelector:sel]) return nil;
    Method m = class_getInstanceMethod(object_getClass(obj), sel);
    if (!m) return nil;
    char *ret = method_copyReturnType(m);
    char c = ret ? ret[0] : 0;
    if (ret) free(ret);
    if (c != '@') return nil;
    return ((id (*)(id, SEL))method_getImplementation(m))(obj, sel);
}

static NSInteger SLProfCallInt(id obj, NSString *selName) {
    SEL sel = NSSelectorFromString(selName);
    if (!obj || !sel || ![obj respondsToSelector:sel]) return 0;
    Method m = class_getInstanceMethod(object_getClass(obj), sel);
    if (!m) return 0;
    return ((NSInteger (*)(id, SEL))method_getImplementation(m))(obj, sel);
}

// 读到「我」页 model 的 uid 就切换当前账号：预设按账号各存一份，换号不会串也不会清。
static void SLProfSetAcct(NSString *uid) {
    if (!uid.length || [uid isEqualToString:@"0"]) return;
    if ([sSLCurAcct isEqualToString:uid]) return;
    sSLCurAcct = [uid copy];
    SLProfStep(@"acct.switch");     // 换号是目前最容易硬崩的一下，先留记号（崩了下次启动能看到）

    // 老版本没写过 owner（更早的安装）：第一次认到账号时把全局预设归到它名下
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if (![d stringForKey:SLProfKeyOwner].length) {
        [d setObject:uid forKey:SLProfKeyOwner];
        SLProfMigrateLegacy();
    }

    // 这个账号自己要模拟谁 —— 落盘过，重启也还在（作品源仍需本次运行里看过对方主页）
    sSLWorkWant = SLProfStr(SLProfKeyWant);
    sSLWorksGen++;                 // 换号后作品列表也要按新账号重判一次
    sSLPostsMgrLog = 0;
    // 换号那一刻抖音正在重建整页；这里同步去「还原被我们改过的图」很容易撞在渲染中途，
    // 用户反馈的「切换账号刷新主页会闪退」有一半可能出在这。改成延后一拍。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ SLProfResetPainted(); });
    sSLProfHits = 0;
    sSLCoverWantURL = nil;
    sSLCoverWantImg = nil;
    sSLCoverAcctKey = nil;          // 封面原图按账号分文件，换号必须丢掉上一个号的
    sSLCoverAcctImg = nil;
    sSLCoverMissLog = 0;
    sSLMyModel = nil;               // 换号了，上一个号的真实资料不能拿来比对
    sSLWasOnMe = NO;                // 巡检下一拍按新号重来
    SLProfPanelCacheDrop();         // 面板已经退了，别再让新页面以为「还在面板里」
    // 换号后这几秒允许跑「把残留刷回真实值」（总开关关着时尤其需要）
    sSLRestoreUntil = [NSProcessInfo processInfo].systemUptime + 8.0;

    SLLog(@"PROF| 已切到账号 %@（预设按账号独立，互不清空）", uid);
    SLLog(@"PROF| 本账号预设：昵称=%@ 赞=%@ 背景=%@ 头像=%@ 作品源=%@",
          SLProfStr(SLProfKeyNickname) ?: @"无",
          SLProfStr(SLProfKeyLike) ?: @"无",
          SLProfStr(SLProfKeyCover) ?: @"无",
          SLProfStr(SLProfKeyAvatar) ?: @"无",
          sSLWorkWant ?: @"无");

    // 换号后马上按新号补一轮，不用等用户离开再回来
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ SLProfTick(); });
    // 页面重建大概 1~2 秒，过了这个窗口还没崩才算安全
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ SLProfStepDone(@"acct.switch"); });
}

// 在「我」页记下当前登录账号的 uid
static void SLProfNoteMyUID(UIViewController *vc) {
    id um = SLProfCallObj(vc, @"userModel");
    id uid = um ? SLProfCallObj(um, @"userID") : nil;
    NSString *s = nil;
    if ([uid isKindOfClass:[NSString class]]) s = uid;
    else if ([uid isKindOfClass:[NSNumber class]]) s = [uid stringValue];
    if (s.length && ![s isEqualToString:@"0"]) {
        sSLProfMyUID = s;
        SLProfSetAcct(s);
        // 注意顺序：SLProfSetAcct 内部会清 sSLMyModel（换号了，旧 model 不能拿来比对），
        // 所以必须在它之后再把这一次的 model 存下来。
        // 原来写在前面，首次进「我」页时刚存就被清掉 —— 于是「按真实文本比对」永远
        // 拿不到真实值，年龄 / 地区 / 学校一条都改不动。
        if (um && sSLMyModel != um) sSLMyModel = um;
    }
}

// 沿 parent 链判断这一摞 VC 属于哪种页面
static int SLProfKindFromVC(UIViewController *vc) {
    Class home   = objc_getClass("AWEUserHomeViewControllerV2");
    Class tab    = objc_getClass("AWEProfileTabContainerViewController");
    Class merged = objc_getClass("AWEProfileMergedTabContainerViewController");
    Class detail = objc_getClass("AWEUserDetailViewControllerV2");   // 他人资料详情页

    UIViewController *p = vc;
    for (int i = 0; i < 10 && p; i++) {
        if (detail && [p isKindOfClass:detail]) return -1;
        if (home && [p isKindOfClass:home]) {
            if ([p respondsToSelector:NSSelectorFromString(@"isCurrentUserProfilePage")]) {
                if (SLProfCallBool(p, @"isCurrentUserProfilePage")) {
                    SLProfNoteMyUID(p);
                    return 1;
                }
                // 首次渲染时这个标志可能还没算好；「我」页独有设置入口，有它就是本人页
                if (SLProfCallObj(p, @"profileSettingComponent") != nil) {
                    SLProfNoteMyUID(p);
                    return 1;
                }
                return -1;
            }
        }
        if ((tab && [p isKindOfClass:tab]) || (merged && [p isKindOfClass:merged])) {
            if ([p respondsToSelector:NSSelectorFromString(@"isCurrentUser")]) {
                return SLProfCallBool(p, @"isCurrentUser") ? 1 : -1;
            }
        }
        p = p.parentViewController;
    }
    return 0;
}

static int SLProfPageKindSlow(void) {
    UIViewController *vc = SLProfTopVC();
    if (!vc) return 0;

    int kind = SLProfKindFromVC(vc);
    if (kind != 0) return kind;

    // 被模态（分享面板 / 我们自己的浮窗）盖住时，看它下面那一层是什么页
    UIViewController *presenter = vc.presentingViewController;
    if (presenter) return SLProfKindFromVC(presenter);
    return 0;
}

static int            sSLProfKindVal   = 0;
static BOOL           sSLProfTopIsOurs = NO;   // 顶层是不是我们自己的面板/日志页
static NSTimeInterval sSLProfGateUntil = 0;

// 页面一变就记一行（只在变化时打，不刷屏），用来确认「我」页到底走到哪一步
static void SLProfNotePageChange(int kind) {
    static int  lastKind = -99;
    static char lastName[160] = {0};
    UIViewController *vc = SLProfTopVC();
    const char *cur = vc ? class_getName([vc class]) : "nil";
    if (kind == lastKind && strcmp(lastName, cur) == 0) return;
    lastKind = kind;
    strncpy(lastName, cur, sizeof(lastName) - 1);
    lastName[sizeof(lastName) - 1] = '\0';
    SLLog(@"PROF| 页面 → %s（kind=%d）", cur, kind);
}

// 0.15s 缓存：getter 一屏几十次调用，不能每次都爬一遍视图树
static int SLProfPageKind(void) {
    if (![NSThread isMainThread]) return sSLProfKindVal;
    static BOOL sInKind = NO;
    if (sInKind) return sSLProfKindVal;      // 防止 isCurrentUserProfilePage 内部回调 getter 时递归
    NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
    if (now < sSLProfGateUntil) return sSLProfKindVal;

    int prev = sSLProfKindVal;
    UIViewController *top = SLProfTopVC();
    sSLProfTopIsOurs = top ? [NSStringFromClass([top class]) hasPrefix:@"SL"] : NO;
    sSLProfGateUntil = now + 0.15;           // 先占住缓存窗口，再往下问页面
    sInKind = YES;
    sSLProfKindVal = SLProfPageKindSlow();
    sInKind = NO;

    if (sSLProfKindVal != prev) {
        if (sSLProfKindVal == -1) SLCapBegin();        // 进别人主页，开始记账
        else if (prev == -1) SLCapFinish();            // 离开，落盘
    }
    SLProfNotePageChange(sSLProfKindVal);
    return sSLProfKindVal;
}

// 这个 model 是不是「我自己」。
//
// v0.8.9 加的硬闸：getter 是全局的，只靠「当前页面是本人主页」判断，
// 信息流预加载 / 首刷视频的作者 model 也会被替换 —— 用户反馈的
// 「进抖音第一个视频的 id 变成伪装的」就是这么来的。
// 现在要求 model.userID == 当前登录账号，别人的 model 一律原样返回。
static BOOL SLProfIsMe(id model) {
    if (!model || !sSLProfMyUID.length) return NO;
    id uidObj = SLProfCallObj(model, @"userID");
    NSString *uid = nil;
    if ([uidObj isKindOfClass:[NSString class]]) uid = uidObj;
    else if ([uidObj isKindOfClass:[NSNumber class]]) uid = [uidObj stringValue];
    return uid.length > 0 && [uid isEqualToString:sSLProfMyUID];
}

// 只在「确认是本人主页」时开门。
// v0.8.4 之前 kind 认不出来时会沿用上一次的状态，结果在信息流/消息页也继续替换，
// 变成「所有人的名字都一样」——这里改成严格模式：认不出来就是关。
// 唯一例外：自己弹出的面板（类名 SL 开头）盖在「我」页上时，沿用上一次的状态，
// 否则面板一开、背后的主页就闪回真实资料。
static BOOL SLProfGate(void) {
    // 先认页面 —— 顺带把「当前登录的是哪个账号」认出来。
    // 顺序很重要：预设按账号分家，没认出账号就读不到本账号的「启用」开关，
    // 一旦先判开关就会永远关着（0.8.9 初版的坑）。
    int kind = [NSThread isMainThread] ? SLProfPageKind() : sSLProfKindVal;
    if (!SLProfileEnabled()) return NO;
    if (kind == 1) {
        sSLProfOnMePage = YES;
        // 换号后第一次进我页：把「要模拟谁」换成本账号自己的那份
        if (!sSLWorkWant.length) sSLWorkWant = SLProfStr(SLProfKeyWant);
        return YES;
    }
    if (kind == 0 && sSLProfOnMePage && sSLProfTopIsOurs) return YES;
    sSLProfOnMePage = NO;
    return NO;
}

// 统计组件 / 模型字段用的松门：只要「我页出现过、还没离开」就算开着。
// 严格门要每次现算页面，页面切换那 0.15 秒缓存里会返回 0，
// 而获赞那种一屏只渲染一次的字段一旦赶上就永远是真实值 —— 这就是「获赞经常失效」。
static BOOL SLProfInAccountPanel(void);              // 定义在「字符串字段」段，松门要用

static BOOL SLProfGateLoose(void) {
    if ([NSThread isMainThread]) SLProfPageKind();   // 顺带把账号认出来
    if (!SLProfileEnabled()) return NO;
    // 明确站在别人主页上：立刻收手。
    // 原来只看「我页出现过」的闩，滑到别人主页后闩还开着 ——
    // 别人的作品会被按伪装对象再换一次，切回自己号时数据就串了。
    if (sSLProfKindVal == -1) { sSLProfOnMePage = NO; return NO; }
    // 账号切换面板盖在「我」页上面时，背后的主页还在渲染。
    // 获赞 / 粉丝这种「一屏只渲染一次」的字段要是赶上这几帧，真实值就被画上去了，
    // 之后无论怎么切都不会再刷新 —— 用户说的「有的时候切完号点赞数是真值」就是它。
    if (sSLProfOnMePage && SLProfInAccountPanel()) return YES;
    return sSLProfOnMePage || sSLProfKindVal == 1;
}

// 门没开时记一笔，用来确认 getter 到底有没有在渲染时被调用（限 12 条）
static void SLProfNoteMiss(NSString *tag) {
    if (sSLProfMissLogged >= 12) return;
    sSLProfMissLogged++;
    SLLog(@"PROF| %@ 被调（门未开）", tag);
}

#pragma mark - 字符串字段

// 从 model 上取 uid（NSString / NSNumber 两种都接）
static NSString *SLProfModelUID(id model) {
    // 账号切换面板里的 cell 不一定是 AWEUserModel，字段名也不一定叫 userID ——
    // 39.9.0 那个面板用的是账号模块自己的 model，只认 userID 就一个都取不到。
    static NSArray *keys = nil;
    static dispatch_once_t onceKeys;
    dispatch_once(&onceKeys, ^{
        // 0.9.13：账号面板的 model 字段名和 AWEUserModel 不一样，
        // 只认 userID/uid 会在面板里一个 uid 都取不到 -> 「按账号独立」那套全部落空。
        keys = @[@"userID", @"uid", @"userId", @"accountID", @"accountId", @"identifier",
                 @"userIDStr", @"uidStr", @"accountUid", @"accountUID", @"secUid", @"secUserID"];
    });
    for (NSString *k in keys) {
        id u = SLProfCallObj(model, k);
        if ([u isKindOfClass:[NSString class]] && [(NSString *)u length]) return u;
        if ([u isKindOfClass:[NSNumber class]]) return [(NSNumber *)u stringValue];
    }
    return nil;
}

// 现在是不是站在账号切换面板上。
//
// 0.9.13 的关键修复。原来「这个 uid 名下存过预设 → 就按预设显示」这条规则没有页面限制，
// 可 getter 是全局的：A 号伪装完之后，A 去点开互关好友 B 的主页，只要 B 名下也存过预设
// （B 往往是我们自己的另一个号），B 的整页就被换成了 B 自己的伪装资料 ——
// 用户报的「A 看 B 是伪装的号不是原号」就是这条。
// 这条规则本来只服务一个场景：切换面板会把好几个号同时渲染出来，那几个 model 不是当前号。
// 所以现在收窄到「面板页才生效」，别的页面一个字都不换。
static NSTimeInterval sSLPanelCacheUntil = 0;
static BOOL sSLPanelCached = NO;

// 从面板切回「我」页的那一下必须立刻作废缓存：
// 原来缓存 0.2 秒，新页面的 header 有整整 0.2 秒被当成「还在面板里」，
// 于是刚切过来的号被按预设改写名字 / 头像 / 简介 —— 用户「切完号还有残留」就是它。
static void SLProfPanelCacheDrop(void) { sSLPanelCacheUntil = 0; }

static BOOL SLProfInAccountPanel(void) {
    if (![NSThread isMainThread]) return NO;
    NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
    if (now < sSLPanelCacheUntil) return sSLPanelCached;
    BOOL hit = NO;
    UIViewController *vc = SLProfTopVC();
    for (int i = 0; i < 5 && vc; i++) {
        NSString *cn = NSStringFromClass([vc class]);
        if ([cn containsString:@"QuickSwitch"] || [cn containsString:@"MultiAccount"] ||
            [cn containsString:@"AccountManagement"] || [cn containsString:@"AccountSwitch"]) {
            hit = YES;
            break;
        }
        vc = vc.presentingViewController;
    }
    sSLPanelCached = hit;
    sSLPanelCacheUntil = now + 0.05;      // 只够一次渲染，不会跨页泄漏
    return hit;
}

static id SLProfAltAccountStr(id model, NSString *key, id orig) {
    if (!SLProfileEnabled()) return orig;          // 总开关关着：一个字都不许改（关掉后的残留就是漏了这条）
    if (!SLProfInAccountPanel()) return orig;      // 不是面板页：别人的名字一律原样
    NSString *uid = SLProfModelUID(model);
    if (!uid.length) return orig;
    // 0.9.17：当前号在面板里那一行也该是伪装资料（原来把它跳过了，
    // 于是「账号管理只有名字是伪装过的」）。下面按 uid 读的就是它自己那份预设。
    NSString *v = SLProfStrForUID(key, uid);
    return v.length ? v : orig;
}

// 记下某个账号的真名。面板改名表就是靠它：预设里只有「要伪装成谁」，
// 自己这个号原本叫什么，只有登录着的时候能读到，读到就落盘。
static void SLProfRememberRealNick(NSString *uid, NSString *name) {
    if (!uid.length || !name.length || name.length > 40) return;
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSString *k = [NSString stringWithFormat:@"%@.%@", SLProfKeyRealNick, uid];
    NSString *old = [d stringForKey:k];
    if ([old isEqualToString:name]) return;
    [d setObject:name forKey:k];
    [d synchronize];
}

#define SL_PROF_STR_HOOK(NAME, KEY, TAG, FIELD)                           \
    static id (*o_##NAME)(id, SEL);                                       \
    static id h_##NAME(id self, SEL _cmd) {                               \
        id v = o_##NAME ? o_##NAME(self, _cmd) : nil;                     \
        if (!SLProfGateLoose()) { SLCapNote(self, FIELD, v);              \
                                  SLProfNoteMiss(TAG);                    \
                                  return SLProfAltAccountStr(self, KEY, v); } \
        if (!SLProfIsMe(self)) return SLProfAltAccountStr(self, KEY, v);  \
        /* 面板里当前号也写着真名：把它记下来（这是唯一能拿到真名的地方， */     \
        /* 因为门一开返回值就被换成了预设名）。 */                              \
        if ([FIELD isEqualToString:@"nickname"] && [v isKindOfClass:[NSString class]] && \
            [(NSString *)v length]) {                                          \
            sSLMyRealNick = [(NSString *)v copy];                              \
            SLProfRememberRealNick(sSLProfMyUID, (NSString *)v);               \
            SLProfRememberRealNick(SLProfModelUID(self), (NSString *)v);       \
        }                                                                      \
        NSString *f = SLProfStr(KEY);                                     \
        if (!f.length) return v;                                          \
        if (sSLProfHits < 12) { sSLProfHits++;                            \
            SLLog(@"PROF| 替换 %@ → %@", TAG, f); }                        \
        return f;                                                         \
    }

SL_PROF_STR_HOOK(nickname, SLProfKeyNickname, @"nickname", @"nickname")
SL_PROF_STR_HOOK(signature, SLProfKeySignature, @"signature", @"signature")
SL_PROF_STR_HOOK(uniqueID, SLProfKeyUID, @"uniqueIDForShow", @"uniqueID")

#pragma mark - 数字字段

#define SL_PROF_NUM_HOOK(NAME, KEY, TAG, FIELD)                           \
    static id (*o_##NAME)(id, SEL);                                       \
    static id h_##NAME(id self, SEL _cmd) {                               \
        id v = o_##NAME ? o_##NAME(self, _cmd) : nil;                     \
        if (!SLProfGateLoose()) { SLCapNote(self, FIELD, v);              \
                                  SLProfNoteMiss(TAG); return v; }        \
        if (!SLProfIsMe(self)) return v;                                  \
        long long n = 0;                                                  \
        if (!SLProfNumber(KEY, &n) || n <= 0) return v;                    \
        if (sSLProfHits < 12) { sSLProfHits++;                            \
            SLLog(@"PROF| 替换 %@：%@ → %lld", TAG,                       \
                  SLProfCountText(v) ?: @"?", n); }                        \
        return @(n);                                                      \
    }

SL_PROF_NUM_HOOK(awemeCount, SLProfKeyAweme, @"awemeCount", @"aweme")
SL_PROF_NUM_HOOK(followingCount, SLProfKeyFollowing, @"followingCount", @"following")
SL_PROF_NUM_HOOK(followerCount, SLProfKeyFollower, @"followerCount", @"follower")
SL_PROF_NUM_HOOK(favoritingCount, SLProfKeyLike, @"favoritingCount", @"like")
SL_PROF_NUM_HOOK(friendCount, SLProfKeyFriend, @"friendCount", @"friend")

// 粉丝数字还有一份字符串版本，喂给不自己格式化的 cell
static id (*o_followerCountStr)(id, SEL);
static id h_followerCountStr(id self, SEL _cmd) {
    id v = o_followerCountStr ? o_followerCountStr(self, _cmd) : nil;
    if (!SLProfGateLoose()) { SLCapNote(self, @"follower", v); return v; }
    if (!SLProfIsMe(self)) return v;
    long long n = 0;
    if (!SLProfNumber(SLProfKeyFollower, &n) || n <= 0) return v;
    return SLProfFormatCount(n);
}

// 获赞的字符串版本（totalFavoriteStr），同理
static id (*o_totalFavoriteStr)(id, SEL);
static id h_totalFavoriteStr(id self, SEL _cmd) {
    id v = o_totalFavoriteStr ? o_totalFavoriteStr(self, _cmd) : nil;
    if (!SLProfGateLoose()) { SLCapNote(self, @"like", v); return v; }
    if (!SLProfIsMe(self)) return v;
    long long n = 0;
    if (!SLProfNumber(SLProfKeyLike, &n) || n <= 0) return v;
    return SLProfFormatCount(n);
}

#pragma mark - 抖音号（header 组件层）
//
// 真机日志里 uniqueIDForShow 明明被替换了，页面上「抖音号」还是原值 ——
// 说明这行字不是现读 model，而是 header 的 id 组件自己拼的：
//   AWEProfileHeaderIdContentComponent_NEWAPI  -idPrefixStr（"抖音号："）+ -idStr
// -idStr 是计算属性（该类没有 setIdStr:），所以直接截它最稳。

static id (*o_headerIDStr)(id, SEL);
static id h_headerIDStr(id self, SEL _cmd) {
    id v = o_headerIDStr ? o_headerIDStr(self, _cmd) : nil;
    NSString *f = SLProfStr(SLProfKeyUID);
    if (!f.length || !SLProfGateLoose()) return v;
    return f;
}

// 账号没设抖音号时 APP 会显示短 ID，这个开关打开才会走「抖音号：」那一行
static BOOL (*o_shouldShowUniqueID)(id, SEL);
static BOOL h_shouldShowUniqueID(id self, SEL _cmd) {
    BOOL v = o_shouldShowUniqueID ? o_shouldShowUniqueID(self, _cmd) : NO;
    if (SLProfGateLoose() && SLProfStr(SLProfKeyUID).length) return YES;
    return v;
}

#pragma mark - 统计数字（组件层）
//
// 获赞 / 互关 不走 AWEUserModel 的 getter，是各自组件算好再交给 cell 的：
//   AWEProfileSocialStatisticPraiseComponent  -displayCountForItem:  （获赞）
//   AWEProfileSocialStatisticMutualComponent  -displayCountForItem:  （互关）
//   AWEProfileSocialStatisticFriendComponent  -displayCountForItem:  （朋友）
//   ...Play / Fans / Follow 同理（作品 / 粉丝 / 关注）
//
// v0.8.5 挂上去却完全没生效，根因是返回值判断写错了：
//   if (v && ![v isKindOfClass:[NSString class]]) return v;
// 这个方法返的其实是 NSNumber，于是每次都在这里原样吐回去，静默失败。
// 现在 NSString / NSNumber / nil 三种都接，只在奇怪类型（富文本之类）上放行。

// 过亿（富文本）那条按用户要求不再特殊处理：认不出的类型一律原样放行，
// 只把 NSString / NSNumber 两种常规返回值换掉。

// 门没开的那几帧，组件算出来的真实数字会直接被画到标签上；获赞这种「一屏只渲染一次」
// 的字段画上去就再也不会重刷（用户：「有的时候切完号，点赞数就失效了」）。
// 这里把那份真实文本记下来，巡检拿它比对标签、换成预设值。
static NSMutableDictionary *sSLStatReal = nil;

static void SLProfStatRemember(NSString *tag, id v) {
    if (!tag.length || ![v isKindOfClass:[NSString class]] || ![(NSString *)v length]) return;
    if (sSLCapOn || sSLProfKindVal == -1) return;      // 别人主页上的数字不能算到我们头上
    if (!sSLCurAcct.length) return;
    // 0.9.17：只在「我」页这一侧记账，而且太短的数字（"0" / "2" / "40"）一律不记。
    // 这个记录是拿去**按文本**换标签的，短数字在页面上到处都是，
    // 一改就是「关注 / 作品 / 互关」跟着一起变 —— 用户说的「数字完全瞎来」。
    if (sSLProfKindVal != 1 && !sSLProfOnMePage) return;
    if ([(NSString *)v length] < 3) return;
    if (!sSLStatReal) sSLStatReal = [NSMutableDictionary dictionary];
    if (sSLStatReal.count > 16) [sSLStatReal removeAllObjects];
    sSLStatReal[tag] = @{ @"uid": sSLCurAcct, @"text": v,
                          @"ts": @([NSProcessInfo processInfo].systemUptime) };
}

// 0.9.18：巡检兜底改成「只换我们自己上一轮写进去的那串字」。
//
// 原来拿「真实值的文本」去整页匹配（"40" / "419" / "2" 这种），
// 页面上到处是这种短数字，一撞上就把粉丝数写到获赞上 ——
// 用户说的「几百万的赞只有几千」「把粉丝数套到获赞上」就是这一步干的。
// 现在只记我们自己写过的伪装文本：切了号 / 改了预设，标签还留着旧伪装值，
// 就把旧的换成新的。别人的真值一个字都不碰。
static NSMutableDictionary *sSLStatWritten = nil;    // tag -> @[ 旧的伪装文本 … ]

static void SLProfStatNoteWritten(NSString *tag, NSString *text) {
    if (!tag.length || !text.length || !sSLCurAcct.length) return;
    if (text.length < 2) return;
    if (!sSLStatWritten) sSLStatWritten = [NSMutableDictionary dictionary];
    if (sSLStatWritten.count > 20) [sSLStatWritten removeAllObjects];
    NSMutableArray *a = sSLStatWritten[tag];
    if (![a isKindOfClass:[NSMutableArray class]]) {
        a = [NSMutableArray array];
        sSLStatWritten[tag] = a;
    }
    if ([a containsObject:text]) return;
    [a addObject:text];
    while (a.count > 3) [a removeObjectAtIndex:0];
}

#define SL_PROF_COUNT_HOOK(NAME, KEY, TAG, FIELD)                          \
    static id (*o_##NAME)(id, SEL, id);                                    \
    static id h_##NAME(id self, SEL _cmd, id item) {                       \
        id v = o_##NAME ? o_##NAME(self, _cmd, item) : nil;                \
        if (!SLProfGateLoose()) {                                          \
            NSString *cv = SLProfCountText(v);                             \
            SLCapNoteValue(FIELD, cv);       /* 组件常比 model 先跑 */      \
            SLCapNote(self, FIELD, cv);                                    \
            SLProfStatRemember(TAG, cv);                                   \
            return v;                                                      \
        }                                                                  \
        long long n = 0;                                                   \
        if (!SLProfNumber(KEY, &n) || n <= 0) return v;                    \
        if (sSLProfHits < 20) { sSLProfHits++;                             \
            SLLog(@"PROF| 替换 %@：%@ → %lld", TAG,                        \
                  SLProfCountText(v) ?: @"?", n); }                        \
        id r = v ? SLProfCountReplace(v, n) : nil;                         \
        id out = r ?: v;                                                   \
        SLProfStatNoteWritten(TAG, SLProfCountText(out));                   \
        return out;                                                        \
    }

SL_PROF_COUNT_HOOK(praiseText, SLProfKeyLike,      @"praise",   @"like")
SL_PROF_COUNT_HOOK(mutualText, SLProfKeyFriend,    @"mutual",   @"friend")
SL_PROF_COUNT_HOOK(friendText, SLProfKeyFriend,    @"friend",   @"friend")
// 播放量以前借用「作品数」的键 —— 用户填作品数=70，播放量就跟着变成 70，
// 看起来像「播放量没同步」。现在有独立的 SLProfKeyPlay。
SL_PROF_COUNT_HOOK(playText,   SLProfKeyPlay,      @"play",     @"play")
SL_PROF_COUNT_HOOK(fansText,   SLProfKeyFollower,  @"fans",     @"follower")
SL_PROF_COUNT_HOOK(followText, SLProfKeyFollowing, @"follow",   @"following")


// 过亿的获赞有时候不走上面的组件，直接由 header 的统计 cell 收文本。
// 这里在最后一环再兜一次：参数是什么类型就还回什么类型，认不出类型就不动。
static void SLProfHookOneObjVoid(Class cls, NSString *selName, IMP imp, IMP *slot, NSString *tag) {
    if (!cls) { SLLog(@"PROF| 跳过 %@：类不存在", tag); return; }
    SEL sel = NSSelectorFromString(selName);
    Method m = SLProfExact(cls, sel);
    if (!m) { SLLog(@"PROF| 跳过 %@：%@ 未实现该 selector", tag, NSStringFromClass(cls)); return; }
    char *ret = method_copyReturnType(m);
    BOOL isVoid = (ret && ret[0] == 'v');
    if (ret) free(ret);
    if (!isVoid) { SLLog(@"PROF| 跳过 %@：返回值不是 void", tag); return; }
    if (method_getNumberOfArguments(m) != 3) { SLLog(@"PROF| 跳过 %@：参数个数不是 1", tag); return; }
    char at[8] = {0};
    method_getArgumentType(m, 2, at, sizeof(at));
    if (at[0] != '@') { SLLog(@"PROF| 跳过 %@：参数不是对象", tag); return; }
    *slot = method_getImplementation(m);
    method_setImplementation(m, imp);
    SLLog(@"PROF| 已挂 %@ @ %@", tag, NSStringFromClass(cls));
}

#define SL_PROF_CELLCOUNT_HOOK(NAME, KEY, TAG, FIELD)                       \
    static void (*o_##NAME)(id, SEL, id);                                   \
    static void h_##NAME(id self, SEL _cmd, id v) {                         \
        if (!SLProfGateLoose()) {                                           \
            SLCapNoteValue(FIELD, SLProfCountText(v));     /* 最后一环也记一笔 */ \
            if (o_##NAME) o_##NAME(self, _cmd, v);                          \
            return;                                                         \
        }                                                                   \
        id nv = v;                                                          \
        long long n = 0;                                                    \
        if (v && SLProfNumber(KEY, &n) && n > 0) {                          \
            id r = SLProfCountReplace(v, n);                                \
            if (r) nv = r;                                                  \
        }                                                                   \
        SLProfStatNoteWritten(TAG, SLProfCountText(nv));                    \
        if (o_##NAME) o_##NAME(self, _cmd, nv);                             \
    }

SL_PROF_CELLCOUNT_HOOK(cellFav,    SLProfKeyLike,      @"stat.praise", @"like")
SL_PROF_CELLCOUNT_HOOK(cellFans,   SLProfKeyFollower,  @"stat.fans",   @"follower")
SL_PROF_CELLCOUNT_HOOK(cellFollow, SLProfKeyFollowing, @"stat.follow", @"following")
SL_PROF_CELLCOUNT_HOOK(cellFriend, SLProfKeyFriend,    @"stat.friend", @"friend")

#pragma mark - 认证 / 学校
//
// 0.9.11 起性别 / 年龄 / 地区整块删除（用户要求）：设置项、资料标签改写、
// header 文本改写、model 上的 getter 钩子全部移除，页面上那一排保持抖音原样。
// 这里只留认证标识和学校 —— 它们本来就是 AWEUserModel 自己给的：
//   -verifyInfo / -customVerifyInfo / -schoolName
// 按账号存一份，只在我页替换。

// 一揽子文本字段存在同一个词典里：SLProf.extra.<我的uid> -> { city: "广东", ... }
static NSArray *SLExtraFields(void) {
    return @[@"verifyInfo", @"customVerifyInfo", @"schoolName"];
}

static NSString *SLExtraStr(NSString *field) {
    if (!field.length) return nil;
    NSDictionary *d = [[NSUserDefaults standardUserDefaults]
                       dictionaryForKey:SLProfScopedKey(SLProfKeyExtra)];
    id v = [d isKindOfClass:[NSDictionary class]] ? d[field] : nil;
    if (![v isKindOfClass:[NSString class]] || ![(NSString *)v length]) return nil;
    return v;
}

// 从快照里把这几个字段抽出来整包写进去（对方没有的就不写，避免凭空多出认证）
static void SLApplySnapExtras(NSDictionary *snap) {
    NSUserDefaults *ud0 = [NSUserDefaults standardUserDefaults];
    id cur = [ud0 dictionaryForKey:SLProfScopedKey(SLProfKeyExtra)];
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    if ([cur isKindOfClass:[NSDictionary class]]) [d addEntriesFromDictionary:cur];
    for (NSString *f in SLExtraFields()) {
        if ([d[f] isKindOfClass:[NSString class]] && [(NSString *)d[f] length]) continue;   // 手填优先
        NSString *v = SLSnapText(snap, f);
        if (v.length) d[f] = v;
    }
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSString *k = SLProfScopedKey(SLProfKeyExtra);
    if (d.count) [ud setObject:[d copy] forKey:k];
    else [ud removeObjectForKey:k];
    [ud synchronize];
}

#define SL_PROF_EXTRA_HOOK(NAME, FIELD)                                    \
    static id (*o_##NAME)(id, SEL);                                        \
    static id h_##NAME(id self, SEL _cmd) {                                \
        id v = o_##NAME ? o_##NAME(self, _cmd) : nil;                      \
        if (!SLProfGateLoose() || !SLProfIsMe(self)) return v;             \
        NSString *f = SLExtraStr(FIELD);                                   \
        return f.length ? f : v;                                           \
    }

SL_PROF_EXTRA_HOOK(verifyInfo, @"verifyInfo")
SL_PROF_EXTRA_HOOK(customVerifyInfo, @"customVerifyInfo")
SL_PROF_EXTRA_HOOK(schoolName, @"schoolName")


#pragma mark - 图片下载 / 直接改图（可还原）
//
// 头图和头像有的走 model getter，有的直接由视图自己去拉图。getter 能截就截，
// 截不到就把对方的图下载下来贴到对应 imageView 上 —— 贴之前记下原图，
// 换账号 / 关掉伪装时贴回去，不留残影。

static NSMapTable *sSLPaintOrig = nil;

static NSMapTable *SLPaintOrig(void) {
    if (sSLPaintOrig) return sSLPaintOrig;
    sSLPaintOrig = [NSMapTable mapTableWithKeyOptions:
                    (NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality)
                                        valueOptions:NSPointerFunctionsStrongMemory];
    return sSLPaintOrig;
}

static void SLProfLoadImage(NSString *url, void (^done)(UIImage *img)) {
    if (!url.length || !done) return;
    static NSMutableDictionary *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });
    UIImage *hit = cache[url];
    if (hit) { done(hit); return; }
    NSURL *u = [NSURL URLWithString:url];
    if (!u) return;
    [[[NSURLSession sharedSession] dataTaskWithURL:u
         completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        if (!d.length) return;
        UIImage *img = [UIImage imageWithData:d];
        if (!img) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            cache[url] = img;
            done(img);
        });
    }] resume];
}

// 贴图前把原图记下来（同一张视图只记第一次，避免记成我们自己贴的那张）
static void SLPaint(UIImageView *iv, NSString *url) {
    if (!iv || !url.length) return;
    NSMapTable *t = SLPaintOrig();
    if (![t objectForKey:iv] && iv.image) [t setObject:iv.image forKey:iv];
    __weak UIImageView *wiv = iv;
    SLProfLoadImage(url, ^(UIImage *img) {
        UIImageView *v = wiv;
        if (!v || !img) return;
        v.image = img;
        v.contentMode = UIViewContentModeScaleAspectFill;
        v.clipsToBounds = YES;
        [v setNeedsDisplay];
    });
}

static void SLProfResetPainted(void) {
    NSMapTable *t = SLPaintOrig();
    if (!t.count) return;
    NSEnumerator *e = [t keyEnumerator];
    for (UIImageView *iv = [e nextObject]; iv; iv = [e nextObject]) {
        UIImage *old = [t objectForKey:iv];
        if (old) iv.image = old;
    }
    [t removeAllObjects];
    SLLog(@"PAINT| 已还原直接贴过的图");
}

#pragma mark - 主页背景图（封面）
//
// 39.9.0 的真身（脱壳包 ivar 确认）：AWEUserModel.profileCover 本身就是
// NSArray<AWEProfileCoverURLModel *>，每个元素带 urlModel / lightCoverColor / darkCoverColor。
// v0.8.7/0.8.8 一直按 profileCover → coverList 去挖，多跳了一层，所以永远「无背景」。
//
// 现在的做法：
//   1) 截 -profileCover：别人主页把这份数组整包留住（颜色/裁切/渐变都是抖音算的）；
//   2) 我页时直接返回一份用保存的 URL 重建的同款数组 —— 重启后照样有背景；
//   3) 再挂封面视图的 configWithCoverList: / configWithURLList:… 兜底，
//      就算哪天 model 那条链不读了，视图层也能换。

static void (*o_coverConfig)(id, SEL, id, id, id);
static void (*o_coverList)(id, SEL, id);
static NSString *SLCurViewUID(void);       // 定义在「伪装主页」段

static NSString *SLProfURLString(id x) {
    if ([x isKindOfClass:[NSURL class]]) return [(NSURL *)x absoluteString];
    if ([x isKindOfClass:[NSString class]]) return x;
    return nil;
}

static NSString *SLProfFirstURL(id list) {
    if (![list isKindOfClass:[NSArray class]]) return nil;
    for (id x in (NSArray *)list) {
        NSString *s = SLProfURLString(x);
        if (s.length) return s;
    }
    return nil;
}

// AWEURLModel 的取图数组方法名是 -URLList（大写 URL），不是 urlList ——
// 两个都试，免得哪天版本改回来又落空。
static NSString *SLProfModelFirstURL(id m) {
    if (!m) return nil;
    NSString *s = SLProfFirstURL(SLProfCallObj(m, @"URLList"));
    if (!s.length) s = SLProfFirstURL(SLProfCallObj(m, @"urlList"));
    if (!s.length) s = SLProfFirstURL(SLProfCallObj(m, @"originURLList"));
    return s;
}

// 从 coverList（模型对象数组）里挖出第一张图的 URL
static NSString *SLProfCoverURL(id coverList) {
    if (![coverList isKindOfClass:[NSArray class]]) return nil;
    for (id item in (NSArray *)coverList) {
        NSString *s = SLProfURLString(item);
        if (s.length) return s;
        s = SLProfModelFirstURL(SLProfCallObj(item, @"urlModel"));
        if (s.length) return s;
        s = SLProfModelFirstURL(item);
        if (s.length) return s;
    }
    return nil;
}

// 把别人的封面记到这个 uid 名下（对象留内存，URL 进快照落盘）
// 只在「正在看别人主页」期间生效（sSLCapOn），避免把我页的封面记到别人名下
static void SLCoverRemember(NSString *uid, id coverList, NSString *url) {
    if (!sSLCapOn || !uid.length) return;
    if (coverList) {
        if (!sSLCoverObjs) sSLCoverObjs = [NSMutableDictionary dictionary];
        if (sSLCoverObjs.count > 12) [sSLCoverObjs removeAllObjects];
        sSLCoverObjs[uid] = coverList;
    }
    if (url.length) {
        if (!sSLCapCur) {
            sSLCapCur = [NSMutableDictionary dictionary];
            sSLCapCur[@"uid"] = uid;
        }
        sSLCapCur[@"cover"] = url;
    }
}

// 封面钩子里统一走这个：URL 认不出人时自动挂起，等 model 那一下认领
static void SLCoverCapture(id coverList, NSString *url) {
    if (!sSLCapOn) return;
    if (SLProfPageKind() == 1) return;      // 已经回到我页：绝不能把我自己的封面记到别人名下
    if ([coverList isKindOfClass:[NSArray class]]) {
        id first = [(NSArray *)coverList firstObject];
        id lc = SLProfCallObj(first, @"lightCoverColor");
        id dc = SLProfCallObj(first, @"darkCoverColor");
        if ([lc isKindOfClass:[NSString class]] && [(NSString *)lc length]) SLCapNoteValue(@"coverLight", lc);
        if ([dc isKindOfClass:[NSString class]] && [(NSString *)dc length]) SLCapNoteValue(@"coverDark", dc);
    }
    if (url.length) SLCapNoteValue(@"cover", url);
    NSString *uid = SLCurViewUID();
    if (uid.length) SLCoverRemember(uid, coverList, nil);
}

// 造一个和抖音同款的 AWEURLModel（只要 urlList 就够 SDWebImage 拉图）。
// 这里不用 -initWithURLList:（ARC 下通过 IMP 调 init 家族容易多释放一次），
// 直接 alloc/init 再用 KVC 落到 URLList 这个 ivar 上。
static id SLProfURLModelFrom(NSString *url) {
    if (!url.length) return nil;
    Class c = objc_getClass("AWEURLModel");
    if (!c) return nil;
    id um = [[c alloc] init];
    @try {
        [um setValue:@[url] forKey:@"URLList"];
        [um setValue:@[url] forKey:@"originURLList"];
    } @catch (__unused NSException *e) {
        return nil;
    }
    return um;
}

// 把对方的封面图直接喂给封面视图。
//
// 0.8.9 是自己 KVC 拼一个 AWEProfileCoverURLModel 再喂回 -configWithCoverList:，
// 结果两头不讨好：抖音的渲染链不认这个拼装对象（日志说换了、屏幕没变），
// 换号时它还是最容易炸的一处（自己拼的对象缺字段，抖音拿去当真的用）。
// 现在改喂真图：-configWithImage: 就是封面视图自己收图的那个入口。
static void (*o_coverImage)(id, SEL, id);
static BOOL sSLCoverBusy = NO;

// 封面图缓存：内存一份（本次启动）、磁盘一份（重启后第一帧就能贴上）。
//
// 只靠「下载完再贴」有个必输的竞态：抖音自己那份封面图也是异步下的，
// 谁后到谁说话 —— 它经常后到，于是背景闪一下又变回自己的。
// 现在改成：拿到图就存起来，之后每次封面视图 layout 都再确认一次，
// 不管抖音什么时候把图刷回去，最后留在屏幕上的都是对方的封面。
static NSMutableDictionary *sSLCoverImgs = nil;   // url -> UIImage

static NSString *SLProfCacheDir(void) {
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
    NSString *base = paths.firstObject;
    if (!base.length) return nil;
    NSString *dir = [base stringByAppendingPathComponent:@"ShenglinDouyin"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES attributes:nil error:NULL];
    return dir;
}

// URL 太脏不能当文件名，压成一个稳定短哈希
static NSString *SLProfURLKey(NSString *url) {
    if (!url.length) return nil;
    uint64_t h = 1469598103934665603ULL;
    const char *p = url.UTF8String;
    for (; p && *p; p++) { h ^= (unsigned char)*p; h *= 1099511628211ULL; }
    return [NSString stringWithFormat:@"cover-%016llx", h];
}

static UIImage *SLProfCoverCached(NSString *url) {
    if (!url.length) return nil;
    if (!sSLCoverImgs) sSLCoverImgs = [NSMutableDictionary dictionary];
    UIImage *img = sSLCoverImgs[url];
    if (img) return img;
    NSString *dir = SLProfCacheDir(), *k = SLProfURLKey(url);
    if (!dir || !k.length) return nil;
    NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:k]];
    if (!d.length) return nil;
    img = [UIImage imageWithData:d];
    if (img) {
        if (sSLCoverImgs.count > 8) [sSLCoverImgs removeAllObjects];
        sSLCoverImgs[url] = img;
    }
    return img;
}

static void SLProfCoverCachePut(NSString *url, UIImage *img) {
    if (!url.length || !img) return;
    if (!sSLCoverImgs) sSLCoverImgs = [NSMutableDictionary dictionary];
    if (sSLCoverImgs.count > 8) [sSLCoverImgs removeAllObjects];
    sSLCoverImgs[url] = img;
    NSString *dir = SLProfCacheDir(), *k = SLProfURLKey(url);
    if (!dir || !k.length) return;
    NSData *d = UIImageJPEGRepresentation(img, 0.92);
    if (d.length) [d writeToFile:[dir stringByAppendingPathComponent:k] atomically:YES];
}

// 按账号再存一张原图。
// 抖音的封面 URL 是带签名的，过期之后同一个链接就下不动了 —— 而重启后我们手上只有这个
// URL，于是「背景图重启就失效」。点「伪装主页」那一刻顺手把图存成本地文件，之后只认它。
// 按账号 + 当前要伪装的那张封面，各存一张原图。
//
// 0.9.6 及以前只按账号存一张（acct-cover-<我的uid>.jpg）—— 同一个账号先后伪装两个人时，
// 文件永远是先存的那张：ForceCover 一看到「本机有图」就直接贴，新对象的封面根本不下载。
// 用户看到的就是「背景有的时候没同步，补一下反而把别人的背景贴过来了」。
// 文件名带上封面 URL 的哈希后，换人即换文件，旧图再也贴不上来。
static NSString *SLProfCoverAcctPathFor(NSString *url) {
    if (!sSLCurAcct.length || !url.length) return nil;
    NSString *dir = SLProfCacheDir();
    if (!dir.length) return nil;
    NSString *k = SLProfURLKey(url);
    if (!k.length) return nil;
    return [dir stringByAppendingPathComponent:
            [NSString stringWithFormat:@"acct-cover-%@-%@.jpg", sSLCurAcct, k]];
}

static NSString *SLProfCoverAcctPath(void) {
    return SLProfCoverAcctPathFor(SLProfStr(SLProfKeyCover));
}


static UIImage *SLProfCoverAcctImage(void) {
    NSString *p = SLProfCoverAcctPath();
    if (!p.length) return nil;
    if (sSLCoverAcctImg && [sSLCoverAcctKey isEqualToString:p]) return sSLCoverAcctImg;
    NSData *d = [NSData dataWithContentsOfFile:p];
    if (!d.length) return nil;
    UIImage *img = [UIImage imageWithData:d];
    if (img) { sSLCoverAcctKey = [p copy]; sSLCoverAcctImg = img; }
    return img;
}

static void SLProfCoverPersistAcct(NSString *uid, UIImage *img) {
    if (!uid.length || !img) return;
    if (!sSLCurAcct.length || ![uid isEqualToString:sSLCurAcct]) return;   // 只存当前账号的
    NSString *p = SLProfCoverAcctPath();
    if (!p.length) return;
    sSLCoverAcctKey = [p copy];
    sSLCoverAcctImg = img;

    NSFileManager *fm = [NSFileManager defaultManager];
    // 旧版那份不分对象的图留着只会误事，顺手删掉
    NSString *dir = SLProfCacheDir();
    if (dir.length) {
        NSString *legacy = [dir stringByAppendingPathComponent:
                            [NSString stringWithFormat:@"acct-cover-%@.jpg", sSLCurAcct]];
        if ([fm fileExistsAtPath:legacy]) [fm removeItemAtPath:legacy error:NULL];
    }
    // 已经存过这张就收手。0.9.6 是每 0.8 秒重写一次 82KB，日志刷了六十多行，
    // 闪存和电量全白耗，且掩盖了「其实一直在写同一张旧图」这个事实。
    if ([fm fileExistsAtPath:p]) return;

    NSData *d = UIImageJPEGRepresentation(img, 0.92);
    if (d.length && [d writeToFile:p atomically:YES]) {
        static NSString *sLoggedPath = nil;
        if (![sLoggedPath isEqualToString:p]) {
            sLoggedPath = [p copy];
            SLLog(@"COVER| 已把封面原图存到本机（账号 %@ · %luKB）",
                  uid, (unsigned long)(d.length / 1024));
        }
    }
}

// 本地还没有这张原图时，按当前账号的封面 URL 下一份存下来
static void SLProfCoverPrefetch(void) {
    NSString *url = SLProfStr(SLProfKeyCover);
    if (!url.length) return;
    if (SLProfCoverAcctImage()) return;
    UIImage *hit = SLProfCoverCached(url);
    if (hit) { SLProfCoverPersistAcct(sSLCurAcct, hit); return; }
    // 巡检每拍都会进来：URL 过期时别每 0.8s 就重下一遍
    static NSTimeInterval sLastTry = 0;
    NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
    if (now - sLastTry < 10.0) return;
    sLastTry = now;
    NSString *uid = [sSLCurAcct copy];
    SLProfLoadImage(url, ^(UIImage *img) {
        if (!img) return;
        SLProfCoverCachePut(url, img);
        SLProfCoverPersistAcct(uid, img);
    });
}

// 把一张现成的图按抖音自己的入口装进封面视图，再兜底贴一次 imageView。
// 返回 YES 表示这次真的换了图（巡检靠它决定要不要打日志）。
static BOOL SLProfPutCoverOn(id view, UIImage *img) {
    if (!view || !img) return NO;
    if (sSLCoverBusy) return NO;
    // 已经是这张了就不折腾（巡检每 0.8s 一次，没必要反复重建封面）
    id cur = SLProfCallObj(view, @"imageView");
    if ([cur isKindOfClass:[UIImageView class]] && ((UIImageView *)cur).image == img) return NO;
    sSLCoverBusy = YES;
    @try {
        if (o_coverImage) o_coverImage(view, NSSelectorFromString(@"configWithImage:"), img);
    } @catch (__unused NSException *e) { }
    id iv = SLProfCallObj(view, @"imageView");
    if ([iv isKindOfClass:[UIImageView class]]) {
        UIImageView *v = iv;
        NSMapTable *t = SLPaintOrig();
        if (![t objectForKey:v] && v.image) [t setObject:v.image forKey:v];
        v.image = img;
        v.contentMode = UIViewContentModeScaleAspectFill;
        v.clipsToBounds = YES;
    }
    sSLCoverBusy = NO;
    return YES;
}

static void SLProfApplyCoverImage(id view) {
    NSString *url = SLProfStr(SLProfKeyCover);
    if (!view || !url.length) return;
    sSLCoverWantURL = url;
    UIImage *hit = SLProfCoverAcctImage() ?: SLProfCoverCached(url);
    if (hit) {
        sSLCoverWantImg = hit;
        SLProfPutCoverOn(view, hit);
        return;
    }
    SLProfLoadImage(url, ^(UIImage *img) {
        if (!img) return;
        SLProfCoverCachePut(url, img);
        SLProfCoverPersistAcct(sSLCurAcct, img);
        if (![sSLCoverWantURL isEqualToString:url]) return;   // 期间又换人了
        sSLCoverWantImg = img;
        SLProfPutCoverOn(view, img);
    });
}

static void h_coverImage(id self, SEL _cmd, id img) {
    if (o_coverImage) o_coverImage(self, _cmd, img);
    if (SLProfGateLoose()) SLProfApplyCoverImage(self);
}

// 封面视图的两个配置入口：先让抖音照原样配好，再把图换成对方的。
// 顺序不能反 —— 反了就被抖音自己那次配置盖回去。
static void h_coverConfig(id self, SEL _cmd, id urls, id light, id dark) {
    if (o_coverConfig) o_coverConfig(self, _cmd, urls, light, dark);
    if (!SLProfGateLoose()) {
        NSString *u = SLProfFirstURL(urls);
        if (!u.length) u = SLProfCoverURL(urls);
        SLCoverCapture(urls, u);
        return;
    }
    SLProfApplyCoverImage(self);
    static BOOL sLogged = NO;
    if (!sLogged) { sLogged = YES; SLLog(@"COVER| 已把对方的封面图贴到背景上（URL 入口）"); }
}

static void h_coverList(id self, SEL _cmd, id coverList) {
    if (o_coverList) o_coverList(self, _cmd, coverList);
    if (!SLProfGateLoose()) {
        SLCoverCapture(coverList, SLProfCoverURL(coverList));
        return;
    }
    SLProfApplyCoverImage(self);
    static BOOL sLogged = NO;
    if (!sLogged) { sLogged = YES; SLLog(@"COVER| 已把对方的封面图贴到背景上（coverList 入口）"); }
}

// 每次布局之后确认一次。抖音的图后到、cell 复用、切换分页，最后都会被这一手按住。
static void (*o_coverLayout)(id, SEL);
static void h_coverLayout(id self, SEL _cmd) {
    if (o_coverLayout) o_coverLayout(self, _cmd);
    if (!sSLCoverWantImg || sSLCoverBusy) return;
    if (!SLProfGateLoose()) return;
    id iv = SLProfCallObj(self, @"imageView");
    if (![iv isKindOfClass:[UIImageView class]]) return;
    if (((UIImageView *)iv).image == sSLCoverWantImg) return;
    SLProfPutCoverOn(self, sSLCoverWantImg);
}

// AWEUserModel -profileCover / -whiteProfileCover：别人主页只记账，我页不再改返回值
// （改返回值等于骗抖音「我的封面是这张」，它自己还会再下载一次；直接贴图更干净）
static id (*o_profileCover)(id, SEL);
static id h_profileCover(id self, SEL _cmd) {
    id v = o_profileCover ? o_profileCover(self, _cmd) : nil;
    if (!SLProfGate() && [v isKindOfClass:[NSArray class]] && [(NSArray *)v count]) {
        NSString *u = SLProfCoverURL(v);
        SLCoverCapture(v, u);
        static BOOL sCapLogged = NO;
        if (!sCapLogged && u.length) {
            sCapLogged = YES;
            SLLog(@"COVER| 已从 model.profileCover 记下对方封面");
        }
    }
    return v;
}

static id (*o_whiteProfileCover)(id, SEL);
static id h_whiteProfileCover(id self, SEL _cmd) {
    id v = o_whiteProfileCover ? o_whiteProfileCover(self, _cmd) : nil;
    if (!SLProfGate() && [v isKindOfClass:[NSArray class]] && [(NSArray *)v count])
        SLCoverCapture(v, SLProfCoverURL(v));
    return v;
}

// 封面视图只在页面初次配置时被调一次。那次如果发生在认出「我」页之前，
// 替换就漏了，之后也不会重来 —— 主动在窗口里把封面视图找出来重贴一遍。
static void SLProfFindCoverViews(UIView *root, NSMutableArray *out) {
    if (!root || !out) return;
    // 每 0.8s 要把整棵视图树走一遍，NSStringFromClass 会每层造一个字符串对象；
    // 这里直接比 C 字符串，省下来的就是滑动的帧。
    if (!strcmp(class_getName([root class]), "AWEProfileBannerBGCoverView")) {
        [out addObject:root];
        return;
    }
    for (UIView *v in [root.subviews copy]) SLProfFindCoverViews(v, out);
}

static void SLProfForceCover(void) {
    if (!SLProfileEnabled() || !SLProfGateLoose()) return;   // 别人主页上绝不改背景
    NSString *url = SLProfStr(SLProfKeyCover);
    if (!url.length) {
        sSLCoverWantURL = nil;
        sSLCoverWantImg = nil;
        return;
    }

    // 换人了（同一个账号先后伪装两个对象）就必须把内存里旧那张丢掉，
    // 否则下面「sSLCoverWantImg 有图就直接贴」会把上一个人的封面又盖回去 ——
    // 这就是「补一下反而把别的背景同步过来」的另一半原因。
    if (![sSLCoverWantURL isEqualToString:url]) sSLCoverWantImg = nil;

    // 先把图拿到手：本机存过的那张最优先（URL 过期也照样有），其次内存/磁盘缓存
    sSLCoverWantURL = url;
    UIImage *cached = SLProfCoverAcctImage() ?: SLProfCoverCached(url);
    if (cached) {
        sSLCoverWantImg = cached;
        SLProfCoverPersistAcct(sSLCurAcct, cached);     // 顺手补一份本地原图
    } else {
        SLProfCoverPrefetch();                          // 内部限流，下好后下一拍就贴
    }

    NSMutableArray *views = [NSMutableArray array];
    UIView *hit = sSLCoverViewWeak;
    if (hit && hit.window) [views addObject:hit];     // 还在屏幕上，直接用
    if (!views.count) {
        for (UIScene *sce in [[UIApplication sharedApplication].connectedScenes copy]) {
            if (![sce isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *w in [((UIWindowScene *)sce).windows copy]) SLProfFindCoverViews(w, views);
        }
        if (views.count) sSLCoverViewWeak = views.firstObject;
    }
    if (!views.count) {
        if (sSLCoverMissLog < 6) { sSLCoverMissLog++; SLLog(@"COVER| 没找到封面视图，跳过"); }
        return;
    }

    NSUInteger changed = 0;
    if (sSLCoverWantImg) {
        for (UIView *v in [views copy]) {
            if (SLProfPutCoverOn(v, sSLCoverWantImg)) changed++;
            [v setNeedsLayout];
        }
        if (changed) SLLog(@"COVER| 已重贴 %lu 处封面", (unsigned long)changed);
    } else {
        // 图还没下好：先让每个封面视图都发起下载，回调到了会自动贴上
        for (UIView *v in [views copy]) SLProfApplyCoverImage(v);
    }
}

#pragma mark - 作品列表 + 播放量（按对方的 id 联网拉）
//
// 主页九宫格由 AWEUserPostsDataManager 自己请求服务器再渲染。要它显示别人的作品，
// 最还原的办法不是「偷 dataSource 塞过去」，而是把这次请求里的 user_id / sec_user_id
// 换成对方的 —— 服务器直接返回对方那一整套：排序、分页、每条播放量、封面全是真的。
//
// 0.8.9 之前塞 dataSource 为什么没用：
//   ① 只在内存里，重启就没了；② 九宫格是 IGListKit，塞进去也不会重建 section；
//   ③ 换号时那份数组还挂在别人的 model 上，最容易串数据。
//
// 现在三层：请求参数换 id（主路）→ dataSource 兜底（万一某版本不读 getter）→ 页面重建。

// v0.10.2：原来「模拟作品」是第 0 段第二个开关，跟总开关分开判。
// 用户要求合并 —— 总开关开着就该连作品一起模拟，关掉就一起收。
// 这里直接跟随总开关；SLProfKeyWorks 只留给老备份文件，读回来也不再生效。
static BOOL SLProfWorksEnabled(void) {
    return SLProfileEnabled();
}

static NSMutableDictionary *sSLWorkSrc = nil;    // uid -> dataSource（内存兜底，可选）
static NSHashTable *sSLMyMgrs = nil;             // 我页的作品数据管理器（弱引用，不持有）
static char kSLPostsUIDKey;

static NSString *SLProfObjText(id v) {
    if ([v isKindOfClass:[NSString class]]) return v;
    if ([v isKindOfClass:[NSNumber class]]) return [v stringValue];
    return nil;
}

// 每个 data manager 建出来时就知道它属于谁，挂到自己身上带走
static id (*o_postsInit)(id, SEL, id, id);
static id h_postsInit(id self, SEL _cmd, id uid, id sec) {
    id r = o_postsInit ? o_postsInit(self, _cmd, uid, sec) : nil;
    NSString *s = SLProfObjText(uid);
    if (s.length && ![s isEqualToString:@"0"]) {
        objc_setAssociatedObject(self, &kSLPostsUIDKey, s, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!sSLMyMgrs) {
            // 按指针认，别用 isEqual: —— 这个类自己重写过比较，能力上也不需要「相等」语义
            sSLMyMgrs = [[NSHashTable alloc] initWithOptions:
                         (NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality)
                                                capacity:4];
        }
        [sSLMyMgrs addObject:self];
        if (sSLPostsMgrLog < 3) {
            sSLPostsMgrLog++;
            SLLog(@"WORKS| 记下作品管理器（uid=%@ · 共 %lu 个）", s,
                  (unsigned long)sSLMyMgrs.count);
        }
    }
    return r;
}

static id (*o_postsDS)(id, SEL);
static void (*o_postsSetDS)(id, SEL, id);
static void h_postsSetDS(id self, SEL _cmd, id ds) {
    // 只记录别人主页那份；「我」页那份绝不在这里注入
    NSString *uid = objc_getAssociatedObject(self, &kSLPostsUIDKey);
    if (uid.length && ds && (SLProfPageKind() == -1 || sSLCapOn)) {
        if (!sSLWorkSrc) sSLWorkSrc = [NSMutableDictionary dictionary];
        if (sSLWorkSrc.count > 12) [sSLWorkSrc removeAllObjects];
        sSLWorkSrc[uid] = ds;                       // 强引用：列表对象跟 model 一起留着
        NSUInteger n = [ds respondsToSelector:@selector(count)] ? [(NSArray *)ds count] : 0;
        if (n) SLLog(@"WORKS| 记住 %@ 的作品列表（%@，%lu 条）", uid,
                     NSStringFromClass([ds class]), (unsigned long)n);
    }
    // 列表一到先挂统计模型 / 改写播放量 —— 那会儿 cell 还没配置，赶得上首屏
    if (ds) SLProfSpoofPlayInList(ds);
    // 切号后抖音会把新账号的第一页 append 到旧账号那份列表后面（日志里 9 条变 21 条）。
    // 在**装进 dataSource 之前**把不是伪装对象的条目剔掉：这样 collectionView 拿到的
    // 始终是一份自洽的数组，diff 走正常的删除/插入，不会出现「条数对不上」的硬崩。
    id out = ds ? SLProfFilterPostsFor(ds, self) : ds;
    if (o_postsSetDS) o_postsSetDS(self, _cmd, out);
}

// 这个 manager 是不是「我」的。
// 认不出归属时按「我的」处理 —— 页面内部会 copy/重建 manager，
// 那些副本身上没有我们挂的标记，之前一律被当成别人的，于是请求参数没换、作品还是自己的。
static BOOL SLProfPostsIsMine(id mgr) {
    if (!mgr) return NO;
    NSString *owner = objc_getAssociatedObject(mgr, &kSLPostsUIDKey);
    if (!owner.length) return YES;
    if (!sSLProfMyUID.length) return YES;
    return [owner isEqualToString:sSLProfMyUID];
}

// 这个管理器「属于哪个账号」→ 读那一份预设。
// 换号那一下，作品管理器可能比 sSLCurAcct 先建出来（页面比 model 先走），
// 用全局的 sSLWorkWant 就会拿到上一个号的伪装对象，或者干脆还没切过来 → 直接拉回自己的作品。
static NSString *SLProfPostsOwner(id mgr) {
    return objc_getAssociatedObject(mgr, &kSLPostsUIDKey);
}

// 0.9.10：切号后作品还是上一个人的。
//
// 0.9.8 日志的现场：12:52:07 切到 880083659660904，页面并没有重建作品管理器
//（全篇只有 12:51:16 那条「记下作品管理器 uid=7432645769423586361」），
// 于是这个管理器的「归属」还停在旧账号上，getter 一直按旧账号的预设返回「周同學」，
// 列表 9 条永远是他 —— 只能重启。
// 归属和当前账号对不上，就说明这个管理器是跨号复用的，归属已经过期：
// 按当前账号读，当前账号没存预设才退回旧归属。
// 这个 uid 是不是「我们自己登录过的号」。
// 0.9.11 的关键修复：别的用户的作品管理器，owner 也是别人的 uid、也跟当前账号不相等，
// 原来一律当成「归属过期」而套上**当前账号**的作品源 —— 结果点开任何人的主页，
// 作品都被换成了我们伪装对象的那一套。只有 owner 名下真的存过预设（说明这个号是我们
// 自己登录并配置过的）才允许走「过期改按当前账号」这条路。
static BOOL SLProfAcctHasPreset(NSString *uid) {
    if (!uid.length) return NO;
    return SLProfStrForUID(SLProfKeyNickname, uid).length
        || SLProfStrForUID(SLProfKeyWant, uid).length
        || SLProfStrForUID(SLProfKeyUID, uid).length
        || SLProfStrForUID(SLProfKeySignature, uid).length
        || SLProfStrForUID(SLProfKeyAvatar, uid).length;
}

static NSString *SLProfWorkWantFor(id mgr) {
    NSString *owner = SLProfPostsOwner(mgr);
    if (owner.length && sSLCurAcct.length && ![owner isEqualToString:sSLCurAcct]) {
        if (!SLProfAcctHasPreset(owner)) return nil;        // 别人主页的管理器：一个字都不改
        NSString *mine = SLProfStrForUID(SLProfKeyWant, sSLCurAcct);
        if (mine.length) {
            static NSString *sLastMine = nil;
            if (![mine isEqualToString:sLastMine]) {
                sLastMine = [mine copy];
                SLLog(@"WORKS| 管理器归属 %@ 已过期，改按当前账号 %@ 的预设要 %@ 的作品",
                      owner, sSLCurAcct, mine);
            }
            return mine;
        }
    }
    if (owner.length) return SLProfStrForUID(SLProfKeyWant, owner);
    return sSLWorkWant;
}

static NSString *SLProfWorkSecFor(id mgr) {
    NSString *owner = SLProfPostsOwner(mgr);
    if (owner.length && sSLCurAcct.length && ![owner isEqualToString:sSLCurAcct]) {
        if (!SLProfAcctHasPreset(owner)) return nil;        // 同上：别人主页不换 sec
        NSString *mine = SLProfStrForUID(SLProfKeySec, sSLCurAcct);
        if (mine.length) return mine;
    }
    if (owner.length) return SLProfStrForUID(SLProfKeySec, owner);
    return SLProfStr(SLProfKeySec);
}

// 0.9.8：不再要求「此刻正站在我页」。
// 换号后的首刷往往发生在我们认出账号之前，用页面门去卡就会永远卡在「拉回自己的作品」，
// 只能重启才好 —— 这就是「切号作品不同步」的真正原因。
// 改成认归属：只有「这个管理器属于我们自己某个账号、而且那个账号存过伪装对象」才换参数。
// 别人主页的管理器 owner 里存的是对方的 uid，永远没有预设，天然不会被误换。
static BOOL SLProfPostsSpoofOn(id mgr) {
    if (!SLProfWorksEnabled()) return NO;
    // 先按当前页面刷新一次状态：作品请求经常发生在页面切换的同一拍，
    // 只读缓存会拿到「上一个页面」的结论（在别人主页上把作品换成我们的伪装对象）。
    if ([NSThread isMainThread]) SLProfPageKind();
    if (sSLProfKindVal == -1) return NO;                 // 明确站在别人主页：立刻收手
    NSString *want = SLProfWorkWantFor(mgr);
    if (!want.length) return NO;
    NSString *owner = SLProfPostsOwner(mgr);
    if (owner.length) return ![want isEqualToString:owner];
    // 认不出归属（页面自己 copy 出来的副本）：退回老规则，但只要有伪装对象就干
    if (!SLProfPostsIsMine(mgr)) return NO;
    if (sSLProfMyUID.length && [want isEqualToString:sSLProfMyUID]) return NO;
    return sSLProfMyUID.length > 0;
}

// 一条作品属于谁（author.uid）
static NSString *SLProfAwemeAuthorUID(id aweme) {
    id a = SLProfCallObj(aweme, @"author");
    id u = a ? SLProfCallObj(a, @"uid") : nil;
    if ([u isKindOfClass:[NSString class]]) return [(NSString *)u length] ? u : nil;
    if ([u isKindOfClass:[NSNumber class]]) return [(NSNumber *)u stringValue];
    return nil;
}

// 切号残留清理：只保留「想要的那个 uid」的作品。
// 认不出作者的条目一律留着（宁可少剔，不能把正常作品误删）。
static id SLProfFilterPostsFor(id ds, id mgr) {
    if (![ds isKindOfClass:[NSArray class]]) return ds;
    NSArray *arr = (NSArray *)ds;
    if (!arr.count) return ds;
    if (!SLProfPostsSpoofOn(mgr)) return ds;
    NSString *want = SLProfWorkWantFor(mgr);
    if (!want.length) return ds;
    NSMutableArray *keep = [NSMutableArray arrayWithCapacity:arr.count];
    NSUInteger drop = 0;
    for (id it in arr) {
        NSString *a = SLProfAwemeAuthorUID(it);
        if (!a.length || [a isEqualToString:want]) [keep addObject:it];
        else drop++;
    }
    if (!drop) return ds;
    // 一条都对不上 = 这大概率不是作品 tab（私密 / 喜欢 各有各的管理器），
    // 清空只会把那个 tab 弄成白板 —— 这时一律不动，只在日志里说一声。
    if (!keep.count) {
        static int sNoneN = 0;
        if (sNoneN < 4) {
            sNoneN++;
            SLLog(@"WORKS| 这 %lu 条都不是 %@ 的，不动它（不是作品 tab 就别管）",
                  (unsigned long)arr.count, want);
        }
        return ds;
    }
    static int sLogN = 0;
    if (sLogN < 8) {
        sLogN++;
        SLLog(@"WORKS| 列表里混了 %lu 条不是 %@ 的（切号残留），装进去之前剔掉，还剩 %lu 条",
              (unsigned long)drop, want, (unsigned long)keep.count);
    }
    return [keep mutableCopy];
}

static id (*o_postsUID)(id, SEL);
static id h_postsUID(id self, SEL _cmd) {
    id v = o_postsUID ? o_postsUID(self, _cmd) : nil;
    if (!SLProfPostsSpoofOn(self)) return v;
    NSString *want = SLProfWorkWantFor(self) ?: sSLWorkWant;
    // 只在「换了一个 id」时打一行：切号后必须能看到这一行真的变了
    static NSString *sLoggedWant = nil;
    if (![want isEqualToString:sLoggedWant]) {
        sLoggedWant = [want copy];
        SLLog(@"WORKS| 作品请求改用对方 id %@（联网拉取）", want);
    }
    return want;
}

static id (*o_postsSec)(id, SEL);
static id h_postsSec(id self, SEL _cmd) {
    id v = o_postsSec ? o_postsSec(self, _cmd) : nil;
    if (!SLProfPostsSpoofOn(self)) return v;
    NSString *sec = SLProfWorkSecFor(self);
    return sec.length ? sec : v;
}

// 有的版本请求参数是 -commonParams 现拼的，两个 id 都在里面
static id (*o_postsParams)(id, SEL);
static id h_postsParams(id self, SEL _cmd) {
    id v = o_postsParams ? o_postsParams(self, _cmd) : nil;
    if (!SLProfPostsSpoofOn(self) || ![v isKindOfClass:[NSDictionary class]]) return v;
    NSMutableDictionary *d = [(NSDictionary *)v mutableCopy];
    static BOOL sKeysLogged = NO;
    if (!sKeysLogged) {
        sKeysLogged = YES;
        SLLog(@"WORKS| 作品请求参数键：%@", [[d allKeys] componentsJoinedByString:@","]);
    }
    NSString *want = SLProfWorkWantFor(self) ?: sSLWorkWant;
    NSString *sec = SLProfWorkSecFor(self);
    for (NSString *k in @[@"user_id", @"uid", @"userID", @"author_id", @"to_user_id"]) {
        id old = d[k];
        if (!old) continue;
        d[k] = [old isKindOfClass:[NSNumber class]] ? @([want longLongValue]) : want;
    }
    if (sec.length) {
        for (NSString *k in @[@"sec_user_id", @"sec_uid", @"secUid", @"sec_user_uid"]) {
            if (d[k]) d[k] = sec;
        }
    }
    return d;
}

// 内存兜底：某个版本万一不读上面两个 getter，还能把记忆里的那份顶上。
//
// v0.9.2 的坑（0.9.3 修）：这里一度放宽成「总开关开 + 我页」就在 dataSource 里过滤私密作品，
// 甚至拿内存快照替换整个列表。dataSource 的条数要跟 collectionView 的 section 对得上，
// IGListKit 做 diff 时前后两次对象数量冷不丁变了，UICollectionView 直接抛
// 「Invalid update: invalid number of items」把进程带走 —— 表现就是「点开我的就闪退」。
//
// 结论：这个 getter 不再改任何东西，一律原样返回。
// 作品靠 h_postsParams 换 id 让服务器直接返回对方那份（条数由服务器给，天然一致）；
// 私密作品只在界面上藏，绝不动 dataSource。
static char kSLSpoofCountKey;      // 上一次补过播放量的条数（只在条数变了才重跑）

static id h_postsDS(id self, SEL _cmd) {
    id orig = o_postsDS ? o_postsDS(self, _cmd) : nil;
    // 只留一行诊断：确认这个 manager 认的是谁
    if (orig && sSLPostsMgrLog < 6 && sSLWorkWant.length && SLProfPostsIsMine(self)) {
        sSLPostsMgrLog++;
        SLLog(@"WORKS| dataSource 原样返回 %lu 条（不在这里换列表）",
              (unsigned long)([orig isKindOfClass:[NSArray class]] ? [(NSArray *)orig count] : 0));
    }
    // v0.9.14：翻页是往**同一份数组里 append**，不会再走 setDataSource:，
    // 所以第二页之后的作品一直没被写过播放量 —— 用户看到的「只有前九个有数，后面全是 0」。
    // 在这里按「条数变了」补一遍，代价只发生在真正翻页的那一下。
    if ([orig isKindOfClass:[NSArray class]] && [(NSArray *)orig count]) {
        NSUInteger cnt = [(NSArray *)orig count];
        id prev = objc_getAssociatedObject(self, &kSLSpoofCountKey);
        if (!prev || [prev unsignedIntegerValue] != cnt) {
            objc_setAssociatedObject(self, &kSLSpoofCountKey, @(cnt),
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (SLProfPlaySpoofOn()) {
                @try { SLProfSpoofPlayInList(orig); } @catch (__unused NSException *e) {}
            }
        }
    }
    return orig;
}

static void SLProfCollectVCs(UIViewController *vc, NSMutableArray *out) {
    if (!vc || out.count > 200) return;
    [out addObject:vc];
    for (UIViewController *c in [vc.childViewControllers copy]) SLProfCollectVCs(c, out);
    if ([vc isKindOfClass:[UINavigationController class]]) {
        for (UIViewController *c in [((UINavigationController *)vc).viewControllers copy])
            SLProfCollectVCs(c, out);
    }
    if ([vc isKindOfClass:[UITabBarController class]]) {
        UIViewController *sel = ((UITabBarController *)vc).selectedViewController;
        if (sel) SLProfCollectVCs(sel, out);
    }
    if (vc.presentedViewController) SLProfCollectVCs(vc.presentedViewController, out);
}

// （SLProfIMP 随「主动刷新作品」一起删掉了：0.9.8 起不再直接调页面的 refresh）

#pragma mark - 面包屑（硬崩没有异常栈，只能留个记号）
//
// 0.9.3 挂的 NSSetUncaughtExceptionHandler 只能抓到 ObjC 异常。
// 真机上这几次闪退一条 CRASH| 都没有 —— 属于信号级硬崩（野指针 / 栈溢出 / 库内部 assert），
// 那种死法什么都不留，日志就停在最后一行，只能靠猜。
// 所以做危险动作之前先把「我正在干嘛」写进文件，正常走完再抹掉。
// 下次启动读到它还躺在那儿，就知道上一轮死在这一步了。

static NSString *sSLStep = nil;

static NSString *SLProfStepPath(void) {
    NSString *dir = SLProfCacheDir();
    if (!dir.length) return nil;
    return [dir stringByAppendingPathComponent:@".prof_step"];
}

static void SLProfStep(NSString *name) {
    sSLStep = [name copy];
    NSString *p = SLProfStepPath();
    if (!p.length || !name.length) return;
    [name writeToFile:p atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}

static void SLProfStepDone(NSString *name) {
    if (name.length && ![sSLStep isEqualToString:name]) return;   // 已经是另一件事了，别误抹
    sSLStep = nil;
    NSString *p = SLProfStepPath();
    if (p.length) [[NSFileManager defaultManager] removeItemAtPath:p error:NULL];
}

// 启动时看一眼：上一轮是不是死在某个我们知道的危险动作上
static void SLProfCheckStepMark(void) {
    NSString *p = SLProfStepPath();
    if (!p.length) return;
    NSString *s = [NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:NULL];
    [[NSFileManager defaultManager] removeItemAtPath:p error:NULL];
    s = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!s.length) return;
    SLLog(@"PROF| 上次进程死在「%@」之后（没有 ObjC 异常，属于硬崩）", s);
    if ([s isEqualToString:@"acct.switch"]) {
        SLLog(@"PROF| 崩在换号那一下：这轮换号后的自动补一轮已延后，且不碰页面刷新");
    }
}

// 找到「我」页里的作品页 —— 只返回**一个**，而且必须是已经显示出来的那个。
//
// 0.9.3 的闪退就是这里：抖音「我」页把「作品 / 私密 / 喜欢」各挂了一个
// AWEPostWorkViewControllerV2，全都躺在 nav 栈里。一把踢到 4 个 = 4 个并发请求，
// 1.1 秒后又对 4 个页面各调一次 reloadDataWithDataSourceChanged 重建 section，
// IGListKit 发现 section 数和 collectionView 对不上，直接抛
// 「Invalid update: invalid number of items」把进程带走。
// 日志就停在「已让作品页按对方 id（…）重新拉取 · 4 处」那一行。
//
// 现在只刷当前真正显示的那一个；别的 tab 被选中时抖音自己会加载。
static NSArray *SLProfWorksVCs(void) {
    NSMutableArray *vcs = [NSMutableArray array];
    for (UIScene *sce in [[UIApplication sharedApplication].connectedScenes copy]) {
        if (![sce isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in [((UIWindowScene *)sce).windows copy])
            SLProfCollectVCs(w.rootViewController, vcs);
    }

    UIViewController *pick = nil;
    for (UIViewController *vc in vcs) {
        if (![NSStringFromClass([vc class]) containsString:@"PostWork"]) continue;
        // 没加载 view / 不在窗口上的页面，调 refresh 等于替它硬开水，最容易出问题
        if (!vc.isViewLoaded || !vc.view.window) continue;
        pick = vc;
        break;
    }
    // 类名换了也不至于瞎：认「在我页里、能被要求重刷」的那个页面
    if (!pick) {
        for (UIViewController *vc in vcs) {
            if (SLProfKindFromVC(vc) != 1) continue;
            if (!vc.isViewLoaded || !vc.view.window) continue;
            if ([vc respondsToSelector:NSSelectorFromString(@"refreshDataWithCompletion:")] ||
                [vc respondsToSelector:NSSelectorFromString(@"refreshDataIsPullRefresh:completion:")]) {
                pick = vc;
                break;
            }
        }
    }
    return pick ? @[ pick ] : @[];
}

// 读一眼作品页现在的列表：条数 + 首条作者
static void SLProfWorksSnapshot(UIViewController *vc, NSUInteger *outN, NSString **outWho) {
    if (outN) *outN = 0;
    if (outWho) *outWho = nil;
    if (!vc) return;
    id dm = SLProfCallObj(vc, @"dataManager");
    id ds = dm ? SLProfCallObj(dm, @"dataSource") : nil;
    if (![ds isKindOfClass:[NSArray class]]) return;
    NSUInteger n = [(NSArray *)ds count];
    if (outN) *outN = n;
    if (!n) return;
    id first = [(NSArray *)ds firstObject];
    id author = SLProfCallObj(first, @"author");
    if (!author) author = SLProfCallObj(SLProfCallObj(first, @"awemeModel"), @"author");
    if (outWho) *outWho = SLProfObjText(author ? SLProfCallObj(author, @"userID") : nil);
}

// 作品同步：**只靠请求参数换 id**，一次 refresh 都不主动调。
//
// 两次血的教训：
//   0.9.5 进页就踢一次 refreshDataWithCompletion: —— 日志里踢完 1 秒进程消失；
//   0.9.7 改成每代最多补 3 次 —— 用户反馈「切换账号刷新主页会闪退」。
// 两次是同一个原因：我们那次 refresh 和页面自己的首刷 / 下拉刷新撞在同一个 dataSource 上，
// IGListKit 前后账对不上，直接是信号级崩溃（连 ObjC 异常都来不及抛，日志一条 CRASH| 都没有）。
//
// 0.9.8 起彻底不碰页面。作品换不换得对，全靠 userID / secUserID / commonParams 这三个 getter，
// 而它们现在按「这个管理器属于哪个账号」去读预设，换号那一下不用等 sSLCurAcct 先切过来。
// 这里只做只读观察：列表对不对、首条作品的播放量是多少，打一行给下一轮定位用。
static void SLProfWorksWatch(void) {
    if (!sSLWorkWant.length || !SLProfWorksEnabled() || !SLProfGateLoose()) return;
    static int sWatchedGen = -1;
    if (sWatchedGen == sSLWorksGen) return;

    NSArray *vcs = SLProfWorksVCs();
    if (!vcs.count) return;                                     // 作品页还没建出来
    NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
    if (sSLOnMeSince <= 0 || now - sSLOnMeSince < 2.5) return;   // 让首刷先回来，别抢

    NSUInteger n = 0;
    NSString *who = nil;
    SLProfWorksSnapshot(vcs.firstObject, &n, &who);
    if (!n) return;                                             // 还在路上，下一拍再看
    sWatchedGen = sSLWorksGen;
    BOOL ok = [who isEqualToString:sSLWorkWant];
    SLLog(@"WORKS| 列表 %lu 条 · 首条作者 %@ · 想要 %@ · %@（不主动刷新）",
          (unsigned long)n, who ?: @"?", sSLWorkWant, ok ? @"对上" : @"没对上");

    // 作品封面上的播放量是服务器给的。抖音对「不是本人发的作品」经常直接回 0，
    // 这一行把服务端给的值打出来 —— 到底是它给的 0，还是被我们改成了 0，一看就知道。
    id dm = SLProfCallObj(vcs.firstObject, @"dataManager");
    id ds = dm ? SLProfCallObj(dm, @"dataSource") : nil;
    id first = ([ds isKindOfClass:[NSArray class]] && [(NSArray *)ds count])
               ? [(NSArray *)ds firstObject] : nil;
    id stats = SLProfCallObj(first, @"statistics") ?: SLProfCallObj(first, @"stats");
    id pc = stats ? SLProfCallObj(stats, @"playCount") : nil;
    SLLog(@"WORKS| 首条作品 播放=%@（服务端原值，0 由 PLAY| 按点赞推算）· %@",
          SLProfObjText(pc) ?: @"nil",
          first ? NSStringFromClass([first class]) : @"nil");
}

#pragma mark - 封面播放量（按点赞推算）
//
// 别人的播放量**拿不到**：抖音服务端对「不是本人发的作品」把统计里的 play_count 直接回 0，
// 客户端也没有任何接口问得到 —— 抖音自己都不给游客看别人的播放量。
// 所以这里不装作拿到了真值，只在本地按点赞推算一个像真的：
//
//     播放 = 点赞 × k        k 由点赞数自身决定（40~80），同一条作品每次算出来都一样
//
// 点赞为 0 的作品按对象地址散列兜底（3 千 ~ 3 万），至少不会显示 0。
// 服务端真给了非 0（本人作品就是这样）就原样放过，一个字都不改。
//
// 两条路一起走，谁先到算谁：
//   1) 统计模型类上挂 -playCount：进 App 就扫一遍「类名带 Statistic」的类挂上；
//      列表回来时再按手里那个真对象补挂一次（这时 cell 还没配置，首屏就生效）
//   2) 统计是 NSMutableDictionary 的版本：直接把 play_count 写进去

typedef struct { Class cls; IMP imp; char wide; } SLPlayOrig;
static SLPlayOrig sPlayOrig[8];
static int  sPlayOrigN = 0;
static BOOL sPlayHookedLogged = NO;

// 被挂过的每个类各记一份原实现；子类继承来的 IMP 顺着父类链找。
// wide = 0 表示它原来返回的是 32 位 int —— 用 64 位签名去转，高位就是垃圾。
static long long SLProfOrigPlay(id self, SEL _cmd) {
    for (Class c = object_getClass(self); c; c = class_getSuperclass(c)) {
        for (int i = 0; i < sPlayOrigN; i++) {
            if (sPlayOrig[i].cls != c) continue;
            if (!sPlayOrig[i].wide)
                return (long long)((int (*)(id, SEL))sPlayOrig[i].imp)(self, _cmd);
            return ((long long (*)(id, SEL))sPlayOrig[i].imp)(self, _cmd);
        }
    }
    return 0;
}

// 只在「我页伪装别人」期间生效；别人主页（kind == -1）一条都不动
// 门放开一点：只要「本账号存过作品源」就算数，不再依赖巡检那一拍是否已经写好 sSLWorkWant。
// 0.9.10 的日志里 `PLAY| 统计对象是 AWEAwemeStatisticsModel · 首条播放 0` 就是被这道门
// 挡掉的（那一拍 sSLWorkWant 还是空），于是推算逻辑一次都没跑。
static BOOL SLProfPlaySpoofOn(void) {
    if (!SLProfWorksEnabled()) return NO;
    if (sSLProfKindVal == -1) return NO;
    if (sSLWorkWant.length) return YES;
    return SLProfStr(SLProfKeyWant).length > 0;
}

// KVC 取标量：不关心它是 long long / int / NSNumber；字典的 key 也走同一条路
static long long SLProfStatsNum(id stats, NSString *key) {
    if (!stats || !key.length) return 0;
    @try {
        id v = [stats valueForKey:key];
        if ([v isKindOfClass:[NSNumber class]]) return [(NSNumber *)v longLongValue];
        if ([v isKindOfClass:[NSString class]]) return [(NSString *)v longLongValue];
    } @catch (__unused NSException *e) {}
    return 0;
}

// 倍率在设置页「数字」里填（SLProf.playrate），空着就是 20 倍。
// 之前那个 40 + digg % 41（平均 60 倍）系统性地大了一倍多 —— 抖音真实播放/点赞比
// 一般在 10~30，几千赞的作品大约 20~30 倍，上万赞的反而降到 10~20 倍。
static long long SLProfPlayRate(void) {
    NSString *t = SLProfStr(SLProfKeyPlayRate);
    long long r = t.length ? t.longLongValue : 0;
    if (r <= 0) return 20;
    if (r > 500) return 500;
    return r;
}

static char kSLStatsAwemeKey;      // 统计对象 -> 所属作品 awemeID（兜底散列要用）

// 点赞为 0 的作品要有个像样的数。这里不能用对象地址：地址每次启动、每次重新解析
// 列表都会变，同一条作品会一会儿 3 千一会儿 2 万。优先用 awemeID 做 FNV 散列，
// 拿不到才退回地址（这时才可能不稳）。
static unsigned long long SLProfStableSeed(id stats) {
    id aid = objc_getAssociatedObject(stats, &kSLStatsAwemeKey);
    if ([aid isKindOfClass:[NSString class]] && [(NSString *)aid length]) {
        unsigned long long h = 1469598103934665603ULL;
        const char *p = [(NSString *)aid UTF8String] ?: "";
        for (; *p; p++) { h ^= (unsigned char)*p; h *= 1099511628211ULL; }
        return h;
    }
    return ((unsigned long long)(uintptr_t)stats >> 4) * 2654435761ULL;
}

static long long SLProfFakePlayFor(id stats, long long orig) {
    if (!stats) return orig;
    long long digg = SLProfStatsNum(stats, @"diggCount");
    if (!digg) digg = SLProfStatsNum(stats, @"digg_count");
    long long play;
    if (digg > 0) {
        play = digg * SLProfPlayRate();                 // 点赞 × 倍率，同一条恒等
    } else {
        play = 2000 + (long long)(SLProfStableSeed(stats) % 9000);   // 2 千 ~ 1.1 万
    }
    return play > orig ? play : orig;
}

static long long h_statsPlay(id self, SEL _cmd) {
    long long orig = SLProfOrigPlay(self, _cmd);
    if (orig > 0) return orig;                          // 服务端给的就是真值，别动
    if (!SLProfPlaySpoofOn()) return orig;
    long long digg = SLProfStatsNum(self, @"diggCount");
    if (!digg) digg = SLProfStatsNum(self, @"digg_count");
    long long play = SLProfFakePlayFor(self, orig);
    static int sLogN = 0;
    if (play != orig && sLogN < 8) {
        sLogN++;
        SLLog(@"PLAY| 封面播放量按点赞推算：点赞 %ld → 播放 %ld", (long)digg, (long)play);
    }
    return play;
}

// 原方法是 32 位 int 的版本：算完截回去，签名和原方法保持一致
static int h_statsPlay32(id self, SEL _cmd) {
    return (int)h_statsPlay(self, _cmd);
}

static void SLProfHookStatsPlay(Class cls) {
    if (!cls || sPlayOrigN >= 8) return;
    SEL ps = NSSelectorFromString(@"playCount");
    Method m = SLProfExact(cls, ps);
    if (!m) return;
    if (method_getImplementation(m) == (IMP)h_statsPlay) return;   // 已经挂过
    char *ret = method_copyReturnType(m);
    char c = ret ? ret[0] : 0;
    if (ret) free(ret);
    if (c != 'q' && c != 'Q' && c != 'i' && c != 'I' && c != 'l' && c != 'L') return;
    if (method_getNumberOfArguments(m) != 2) return;
    if (!SLProfExact(cls, NSSelectorFromString(@"diggCount"))) return;   // 没有点赞数就没法算
    BOOL wide = (c == 'q' || c == 'Q' || c == 'l' || c == 'L');
    sPlayOrig[sPlayOrigN].cls = cls;
    sPlayOrig[sPlayOrigN].imp = method_getImplementation(m);
    sPlayOrig[sPlayOrigN].wide = wide ? 1 : 0;
    sPlayOrigN++;
    method_setImplementation(m, wide ? (IMP)h_statsPlay : (IMP)h_statsPlay32);
    SLLog(@"PLAY| 已挂 playCount @ %@（返回 %s）", NSStringFromClass(cls), wide ? "64 位" : "32 位");
}

// 手里就有真对象：按它的类（连同父类）现挂 —— 比扫类名准
static void SLProfHookStatsPlayObject(id stats) {
    if (!stats || [stats isKindOfClass:[NSDictionary class]]) return;
    int guard = 0;
    for (Class c = object_getClass(stats); c && guard < 4; c = class_getSuperclass(c), guard++) {
        if (c == [NSObject class]) break;
        SLProfHookStatsPlay(c);
    }
}

// 0.9.13：这里原来是进 App 后 1.5s 扫一遍全库（objc_getClassList）。
//
// 这一下比看起来贵得多：getClassList 会把**所有**类都 realize 一遍（二十多万个），
// 全程握着 runtime 锁，主线程刚好在画首屏 —— 用户说的「每次进抖音卡死」就是这里。
// 而它扫出来的收益只有一个类（0.9.12 日志：挂了 1 个类），
// 真正的统计对象 AWEAwemeStatisticsModel 一直是作品列表回来时
// 按手里的真对象现挂的（SLProfHookStatsPlayObject），而且播放量是直接写模型的，
// 不依赖 getter 是否提前挂好。所以这一步整个删掉，只留一行日志说明。
static void SLProfHookStatsPlayAll(void) {
    SLLog(@"PLAY| 不做启动全库扫描（改为作品列表回来时现挂，已挂 %d 个类）", sPlayOrigN);
}

// 作品列表回来时：补挂 + 字典版本就地改
// 0.10.4：把「写一条播放量」抽成一个函数，模型 / 字典两种形态都走这里。
static void SLProfWritePlay(id stats, long long want) {
    if (!stats || want <= 0) return;
    if ([stats isKindOfClass:[NSMutableDictionary class]]) {
        @try { [(NSMutableDictionary *)stats setObject:@(want) forKey:@"play_count"]; }
        @catch (__unused NSException *e) {}
        return;
    }
    @try { [stats setValue:@(want) forKey:@"playCount"]; }
    @catch (__unused NSException *e) {}
    @try {
        if ([stats respondsToSelector:NSSelectorFromString(@"setPlayCountStr:")])
            [stats setValue:SLProfFormatCount(want) forKey:@"playCountStr"];
    } @catch (__unused NSException *e) {}
}

// 0.10.6：记下「这条作品的播放是我们自己写进去的估算值」。
// TikHub 的真值比列表晚到，之前只认 cur<=0，估算一写上去真值就再也盖不动了。
static NSMutableDictionary *sSLPlayOurs = nil;
static long long SLProfPlayOursValue(NSString *aid) {
    if (!aid.length) return 0;
    NSNumber *v = sSLPlayOurs[aid];
    return v ? v.longLongValue : 0;
}
static BOOL SLProfPlayIsOurs(NSString *aid, long long cur) {
    long long mine = SLProfPlayOursValue(aid);
    return mine > 0 && cur == mine;
}
static void SLProfPlayMarkOurs(NSString *aid, long long v) {
    if (!aid.length || v <= 0) return;
    if (!sSLPlayOurs) sSLPlayOurs = [NSMutableDictionary dictionary];
    if (sSLPlayOurs.count > 600) [sSLPlayOurs removeAllObjects];
    sSLPlayOurs[aid] = @(v);
}

static NSString *SLProfAwemeIDOfModel(id model) {
    if (!model) return nil;
    id aid = SLProfCallObj(model, @"awemeID");
    if (![aid isKindOfClass:[NSString class]]) aid = SLProfCallObj(model, @"awemeId");
    if (![aid isKindOfClass:[NSString class]]) {
        id inner = SLProfCallObj(model, @"awemeModel");
        aid = inner ? SLProfCallObj(inner, @"awemeID") : nil;
    }
    return [aid isKindOfClass:[NSString class]] ? (NSString *)aid : nil;
}

// 格子配置时再核对一次：TikHub 的值比列表晚到，首屏没赶上，滚动重配时要补上。
static void (*o_cellConfig)(id, SEL, NSInteger, id);
static void h_cellConfig(id self, SEL _cmd, NSInteger idx, id model) {
    if (SLProfPlaySpoofOn() && [SLPlayAPI ready]) {
        NSString *aid = SLProfAwemeIDOfModel(model);
        NSNumber *real = aid ? [SLPlayAPI cachedPlayCountForAwemeID:aid] : nil;
        if (real) {
            id stats = SLProfCallObj(model, @"statistics") ?: SLProfCallObj(model, @"stats");
            long long cur = SLProfStatsNum(stats, @"playCount");
            if (cur <= 0) cur = SLProfStatsNum(stats, @"play_count");
            if (real.longLongValue > 0 && cur != real.longLongValue &&
                (cur <= 0 || SLProfPlayIsOurs(aid, cur))) {
                SLProfWritePlay(stats, real.longLongValue);
                SLProfPlayMarkOurs(aid, real.longLongValue);
            }
        }
    }
    if (o_cellConfig) o_cellConfig(self, _cmd, idx, model);
}

static void SLProfSpoofPlayInList(id ds) {
    if (![ds isKindOfClass:[NSArray class]]) return;
    NSArray *arr = (NSArray *)ds;
    if (!arr.count) return;
    // 0.9.14：上限从 60 放到 300 —— 翻到第二页以后的作品也要写，不能只照顾首屏
    NSUInteger n = MIN(arr.count, (NSUInteger)300);
    NSMutableArray *needIDs = [NSMutableArray array];
    for (NSUInteger i = 0; i < n; i++) {
        id item = arr[i];
        id stats = SLProfCallObj(item, @"statistics");
        if (!stats) stats = SLProfCallObj(item, @"stats");
        if (!stats) continue;
        NSString *aid = SLProfAwemeIDOfModel(item);
        // 把「这条统计属于哪条作品」记下来：点赞为 0 时按 awemeID 散列，数字才稳定
        if (aid.length) {
            objc_setAssociatedObject(stats, &kSLStatsAwemeKey, aid, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [needIDs addObject:aid];
        }
        SLProfHookStatsPlayObject(stats);
        if (!SLProfPlaySpoofOn()) continue;

        NSNumber *real = aid.length ? [SLPlayAPI cachedPlayCountForAwemeID:aid] : nil;
        if ([stats isKindOfClass:[NSMutableDictionary class]]) {
            long long cur = SLProfStatsNum(stats, @"play_count");
            long long want = real ? real.longLongValue : SLProfFakePlayFor(stats, cur);
            BOOL ours = SLProfPlayIsOurs(aid, cur);
            if (want > cur || (ours && want != cur)) {
                SLProfWritePlay(stats, want);
                SLProfPlayMarkOurs(aid, want);
            }
        } else {
            // 模型版本：光挂 getter 不够 —— 39.9.0 的封面不读 playCount，读的是解析时就
            // 算好的那份。这里直接把值写进对象，cell 配的时候就是新数字了。
            long long cur = SLProfStatsNum(stats, @"playCount");
            if (cur <= 0) cur = SLProfStatsNum(stats, @"play_count");
            long long realPlay = real ? real.longLongValue : 0;
            BOOL shouldWrite = (cur <= 0);
            // 估算已经写上去时，TikHub 的真值要能覆盖一次
            if (realPlay > 0 && cur > 0 && realPlay != cur && SLProfPlayIsOurs(aid, cur)) shouldWrite = YES;
            if (shouldWrite) {
                long long want = realPlay > 0 ? realPlay : SLProfFakePlayFor(stats, cur);
                SLProfWritePlay(stats, want);
                SLProfPlayMarkOurs(aid, want);
                static int sWriteN = 0;
                if (sWriteN < 8) {
                    sWriteN++;
                    long long after = SLProfStatsNum(stats, @"playCount");
                    SLLog(@"PLAY| 已把播放写成 %lld（%@ · 读回 %lld）",
                          want, realPlay > 0 ? @"TikHub 真值" : @"点赞估算", after);
                }
            }
        }
    }
    // 有开关、有 Key 才发请求；缺一条链接直接跳过，估算值照用
    if (needIDs.count) [SLPlayAPI prefetchForAwemeIDs:needIDs];
    if (!sPlayHookedLogged) {
        sPlayHookedLogged = YES;
        id item = arr.firstObject;
        id stats = SLProfCallObj(item, @"statistics") ?: SLProfCallObj(item, @"stats");
        SLLog(@"PLAY| 统计对象是 %@ · 已挂 %d 个类 · 首条播放 %@",
              stats ? NSStringFromClass([stats class]) : @"nil", sPlayOrigN,
              SLProfObjText(SLProfCallObj(stats, @"playCount")) ?: @"nil");
    }
}

// 巡检最后一道兜底：把「画成真实值」的那几个统计标签换回预设值。
// 只在记录还新鲜（5 秒内）时跑，换完就把记录删掉，不会每拍扫一遍视图树。
// 这个 label 是不是长在 header 的统计区里（只在那儿动手，别碰整页）
static BOOL SLProfInStatContainer(UIView *v, UIView *root) {
    for (UIView *p = v; p && p != root; p = p.superview) {
        NSString *cn = NSStringFromClass([p class]);
        if ([cn containsString:@"Statistic"] || [cn containsString:@"StatItem"] ||
            [cn containsString:@"Header"]) return YES;
    }
    return NO;
}

static void SLProfFixStatLabels(void) {
    if (!sSLStatWritten.count) return;
    if (!SLProfileEnabled() || !sSLCurAcct.length) return;
    if (SLProfPageKind() != 1 && !sSLProfOnMePage) return;

    // tag → 预设键。praise / stat.praise 是同一件事的两条链路，都要收
    NSArray *pairs = @[@[@"praise", SLProfKeyLike], @[@"stat.praise", SLProfKeyLike],
                       @[@"fans", SLProfKeyFollower], @[@"stat.fans", SLProfKeyFollower],
                       @[@"follow", SLProfKeyFollowing], @[@"stat.follow", SLProfKeyFollowing],
                       @[@"friend", SLProfKeyFriend], @[@"stat.friend", SLProfKeyFriend]];
    NSMutableDictionary *map = [NSMutableDictionary dictionary];   // 旧伪装文本 → 现在该显示的
    NSMutableSet *dupe = [NSMutableSet set];
    for (NSArray *p in pairs) {
        NSArray *olds = sSLStatWritten[p[0]];
        if (![olds isKindOfClass:[NSArray class]] || !olds.count) continue;
        long long n = 0;
        if (!SLProfNumber(p[1], &n) || n <= 0) continue;
        NSString *fake = SLProfFormatCount(n);
        if (!fake.length) continue;
        for (NSString *old in olds) {
            if (![old isKindOfClass:[NSString class]] || !old.length) continue;
            if ([old isEqualToString:fake]) continue;
            if (map[old]) { [dupe addObject:old]; continue; }   // 两个字段写过同一个字，分不清
            map[old] = fake;
        }
    }
    for (NSString *x in dupe) [map removeObjectForKey:x];
    if (!map.count) return;

    UIViewController *top = SLProfTopVC();
    if (!top.isViewLoaded) return;
    int changed = 0;
    NSMutableArray *stack = [NSMutableArray arrayWithObject:top.view];
    int guard = 0;
    while (stack.count && guard++ < 1500) {
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        // 只动 header 统计区里的 label，别的地方一个字都不碰
        if ([v isKindOfClass:[UILabel class]] && SLProfInStatContainer(v, top.view)) {
            UILabel *lb = (UILabel *)v;
            NSString *tx = lb.text.length ? lb.text : lb.attributedText.string;
            NSString *w = tx.length ? map[tx] : nil;
            if (w.length && ![tx isEqualToString:w]) { lb.text = w; changed++; }
        }
        [stack addObjectsFromArray:v.subviews];
    }
    if (changed) SLLog(@"PROF| 把 %d 处旧伪装数字换成当前预设值", changed);
}

#pragma mark - 账号切换面板里的昵称
//
// 面板里同时渲染好几个号，每个号各自的 cell 有可能不是 AWEUserModel。
// 只在「这个 uid 不是当前登录号、而且它名下真的存过昵称预设」时才换，别人一律原样。

// 面板上每个号要显示的字段：0 昵称、1 头像、2 粉丝、3 获赞、4 作品、5 关注
//
// 0.9.14 只挂了 nickname —— 用户反馈「账号管理只有名字是伪装的，头像、粉丝还是真的」。
// 与其一个个猜字段名，不如把白名单类上「长得像这几样东西」的无参 getter 全接过来。
// 只接**返回对象**的（'@'）：返回整数的 getter 用 id 签名顶上去会写坏寄存器（ABI 不同）。
typedef struct { Class cls; SEL sel; IMP imp; int kind; } SLAcctHookOrig;
static SLAcctHookOrig sAcctHookOrig[192];
static int sAcctHookN = 0;

// 面板上见到的「uid → 真名」。面板的 cell 有可能不走任何 getter 而是自己缓存文本，
// 所以这里顺手把每个号的真名记下来，SLProfFixPanelTree 拿它做「真名 → 预设名」的替换表。
static NSMutableDictionary *sSLPanelReal = nil;
static int sSLPanelDumpN = 0;

static void SLProfRememberRealName(NSString *uid, NSString *name) {
    if (!uid.length || !name.length) return;
    if (!sSLPanelReal) sSLPanelReal = [NSMutableDictionary dictionary];
    if (sSLPanelReal.count > 40) [sSLPanelReal removeAllObjects];
    sSLPanelReal[uid] = name;
    SLProfRememberRealNick(uid, name);        // 顺手落盘，下次开局也能用
}

static int SLProfAcctFieldKind(const char *sn) {
    if (!sn || !*sn) return -1;
    char low[160];
    size_t k = 0;
    for (size_t i = 0; sn[i] && k < sizeof(low) - 1; i++) {
        char c = sn[i];
        low[k++] = (c >= 'A' && c <= 'Z') ? (char)(c + 32) : c;   // 不用 tolower，少一个头文件依赖
    }
    low[k] = '\0';
    if (strchr(low, ':')) return -1;              // 带参数的不碰
    if (strstr(low, "nickname") || strstr(low, "displayname") || strstr(low, "showname") ||
        strstr(low, "accountname") || strstr(low, "username") || strstr(low, "nick_name") ||
        strstr(low, "nicknamefor") || strstr(low, "nametoshow")) return 0;
    if (strstr(low, "follower") || strstr(low, "fans") || strstr(low, "subscriber")) return 2;
    if (strstr(low, "praise") || strstr(low, "digg") || strstr(low, "totallike") ||
        strstr(low, "likecount") || strstr(low, "like_count")) return 3;
    if (strstr(low, "aweme") || strstr(low, "workscount") || strstr(low, "videocount")) return 4;
    if (strstr(low, "following") || strstr(low, "followcount")) return 5;
    // 头像放最后判：avatarURL / avatarThumb / headImage… 都归它
    if (strstr(low, "avatar") || strstr(low, "headimg") || strstr(low, "headimage") ||
        strstr(low, "headurl") || strstr(low, "portrait")) return 1;
    return -1;
}

// 原来那个实现：按「类 + selector」查。同一类挂了好几个 getter 时，
// 0.9.14 那种「只按类查」会把 A 的实现拿去顶 B，等于给页面喂了个错值。
static IMP SLProfAcctOrigIMP(id self, SEL _cmd) {
    for (Class c = object_getClass(self); c; c = class_getSuperclass(c)) {
        for (int i = 0; i < sAcctHookN; i++) {
            if (sAcctHookOrig[i].cls == c && sel_isEqual(sAcctHookOrig[i].sel, _cmd))
                return sAcctHookOrig[i].imp;
        }
    }
    return NULL;
}

static int SLProfAcctKindOf(SEL _cmd) {
    for (int i = 0; i < sAcctHookN; i++)
        if (sel_isEqual(sAcctHookOrig[i].sel, _cmd)) return sAcctHookOrig[i].kind;
    return -1;
}

static id h_acctField(id self, SEL _cmd) {
    IMP o = SLProfAcctOrigIMP(self, _cmd);
    id v = o ? ((id (*)(id, SEL))o)(self, _cmd) : nil;
    // 总开关关掉之后这里一个字都不能改。面板缓存经常在切号那一瞬还是「在面板里」，
    // 新切过来的号就会被按预设改写 —— 用户「关掉伪装后名字头像简介还有残留」就是漏了这条。
    if (!SLProfileEnabled()) return v;
    if (!SLProfInAccountPanel()) return v;
    NSString *uid = SLProfModelUID(self);
    if (!uid.length) return v;

    int kind = SLProfAcctKindOf(_cmd);
    if (kind == 0) {
        if (![v isKindOfClass:[NSString class]] || ![(NSString *)v length]) return v;
        NSString *n = SLProfStrForUID(SLProfKeyNickname, uid);
        // 已经是伪装名了就别再记成「真名」—— 否则真名表会被自己污染，
        // 下一轮改名就成了「余小姐 → 余小姐」，再也还原不回真名。
        if (n.length && [n isEqualToString:v]) return v;
        SLProfRememberRealName(uid, v);       // 真名（哪怕这个号没预设，兜底改名也能用）
        if (!n.length) return v;
        static int sLoggedN = 0;
        if (sLoggedN < 6) {
            sLoggedN++;
            SLLog(@"PROF| 账号面板里的号（%@）「%@」→「%@」", uid, v, n);
        }
        return n;
    }
    if (kind == 1) {
        NSString *url = SLProfStrForUID(SLProfKeyAvatar, uid);
        if (!url.length) return v;
        // 面板有的字段直接是 URL 字符串 / NSURL，不要一律要求 AWEURLModel
        if ([v isKindOfClass:[NSString class]]) return url;
        if ([v isKindOfClass:[NSURL class]]) return [NSURL URLWithString:url];
        Class uc = objc_getClass("AWEURLModel");
        // 必须原本就是一张图（v 是 AWEURLModel）：名字里带 avatar 但返回数组/dict 的
        // getter 我们不能塞个 URLModel 回去，那样的返回值调用方一用就崩。
        if (!uc || !v || ![v isKindOfClass:uc]) return v;
        static NSMutableDictionary *cache = nil;
        if (!cache) cache = [NSMutableDictionary dictionary];
        NSString *ck = [NSString stringWithFormat:@"%@|%@", uid, url];
        id m = cache[ck];
        if (!m) {
            m = SLProfURLModelFrom(url);
            if (m) cache[ck] = m;
        }
        if (!m) return v;
        static int sAvN = 0;
        if (sAvN < 4) { sAvN++; SLLog(@"PANEL| 账号面板里的号（%@）头像换成预设那张", uid); }
        return m;
    }
    // 2~5：粉丝 / 获赞 / 作品 / 关注
    NSString *key = (kind == 2) ? SLProfKeyFollower :
                    (kind == 3) ? SLProfKeyLike :
                    (kind == 4) ? SLProfKeyAweme : SLProfKeyFollowing;
    long long n = 0;
    if (!SLProfNumberFromValue(SLProfStrForUID(key, uid), &n)) return v;
    if ([v isKindOfClass:[NSNumber class]]) return @(n);
    if ([v isKindOfClass:[NSString class]]) return SLProfCountWithSuffix(v, n);
    return v;
}

// 面板上的粉丝 / 获赞很多是「返回整数」的 getter（fansCount / followerCount / awemeCount），
// 0.9.15 只接了返回对象的，所以数字一直没变。按返回类型分别顶上去：
// 类型对不上会写坏寄存器，所以每种类型单独一个函数。
static long long SLProfAcctNumFor(id self, SEL _cmd, long long v) {
    if (!SLProfileEnabled()) return v;
    if (!SLProfInAccountPanel()) return v;
    int kind = SLProfAcctKindOf(_cmd);
    if (kind < 2) return v;
    NSString *uid = SLProfModelUID(self);
    if (!uid.length) return v;
    NSString *key = (kind == 2) ? SLProfKeyFollower :
                    (kind == 3) ? SLProfKeyLike :
                    (kind == 4) ? SLProfKeyAweme : SLProfKeyFollowing;
    long long n = 0;
    if (!SLProfNumberFromValue(SLProfStrForUID(key, uid), &n)) return v;
    return n;
}

static long long h_acct_i64(id self, SEL _cmd) {
    IMP o = SLProfAcctOrigIMP(self, _cmd);
    long long v = o ? ((long long (*)(id, SEL))o)(self, _cmd) : 0;
    return SLProfAcctNumFor(self, _cmd, v);
}
static int h_acct_i32(id self, SEL _cmd) {
    IMP o = SLProfAcctOrigIMP(self, _cmd);
    int v = o ? ((int (*)(id, SEL))o)(self, _cmd) : 0;
    return (int)SLProfAcctNumFor(self, _cmd, (long long)v);
}
static unsigned long long h_acct_u64(id self, SEL _cmd) {
    IMP o = SLProfAcctOrigIMP(self, _cmd);
    unsigned long long v = o ? ((unsigned long long (*)(id, SEL))o)(self, _cmd) : 0;
    return (unsigned long long)SLProfAcctNumFor(self, _cmd, (long long)v);
}
static unsigned int h_acct_u32(id self, SEL _cmd) {
    IMP o = SLProfAcctOrigIMP(self, _cmd);
    unsigned int v = o ? ((unsigned int (*)(id, SEL))o)(self, _cmd) : 0;
    return (unsigned int)SLProfAcctNumFor(self, _cmd, (long long)v);
}
static double h_acct_f64(id self, SEL _cmd) {
    IMP o = SLProfAcctOrigIMP(self, _cmd);
    double v = o ? ((double (*)(id, SEL))o)(self, _cmd) : 0;
    return (double)SLProfAcctNumFor(self, _cmd, (long long)v);
}

// 一个类上所有「像昵称 / 头像 / 数字」的无参 getter 全挂上。
// 面板的 cell 不一定是读 -nickname：可能是 accountNickname / avatarThumb / followerCount…
static void SLProfHookAcctFields(Class cls) {
    if (!cls) return;
    unsigned int mn = 0;
    Method *ms = class_copyMethodList(cls, &mn);
    if (!ms) return;
    int added = 0;
    for (unsigned int i = 0; i < mn && sAcctHookN < 192; i++) {
        SEL sel = method_getName(ms[i]);
        const char *sn = sel_getName(sel);
        if (method_getNumberOfArguments(ms[i]) != 2) continue;
        char *ret = method_copyReturnType(ms[i]);
        char c = ret ? ret[0] : 0;
        if (ret) free(ret);

        IMP newIMP = NULL;
        int kind = SLProfAcctFieldKind(sn);      // 0 名字 / 1 头像 / 2~5 数字
        if (c == '@') {
            if (kind < 0) continue;
            newIMP = (IMP)h_acctField;
        } else {
            // 只碰数字型；布尔（isFollowing / hasXXX）绝对不能改，否则会把按钮/开关烧掉
            if (c == 'B' || c == 'c' || c == 'v' || c == '*') continue;
            if (strncmp(sn, "is", 2) == 0 || strncmp(sn, "has", 3) == 0 ||
                strncmp(sn, "can", 3) == 0 || strncmp(sn, "should", 6) == 0) continue;
            if (kind < 2) continue;
            if (c == 'q' || c == 'l')      newIMP = (IMP)h_acct_i64;
            else if (c == 'i')             newIMP = (IMP)h_acct_i32;
            else if (c == 'Q' || c == 'L') newIMP = (IMP)h_acct_u64;
            else if (c == 'I')             newIMP = (IMP)h_acct_u32;
            else if (c == 'd' || c == 'f') newIMP = (IMP)h_acct_f64;
            if (!newIMP) continue;
        }

        IMP imp = method_getImplementation(ms[i]);
        if (imp == newIMP) continue;
        BOOL dup = NO;
        for (int j = 0; j < sAcctHookN; j++)
            if (sAcctHookOrig[j].cls == cls && sel_isEqual(sAcctHookOrig[j].sel, sel)) { dup = YES; break; }
        if (dup) continue;
        sAcctHookOrig[sAcctHookN].cls = cls;
        sAcctHookOrig[sAcctHookN].sel = sel;
        sAcctHookOrig[sAcctHookN].imp = imp;
        sAcctHookOrig[sAcctHookN].kind = kind;
        sAcctHookN++;
        method_setImplementation(ms[i], newIMP);
        added++;
    }
    free(ms);
    if (added) SLLog(@"PROF| 账号面板：%@ 挂了 %d 个字段 getter（名字 / 头像 / 数字）",
                     NSStringFromClass(cls), added);
}

// getter 之外再兜两层。
//
// 0.9.13 建好了「真名 → 预设名」的表，日志里也确实打出来了，可界面一个字没变。
// 原因很简单：39.9.0 的切换面板把内容放在**另一个 window** 里（半屏浮层自己的窗口），
// 我们只扫了 top.view，所以一个标签都没碰到。
// 现在把所有可见窗口都扫一遍；真名从「落盘的每个号的真名」里取，不再只认识当前这个号。

static NSMutableArray *sSLPanelTexts = nil;   // 诊断用：本轮扫到的标签文本

static void SLProfPanelMapAdd(NSMutableDictionary *map, NSString *real, NSString *fake) {
    if (!real.length || !fake.length || real.length > 30) return;
    if ([real isEqualToString:fake]) return;
    // 面板上的固定文案（万一真名取错，就会把「编辑主页」改成昵称，肉眼一看就是坏了）
    static NSArray *bad = nil;
    if (!bad) bad = @[@"编辑主页", @"创建 AI 形象", @"创建AI形象", @"全部", @"作品",
                      @"私密", @"喜欢", @"收藏", @"切换账号", @"添加账号"];
    for (NSString *b in bad) if ([real isEqualToString:b]) return;
    map[real] = fake;
}

// 真名 → 预设名
static NSDictionary *SLProfPanelNameMap(void) {
    static NSDictionary *sCached = nil;
    static NSTimeInterval sUntil = 0;
    NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
    if (sCached && now < sUntil) return sCached;
    sUntil = now + 3.0;
    NSMutableDictionary *map = [NSMutableDictionary dictionary];
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];

    // ① 落盘的真名（每个号登录时都记过一次，最全）
    NSString *prefix = [SLProfKeyRealNick stringByAppendingString:@"."];
    for (NSString *k in [d dictionaryRepresentation]) {
        if (![k isKindOfClass:[NSString class]] || ![k hasPrefix:prefix]) continue;
        if (k.length <= prefix.length) continue;
        NSString *uid = [k substringFromIndex:prefix.length];
        id r = [d objectForKey:k];
        if (![r isKindOfClass:[NSString class]]) continue;
        SLProfPanelMapAdd(map, r, SLProfStrForUID(SLProfKeyNickname, uid));
    }
    // ② 快照库（点开过的人）
    NSDictionary *store = SLCapStore();
    for (NSString *u in store) {
        id dd = store[u];
        if (![dd isKindOfClass:[NSDictionary class]]) continue;
        id nv = dd[@"nickname"];
        if (![nv isKindOfClass:[NSString class]]) continue;
        SLProfPanelMapAdd(map, nv, SLProfStrForUID(SLProfKeyNickname, u));
    }
    // ③ 手里留着的对方真实 model
    for (NSString *u in [sSLFakeUsers allKeys]) {
        id nv = SLProfCallObj(sSLFakeUsers[u], @"nickname");
        if (![nv isKindOfClass:[NSString class]]) continue;
        SLProfPanelMapAdd(map, nv, SLProfStrForUID(SLProfKeyNickname, u));
    }
    // ④ 面板上刚抓到的真名（最准，最后写覆盖前面）
    for (NSString *u in [sSLPanelReal allKeys]) {
        SLProfPanelMapAdd(map, sSLPanelReal[u], SLProfStrForUID(SLProfKeyNickname, u));
    }
    // ⑤ 当前登录号
    SLProfPanelMapAdd(map, sSLMyRealNick, SLProfStr(SLProfKeyNickname));

    if (sSLPanelDumpN < 2) {
        sSLPanelDumpN++;
        SLLog(@"PANEL| 改名表 %lu 条：%@", (unsigned long)map.count,
              map.count ? [[map allKeys] componentsJoinedByString:@" / "] : @"（空）");
    }
    sCached = [map copy];
    return sCached;
}

// 往上找 cell，再从 cell 上读出这个号是谁。认不出就返回 nil（那就只靠改名表）。
static NSString *SLProfPanelCellUID(UIView *v) {
    for (UIView *p = v; p; p = p.superview) {
        NSString *cn = NSStringFromClass([p class]);
        if (![cn containsString:@"Cell"]) continue;
        for (NSString *k in @[@"viewModel", @"model", @"accountModel", @"account",
                              @"userModel", @"item", @"data", @"info"]) {
            @try {
                id m = [p valueForKey:k];
                if (!m || [m isKindOfClass:[NSString class]]) continue;
                NSString *u = SLProfModelUID(m);
                if (u.length) return u;
            } @catch (__unused NSException *e) {}
        }
        unsigned int n = 0;
        Ivar *ivs = class_copyIvarList([p class], &n);
        NSString *hit = nil;
        for (unsigned int i = 0; ivs && i < n; i++) {
            const char *tn = ivar_getTypeEncoding(ivs[i]);
            if (!tn || tn[0] != '@') continue;
            @try {
                id o = object_getIvar(p, ivs[i]);
                NSString *u = SLProfModelUID(o);
                if (u.length) { hit = u; break; }
            } @catch (__unused NSException *e) {}
        }
        if (ivs) free(ivs);
        if (hit.length) return hit;
        return nil;
    }
    return nil;
}

// 面板上的头像大多不是从 model 的 avatarXXX 取的 —— cell 自己摆一个 UIImageView，
// 让图片库按 URL 去下载。所以只截 getter 在面板里永远看不到效果（用户：「只有名字被伪装」）。
// 这里按「cell 上的 uid → 预设头像 URL」直接把图贴上去；图片有内存缓存，第二次开面板是瞬间的。
static char kSLPanelAvatarKey = 0;
static char kSLPanelAvatarImgKey = 0;    // 已经贴上去的那张图（校验用）
static char kSLPanelNumKey = 0;

// cell 上那个「号」的对象。SLProfPanelCellUID 只拿 uid，这里要拿 model 本身：
// 面板上的粉丝 / 获赞很多时候是 label 直接拼的文本（"1.2万粉丝"），getter 那层拦不住，
// 只能回过头去问 model 真值是多少，再按文本换。
static id SLProfPanelCellModel(UIView *v) {
    for (UIView *p = v; p; p = p.superview) {
        NSString *cn = NSStringFromClass([p class]);
        if (![cn containsString:@"Cell"]) continue;
        for (NSString *k in @[@"viewModel", @"model", @"accountModel", @"account",
                              @"userModel", @"item", @"data", @"info"]) {
            @try {
                id m = [p valueForKey:k];
                if (!m || [m isKindOfClass:[NSString class]]) continue;
                if (SLProfModelUID(m).length) return m;
            } @catch (__unused NSException *e) {}
        }
        unsigned int n = 0;
        Ivar *ivs = class_copyIvarList([p class], &n);
        id hit = nil;
        for (unsigned int i = 0; ivs && i < n; i++) {
            const char *tn = ivar_getTypeEncoding(ivs[i]);
            if (!tn || tn[0] != '@') continue;
            @try {
                id o = object_getIvar(p, ivs[i]);
                if (o && SLProfModelUID(o).length) { hit = o; break; }
            } @catch (__unused NSException *e) {}
        }
        if (ivs) free(ivs);
        return hit;
    }
    return nil;
}

// 读面板 cell 上那个号的**真实**数字。
// 这些 getter 可能已经被我们 hook 过（白名单类），直接调拿到的是预设值 ——
// 那就成了「自己和自己比」，一个都改不动。所以先找回原始 IMP 再调。
static long long SLProfPanelRawNum(id model, NSString *selName) {
    SEL sel = NSSelectorFromString(selName);
    if (!model || !sel || ![model respondsToSelector:sel]) return 0;
    Method m = class_getInstanceMethod(object_getClass(model), sel);
    if (!m) return 0;
    IMP imp = SLProfAcctOrigIMP(model, sel);
    if (!imp) imp = method_getImplementation(m);
    char *ret = method_copyReturnType(m);
    char c = ret ? ret[0] : 0;
    if (ret) free(ret);
    if (c == '@') {
        id v = ((id (*)(id, SEL))imp)(model, sel);
        if (![v isKindOfClass:[NSString class]] && ![v isKindOfClass:[NSNumber class]]) return 0;
        long long n = 0;
        return SLProfNumberFromValue([v description], &n) ? n : 0;
    }
    if (c == 'q' || c == 'l') return ((long long (*)(id, SEL))imp)(model, sel);
    if (c == 'i')             return (long long)((int (*)(id, SEL))imp)(model, sel);
    if (c == 'Q' || c == 'L') return (long long)((unsigned long long (*)(id, SEL))imp)(model, sel);
    if (c == 'I')             return (long long)((unsigned int (*)(id, SEL))imp)(model, sel);
    if (c == 'd' || c == 'f') return (long long)((double (*)(id, SEL))imp)(model, sel);
    return 0;
}

// 面板上的粉丝 / 获赞：按「真值文本 → 预设文本」改 label。
// 只认「文本正好等于真值」或「真值 + 粉丝/获赞…」，不会把别的字改掉。
// 面板上这个号填的预设数字（0 = 没填）
static long long SLProfPanelWantNum(NSString *key, NSString *uid) {
    long long n = 0;
    if (!SLProfNumberFromValue(SLProfStrForUID(key, uid), &n)) return 0;
    return n > 0 ? n : 0;
}

// 按面板原来的写法排版：原来是 "15.9w" 就还写 w，原来是 "1.2万" 就还写 万
static NSString *SLProfPanelFormatLike(NSString *token, long long n) {
    if (n >= 100000000) return [NSString stringWithFormat:@"%.1f亿", n / 100000000.0];
    if (n >= 10000) {
        BOOL useW = ([token rangeOfString:@"w"].location != NSNotFound ||
                     [token rangeOfString:@"W"].location != NSNotFound);
        if (useW) return [NSString stringWithFormat:@"%.1fw", n / 10000.0];
        return [NSString stringWithFormat:@"%.1f万", n / 10000.0];
    }
    return [NSString stringWithFormat:@"%lld", n];
}

// "4217 粉丝" / "15.9w 粉丝" / "1.3亿获赞" → 换成这个号的预设数字，后缀和空格原样保留。
//
// 面板那行数字是 cell 自己拼的文本（日志里的 "4217 粉丝"），光挂 model getter
// 拦不住 —— 有的行走的根本不是我们挂了钩子的那个 model。但「粉丝 / 获赞 / 关注 / 作品」
// 这几个字是稳的：认到后缀就知道该用哪一份预设，**不需要知道真值是多少**。
static NSString *SLProfPanelCountLine(NSString *tx, NSString *uid) {
    if (!tx.length || !uid.length) return nil;
    static NSArray *sufs = nil;
    if (!sufs) sufs = @[@"粉丝", @"获赞", @"关注", @"作品"];
    for (NSString *suf in sufs) {
        if (![tx hasSuffix:suf]) continue;
        NSString *head = [tx substringToIndex:tx.length - suf.length];
        NSString *trim = [head stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (!trim.length) continue;
        // 前缀必须整段都是数字（允许 12.5 / 万 / 亿 / w），否则是别的文案，别动
        NSCharacterSet *ok = [NSCharacterSet characterSetWithCharactersInString:@"0123456789.万亿wW"];
        if ([[trim stringByTrimmingCharactersInSet:ok] length]) continue;
        NSString *key = [suf isEqualToString:@"粉丝"] ? SLProfKeyFollower :
                        [suf isEqualToString:@"获赞"] ? SLProfKeyLike :
                        [suf isEqualToString:@"关注"] ? SLProfKeyFollowing : SLProfKeyAweme;
        long long n = SLProfPanelWantNum(key, uid);
        if (n <= 0) continue;
        NSString *fake = SLProfPanelFormatLike(trim, n);
        if (!fake.length || [fake isEqualToString:trim]) return nil;   // 已经是预设值
        NSUInteger spaces = head.length - trim.length;                 // 原来的那个空格留着
        NSMutableString *gap = [NSMutableString string];
        for (NSUInteger i = 0; i < spaces; i++) [gap appendString:@" "];
        return [NSString stringWithFormat:@"%@%@%@", fake, gap, suf];
    }
    return nil;
}

// 面板上的粉丝 / 获赞：两层替换
//   ① 带后缀的（"4217 粉丝"）→ 按后缀直接换，最稳
//   ② 纯数字的 → 用这个 cell 上那个 model 的真值文本反查（同一个 cell 里的数字都归这个号，
//      所以这张表只在本 cell 内生效，不会串到别人身上）
static void SLProfPanelFixNumbers(UIView *cell, NSString *uid) {
    if (!cell || !uid.length) return;
    id model = SLProfPanelCellModel(cell);

    NSMutableDictionary *map = [NSMutableDictionary dictionary];
    if (model) {
        NSArray *specs = @[
            @[SLProfKeyFollower,  @[@"followerCount", @"followerCountStr", @"fansCount",
                                    @"fansCountStr", @"followerCountString", @"fansCountString"]],
            @[SLProfKeyLike,      @[@"favoritingCount", @"favoritingCountStr", @"totalFavorited",
                                    @"totalFavoriteCount", @"totalFavoriteStr",
                                    @"praiseCount", @"diggCount"]],
            @[SLProfKeyAweme,     @[@"awemeCount", @"awemeCountStr"]],
            @[SLProfKeyFollowing, @[@"followingCount", @"followingCountStr"]],
        ];
        NSMutableArray *cands = [NSMutableArray array];      // @[ 真值文本, 预设文本 ]
        for (NSArray *sp in specs) {
            long long fake = SLProfPanelWantNum(sp[0], uid);
            if (fake <= 0) continue;
            NSString *fakeText = SLProfFormatCount(fake);
            for (NSString *g in sp[1]) {
                long long real = SLProfPanelRawNum(model, g);
                if (real <= 0) continue;
                NSString *realText = SLProfFormatCount(real);
                if (!realText.length || [realText isEqualToString:fakeText]) continue;
                [cands addObject:@[realText, fakeText]];
                NSString *plain = [NSString stringWithFormat:@"%lld", real];
                if (![plain isEqualToString:realText]) [cands addObject:@[plain, fakeText]];
            }
        }
        NSMutableSet *dupe = [NSMutableSet set];
        for (NSArray *c in cands) if (map[c[0]]) [dupe addObject:c[0]];
        for (NSArray *c in cands) map[c[0]] = c[1];
        for (NSString *d in dupe) [map removeObjectForKey:d];
    }

    int changed = 0;
    NSMutableArray *stack = [NSMutableArray arrayWithObject:cell];
    int guard = 0;
    while (stack.count && guard++ < 500) {
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        if ([v isKindOfClass:[UILabel class]]) {
            UILabel *lb = (UILabel *)v;
            NSString *tx = lb.text.length ? lb.text : lb.attributedText.string;
            if (tx.length) {
                NSString *line = SLProfPanelCountLine(tx, uid);
                if (line.length && ![line isEqualToString:tx]) { lb.text = line; changed++; tx = line; }
                NSString *w = map.count ? map[tx] : nil;
                if (!w.length && tx.length) {
                    for (NSString *suf in @[@"粉丝", @"获赞", @"关注", @"作品"]) {
                        if (![tx hasSuffix:suf]) continue;
                        NSString *head = [tx substringToIndex:tx.length - suf.length];
                        if (map[head]) { w = [map[head] stringByAppendingString:suf]; break; }
                    }
                }
                if (w.length && ![tx isEqualToString:w]) { lb.text = w; changed++; }
            }
        }
        [stack addObjectsFromArray:v.subviews];
    }
    if (changed) {
        NSString *done = objc_getAssociatedObject(cell, &kSLPanelNumKey);
        if (![done isEqualToString:uid]) {
            objc_setAssociatedObject(cell, &kSLPanelNumKey, uid, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            static int sNumN = 0;
            if (sNumN < 8) { sNumN++; SLLog(@"PANEL| 按 cell 上的号（%@）改了 %d 处数字", uid, changed); }
        }
    }
}

// 面板旁边露着「我」页：它的 header cell 也会被扫到（日志里的 AWEProfileHeader*Cell）。
// 在那种 cell 上用「cell 上的 uid + 真值文本」改字，就会把粉丝数写到获赞上 —— 一律不碰。
static BOOL SLProfPanelIsMyPageCell(UIView *v) {
    NSString *cn = NSStringFromClass([v class]);
    if (!cn.length) return NO;
    return [cn containsString:@"AWEProfileHeader"] || [cn containsString:@"AWEUserProfile"] ||
           [cn containsString:@"AWEProfileTab"] || [cn containsString:@"AWEProfileBanner"];
}

static int sSLPanelCellDumpN = 0;

static BOOL SLProfPanelSquareish(UIView *v, UIView *cell, CGFloat *outW) {
    // 0.9.17：面板头像不一定是 UIImageView —— 39.9.0 有的版本直接往 layer.contents
    // 塞图，有的套了一层容器。原来死认 UIImageView + 26~120 方图，
    // 结果一颗都没命中（日志里从头到尾没有「头像按 URL 贴好了」）。
    BOOL isIV = [v isKindOfClass:[UIImageView class]];
    BOOL hasImg = (v.layer.contents != NULL);
    if (!isIV && !hasImg) return NO;
    if (v.isHidden || v.alpha < 0.05) return NO;
    CGRect r = [v convertRect:v.bounds toView:cell];
    CGFloat w = r.size.width, h = r.size.height;
    if (w < 20.0 || w > 170.0 || h < 20.0 || h > 190.0) return NO;
    CGFloat diff = (w > h) ? (w - h) : (h - w);
    if (diff > 14.0) return NO;                                  // 近方形就行
    if (CGRectGetMinX(r) > CGRectGetWidth(cell.bounds) * 0.60) return NO;   // 头像都在左边
    if (outW) *outW = w;
    return YES;
}

static void SLProfPanelPaintAvatar(UIView *cell, NSString *uid) {
    if (!cell || !uid.length) return;
    NSString *url = SLProfStrForUID(SLProfKeyAvatar, uid);
    if (!url.length) return;

    UIView *best = nil;
    CGFloat bestW = 0;
    NSMutableArray *q = [NSMutableArray arrayWithObject:cell];
    int guard = 0;
    while (q.count && guard++ < 400) {
        UIView *v = q.firstObject;
        [q removeObjectAtIndex:0];
        CGFloat w = 0;
        // 优先 UIImageView（能直接设 image），没有才退到 layer.contents
        if (SLProfPanelSquareish(v, cell, &w)) {
            BOOL isIV = [v isKindOfClass:[UIImageView class]];
            CGFloat score = w + (isIV ? 1000.0 : 0.0);
            if (score > bestW) { bestW = score; best = v; }
        }
        for (UIView *c in v.subviews) [q addObject:c];
    }
    if (!best) {
        static int sMissN = 0;
        if (sMissN < 3) { sMissN++;
            SLLog(@"PANEL| 头像：cell 里没找到可贴的方块图（%lu 个子视图 · uid %@）",
                  (unsigned long)cell.subviews.count, uid); }
        return;
    }

    // 0.9.19：光比 URL 不够 —— cell 复用 / 重新布局时抖音会把自己那张图设回来，
    // 而 associated 还记着「贴过了」，于是到此为止、再也不贴，看起来就是「头像有时候消失」。
    // 现在还要核对当前真正显示的是不是我们那张图。
    NSString *done = objc_getAssociatedObject(best, &kSLPanelAvatarKey);
    UIImage *painted = objc_getAssociatedObject(best, &kSLPanelAvatarImgKey);
    if ([done isEqualToString:url] && [painted isKindOfClass:[UIImage class]]) {
        BOOL stillMine = NO;
        if ([best isKindOfClass:[UIImageView class]]) {
            stillMine = ([(UIImageView *)best image] == painted);
        } else {
            stillMine = (best.layer.contents == (__bridge id)painted.CGImage);
        }
        if (stillMine) return;                       // 这张确实还是预设图，不用再贴
    }
    objc_setAssociatedObject(best, &kSLPanelAvatarKey, url, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    __weak UIView *wiv = best;
    NSString *want = [url copy];
    SLProfLoadImage(url, ^(UIImage *img) {
        UIView *iv = wiv;
        if (!iv || !img) return;
        NSString *now = objc_getAssociatedObject(iv, &kSLPanelAvatarKey);
        if (![now isEqualToString:want]) return;     // 这个格子已经被换成别的号了
        if ([iv isKindOfClass:[UIImageView class]]) {
            UIImageView *iiv = (UIImageView *)iv;
            iiv.image = img;
            iiv.contentMode = UIViewContentModeScaleAspectFill;
            iiv.clipsToBounds = YES;
        } else {
            iv.layer.contents = (__bridge id)img.CGImage;
            iv.layer.contentsGravity = kCAGravityResizeAspectFill;
            iv.layer.masksToBounds = YES;
        }
        // 记下「这张图是我们贴的」，下一轮拿它和当前显示的内容比对
        objc_setAssociatedObject(iv, &kSLPanelAvatarImgKey, img, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    });
    static int sAvN = 0;
    if (sAvN < 4) { sAvN++; SLLog(@"PANEL| 账号面板里的号（%@）头像按 URL 贴好了", uid); }
}

// 扫一棵树：先把「文本正好等于某个真名」的换掉；顺手把 cell 上的头像按预设贴掉。
//
// 0.9.15 这里还有一层「认不出真名就按 cell 上的 uid 猜一个像昵称的标签改」的兜底，
// 结果把「编辑主页」「创建 AI 形象」「全部」「女·26岁」全改成了昵称 —— 比不改还糟。
// 现在只剩「真名表」这一条路：真名每个号登录时都落过盘，够用了。
// 这个窗口/这棵 VC 树是不是账号面板。
// 面板有时是独立 window（windowLevel 更高），有时就是 present 在我页之上 —— 两种都认。
static BOOL SLProfVCIsPanel(UIViewController *vc, int depth) {
    if (!vc || depth > 8) return NO;
    NSString *cn = NSStringFromClass([vc class]);
    if ([cn containsString:@"QuickSwitch"] || [cn containsString:@"MultiAccount"]) return YES;
    // 这个 SDK 的 UIViewController 没暴露 children 属性（真机没问题，编译不过），
    // 走 KVC 读 childViewControllers，谁的 SDK 都不会报错。
    NSArray *kids = nil;
    @try { kids = [vc valueForKey:@"childViewControllers"]; } @catch (__unused NSException *e) {}
    if ([kids isKindOfClass:[NSArray class]]) {
        for (UIViewController *c in kids) if (SLProfVCIsPanel(c, depth + 1)) return YES;
    }
    return SLProfVCIsPanel(vc.presentedViewController, depth + 1);
}

static BOOL SLProfPanelWindowIsPanel(UIWindow *w) {
    if (!w) return NO;
    if (w.windowLevel > UIWindowLevelNormal + 0.01) return YES;      // 独立浮层窗口
    if (SLProfVCIsPanel(w.rootViewController, 0)) return YES;
    // 面板有时候是 present 在我页之上、共用主窗口。这时只有「top VC 落在的那个窗口」
    // 才算面板窗口 —— 否则背后那个我页窗口也会被当成面板，把作品封面贴成头像。
    UIViewController *top = SLProfTopVC();
    if (top && top.isViewLoaded && top.view.window == w) return SLProfVCIsPanel(top, 0);
    return NO;
}

static void SLProfFixPanelTree(UIView *root, NSDictionary *map, int *labels, int *matched,
                               BOOL isPanelWin) {
    if (!root) return;
    NSMutableArray *stack = [NSMutableArray arrayWithObject:root];
    NSMutableArray *cells = [NSMutableArray array];      // 这一棵树里认出来的 cell（改完名字再贴头像）
    int before = *matched;
    int guard = 0;
    while (stack.count && guard++ < 2000) {
        UIView *v = stack.lastObject;
        [stack removeLastObject];

        if ([v isKindOfClass:[UILabel class]]) {
            (*labels)++;
            UILabel *lb = (UILabel *)v;
            NSString *tx = lb.text.length ? lb.text : lb.attributedText.string;
            if (tx.length && sSLPanelTexts.count < 14) [sSLPanelTexts addObject:tx];
            NSString *w = tx.length ? map[tx] : nil;
            if (!w.length && tx.length) {
                // 「昵称 + 小后缀」/ 被截断：只换前缀
                for (NSString *r in map) {
                    if (tx.length > r.length && tx.length <= r.length + 6 && [tx hasPrefix:r]) {
                        w = [map[r] stringByAppendingString:[tx substringFromIndex:r.length]];
                        break;
                    }
                }
            }
            if (w.length && ![tx isEqualToString:w]) {
                lb.text = w;
                (*matched)++;
                if (*matched <= 6) SLLog(@"PANEL| 账号面板「%@」→「%@」", tx, w);
            }
        } else if ([v isKindOfClass:[UITextField class]]) {
            (*labels)++;
            UITextField *tf = (UITextField *)v;
            NSString *w = tf.text.length ? map[tf.text] : nil;
            if (w.length && ![tf.text isEqualToString:w]) { tf.text = w; (*matched)++; }
        }

        NSString *cn = NSStringFromClass([v class]);
        if ([cn containsString:@"Cell"] && ![cn containsString:@"CollectionView"] &&
            !SLProfPanelIsMyPageCell(v)) {
            NSString *uid = SLProfPanelCellUID(v);
            if (uid.length && cells.count < 40) [cells addObject:@[v, uid]];
        }
        [stack addObjectsFromArray:v.subviews];
    }

    // 只打一次：账号行到底是什么类、里面摆了哪些字。
    // 下次「数字没变 / 头像没换」时，这一行就能看出是哪种 model、有没有「粉丝」后缀。
    if (isPanelWin && cells.count && sSLPanelCellDumpN < 1) {
        sSLPanelCellDumpN++;
        NSMutableString *d = [NSMutableString string];
        for (NSArray *pair in cells) {
            if (d.length > 700) break;
            UIView *c = pair[0];
            [d appendFormat:@"[%@ uid=%@ 文本", NSStringFromClass([c class]), pair[1]];
            NSMutableArray *q2 = [NSMutableArray arrayWithObject:c];
            int g2 = 0, shown = 0;
            while (q2.count && g2++ < 150 && shown < 5) {
                UIView *x = q2.firstObject;
                [q2 removeObjectAtIndex:0];
                if ([x isKindOfClass:[UILabel class]]) {
                    UILabel *lb = (UILabel *)x;
                    NSString *tx = lb.text.length ? lb.text : lb.attributedText.string;
                    if (tx.length) { shown++; [d appendFormat:@"|%@", tx]; }
                }
                [q2 addObjectsFromArray:x.subviews];
            }
            [d appendString:@"] "];
        }
        if (d.length) SLLog(@"PANEL| 账号行 %@", d);
    }

    // 头像留到最后贴。
    // 0.9.17：原来要求「这一轮真的改到了名字」才贴 —— 可名字一旦改过、下一轮没得改，
    // 头像就永远轮不到（用户：「账号管理只有名字被伪装」）。
    // 现在只要扫到了带 uid 的 cell 就贴；贴图自己按 URL 去重，重复调用是空转。
    // 只在「确实是面板」的窗口里动手；别的窗口（背后的「我」页）还是老规矩 ——
    // 只有这一轮真的改到过名字才顺手贴一下，免得把作品卡片里的封面当成头像。
    BOOL allow = isPanelWin || (*matched > before);
    if (!allow) return;
    for (NSArray *pair in cells) {
        SLProfPanelPaintAvatar(pair[0], pair[1]);
        SLProfPanelFixNumbers(pair[0], pair[1]);
    }
}

// 面板有几个窗口都要扫
static void SLProfPanelWalkWindows(NSDictionary *map, int *labels, int *matched) {
    NSMutableArray *wins = [NSMutableArray array];
    for (UIScene *sce in [[UIApplication sharedApplication].connectedScenes copy]) {
        if (![sce isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in [((UIWindowScene *)sce).windows copy]) {
            if (!w.isHidden) [wins addObject:w];
        }
    }
    // 老接口再兜一遍（有些浮层窗口不在 scene.windows 里，或者挂在 application.windows 上）
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        if (w.isHidden || [wins containsObject:w]) continue;
        [wins addObject:w];
    }
#pragma clang diagnostic pop
    for (UIWindow *w in wins) {
        BOOL isPanel = SLProfPanelWindowIsPanel(w);
        @try { SLProfFixPanelTree(w, map, labels, matched, isPanel); }
        @catch (__unused NSException *e) {}
    }
}

// ---------------------------------------------------------------------------
// 面板的另一条路：在「面板自己那棵树」上按行处理。
//
// 39.9.0 的面板里，数字和头像都不从我们挂了钩子的 model 取。
// 日志里那两个 AWEProfileHeader*Cell 其实是背后「我」页的 header ——
// 面板自己的行没有 "Cell" 类名，所以「按 cell 找 uid」这条路一直空转，
// 用户看到的就是「账号管理只有名字生效」。
//
// 但每一行必然写着这个号的名字（真名，或者我们已经换过的伪装名）。
// 那就反过来认人：这一行里认得出是谁，再改这一行的头像和数字。
static NSString *SLProfPanelUIDForNameText(NSString *tx) {
    if (!tx.length || tx.length > 40) return nil;
    static NSTimeInterval sUntil = 0;
    static NSMutableDictionary *sIdx = nil;
    NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
    if (!sIdx || now > sUntil) {
        sUntil = now + 3.0;
        sIdx = [NSMutableDictionary dictionary];
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        NSString *nickPfx = [SLProfKeyNickname stringByAppendingString:@"."];
        NSString *realPfx = [SLProfKeyRealNick stringByAppendingString:@"."];
        for (NSString *k in [d dictionaryRepresentation]) {
            if (![k isKindOfClass:[NSString class]]) continue;
            BOOL isNick = [k hasPrefix:nickPfx];
            BOOL isReal = !isNick && [k hasPrefix:realPfx];
            if (!isNick && !isReal) continue;
            NSString *uid = [k substringFromIndex:(isNick ? nickPfx.length : realPfx.length)];
            id v = [d objectForKey:k];
            if (!uid.length || ![v isKindOfClass:[NSString class]] || ![(NSString *)v length]) continue;
            if (isNick || !sIdx[v]) sIdx[v] = uid;      // 伪装名优先
        }
    }
    NSString *u = sIdx[tx];
    return [u isKindOfClass:[NSString class]] ? u : nil;
}

// 从某个视图往上找 5 层：哪一层的子树里**只**写着某一个号的名字，这一层就是那一行。
// 一层里出现两个号的名字就说明已经爬到列表外面了，立刻停手（宁可不改，也别改错）。
static NSString *SLProfPanelAnchorUID(UIView *v) {
    UIView *p = v;
    for (int depth = 0; p && depth < 5; depth++, p = p.superview) {
        NSMutableArray *q = [NSMutableArray arrayWithObject:p];
        NSMutableSet *uids = [NSMutableSet set];
        int guard = 0, seen = 0;
        while (q.count && guard++ < 220 && seen < 44) {
            UIView *x = q.lastObject;
            [q removeLastObject];
            if ([x isKindOfClass:[UILabel class]]) {
                UILabel *lb = (UILabel *)x;
                NSString *tx = lb.text.length ? lb.text : lb.attributedText.string;
                if (tx.length) {
                    seen++;
                    NSString *u = SLProfPanelUIDForNameText(tx);
                    if (u.length) [uids addObject:u];
                }
            }
            [q addObjectsFromArray:x.subviews];
        }
        if (uids.count == 1) return [uids anyObject];
        if (uids.count > 1) return nil;
    }
    return nil;
}

// 面板这一棵树：改名 → 数字 → 头像
static void SLProfPanelFixPanelView(UIView *root, NSDictionary *map, int *labels, int *matched) {
    if (!root) return;
    NSMutableArray *texts = [NSMutableArray array];     // @[ label, 文本 ]
    NSMutableArray *squares = [NSMutableArray array];   // 方块图（头像候选）
    NSMutableArray *stack = [NSMutableArray arrayWithObject:root];
    int guard = 0;
    while (stack.count && guard++ < 2500) {
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        if ([v isKindOfClass:[UILabel class]]) {
            (*labels)++;
            UILabel *lb = (UILabel *)v;
            NSString *tx = lb.text.length ? lb.text : lb.attributedText.string;
            if (tx.length) [texts addObject:@[v, tx]];
        }
        if ([v isKindOfClass:[UIImageView class]] || v.layer.contents) {
            CGRect r = v.frame;
            CGFloat dw = r.size.width - r.size.height;
            if (dw < 0) dw = -dw;
            if (r.size.width >= 20 && r.size.width <= 120 &&
                r.size.height >= 20 && r.size.height <= 120 && dw <= 10)
                [squares addObject:v];
        }
        [stack addObjectsFromArray:v.subviews];
    }

    // ① 改名：只认「真名 → 预设名」这张表，和以前一样
    for (NSArray *pair in texts) {
        UILabel *lb = pair[0];
        NSString *tx = pair[1];
        NSString *w = tx.length ? map[tx] : nil;
        if (!w.length || [tx isEqualToString:w]) continue;
        lb.text = w;
        (*matched)++;
        if (*matched <= 6) SLLog(@"PANEL| 账号面板「%@」→「%@」", tx, w);
    }

    // ② 数字：认后缀（"4217 粉丝" / "15.9w 粉丝"），按这一行是谁取预设
    for (NSArray *pair in texts) {
        UILabel *lb = pair[0];
        NSString *tx = lb.text.length ? lb.text : lb.attributedText.string;
        if (!tx.length) continue;
        NSString *u = SLProfPanelAnchorUID(lb);
        if (!u.length) continue;
        NSString *line = SLProfPanelCountLine(tx, u);
        if (line.length && ![line isEqualToString:tx]) {
            lb.text = line;
            (*matched)++;
        }
    }

    // ②b 「41.1w」和「粉丝」被拆成两个 label 的版本：按几何位置配对，再按后缀换数字。
    // 上面那条 hasSuffix 只认「一个 label 里带后缀」，面板改版后就一个都命中不了，
    // 用户看到的就是「粉丝数根本不准」。
    {
        NSCharacterSet *numSet = [NSCharacterSet characterSetWithCharactersInString:
                                  @"0123456789.万亿wW"];
        for (NSArray *pair in texts) {
            UILabel *lb = pair[0];
            NSString *suf = lb.text.length ? lb.text : lb.attributedText.string;
            if (![suf isEqualToString:@"粉丝"] && ![suf isEqualToString:@"获赞"] &&
                ![suf isEqualToString:@"关注"] && ![suf isEqualToString:@"作品"]) continue;
            NSString *u = SLProfPanelAnchorUID(lb);
            if (!u.length) continue;
            CGRect sr = [lb convertRect:lb.bounds toView:root];
            UILabel *bestNum = nil;
            NSString *bestTx = nil;
            CGFloat bestD = 1e9;
            for (NSArray *p2 in texts) {
                UILabel *n2 = p2[0];
                if (n2 == lb) continue;
                NSString *t2 = n2.text.length ? n2.text : n2.attributedText.string;
                if (!t2.length) continue;
                if ([[t2 stringByTrimmingCharactersInSet:numSet] length]) continue;   // 必须整段是数字
                NSString *u2 = SLProfPanelAnchorUID(n2);
                if (u2.length && ![u isEqualToString:u2]) continue;
                CGRect nr = [n2 convertRect:n2.bounds toView:root];
                if (!CGRectIntersectsRect(CGRectInset(nr, 0, -6), sr)) continue;      // 要同一行
                CGFloat d = CGRectGetMaxX(nr) - CGRectGetMinX(sr);
                if (d < 0) d = -d;
                if (d < bestD) { bestD = d; bestNum = n2; bestTx = t2; }
            }
            if (!bestNum || !bestTx.length) continue;
            NSString *line = SLProfPanelCountLine([bestTx stringByAppendingString:suf], u);
            if (!line.length) continue;
            NSString *num = [line substringToIndex:line.length - suf.length];
            if (num.length && ![num isEqualToString:bestTx]) { bestNum.text = num; (*matched)++; }
        }
    }

    // ③ 头像：这一行的方块图贴成这个号的预设头像
    for (UIView *iv in squares) {
        NSString *u = SLProfPanelAnchorUID(iv);
        if (!u.length) continue;
        SLProfPanelPaintAvatar(iv, u);
    }
}

// 只在这个页面干活，别的页面一拍都不多花
static void SLProfFixAccountPanelIfVisible(void) {
    if (![NSThread isMainThread]) return;
    if (!SLProfileEnabled()) return;          // 关掉之后面板一律显示真名真头像
    static NSTimeInterval sLast = 0;
    NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
    // 0.9.17：0.35 秒一轮、每轮全窗口扫 145 个标签再改 4 处，日志里一秒能刷两屏 ——
    // 面板卡、日志也被冲爆。降到 0.55 秒，改完的内容有 associated 去重，不会重复贴图。
    if (now - sLast < 0.55) return;
    if (!SLProfInAccountPanel()) return;
    sLast = now;

    NSDictionary *map = SLProfPanelNameMap();
    if (!sSLPanelTexts) sSLPanelTexts = [NSMutableArray array];
    [sSLPanelTexts removeAllObjects];

    int labels = 0, matched = 0;
    SLProfPanelWalkWindows(map, &labels, &matched);

    // 面板自己那棵树：按行认人，补上头像和粉丝/获赞
    UIViewController *pv = SLProfTopVC();
    if (!pv || !SLProfVCIsPanel(pv, 0)) {
        pv = nil;
        for (UIScene *sce in [[UIApplication sharedApplication].connectedScenes copy]) {
            if (![sce isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *w in [((UIWindowScene *)sce).windows copy]) {
                if (w.isHidden || !w.rootViewController.isViewLoaded) continue;
                if (SLProfVCIsPanel(w.rootViewController, 0)) { pv = w.rootViewController; break; }
            }
            if (pv) break;
        }
    }
    if (pv && pv.isViewLoaded && pv.view) {
        @try { SLProfPanelFixPanelView(pv.view, map, &labels, &matched); }
        @catch (__unused NSException *e) {}
    }

    // 只打一次：把面板 cell 里到底摆了些什么打出来，头像贴不上时一眼能看出是哪种视图。
    static BOOL sDumped = NO;
    if (!sDumped && SLProfInAccountPanel()) {
        NSMutableString *d = [NSMutableString string];
        int shown = 0;
        for (UIScene *sce in [[UIApplication sharedApplication].connectedScenes copy]) {
            if (![sce isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *w in ((UIWindowScene *)sce).windows) {
                if (w.isHidden) continue;
                NSMutableArray *st = [NSMutableArray arrayWithObject:w];
                int g = 0;
                while (st.count && g++ < 900 && shown < 4) {
                    UIView *v = st.lastObject;
                    [st removeLastObject];
                    NSString *cn = NSStringFromClass([v class]);
                    if ([cn containsString:@"Cell"] && ![cn containsString:@"CollectionView"]) {
                        NSString *u = SLProfPanelCellUID(v);
                        if (u.length) {
                            shown++;
                            [d appendFormat:@"[%@ uid=%@ 子视图 %lu: ", cn, u,
                             (unsigned long)v.subviews.count];
                            int k = 0;
                            for (UIView *s in v.subviews) {
                                if (k++ >= 8) { [d appendString:@"…"]; break; }
                                NSString *sn = NSStringFromClass([s class]);
                                CGRect r = s.frame;
                                [d appendFormat:@"%@:%.0fx%.0f ", sn, r.size.width, r.size.height];
                            }
                            [d appendString:@"] "];
                        }
                    }
                    [st addObjectsFromArray:v.subviews];
                }
            }
        }
        if (d.length) { sDumped = YES; SLLog(@"PANEL| 结构 %@", d); }
    }

    if (matched) {
        SLLog(@"PANEL| 本轮共改 %d 处（窗口内标签 %d 个 · 表 %lu 条）",
              matched, labels, (unsigned long)map.count);
    } else if (labels && sSLPanelDumpN < 3) {
        sSLPanelDumpN++;
        SLLog(@"PANEL| 没对上：标签 %d 个 · 表 %lu 条 · 内容 %@", labels, (unsigned long)map.count,
              sSLPanelTexts.count ? [sSLPanelTexts componentsJoinedByString:@" | "] : @"（空）");
    }
}

#pragma mark - 头像
//
// 头像是 AWEUserModel 上的一组 getter（avatarThumb / avatarMedium / avatarLarger …）给出来的，
// header 里的 AWEAvatarImageView 也是拿着 user model 去读。所以最稳的办法不是自己造 URL，
// 而是把**对方那个真实 model** 存下来，我页读头像时原样返回对方的对象 —— 类型天然一致。
//
// v0.8.9：39.9.0 的头像字段叫 avatarLarger（不是 avatarLarge，后者根本不存在），
// 之前漏挂最大的那张，所以页面上一直是自己的头像。
// 另外重启后内存里没有对方的 model，这里再用保存的 URL 重建一个同款 AWEURLModel。
// 万一某条链路不读 getter，回我页时再把窗口里最大的那颗方形头像直接贴成对方的图。

static BOOL sSLAvatarBusy = NO;      // 防止 getter 里再回调自己

// 不是当前号、但自己也存过伪装头像（账号切换面板里的其他号）→ 按那份 URL 重建
static id SLProfAltAvatar(id model, id orig, NSString *getter) {
    if (sSLAvatarBusy) return orig;
    if (!SLProfileEnabled()) return orig;     // 总开关关着：头像也一个字都不许换
    // 同上：只在账号切换面板里给「没切到的号」换头像。
    // 不然别人主页（尤其是自己的另一个号）头像也会被换成预设的那张。
    if (!SLProfInAccountPanel()) return orig;
    NSString *uid = SLProfModelUID(model);
    if (!uid.length) return orig;
    NSString *url = SLProfStrForUID(SLProfKeyAvatar, uid);
    if (!url.length) return orig;
    Class uc = objc_getClass("AWEURLModel");
    if (!uc || (orig && ![orig isKindOfClass:uc])) return orig;
    sSLAvatarBusy = YES;
    id rb = SLProfURLModelFrom(url);
    sSLAvatarBusy = NO;
    if (!rb) return orig;
    static BOOL sAltLogged = NO;
    if (!sAltLogged) { sAltLogged = YES;
        SLLog(@"AVATAR| 另一个已伪装的号（%@）按预设重建头像", uid); }
    return rb;
}

static id SLProfAvatarDo(id model, id orig, NSString *getter) {
    if (sSLAvatarBusy) return orig;
    if (!SLProfGate()) return SLProfAltAvatar(model, orig, getter);
    if (!SLProfIsMe(model)) return SLProfAltAvatar(model, orig, getter);

    id other = sSLWorkWant.length ? sSLFakeUsers[sSLWorkWant] : nil;
    if (other && other != model) {
        sSLAvatarBusy = YES;
        id fake = SLProfCallObj(other, getter);
        sSLAvatarBusy = NO;
        if (fake && (!orig || [fake class] == [orig class])) {
            static BOOL sAvLogged = NO;
            if (!sAvLogged) { sAvLogged = YES; SLLog(@"AVATAR| model.%@ 已返回对方的头像对象", getter); }
            return fake;
        }
    }

    // 重启后 / 对方 model 已被回收：用保存的 URL 重建一份
    NSString *url = SLProfStr(SLProfKeyAvatar);
    if (!url.length) return orig;
    Class uc = objc_getClass("AWEURLModel");
    if (!uc || (orig && ![orig isKindOfClass:uc])) return orig;
    static NSString *sCachedKey = nil;
    static id sCachedModel = nil;
    id rebuilt = nil;
    if (sCachedModel && [sCachedKey isEqualToString:url]) {
        rebuilt = sCachedModel;
    } else {
        rebuilt = SLProfURLModelFrom(url);
        if (rebuilt) { sCachedKey = [url copy]; sCachedModel = rebuilt; }
    }
    if (!rebuilt) return orig;
    static BOOL sAvUrlLogged = NO;
    if (!sAvUrlLogged) {
        sAvUrlLogged = YES;
        SLLog(@"AVATAR| model.%@ 已用保存的 URL 重建头像（%@）", getter, url);
    }
    return rebuilt;
}

#define SL_AVATAR_HOOK(NAME, GETTER)                                   \
    static id (*o_##NAME)(id, SEL);                                    \
    static id h_##NAME(id self, SEL _cmd) {                            \
        id v = o_##NAME ? o_##NAME(self, _cmd) : nil;                  \
        return SLProfAvatarDo(self, v, GETTER);                        \
    }

SL_AVATAR_HOOK(avThumb,  @"avatarThumb")
SL_AVATAR_HOOK(avMedium, @"avatarMedium")
SL_AVATAR_HOOK(avLarger, @"avatarLarger")
SL_AVATAR_HOOK(av168,    @"avatar168")
SL_AVATAR_HOOK(av300,    @"avatar300")

// 从 model 里挑一张最清晰的头像 URL（抓快照 / 贴图兜底用）
static NSString *SLProfAvatarURL(id model) {
    if (!model) return nil;
    for (NSString *n in @[@"avatarLarger", @"avatar300", @"avatarMedium",
                          @"avatar168", @"avatarThumb"]) {
        id v = SLProfCallObj(model, n);
        NSString *s = SLProfURLString(v);
        if (!s.length) s = SLProfModelFirstURL(v);
        if (s.length) return s;
    }
    return SLProfFirstURL(SLProfCallObj(model, @"avatarURLs"));
}

// 在页面里找「最像头像」的那张图：接近正方形、尺寸 44~200、位于上半屏
static UIImageView *SLProfBigSquareImage(UIView *root, UIView *win, CGFloat *outW) {
    UIImageView *best = nil;
    CGFloat bestW = 0;
    for (UIView *v in [root.subviews copy]) {
        if ([v isKindOfClass:[UIImageView class]]) {
            CGRect r = [v convertRect:v.bounds toView:win];
            CGFloat w = r.size.width, h = r.size.height;
            CGFloat diff = (w > h) ? (w - h) : (h - w);
            BOOL square = (diff < 6.0) && w >= 44.0 && w <= 200.0;
            BOOL upper  = (r.origin.y >= 0) && (CGRectGetMidY(r) < win.bounds.size.height * 0.45);
            if (square && upper && w > bestW) { bestW = w; best = (UIImageView *)v; }
        }
        CGFloat subW = 0;
        UIImageView *deep = SLProfBigSquareImage(v, win, &subW);
        if (deep && subW > bestW) { bestW = subW; best = deep; }
    }
    if (outW) *outW = bestW;
    return best;
}

static void SLProfPaintAvatar(void) {
    if (!SLProfileEnabled() || !SLProfGate()) return;
    NSString *url = SLProfStr(SLProfKeyAvatar);
    if (!url.length) url = SLProfAvatarURL(sSLWorkWant.length ? sSLFakeUsers[sSLWorkWant] : nil);
    if (!url.length) return;

    UIViewController *top = SLProfTopVC();
    UIView *win = top.view.window;
    if (!win || !top.isViewLoaded) return;

    CGFloat w = 0;
    UIImageView *iv = SLProfBigSquareImage(top.view, win, &w);
    if (!iv || w < 44.0) return;
    SLPaint(iv, url);
    static BOOL sPainted = NO;
    if (!sPainted) { sPainted = YES; SLLog(@"AVATAR| 已把 %.0fpt 的头像换成对方的", w); }
}


#pragma mark - 「伪装主页」（别人主页左上角那颗胶囊）
//
// 挂在 AWEProfileNavigationContainerView 里、贴着返回按钮右边，滚动时跟着导航栏一起淡出。
// 点一下 = 把这个人的整套资料写进预设 + 打开总开关。
//
// v0.8.7 修的关键问题：点下去数据不全。
// 原来是「先读 store[uid]」，而 store 里那份很可能是先前在关注/粉丝列表里瞥一眼留下的
// 残片（只有 uid + 昵称），真正完整的还在内存里的 sSLCapCur 里没落盘。
// 现在：先 SLCapFlush 落盘，再从当前页面的 userModel 现场读取一遍，最后合并。

#define SLFakeTag 0x5A0B20

static __weak UIViewController *sSLFakeVC = nil;
static NSString *sSLFakeUID = nil;

static NSString *SLFakeNumText(id v) {
    if ([v isKindOfClass:[NSNumber class]]) return [NSString stringWithFormat:@"%lld", [v longLongValue]];
    if (![v isKindOfClass:[NSString class]]) return nil;
    NSString *s = [(NSString *)v stringByTrimmingCharactersInSet:
                   [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!s.length || [s isEqualToString:@"0"] || [s isEqualToString:@"(null)"]) return nil;
    return s;
}

// 当前详情页是谁（封面那几个钩子比这个函数先定义，所以在这里给出实现）
static NSString *SLCurViewUID(void) {
    return sSLFakeUID.length ? sSLFakeUID : nil;
}

// 现场从 model 读取一份：点下去那一刻详情接口早回来了，数字都是真的
static NSDictionary *SLFakeHarvest(id model) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    if (!model) return out;
    NSArray *pairs = @[@"uid:userID", @"sec:secUserID", @"nickname:nickname",
                       @"signature:signature", @"uniqueID:uniqueIDForShow",
                       @"aweme:awemeCount", @"following:followingCount", @"follower:followerCount",
                       @"like:favoritingCount", @"friend:friendCount"];
    for (NSString *p in pairs) {
        NSArray *kv = [p componentsSeparatedByString:@":"];
        if (kv.count != 2) continue;
        id v = SLProfCallObj(model, kv[1]);
        NSString *t = SLFakeNumText(v);
        if (t.length) out[(NSString *)kv[0]] = t;
    }

    // 获赞有的版本不放在 favoritingCount 上（那一刻还可能是 0），
    // 只在格式化字段 / 别名里。少这一个，用户就会看到「有的人的获赞伪装不了」。
    {
        long long cur = 0;
        BOOL ok = out[@"like"] && SLProfNumberFromValue(out[@"like"], &cur) && cur > 0;
        if (!ok) {
            for (NSString *f in @[@"totalFavorited", @"totalFavoriteCount", @"likeCount",
                                  @"diggCount", @"praiseCount", @"totalFavoriteStr"]) {
                NSString *t = SLFakeNumText(SLProfCallObjSafe(model, f));
                long long n = 0;
                if (t.length && SLProfNumberFromValue(t, &n) && n > 0) {
                    out[@"like"] = t;
                    break;
                }
            }
        }
    }

    // 背景图：model.profileCover 本身就是 NSArray<AWEProfileCoverURLModel *>，
    // 元素里带 urlModel（AWEURLModel.urlList）+ 浅色/深色蒙层色。
    // v0.8.8 还按 profileCover.coverList 多挖了一层，所以日志里一直是「无背景」。
    id covers = SLProfCallObj(model, @"profileCover");
    if (![covers isKindOfClass:[NSArray class]] || [(NSArray *)covers count] == 0)
        covers = SLProfCallObj(model, @"whiteProfileCover");
    if ([covers isKindOfClass:[NSArray class]]) {
        NSString *cu = SLProfCoverURL(covers);
        if (cu.length) out[@"cover"] = cu;
        id first = [(NSArray *)covers firstObject];
        id lc = SLProfCallObj(first, @"lightCoverColor");
        id dc = SLProfCallObj(first, @"darkCoverColor");
        if ([lc isKindOfClass:[NSString class]] && [(NSString *)lc length]) out[@"coverLight"] = lc;
        if ([dc isKindOfClass:[NSString class]] && [(NSString *)dc length]) out[@"coverDark"] = dc;
    }

    // 主页标识：专属会员 / 群聊 / 橱窗 —— 对方有的才记下来，套用时按需打开
    if (SLProfCallBool(model, @"hasMembership")) out[@"member"] = @"1";
    if (SLProfCallBool(model, @"canShowGroupCard")) out[@"group"] = @"1";
    if (SLProfCallBool(model, @"withShopEntry") ||
        SLProfCallBool(model, @"withFusionShopEntry") ||
        SLProfCallBool(model, @"withTaobaoShopEntry") ||
        SLProfCallBool(model, @"hasAwemeGoodsEntry")) out[@"shop"] = @"1";

    // 头像：header 用的那几张里挑最清晰的存一份 URL（重启后靠它兜底重建）
    NSString *av = SLProfAvatarURL(model);
    if (av.length) out[@"avatar"] = av;

    // 性别 / 年龄 / 现成的「女 · 22岁」
    NSInteger g = SLProfCallInt(model, @"gender");
    if (g > 0) out[@"gender"] = [NSString stringWithFormat:@"%ld", (long)g];
    NSInteger age = SLProfCallInt(model, @"userAge");
    if (age > 0) out[@"age"] = [NSString stringWithFormat:@"%ld", (long)age];
    id gt = SLProfCallObj(model, @"genderDisplayString");
    if ([gt isKindOfClass:[NSString class]] && [(NSString *)gt length]) out[@"genderText"] = gt;

    // 地区 / IP 属地 / 认证 / 学校 —— 主页上看得见的都采集过来
    for (NSString *f in SLExtraFields()) {
        id ev = SLProfCallObj(model, f);
        if ([ev isKindOfClass:[NSString class]] && [(NSString *)ev length]) out[f] = ev;
    }
    return out;
}

static void SLFakeMerge(NSMutableDictionary *into, NSDictionary *from) {
    if (!into || !from) return;
    for (NSString *k in from) {
        if ([k isEqualToString:@"ts"]) continue;
        id nv = from[k];
        id ov = into[k];
        if (!ov || SLCapBetter(ov, nv)) into[k] = nv;
    }
}

// 把现场采集到的字段并进快照库（不覆盖更好的值），列表里也能立刻看到
static void SLFakeStore(NSString *uid, NSDictionary *fields) {
    if (!uid.length || !fields.count) return;
    NSMutableDictionary *store = SLCapStore();
    id old = store[uid];
    NSMutableDictionary *merged = [old isKindOfClass:[NSDictionary class]]
        ? [old mutableCopy] : [NSMutableDictionary dictionary];
    SLFakeMerge(merged, fields);
    if (merged.count < 2) return;
    merged[@"uid"] = uid;
    merged[@"ts"] = @([[NSDate date] timeIntervalSince1970]);
    store[uid] = merged;
    SLCapPersist();
}

static NSDictionary *SLFakeSnapshot(UIViewController *vc) {
    SLCapFlush();                              // 先把内存里那份落盘，别再读旧残片

    NSString *uid = sSLFakeUID;
    id um = vc ? SLProfCallObj(vc, @"userModel") : nil;
    if (!uid.length) uid = SLFakeNumText(um ? SLProfCallObj(um, @"userID") : nil);
    if (!uid.length && sSLCapLastKey.length) uid = sSLCapLastKey;

    NSMutableDictionary *snap = [NSMutableDictionary dictionary];
    if (uid.length) {
        NSDictionary *old = SLCapStore()[uid];
        if ([old isKindOfClass:[NSDictionary class]]) [snap addEntriesFromDictionary:old];
    }
    SLFakeMerge(snap, SLFakeHarvest(um));      // model 现场值最权威，压在上面
    if (sSLCapPend.count) SLFakeMerge(snap, sSLCapPend);
    if (snap.count < 2) return nil;

    if (uid.length) SLFakeStore(uid, snap);     // 列表里也能看到这份完整的
    return snap;
}

@interface SLFakeTarget : NSObject
+ (instancetype)shared;
- (void)tap:(UIButton *)b;
@end

@implementation SLFakeTarget
+ (instancetype)shared {
    static SLFakeTarget *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [[SLFakeTarget alloc] init]; });
    return s;
}

// 反馈：按下收缩 → 松手回弹；图标淡入一枚绿对勾，1.1 秒后淡回原样。
// 旧版是把文字整个换成 ✓ 再换回来，硬切两下，看着很割裂。
- (void)celebrate:(UIButton *)b {
    UIImpactFeedbackGenerator *hap = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [hap prepare];
    [hap impactOccurred];

    [UIView animateWithDuration:0.10 delay:0
                        options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{ b.transform = CGAffineTransformMakeScale(0.94, 0.94); }
                     completion:^(BOOL finished) {
        [UIView animateWithDuration:0.45 delay:0 usingSpringWithDamping:0.55 initialSpringVelocity:0.9
                            options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState
                         animations:^{ b.transform = CGAffineTransformIdentity; }
                         completion:nil];
    }];

    UIImageView *icon = (UIImageView *)[b viewWithTag:SLFakeTag + 3];
    if (!icon) return;
    UIImage *orig = icon.image;
    UIColor *origTint = icon.tintColor;
    UIImage *tick = [UIImage systemImageNamed:@"checkmark.circle.fill"];
    if (!tick) return;

    __weak UIImageView *wicon = icon;
    [UIView transitionWithView:icon duration:0.18
                       options:UIViewAnimationOptionTransitionCrossDissolve
                    animations:^{
        icon.image = tick;
        icon.tintColor = [UIColor colorWithRed:0.30 green:0.92 blue:0.56 alpha:1.0];
    } completion:^(BOOL finished) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.1 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            UIImageView *v = wicon;
            if (!v) return;
            [UIView transitionWithView:v duration:0.22
                               options:UIViewAnimationOptionTransitionCrossDissolve
                            animations:^{
                v.image = orig;
                v.tintColor = origTint ?: [UIColor whiteColor];
            } completion:nil];
        });
    }];
}

- (void)tap:(UIButton *)b {
    NSDictionary *snap = SLFakeSnapshot(sSLFakeVC);
    if (!snap) {
        [AWECAUtils showToast:@"还没抓到这个人，等一下再点"];
        return;
    }

    SLApplySnap(snap);
    sSLWorkWant = SLSnapText(snap, @"uid") ?: sSLFakeUID;

    // 0.10.6：页面文本抓的获赞/粉丝是近似值（有时还会串成别的短数字），
    // 套用之后按接口（profile/other 的 total_favorited）再取一次真整数覆盖预设
    {
        NSString *apiSec = SLSnapText(snap, @"sec");
        NSString *apiUID = SLSnapText(snap, @"uid");
        if (apiSec.length || apiUID.length) SLProfPullNumbersFromAPI(apiSec, apiUID);
    }

    NSString *nick = SLSnapText(snap, @"nickname") ?: @"对方";
    SLLog(@"FAKE| 套用 %@ · 字段 %lu · 作品源 %@", nick, (unsigned long)snap.count,
          sSLWorkWant.length ? (sSLWorkSrc[sSLWorkWant] ? @"有" : @"无") : @"无");
    [AWECAUtils showToast:[NSString stringWithFormat:@"已套用 %@ · 回我页查看", nick]];

    [self celebrate:b];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (SLProfGate() || sSLProfOnMePage) {
            SLProfForceCover();
            SLProfPaintAvatar();
        }
    });
}
@end

static UIButton *SLFakeMake(void) {
    NSString *text = @"伪装主页";
    UIFont *font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
    UIImage *icon = [[UIImage systemImageNamed:@"theatermasks.fill"]
                     imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    if (!icon) {
        icon = [[UIImage systemImageNamed:@"theatermasks"]
                imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }
    CGFloat iconW = icon ? 15.0 : 0.0;
    CGFloat gap = icon ? 4.0 : 0.0;
    CGSize ts = [text sizeWithAttributes:@{NSFontAttributeName: font}];
    CGFloat w = 10.0 + iconW + gap + ceil(ts.width) + 10.0;
    CGFloat h = 30.0;

    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.tag = SLFakeTag;
    b.frame = CGRectMake(0, 0, w, h);
    b.backgroundColor = [UIColor clearColor];

    UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:
        [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    blur.frame = b.bounds;
    blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    blur.userInteractionEnabled = NO;
    blur.layer.cornerRadius = h / 2.0;
    blur.layer.cornerCurve = kCACornerCurveContinuous;
    blur.layer.borderWidth = 0.5;
    blur.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.22].CGColor;
    blur.clipsToBounds = YES;
    [b addSubview:blur];

    CGFloat x = 10.0;
    if (icon) {
        UIImageView *iv = [[UIImageView alloc] initWithImage:icon];
        iv.tag = SLFakeTag + 3;                 // 点按反馈时换成绿对勾
        iv.frame = CGRectMake(x, (h - iconW) / 2.0, iconW, iconW);
        iv.contentMode = UIViewContentModeScaleAspectFit;
        iv.tintColor = [UIColor whiteColor];
        iv.userInteractionEnabled = NO;
        [b addSubview:iv];
        x += iconW + gap;
    }
    UILabel *lab = [[UILabel alloc] initWithFrame:CGRectMake(x, 0, w - x - 10.0, h)];
    lab.tag = SLFakeTag + 1;
    lab.text = text;
    lab.textColor = [UIColor whiteColor];
    lab.font = font;
    lab.userInteractionEnabled = NO;
    [b addSubview:lab];

    [b addTarget:[SLFakeTarget shared] action:@selector(tap:) forControlEvents:UIControlEventTouchUpInside];
    return b;
}

static UIView *SLProfFindNavContainer(UIView *root) {
    if (!root) return nil;
    if ([NSStringFromClass([root class]) isEqualToString:@"AWEProfileNavigationContainerView"]) return root;
    for (UIView *v in [root.subviews copy]) {
        UIView *r = SLProfFindNavContainer(v);
        if (r) return r;
    }
    return nil;
}

// 找导航容器里最靠左的那颗可点控件（就是返回按钮）
static UIView *SLProfFindLeftControl(UIView *root, UIView *host) {
    UIView *best = nil;
    CGFloat bestX = CGFLOAT_MAX;
    for (UIView *v in [root.subviews copy]) {
        if (v.tag == SLFakeTag) continue;
        CGRect r = [v convertRect:v.bounds toView:host];
        BOOL clickable = ([v isKindOfClass:[UIButton class]] || [v isKindOfClass:[UIControl class]]);
        if (clickable && !v.hidden && r.size.width >= 18 && r.size.width <= 130 && r.size.height >= 18) {
            if (r.origin.x < bestX) { bestX = r.origin.x; best = v; }
        }
        UIView *deep = SLProfFindLeftControl(v, host);
        if (deep) {
            CGRect dr = [deep convertRect:deep.bounds toView:host];
            if (dr.origin.x < bestX) { bestX = dr.origin.x; best = deep; }
        }
    }
    return best;
}

static void SLFakeRelayout(void) {
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in [((UIWindowScene *)s).windows copy]) {
            UIButton *pill = (UIButton *)[w viewWithTag:SLFakeTag];
            if (!pill || !pill.superview) continue;
            UIView *host = pill.superview;
            UIView *nav = SLProfFindNavContainer(host);
            UIView *anchor = nav ? SLProfFindLeftControl(nav, host) : nil;
            if (!anchor) continue;
            CGRect ar = [anchor convertRect:anchor.bounds toView:host];
            if (ar.size.height <= 0 || ar.size.width <= 0) continue;
            pill.frame = CGRectMake(CGRectGetMaxX(ar) + 8.0,
                                    CGRectGetMidY(ar) - pill.frame.size.height / 2.0,
                                    pill.frame.size.width, pill.frame.size.height);
        }
    }
}

static void SLFakeMount(UIViewController *vc) {
    if (!vc || !vc.isViewLoaded) return;
    UIView *host = vc.view;
    if (!host.window) return;
    if ([host viewWithTag:SLFakeTag]) return;

    // 挂在页面根视图上（导航容器重写了 hitTest:，塞进去可能点不到），
    // 但位置跟着返回按钮走。
    UIButton *pill = SLFakeMake();
    [host addSubview:pill];

    UIView *nav = SLProfFindNavContainer(host);
    UIView *anchor = nav ? SLProfFindLeftControl(nav, host) : nil;
    if (anchor) {
        CGRect ar = [anchor convertRect:anchor.bounds toView:host];
        pill.frame = CGRectMake(CGRectGetMaxX(ar) + 8.0, CGRectGetMidY(ar) - 15.0,
                                pill.frame.size.width, 30.0);
    } else {
        pill.frame = CGRectMake(52.0, host.safeAreaInsets.top + 6.0,
                                pill.frame.size.width, 30.0);
    }

    SLLog(@"FAKE| 已挂「伪装主页」（anchor=%@ frame=%@）",
          anchor ? NSStringFromClass([anchor class]) : @"nil",
          NSStringFromCGRect(pill.frame));

    // 导航栏这一刻通常还没布局完，稍后再对一次位
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ SLFakeRelayout(); });
}

// 导航栏滚动淡出时，自己那颗按钮跟着一起淡
static void (*o_navAlpha)(id, SEL, double, BOOL);
static void h_navAlpha(id self, SEL _cmd, double alpha, BOOL force) {
    if (o_navAlpha) o_navAlpha(self, _cmd, alpha, force);
    UIView *nav = (UIView *)self;
    UIView *pill = [nav.window viewWithTag:SLFakeTag];
    if (pill) pill.alpha = alpha;
}

static void (*o_detailAppear)(id, SEL, BOOL);
static void h_detailAppear(id self, SEL _cmd, BOOL animated) {
    if (o_detailAppear) o_detailAppear(self, _cmd, animated);

    // 这是「别人主页」这个类出现的第一刻，直接落闸，不等 0.15s 的页面缓存过期。
    // 少了这一行，刚 push 的那几帧仍按「在我页」处理，对方的资料会被换成我们的预设。
    sSLProfKindVal = -1;
    sSLProfGateUntil = 0;
    sSLProfOnMePage = NO;

    __weak UIViewController *wvc = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        UIViewController *vc = wvc;
        if (!vc) return;
        id um = SLProfCallObj(vc, @"userModel");
        NSString *uid = SLFakeNumText(um ? SLProfCallObj(um, @"userID") : nil);
        sSLFakeUID = uid.length ? uid : nil;   // 取不到就清空，绝不沿用上一个人的
        sSLFakeVC = vc;
        // 详情页已经出现了，确保记账是开着的（封面/头像那几条都靠它判断「现在在谁的主页」）
        if (!sSLCapOn && SLProfPageKindSlow() == -1) sSLCapOn = YES;
        if (uid.length && um) {
            // 把对方真实 model 留一份：头像直接拿它的对象，类型天然对
            if (!sSLFakeUsers) sSLFakeUsers = [NSMutableDictionary dictionary];
            if (sSLFakeUsers.count > 12) [sSLFakeUsers removeAllObjects];
            sSLFakeUsers[uid] = um;
            // 封面那组模型对象也顺手保留一份（这一屏此刻就是他的）
            id pf = SLProfCallObj(um, @"profileCover");
            if (![pf isKindOfClass:[NSArray class]] || ![(NSArray *)pf count])
                pf = SLProfCallObj(um, @"whiteProfileCover");
            if ([pf isKindOfClass:[NSArray class]] && [(NSArray *)pf count])
                SLCoverRemember(uid, pf, SLProfCoverURL(pf));
            SLFakeStore(uid, SLFakeHarvest(um));
        }
        SLFakeMount(vc);

        // 详情接口回来得晚，1.5 秒后再读取一遍，数字/背景图才齐
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            UIViewController *v2 = wvc;
            if (!v2) return;
            NSString *u2 = sSLFakeUID;
            if (!u2.length) return;
            id m2 = SLProfCallObj(v2, @"userModel");
            if (!m2) return;
            NSDictionary *hv = SLFakeHarvest(m2);
            if (hv.count) {
                SLFakeStore(u2, hv);
                SLLog(@"FAKE| 补抓 %@：%@ 项（%@）", u2, @(hv.count), hv[@"cover"] ? @"含背景" : @"无背景");
            }
        });
    });
}

#pragma mark - 容器进退（第二道门）
//
// 主判据是上面那个按可见页面判断的实时逻辑。这里再把「我」页容器的
// appear / disappear 挂上：万一以后版本类名不再是 Profile 开头，这条还能兜住，
// 而且日志里能直接看到容器有没有真的出现。

typedef struct { Class cls; SEL sel; IMP orig; } SLProfSlot;
static SLProfSlot sSLProfSlots[8];
static int sSLProfSlotCount = 0;

static IMP SLProfFindOrig(id self, SEL sel) {
    Class c = object_getClass(self);
    for (int i = 0; i < sSLProfSlotCount; i++)
        if (sSLProfSlots[i].sel == sel && sSLProfSlots[i].cls == c) return sSLProfSlots[i].orig;
    for (int i = 0; i < sSLProfSlotCount; i++)
        if (sSLProfSlots[i].sel == sel) return sSLProfSlots[i].orig;
    return NULL;
}

static void h_profEnterPage(id self, SEL _cmd, BOOL animated) {
    if (!sSLProfOnMePage) SLLog(@"PROF| 进入本人主页（%@）", NSStringFromClass([self class]));
    sSLProfOnMePage = YES;
    sSLProfGateUntil = 0;
    SLProfPanelCacheDrop();          // 已经从面板回到我页了
    sSLWasOnMe = YES;
    // 每次进来都算新的一代：作品要重新按对方 id 拉，不能因为「这个号刷过」就跳过
    sSLWorksGen++;
    IMP o = SLProfFindOrig(self, _cmd);
    if (o) ((void (*)(id, SEL, BOOL))o)(self, _cmd, animated);

    // 头图 / 头像 / 九宫格在页面出现时可能已经按真实资料配好了，这里补几遍：
    // 页面渲染、接口回填、列表复用都发生在这两三秒里，只补一次经常赶不上。
    // （真机上这个回调有时根本不触发，所以真正的兜底是 SLProfTick 的巡检）
    for (int i = 0; i < 3; i++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                     (int64_t)((0.55 + 0.9 * i) * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            SLProfTick();
        });
    }
}

// 总开关关掉那一刻的收尾。0.9.13 之前只是「不再替换」，界面和内存里还留着上一个人的东西：
// 贴上去的头像和背景图、作品管理器的目标 id、巡检状态。
// 用户的原话：「关闭伪装后，切换账号还有残留」。
static void SLProfOnMasterOff(void) {
    sSLWorkWant = nil;
    sSLProfHits = 0;
    sSLCoverWantURL = nil;
    sSLCoverWantImg = nil;
    sSLCoverAcctKey = nil;
    sSLCoverAcctImg = nil;
    sSLWorksGen++;
    sSLWasOnMe = NO;
    sSLOffTicks = 0;
    sSLProfOnMePage = NO;
    sSLProfGateUntil = 0;
    sSLMyModel = nil;
    if (sSLWorkSrc) [sSLWorkSrc removeAllObjects];
    // 已经贴到视图上的图（头像 / 背景）恢复原样，别留残影。
    // 延后一拍：关开关那一瞬间页面可能正在重建。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ SLProfResetPainted(); });
    SLLog(@"PROF| 总开关已关：清掉贴图 / 作品源 / 巡检状态（所有账号一起生效）");
}

static void h_profLeavePage(id self, SEL _cmd, BOOL animated) {
    if (sSLProfOnMePage) SLLog(@"PROF| 离开本人主页，恢复原样");
    sSLProfOnMePage = NO;
    sSLProfGateUntil = 0;
    IMP o = SLProfFindOrig(self, _cmd);
    if (o) ((void (*)(id, SEL, BOOL))o)(self, _cmd, animated);
}

#pragma mark - 驻留巡检（v0.9.2 的核心）
//
// 0.9.1 把「背景图 / 年龄地区 / 私密入口 / 作品重拉」全挂在容器的 viewDidAppear: 后面。
// 真机日志：整场都没有 `PROF| 进入本人主页` —— 39.9.0 这次根本没触发那个回调
// （容器早就在，或者压根走的是另一个类），于是这一整串静默不生效：
// 背景重启没图、年龄地区不动、私密入口还在、作品没人去踢。
//
// 不再赌回调：只要「我」页在，就每 0.8 秒确认一遍，缺什么补什么。
// 每一步内部都有「已经对了就立刻返回」的短路，稳定之后几乎不产生开销。

// v0.9.3：上一轮如果是被我们的异常带崩的，这一轮先保守一点 ——
// 只保留「只改值、不动结构」的活（封面上图 / 头像 / 数字），
// 文本改写、私密隐藏、作品重拉先停一轮，别再一进「我的」就闪退。
static BOOL sSLProfSafeMode = NO;

static NSString *SLProfCrashMarkPath(void) {
    NSString *dir = SLProfCacheDir();
    if (!dir.length) return nil;
    return [dir stringByAppendingPathComponent:@".prof_crash"];
}

static void SLProfWriteCrashMark(void) {
    NSString *p = SLProfCrashMarkPath();
    if (!p.length) return;
    [@"1" writeToFile:p atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}

static void SLProfCheckCrashMark(void) {
    NSString *p = SLProfCrashMarkPath();
    if (!p.length) return;
    NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:p error:NULL];
    if (!a) return;
    NSDate *d = a[NSFileModificationDate];
    NSTimeInterval age = d ? -[d timeIntervalSinceNow] : 1e9;
    [[NSFileManager defaultManager] removeItemAtPath:p error:NULL];
    if (age >= 0 && age < 1800) {
        sSLProfSafeMode = YES;
        SLLog(@"PROF| 上次异常退出（%d 分钟前），本次先走保守模式", (int)(age / 60));
    }
}

// ── 作品：切号后不用再手动下拉 ────────────────────────────────────────────────
//
// 「进页就刷」这条路 0.9.5 / 0.9.7 走过两次，两次都是我们的刷新和页面首刷撞在同一个
// dataSource 上，IGListKit 前后账对不上 → 信号级硬崩。所以这次条件卡得很死：
//   · 只在「我页」、页面已经站稳 2 秒以上（首刷肯定回来了）
//   · 只在列表里装的确实是别人的作品时动手
//   · 每次换号只拉一次，两次之间至少隔 6 秒
//   · 走抖音自己的下拉刷新入口（refreshDataIsPullRefresh:），它内部就是完整的
//     加载 → setDataSource: → adapter 更新，我们一步都不绕
// 换号后「作品还是上一个号的，要下拉才刷新」就是靠这条修掉的。
// 页面里那个网格（判断用户是不是正在自己下拉；正在拉就绝对不许再踢一次）
static UICollectionView *SLProfFindGrid(UIView *root) {
    NSMutableArray *q = [NSMutableArray arrayWithObject:root];
    int guard = 0;
    while (q.count && guard++ < 400) {
        UIView *v = q.firstObject;
        [q removeObjectAtIndex:0];
        if ([v isKindOfClass:[UICollectionView class]]) return (UICollectionView *)v;
        for (UIView *c in v.subviews) [q addObject:c];
    }
    return nil;
}

static NSTimeInterval sSLRefreshLastAt = 0;
static NSTimeInterval sSLSeenOnMeAt = 0;      // 这一轮开始停在「我」页的时刻（2 秒后才允许动手）
static int sSLRefreshKickedGen = -1;

static void SLProfKickRefreshIfStale(void) {
    if (![NSThread isMainThread]) return;
    if (sSLProfSafeMode) return;
    if (sSLProfKindVal != 1) { sSLSeenOnMeAt = 0; return; }   // 只在我页
    if (sSLRefreshKickedGen == sSLWorksGen) return;           // 这一代已经查过了
    NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
    // 站稳 2 秒再动手：页面自己的首刷必须已经回来，否则就是 0.9.5 那次硬崩
    if (sSLSeenOnMeAt <= 0) { sSLSeenOnMeAt = now; return; }
    if (now - sSLSeenOnMeAt < 2.0) return;
    if (now - sSLRefreshLastAt < 6.0) return;

    NSArray *vcs = SLProfWorksVCs();
    if (!vcs.count) return;
    UIViewController *vc = vcs.firstObject;
    if (!vc.isViewLoaded || !vc.view.window) return;

    id dm = SLProfCallObj(vc, @"dataManager");
    id ds = dm ? SLProfCallObj(dm, @"dataSource") : nil;
    if (![ds isKindOfClass:[NSArray class]] || ![(NSArray *)ds count]) return;

    // 该看到谁：作品伪装开着就是伪装对象，关着就是我自己
    NSString *expect = SLProfWorksEnabled() ? sSLWorkWant : nil;
    if (!expect.length) expect = sSLProfMyUID;
    if (!expect.length) return;

    NSUInteger n = [(NSArray *)ds count];
    NSUInteger probe = n < 6 ? n : 6;
    BOOL stale = NO;
    for (NSUInteger i = 0; i < probe; i++) {
        NSString *a = SLProfAwemeAuthorUID(((NSArray *)ds)[i]);
        if (a.length && ![a isEqualToString:expect]) { stale = YES; break; }
    }
    if (!stale) { sSLRefreshKickedGen = sSLWorksGen; return; }   // 已经对了，这一代不用再查

    // 用户自己正在下拉 / 正在惯性滚动：这一拍让开，等他停手再说（撞上就是硬崩）
    UICollectionView *grid = SLProfFindGrid(vc.view);
    if (grid && (grid.isDragging || grid.isTracking || grid.isDecelerating)) return;

    SEL pull = NSSelectorFromString(@"refreshDataIsPullRefresh:completion:");
    SEL plain = NSSelectorFromString(@"refreshDataWithCompletion:");
    Method m = [vc respondsToSelector:pull] ? class_getInstanceMethod(object_getClass(vc), pull) : NULL;
    if (!m && [vc respondsToSelector:plain])
        m = class_getInstanceMethod(object_getClass(vc), plain);
    if (!m) return;

    sSLRefreshKickedGen = sSLWorksGen;
    sSLRefreshLastAt = now;
    SLProfStep(@"works.refresh");
    SLLog(@"WORKS| 列表还是别人的（该看到 %@），替用户拉一次（走抖音自己的下拉刷新入口）", expect);
    @try {
        // 静态 block：放在堆上活一辈子。栈上的 block 被对方存起来、等我们返回之后再调用，
        // 那就是一块野内存（信号级崩溃，连异常都抓不到）。
        static void (^done)(void) = nil;
        if (!done) done = [^{} copy];
        if (sel_isEqual(method_getName(m), pull)) {
            ((void (*)(id, SEL, BOOL, id))method_getImplementation(m))(vc, pull, YES, done);
        } else {
            ((void (*)(id, SEL, id))method_getImplementation(m))(vc, plain, done);
        }
    } @catch (NSException *e) {
        SLLog(@"WORKS| 替用户刷新时出异常：%@", e.reason ?: @"?");
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ SLProfStepDone(@"works.refresh"); });
}

// ── 关掉总开关后：把页面上残留的「预设文字 / 预设头像」刷回真实值 ──────────────
//
// 关掉之后所有 getter 都返回真值，所以「问页面要 model」拿到的就是真名 / 真简介，
// 剩下的事只是把还写着预设内容的那几处换回来。以前这里什么都不做，
// 用户看到的就是「关掉伪装、切换账号后名字头像简介还是伪装的」。
static NSDictionary *SLProfFakeNames(void) {
    static NSDictionary *sCache = nil;
    static NSTimeInterval sUntil = 0;
    NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
    if (sCache && now < sUntil) return sCache;
    sUntil = now + 3.0;
    NSMutableDictionary *map = [NSMutableDictionary dictionary];
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSString *prefix = [SLProfKeyRealNick stringByAppendingString:@"."];
    for (NSString *k in [d dictionaryRepresentation]) {
        if (![k isKindOfClass:[NSString class]] || ![k hasPrefix:prefix]) continue;
        if (k.length <= prefix.length) continue;
        NSString *uid = [k substringFromIndex:prefix.length];
        id r = [d objectForKey:k];
        if (![r isKindOfClass:[NSString class]] || ![(NSString *)r length]) continue;
        NSString *fake = SLProfStrForUID(SLProfKeyNickname, uid);
        if (fake.length && ![fake isEqualToString:r]) map[fake] = r;
    }
    NSString *curFake = SLProfStr(SLProfKeyNickname);
    if (curFake.length && sSLMyRealNick.length && ![curFake isEqualToString:sSLMyRealNick])
        map[curFake] = sSLMyRealNick;
    sCache = [map copy];
    return sCache;
}

static NSSet *SLProfFakeSignatures(void) {
    static NSSet *sCache = nil;
    static NSTimeInterval sUntil = 0;
    NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
    if (sCache && now < sUntil) return sCache;
    sUntil = now + 3.0;
    NSMutableSet *set = [NSMutableSet set];
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSString *prefix = [SLProfKeyRealNick stringByAppendingString:@"."];
    for (NSString *k in [d dictionaryRepresentation]) {
        if (![k isKindOfClass:[NSString class]] || ![k hasPrefix:prefix]) continue;
        if (k.length <= prefix.length) continue;
        NSString *uid = [k substringFromIndex:prefix.length];
        NSString *sig = SLProfStrForUID(SLProfKeySignature, uid);
        if (sig.length) [set addObject:sig];
    }
    NSString *curSig = SLProfStr(SLProfKeySignature);
    if (curSig.length) [set addObject:curSig];
    sCache = [set copy];
    return sCache;
}

static void SLProfRestoreRealOnMe(void) {
    if (![NSThread isMainThread]) return;
    if (SLProfileEnabled()) return;                     // 只在关掉的时候干活
    NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
    if (now > sSLRestoreUntil) return;                  // 只在关掉 / 换号后的几秒内跑
    if (SLProfPageKind() != 1) return;
    static NSTimeInterval sLast = 0;
    if (now - sLast < 0.9) return;
    sLast = now;

    UIViewController *top = SLProfTopVC();
    if (!top.isViewLoaded || !top.view.window) return;
    id um = SLProfCallObj(top, @"userModel");
    id rn = SLProfCallObj(um, @"nickname");
    id rs = SLProfCallObj(um, @"signature");
    NSString *realNick = [rn isKindOfClass:[NSString class]] ? rn : nil;
    NSString *realSig  = [rs isKindOfClass:[NSString class]] ? rs : nil;

    NSDictionary *names = SLProfFakeNames();
    NSSet *sigs = SLProfFakeSignatures();
    if (names.count || sigs.count) {
        int changed = 0, seen = 0;
        NSMutableArray *stack = [NSMutableArray arrayWithObject:top.view];
        int guard = 0;
        while (stack.count && guard++ < 1500) {
            UIView *v = stack.lastObject;
            [stack removeLastObject];
            if ([v isKindOfClass:[UILabel class]]) {
                UILabel *lb = (UILabel *)v;
                NSString *tx = lb.text.length ? lb.text : lb.attributedText.string;
                seen++;
                if (tx.length && realNick.length && names[tx] && ![tx isEqualToString:realNick]) {
                    lb.text = realNick;
                    changed++;
                } else if (tx.length && realSig.length && [sigs containsObject:tx] &&
                           ![tx isEqualToString:realSig]) {
                    lb.text = realSig;
                    changed++;
                }
            }
            [stack addObjectsFromArray:v.subviews];
        }
        if (changed) SLLog(@"PROF| 关掉后把 %d 处残留文字刷回真实值（扫了 %d 个标签）", changed, seen);
    }

    // 头像：把大方形那颗按「页面上真实 model」的地址重新贴一次（只贴一次，别每拍重下）
    NSString *realAv = SLProfAvatarURL(um);
    static NSString *sLastAv = nil;
    if (realAv.length && ![realAv isEqualToString:sLastAv]) {
        CGFloat w = 0;
        UIImageView *iv = SLProfBigSquareImage(top.view, top.view.window, &w);
        if (iv && w >= 44.0) {
            sLastAv = [realAv copy];
            SLPaint(iv, realAv);
            SLLog(@"PROF| 关掉后把头像按真实地址重贴一次");
        }
    }
    SLProfResetPainted();     // 我们自己贴过、还没还原的（背景 / 头像）一次性还原
}

static BOOL sSLProfLastOn = YES;      // 上一拍总开关的状态（用来抓「刚被关掉」那一下）

static void SLProfTick(void) {
    if (![NSThread isMainThread]) return;
    static BOOL sInTick = NO;
    if (sInTick) return;              // 定时器在 CommonModes 里，滚动时会重入，必须挡一下
    sInTick = YES;

    // 每一步单独兜异常：万一抖音某个版本在某个环节抛异常，
    // 顶多是这一项不生效，不能把整个 App 带走。
#define SL_TICK_STEP(NAME, CODE)                                          \
    @try { CODE; }                                                        \
    @catch (NSException *e) {                                             \
        static BOOL sOnce_##NAME = NO;                                     \
        if (!sOnce_##NAME) { sOnce_##NAME = YES;                           \
            SLLog(@"PROF| 巡检「%s」出异常：%@", #NAME, e.reason ?: @"?"); } \
    }

    if (!SLProfileEnabled()) {
        if (sSLProfLastOn) { sSLProfLastOn = NO; SLProfOnMasterOff();
                             sSLRestoreUntil = [NSProcessInfo processInfo].systemUptime + 8.0; }
        // 关掉之后也不能就此撒手：界面上还写着预设的名字 / 简介、头像还是预设那张，
        // 换号后作品还停在上一个伪装对象上。这两件事必须在关掉的路径上也跑。
        SL_TICK_STEP(offrestore, SLProfRestoreRealOnMe());
        SL_TICK_STEP(offworks,   SLProfKickRefreshIfStale());
        sSLWasOnMe = NO; sInTick = NO;
        return;
    }
    sSLProfLastOn = YES;

    // 账号切换面板不在「我」页，得在下面的提前 return 之前处理
    SLProfFixAccountPanelIfVisible();

    int kind = SLProfPageKind();
    // 「我页出现过」这个闩只有严格门会放下；离开后如果没人再走严格门，它会一直开着，
    // 于是在别的 tab 上也继续替换。连续三拍看不见我页就自己收掉（页面切换那 1~2 拍不算）。
    if (kind == 0 && !sSLProfTopIsOurs) {
        if (++sSLOffTicks >= 3) sSLProfOnMePage = NO;
    } else {
        sSLOffTicks = 0;
    }
    BOOL onMe = (kind == 1) || (sSLProfKindVal == 1) || sSLProfOnMePage;
    if (!onMe || !SLProfGateLoose()) {
        if (sSLWasOnMe) { sSLWasOnMe = NO; SLLog(@"PROF| 我页不在，巡检待机"); }
        sInTick = NO;
        return;
    }
    if (!sSLWasOnMe) {
        sSLWasOnMe = YES;
        // 每次回到「我」页都算新的一代：作品要按对方 id 重新判一次
        sSLWorksGen++;
        // 作品那边「页面站稳了没有」从这一刻起算，别跟首刷抢
        sSLOnMeSince = [NSProcessInfo processInfo].systemUptime;
        SLLog(@"PROF| 我页在，开始驻留巡检（缺什么补什么）%@", sSLProfSafeMode ? @"· 保守模式" : @"");
    }

    sSLTickCount++;

    if (!sSLProfSafeMode) SL_TICK_STEP(statfix, SLProfFixStatLabels());
    SL_TICK_STEP(cover,   SLProfCoverPrefetch(); SLProfForceCover());
    if (!sSLProfSafeMode) SL_TICK_STEP(works, SLProfWorksWatch());
    if (!sSLProfSafeMode) SL_TICK_STEP(refresh, SLProfKickRefreshIfStale());
    if (sSLTickCount % 4 == 0) SL_TICK_STEP(avatar, SLProfPaintAvatar());
#undef SL_TICK_STEP

    sInTick = NO;
}

static void SLProfStartTicker(void) {
    static BOOL sStarted = NO;
    if (sStarted) return;
    sStarted = YES;
    NSTimer *t = [NSTimer timerWithTimeInterval:0.8 repeats:YES
                                          block:^(NSTimer *timer) { (void)timer; SLProfTick(); }];
    // CommonModes：滚动时也要跑，不然一滑就停摆
    [[NSRunLoop mainRunLoop] addTimer:t forMode:NSRunLoopCommonModes];
}

static void SLProfHookPageLifecycle(Class cls) {
    if (!cls) return;
    NSString *name = NSStringFromClass(cls);
    Method a = SLProfExact(cls, @selector(viewDidAppear:));
    if (a) {
        if (sSLProfSlotCount < 8)
            sSLProfSlots[sSLProfSlotCount++] = (SLProfSlot){ cls, @selector(viewDidAppear:), method_getImplementation(a) };
        method_setImplementation(a, (IMP)h_profEnterPage);
        SLLog(@"PROF| 已挂 viewDidAppear: @ %@", name);
    }
    Method d = SLProfExact(cls, @selector(viewWillDisappear:));
    if (d) {
        if (sSLProfSlotCount < 8)
            sSLProfSlots[sSLProfSlotCount++] = (SLProfSlot){ cls, @selector(viewWillDisappear:), method_getImplementation(d) };
        method_setImplementation(d, (IMP)h_profLeavePage);
        SLLog(@"PROF| 已挂 viewWillDisappear: @ %@", name);
    }
}

#pragma mark - 装配

// 换号闪退如果真是我们引起的，至少要留下是什么异常、炸在哪一行。
// 只挂未捕获异常（ObjC 异常都能抓到），不改信号处理。
static void SLProfUncaught(NSException *e) {
    NSString *name = e.name ?: @"?";
    NSString *reason = e.reason ?: @"?";
    NSString *stack = [[e callStackSymbols] componentsJoinedByString:@"\n"];
    SLLog(@"CRASH| %@: %@\n%@", name, reason, stack);
    // 留个记号：下次启动先走保守模式，别一进「我的」就再崩一遍
    SLProfWriteCrashMark();
}

static void SLNetProbe(void);   // 0.10.8 取数通路探测：切后台线程预热，先给原型

void SLProfileStart(void) {
    if (sSLProfStarted) return;
    sSLProfStarted = YES;
    NSSetUncaughtExceptionHandler(&SLProfUncaught);
    SLProfCheckCrashMark();    // 上次挂在我们的异常里？这轮先保守
    SLProfCheckStepMark();     // 上次是硬崩？看看死在哪个危险动作上

    SLProfMigrateLegacy();     // 老版本的单账号预设搬到 owner 名下，只做一次

    Class user = objc_getClass("AWEUserModel");
    SLProfHookGetter(user, @selector(nickname), (IMP)h_nickname, (IMP *)&o_nickname, @"nickname");
    SLProfHookGetter(user, @selector(signature), (IMP)h_signature, (IMP *)&o_signature, @"signature");
    SLProfHookGetter(user, NSSelectorFromString(@"uniqueIDForShow"),
                     (IMP)h_uniqueID, (IMP *)&o_uniqueID, @"uniqueIDForShow");
    SLProfHookGetter(user, NSSelectorFromString(@"awemeCount"),
                     (IMP)h_awemeCount, (IMP *)&o_awemeCount, @"awemeCount");
    SLProfHookGetter(user, NSSelectorFromString(@"followingCount"),
                     (IMP)h_followingCount, (IMP *)&o_followingCount, @"followingCount");
    SLProfHookGetter(user, NSSelectorFromString(@"followerCount"),
                     (IMP)h_followerCount, (IMP *)&o_followerCount, @"followerCount");
    SLProfHookGetter(user, NSSelectorFromString(@"followerCountStr"),
                     (IMP)h_followerCountStr, (IMP *)&o_followerCountStr, @"followerCountStr");
    SLProfHookGetter(user, NSSelectorFromString(@"favoritingCount"),
                     (IMP)h_favoritingCount, (IMP *)&o_favoritingCount, @"favoritingCount");
    SLProfHookGetter(user, NSSelectorFromString(@"friendCount"),
                     (IMP)h_friendCount, (IMP *)&o_friendCount, @"friendCount");
    SLProfHookGetter(user, NSSelectorFromString(@"totalFavoriteStr"),
                     (IMP)h_totalFavoriteStr, (IMP *)&o_totalFavoriteStr, @"totalFavoriteStr");
    SLProfHookBoolGetter(user, NSSelectorFromString(@"shouldShowUniqueID"),
                         (IMP)h_shouldShowUniqueID, (IMP *)&o_shouldShowUniqueID, @"shouldShowUniqueID");

    // header 里那行「抖音号：xxx」由 id 组件自己拼，不读 model 的 getter
    Class idComp = objc_getClass("AWEProfileHeaderIdContentComponent_NEWAPI");
    SLProfHookGetter(idComp, @selector(idStr), (IMP)h_headerIDStr, (IMP *)&o_headerIDStr, @"header.idStr");

    // 获赞 / 互关 / 朋友 / 作品 / 粉丝 / 关注：数字由各自的统计组件算，截这里才改得动
    SLProfHookOneObj(objc_getClass("AWEProfileSocialStatisticPraiseComponent"),
                     NSSelectorFromString(@"displayCountForItem:"),
                     (IMP)h_praiseText, (IMP *)&o_praiseText, @"praise.displayCount");
    SLProfHookOneObj(objc_getClass("AWEProfileSocialStatisticMutualComponent"),
                     NSSelectorFromString(@"displayCountForItem:"),
                     (IMP)h_mutualText, (IMP *)&o_mutualText, @"mutual.displayCount");
    SLProfHookOneObj(objc_getClass("AWEProfileSocialStatisticFriendComponent"),
                     NSSelectorFromString(@"displayCountForItem:"),
                     (IMP)h_friendText, (IMP *)&o_friendText, @"friend.displayCount");
    SLProfHookOneObj(objc_getClass("AWEProfileSocialStatisticPlayComponent"),
                     NSSelectorFromString(@"displayCountForItem:"),
                     (IMP)h_playText, (IMP *)&o_playText, @"play.displayCount");
    SLProfHookOneObj(objc_getClass("AWEProfileSocialStatisticFansComponent"),
                     NSSelectorFromString(@"displayCountForItem:"),
                     (IMP)h_fansText, (IMP *)&o_fansText, @"fans.displayCount");
    SLProfHookOneObj(objc_getClass("AWEProfileSocialStatisticFollowComponent"),
                     NSSelectorFromString(@"displayCountForItem:"),
                     (IMP)h_followText, (IMP *)&o_followText, @"follow.displayCount");

    // 主页背景图：profileCover 是真正的数据源；视图层两个入口也兜住
    {
        SLProfHookGetter(user, NSSelectorFromString(@"profileCover"),
                         (IMP)h_profileCover, (IMP *)&o_profileCover, @"profileCover");
        SLProfHookGetter(user, NSSelectorFromString(@"whiteProfileCover"),
                         (IMP)h_whiteProfileCover, (IMP *)&o_whiteProfileCover, @"whiteProfileCover");

        Class cover = objc_getClass("AWEProfileBannerBGCoverView");
        Method l = cover ? SLProfExact(cover, NSSelectorFromString(@"configWithCoverList:")) : NULL;
        if (l && method_getNumberOfArguments(l) == 3) {
            o_coverList = (void (*)(id, SEL, id))method_getImplementation(l);
            method_setImplementation(l, (IMP)h_coverList);
            SLLog(@"PROF| 已挂 cover.configCoverList @ AWEProfileBannerBGCoverView");
        } else {
            SLLog(@"PROF| 跳过 cover.configCoverList：类或方法不存在");
        }
        Method m = cover ? SLProfExact(cover, NSSelectorFromString(@"configWithURLList:lightColorList:darkColorList:")) : NULL;
        if (m && method_getNumberOfArguments(m) == 5) {
            o_coverConfig = (void (*)(id, SEL, id, id, id))method_getImplementation(m);
            method_setImplementation(m, (IMP)h_coverConfig);
            SLLog(@"PROF| 已挂 cover.configURLList @ AWEProfileBannerBGCoverView");
        } else {
            SLLog(@"PROF| 跳过 cover.configURLList：类或方法不存在");
        }
        // 直接收图的那个入口：换成对方的图最稳的一条路
        Method ci = cover ? SLProfExact(cover, NSSelectorFromString(@"configWithImage:")) : NULL;
        if (ci && method_getNumberOfArguments(ci) == 3) {
            o_coverImage = (void (*)(id, SEL, id))method_getImplementation(ci);
            method_setImplementation(ci, (IMP)h_coverImage);
            SLLog(@"PROF| 已挂 cover.configImage @ AWEProfileBannerBGCoverView");
        } else {
            SLLog(@"PROF| 跳过 cover.configImage：类或方法不存在");
        }
        // 每次布局后再确认一次：抖音自己那张图后到也不会把我们盖掉
        Method ly = cover ? SLProfExact(cover, @selector(layoutSubviews)) : NULL;
        if (ly && method_getNumberOfArguments(ly) == 2) {
            o_coverLayout = (void (*)(id, SEL))method_getImplementation(ly);
            method_setImplementation(ly, (IMP)h_coverLayout);
            SLLog(@"PROF| 已挂 cover.layoutSubviews @ AWEProfileBannerBGCoverView");
        } else {
            SLLog(@"PROF| 跳过 cover.layoutSubviews：类或方法不存在");
        }
    }

    // 头像：我页读头像时返回对方 model 的那份对象（没有就用保存的 URL 重建）
    {
        Class user2 = objc_getClass("AWEUserModel");
        SLProfHookGetter(user2, NSSelectorFromString(@"avatarThumb"),
                         (IMP)h_avThumb, (IMP *)&o_avThumb, @"avatarThumb");
        SLProfHookGetter(user2, NSSelectorFromString(@"avatarMedium"),
                         (IMP)h_avMedium, (IMP *)&o_avMedium, @"avatarMedium");
        SLProfHookGetter(user2, NSSelectorFromString(@"avatarLarger"),
                         (IMP)h_avLarger, (IMP *)&o_avLarger, @"avatarLarger");
        SLProfHookGetter(user2, NSSelectorFromString(@"avatar168"),
                         (IMP)h_av168, (IMP *)&o_av168, @"avatar168");
        SLProfHookGetter(user2, NSSelectorFromString(@"avatar300"),
                         (IMP)h_av300, (IMP *)&o_av300, @"avatar300");
    }

    // 认证 / 学校：跟着对方走。
    // 性别 / 年龄 / 地区整块已按用户要求删除（0.9.11）：设置项、资料标签改写、
    // header 文本改写、model 上的 getter 钩子全部不再存在，页面上那排就是抖音原样。
    {
        Class u3 = objc_getClass("AWEUserModel");
        SLProfHookGetter(u3, NSSelectorFromString(@"verifyInfo"),
                         (IMP)h_verifyInfo, (IMP *)&o_verifyInfo, @"verifyInfo");
        SLProfHookGetter(u3, NSSelectorFromString(@"customVerifyInfo"),
                         (IMP)h_customVerifyInfo, (IMP *)&o_customVerifyInfo, @"customVerifyInfo");
        SLProfHookGetter(u3, NSSelectorFromString(@"schoolName"),
                         (IMP)h_schoolName, (IMP *)&o_schoolName, @"schoolName");
    }

    // 获赞 / 粉丝 / 关注 / 互关：header 统计 cell 收文本的那一环（大数字兜底）
    for (NSString *cn in @[@"AWEProfileHeaderSocialStatisticCollectionViewCell",
                           @"AWEProfileHeaderSocialStatisticCollectionViewCellV2"]) {
        Class cc = objc_getClass(cn.UTF8String);
        if (!cc) continue;
        SLProfHookOneObjVoid(cc, @"updateFavoritedCount:",
                             (IMP)h_cellFav, (IMP *)&o_cellFav, @"statCell.praise");
        SLProfHookOneObjVoid(cc, @"updateFansCount:",
                             (IMP)h_cellFans, (IMP *)&o_cellFans, @"statCell.fans");
        SLProfHookOneObjVoid(cc, @"updateFollowCount:",
                             (IMP)h_cellFollow, (IMP *)&o_cellFollow, @"statCell.follow");
        SLProfHookOneObjVoid(cc, @"updateFriendsCount:",
                             (IMP)h_cellFriend, (IMP *)&o_cellFriend, @"statCell.friend");
    }

    // 账号切换面板：39.9.0 那个面板（DYAQuickSwitchMultiAccountViewController）里
    // 每个号的 cell 不一定拿 AWEUserModel，可能是账号模块自己的 model ——
    // 挂在 AWEUserModel 上的 nickname 追不上它们，框里「没切到的号」就还原成真名。
    // 这里把类名带 Account、自己又实现 nickname 的类一起挂上（只对「非当前账号 + 存过预设」生效）。
    {
        // 0.9.13：这里原来是 objc_getClassList 全库扫描（抖音 20 多万个类），
        // 而且会把所有类 realize 一遍 —— 启动那一下卡死的主要就是它和下面 PLAY 那次。
        // 实际挂上的类就是固定的这几个（0.9.12 日志里列得清清楚楚），改成白名单，零开销。
        static const char *kAcctClasses[] = {
            "DYVCDAccountManagementCellViewModel",
            "DYAQuickSwitchMultiAccountCellViewModel",
            "DYAQuickSwitchAccountCellViewModel",
            "AWEAccountSwitchCellViewModel",
            "AWEAccountManagementCellViewModel",
            "DYVCDAccountManagementCell",
            "AWEXBridgeAccountService",
            "AWEIMMessageAccountCardProps",
            "INPaymentAccount",
            "AWEIMOfficialAccountCardContentComponent",
            "BDXBridgeAccountGetUserInfoByCookieResponse",
            "BDXBridgeAccountGetHistoryUserInfoResponse",
            "DYAAwemeAccountModel",
            "AWEAccountModel",
            "DYAUserAccountModel",
            // 注意：绝不能把 AWEUserModel 放进来 —— 它的 nickname 已经挂了 h_nickname，
            // 再叠一层会在非面板页（别人主页）把名字也按预设改掉，等于复发刚才那个 bug。
        };
        int hit = 0;
        for (size_t i = 0; i < sizeof(kAcctClasses) / sizeof(kAcctClasses[0]); i++) {
            Class c = objc_getClass(kAcctClasses[i]);
            if (!c) continue;
            SLProfHookAcctFields(c);
            hit++;
        }
        SLLog(@"PROF| 账号面板：白名单 %d 个类，共挂 %d 个字段 getter（名字 / 头像 / 数字，不再全库扫描）",
              hit, sAcctHookN);
    }

    // 别人主页：挂 viewDidAppear:，把「伪装主页」胶囊挂上去
    {
        Class detail = objc_getClass("AWEUserDetailViewControllerV2");
        Method m = detail ? SLProfExact(detail, @selector(viewDidAppear:)) : NULL;
        if (m) {
            o_detailAppear = (void (*)(id, SEL, BOOL))method_getImplementation(m);
            method_setImplementation(m, (IMP)h_detailAppear);
            SLLog(@"PROF| 已挂 viewDidAppear: @ AWEUserDetailViewControllerV2（伪装主页）");
        } else {
            SLLog(@"PROF| 跳过伪装主页：AWEUserDetailViewControllerV2 无 viewDidAppear:");
        }
        // 导航栏淡出时把我们的按钮一起带走
        Class nav = objc_getClass("AWEProfileNavigationContainerView");
        Method nm = nav ? SLProfExact(nav, NSSelectorFromString(@"updateWithAlpha:force:")) : NULL;
        if (nm && method_getNumberOfArguments(nm) == 4) {
            o_navAlpha = (void (*)(id, SEL, double, BOOL))method_getImplementation(nm);
            method_setImplementation(nm, (IMP)h_navAlpha);
            SLLog(@"PROF| 已挂 nav.updateWithAlpha:force:");
        } else {
            SLLog(@"PROF| 跳过 nav.opacity：没有 updateWithAlpha:force:");
        }
    }

    // 作品列表（含每条封面的播放量）：别人主页记住 dataSource，我页换成他的
    {
        Class posts = objc_getClass("AWEUserPostsDataManager");
        if (posts) {
            // 记下这个 data manager 属于谁
            Method im = SLProfExact(posts, NSSelectorFromString(@"initWithUserID:secUserID:"));
            if (im && method_getNumberOfArguments(im) == 4) {
                o_postsInit = (id (*)(id, SEL, id, id))method_getImplementation(im);
                method_setImplementation(im, (IMP)h_postsInit);
                SLLog(@"PROF| 已挂 posts.initWithUserID:secUserID:");
            }
            Method sd = SLProfExact(posts, NSSelectorFromString(@"setDataSource:"));
            if (sd && method_getNumberOfArguments(sd) == 3) {
                o_postsSetDS = (void (*)(id, SEL, id))method_getImplementation(sd);
                method_setImplementation(sd, (IMP)h_postsSetDS);
                SLLog(@"PROF| 已挂 posts.setDataSource:");
            }
            Method gd = SLProfExact(posts, NSSelectorFromString(@"dataSource"));
            if (gd) {
                SLProfHookGetter(posts, NSSelectorFromString(@"dataSource"),
                                 (IMP)h_postsDS, (IMP *)&o_postsDS, @"posts.dataSource");
            }
            // 请求里的那两个人：换成对方的，服务器就按对方 id 返回作品
            SLProfHookGetter(posts, NSSelectorFromString(@"userID"),
                             (IMP)h_postsUID, (IMP *)&o_postsUID, @"posts.userID");
            SLProfHookGetter(posts, NSSelectorFromString(@"secUserID"),
                             (IMP)h_postsSec, (IMP *)&o_postsSec, @"posts.secUserID");
            SLProfHookGetter(posts, NSSelectorFromString(@"commonParams"),
                             (IMP)h_postsParams, (IMP *)&o_postsParams, @"posts.commonParams");
        } else {
            SLLog(@"PROF| 跳过作品列表：AWEUserPostsDataManager 不存在");
        }
    }

    // 封面播放量：全类扫描要遍历抖音二十多万个类，放在启动这一下会明显拖慢首屏。
    // 延后 1.5s（首屏画完）再扫；列表回来时另有一条「按真对象现挂」的路，不会漏。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ SLProfHookStatsPlayAll(); });

    // 「我」页容器：挂 appear / disappear 当第二道门，并留下现场日志
    SLProfHookPageLifecycle(objc_getClass("AWEProfileTabContainerViewController"));
    SLProfHookPageLifecycle(objc_getClass("AWEProfileMergedTabContainerViewController"));
    SLProfHookPageLifecycle(objc_getClass("AWEProfileBaseContainerViewController"));

    // 精确播放量（0.10.4）：TikHub 的值比作品列表晚到，格子重配时按缓存补一次。
    // 只认「已经实现的类」，方法签名不符就跳过，宁可不挂也不乱改别人的 cell。
    for (NSString *cn in @[@"AWEDetailAwemeCollectionViewCell",
                           @"AWEAwemeCollectionViewCell",
                           @"AWEAwemeDetailCollectionViewCell"]) {
        Class c = objc_getClass(cn.UTF8String);
        if (!c) continue;
        Method m = SLProfExact(c, NSSelectorFromString(@"configCell:index:model:"));
        if (!m || method_getNumberOfArguments(m) != 4) continue;
        char *rt = method_copyReturnType(m);
        BOOL isVoid = rt && rt[0] == 'v';
        if (rt) free(rt);
        if (!isVoid) continue;
        char a3[8] = {0};
        method_getArgumentType(m, 3, a3, sizeof(a3));
        if (a3[0] != '@') continue;
        o_cellConfig = (void (*)(id, SEL, NSInteger, id))method_getImplementation(m);
        method_setImplementation(m, (IMP)h_cellConfig);
        SLLog(@"PLAY| 已挂 configCell:index:model: @ %@（TikHub 真值补写）", cn);
        break;
    }

    // 后台补到新播放量后，把当前作品列表里的统计对象就地改一遍（不 reload、不动 dataSource）
    [[NSNotificationCenter defaultCenter] addObserverForName:SLPlayCacheDidUpdateNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(__unused NSNotification *note) {
        if (!SLProfileEnabled()) return;
        for (UIViewController *vc in SLProfWorksVCs()) {
            id dm = SLProfCallObj(vc, @"dataManager");
            id ds = dm ? SLProfCallObj(dm, @"dataSource") : nil;
            if (ds) @try { SLProfSpoofPlayInList(ds); }
                    @catch (__unused NSException *e) {}
        }
    }];

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
        SLNetProbe();
    });

    SLLog(@"PROF| ==== 主页伪装 v%@ · 已挂载 · 快照 %lu 个 ====", SLProfVersion, (unsigned long)SLSnapList().count);
    SLProfStartTicker();       // 0.8s 驻留巡检：不依赖任何一次 viewDidAppear 恰好触发
    // 账号要等我页出现才认得出，晚点再打一行状态，免得开局那行永远是「账号 ?」
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        SLLog(@"PROF| 状态：开=%d · 账号 %@ · 已填 %ld 项 · 作品源 %@",
              SLProfileEnabled(), sSLCurAcct ?: @"?", (long)SLProfileFilledCount(),
              sSLWorkWant.length ? sSLWorkWant : @"无");
    });

    UIViewController *top = SLProfTopVC();
    SLLog(@"PROF| 启动时顶层页面 = %@", top ? NSStringFromClass([top class]) : @"nil");
}

#pragma mark - 编辑器

// 总开关的唯一写入点（编辑页开关、环形扇短按都走这里）。
// 关掉时除了清场，还要把「恢复真实值」的窗口打开 —— 巡检只在那个窗口里
// 把页面上残留的预设名字 / 头像刷回真值，不然会一直挂到下次重进主页。
void SLProfileSetEnabled(BOOL on) {
    BOOL was = SLProfileEnabled();
    SLProfSetBoolGlobal(on, SLProfKeyEnabled);
    if (on) {
        SLLog(@"PROF| 总开关 = 1（全局）");
        // 已经停在「我」页就立刻换背景；其余字段下一拍巡检会套用
        if (was != on) { if (SLProfGate()) SLProfForceCover(); }
        return;
    }
    if (was) {
        SLProfOnMasterOff();                             // 清贴图 / 作品源 / 巡检状态
        sSLRestoreUntil = [NSProcessInfo processInfo].systemUptime + 8.0;
    }
    SLLog(@"PROF| 总开关 = 0（全局）");
}

#pragma mark - 在线拉资料（0.10.4）

// 走抖音自己的网络栈：签名、cookie、common params 全由 App 负责，
// 我们只提供 sec_user_id / unique_id。拉不到就老老实实说一句，不猜、不造。
// 0.10.8：取数通路改成「探测」。0.10.7 写死 AWENetworkService，真机日志
// 直接打「这个版本找不到网络服务」——类根本不在。这里先在几个已知类名里找，
// 找不到就把全库类表扫一遍：凡是「能拿到单例 + 有 getWithURLString:params:completion:」
// 的类就接管，并把探测结果写进日志，下一次真机就知道真正该用哪个。
static id sSLNetSvc = nil;
static NSString *sSLNetSel = nil;
static BOOL sSLNetProbed = NO;

static NSArray<NSString *> *SLNetSels(void) {
    return @[@"getWithURLString:params:completion:",
             @"getWithURLString:params:completionBlock:",
             @"getWithURLString:params:completionHandler:",
             @"getWithURLString:params:callback:",
             @"getWithURL:params:completion:",
             @"requestWithURLString:params:completion:",
             @"requestWithURL:params:completion:",
             @"getWithPath:params:completion:"];
}

static id SLNetSingleton(Class c) {
    for (NSString *n in @[@"sharedInstance", @"sharedService", @"defaultService",
                          @"sharedManager", @"defaultManager", @"shared", @"service"]) {
        SEL sel = NSSelectorFromString(n);
        if (![c respondsToSelector:sel]) continue;
        id o = ((id (*)(id, SEL))objc_msgSend)(c, sel);
        if (o) return o;
    }
    return nil;
}

static void SLNetProbe(void) {
    if (sSLNetProbed) return;
    sSLNetProbed = YES;

    // 1) 已知类名先试，代价最小
    for (NSString *cn in @[@"AWENetworkService", @"AWEHttpService", @"AWEAPIService",
                           @"AWENetworkManager", @"AWEUserService"]) {
        Class c = NSClassFromString(cn);
        if (!c) continue;
        id svc = SLNetSingleton(c);
        if (!svc) continue;
        for (NSString *selName in SLNetSels()) {
            if (![svc respondsToSelector:NSSelectorFromString(selName)]) continue;
            sSLNetSvc = svc;
            sSLNetSel = selName;
            SLLog(@"PROF| 网络服务：%@ -%@ · 已知类名命中", cn, selName);
            return;
        }
    }

    // 2) 全库探测：名字带 Network / Service / API，且实例上真有取数方法
    int total = objc_getClassList(NULL, 0);
    if (total <= 0) { SLLog(@"PROF| 网络服务：类表为空"); return; }
    Class *classes = (Class *)malloc(sizeof(Class) * (size_t)total);
    if (!classes) { SLLog(@"PROF| 网络服务：类表分配失败"); return; }
    total = objc_getClassList(classes, total);

    int logged = 0;
    for (int i = 0; i < total && !sSLNetSvc; i++) {
        Class c = classes[i];
        NSString *cn = NSStringFromClass(c);
        if (!cn.length || [cn hasPrefix:@"_"]) continue;

        for (NSString *selName in SLNetSels()) {
            if (!class_getInstanceMethod(c, NSSelectorFromString(selName))) continue;
            BOOL nameHit = ([cn rangeOfString:@"Network"].location != NSNotFound ||
                            [cn rangeOfString:@"Service"].location != NSNotFound ||
                            [cn rangeOfString:@"API"].location != NSNotFound);
            if (logged < 12) {
                logged++;
                SLLog(@"PROF| 网络候选：%@ -%@%@", cn, selName, nameHit ? @"（名字也像）" : @"");
            }
            id svc = SLNetSingleton(c);
            if (!svc) continue;
            sSLNetSvc = svc;
            sSLNetSel = selName;
            SLLog(@"PROF| 网络服务：%@ -%@ · 全库探测命中", cn, selName);
            break;
        }
    }
    free(classes);
    if (!sSLNetSvc) SLLog(@"PROF| 网络服务：全库 %d 个类里没找到能用的取数方法", total);
}

// 发一个 GET；没探测到通路就返回 NO，调用方自己回落
static BOOL SLNetSend(NSString *url, NSDictionary *params, void (^cb)(id, id)) {
    SLNetProbe();
    if (!sSLNetSvc || !sSLNetSel.length) return NO;
    SEL sel = NSSelectorFromString(sSLNetSel);
    ((void (*)(id, SEL, id, id, id))objc_msgSend)(sSLNetSvc, sel, url, params, cb);
    return YES;
}

static NSDictionary *SLProfFindUserDict(id obj, int depth) {
    if (!obj || depth > 6) return nil;
    if ([obj isKindOfClass:[NSArray class]]) {
        for (id v in (NSArray *)obj) {
            NSDictionary *r = SLProfFindUserDict(v, depth + 1);
            if (r) return r;
        }
        return nil;
    }
    if (![obj isKindOfClass:[NSDictionary class]]) return nil;
    NSDictionary *d = (NSDictionary *)obj;
    id nick = d[@"nickname"], uq = d[@"unique_id"], tf = d[@"total_favorited"];
    if ((nick || uq) && (tf || d[@"follower_count"] || d[@"sec_uid"])) return d;
    for (NSString *k in d) {
        id v = d[k];
        if ([v isKindOfClass:[NSDictionary class]] || [v isKindOfClass:[NSArray class]]) {
            NSDictionary *r = SLProfFindUserDict(v, depth + 1);
            if (r) return r;
        }
    }
    return nil;
}

static NSString *SLProfDigits(id v) {
    if ([v isKindOfClass:[NSNumber class]]) return [NSString stringWithFormat:@"%lld", [(NSNumber *)v longLongValue]];
    if ([v isKindOfClass:[NSString class]]) {
        NSString *t = [(NSString *)v stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return t.length ? t : nil;
    }
    return nil;
}

static NSString *SLProfDictURL(id obj) {
    if ([obj isKindOfClass:[NSString class]] && [(NSString *)obj length]) return obj;
    if ([obj isKindOfClass:[NSDictionary class]]) {
        id list = ((NSDictionary *)obj)[@"url_list"] ?: ((NSDictionary *)obj)[@"urlList"];
        if ([list isKindOfClass:[NSArray class]]) {
            for (id u in (NSArray *)list)
                if ([u isKindOfClass:[NSString class]] && [(NSString *)u length]) return u;
        }
    }
    if ([obj isKindOfClass:[NSArray class]]) {
        for (id u in (NSArray *)obj)
            if ([u isKindOfClass:[NSString class]] && [(NSString *)u length]) return u;
    }
    return nil;
}

// 输入：抖音号 / 个人主页分享链接 / 直接 sec_uid
static void SLProfResolveInput(NSString *raw, NSString **outSec, NSString **outUnique) {
    NSString *t = [(raw ?: @"") stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    *outSec = nil; *outUnique = nil;
    if (!t.length) return;

    NSRegularExpression *reSec =
        [NSRegularExpression regularExpressionWithPattern:@"sec_uid=([A-Za-z0-9_\\-%]+)" options:0 error:NULL];
    NSTextCheckingResult *m = [reSec firstMatchInString:t options:0 range:NSMakeRange(0, t.length)];
    if (m && m.numberOfRanges > 1) {
        NSString *v = [t substringWithRange:[m rangeAtIndex:1]];
        v = [v stringByRemovingPercentEncoding] ?: v;
        if (v.length) { *outSec = v; return; }
    }
    NSRegularExpression *reUser =
        [NSRegularExpression regularExpressionWithPattern:@"/user/([A-Za-z0-9_\\-]+)" options:0 error:NULL];
    m = [reUser firstMatchInString:t options:0 range:NSMakeRange(0, t.length)];
    if (m && m.numberOfRanges > 1) {
        NSString *v = [t substringWithRange:[m rangeAtIndex:1]];
        if (v.length) { *outSec = v; return; }
    }
    // 一串字母/数字/下划线：当抖音号用
    NSCharacterSet *bad = [[NSCharacterSet characterSetWithCharactersInString:
                            @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-"] invertedSet];
    if ([t rangeOfCharacterFromSet:bad].location == NSNotFound && t.length <= 40) *outUnique = t;
}

// 拉取并直接写成预设。数字一律存整数，不再存「1.2万」这种近似文本。
void SLProfileFetchTarget(NSString *input, void (^done)(BOOL ok, NSString *msg)) {
    void (^finish)(BOOL, NSString *) = ^(BOOL ok, NSString *m) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (done) done(ok, m ?: @""); });
    };

    NSString *sec = nil, *unique = nil;
    SLProfResolveInput(input, &sec, &unique);
    if (!sec.length && !unique.length) {
        finish(NO, @"没认出抖音号或主页链接，粘贴对方个人主页的分享链接试试");
        return;
    }

    SLNetProbe();
    if (!sSLNetSvc) {
        finish(NO, @"这个抖音版本找不到网络服务，先手填资料");
        return;
    }

    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    if (sec.length) params[@"sec_user_id"] = sec;
    else params[@"unique_id"] = unique;

    NSString *url = @"https://aweme.snssdk.com/aweme/v1/user/profile/other/";
    SLLog(@"PROF| 拉取目标资料：%@=%@", sec.length ? @"sec_user_id" : @"unique_id",
          sec.length ? sec : unique);

    void (^cb)(id, id) = ^(id result, id error) {
        id json = result;
        if ([json isKindOfClass:[NSData class]]) {
            json = [NSJSONSerialization JSONObjectWithData:(NSData *)json options:0 error:NULL];
        } else if ([json isKindOfClass:[NSString class]]) {
            NSData *d = [(NSString *)json dataUsingEncoding:NSUTF8StringEncoding];
            json = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL] : nil;
        }
        NSDictionary *user = SLProfFindUserDict(json, 0);
        if (!user) {
            SLLog(@"PROF| 拉取失败：返回里没有用户字典（%@）", error ?: @"无错误信息");
            finish(NO, @"没拉到资料，确认对方主页能正常打开后再试");
            return;
        }

        NSString *nick = SLProfDigits(user[@"nickname"]) ?: nil;
        // 昵称可能是 NSString，不是数字
        id nickObj = user[@"nickname"];
        if ([nickObj isKindOfClass:[NSString class]]) nick = (NSString *)nickObj;

        void (^put)(id, NSString *, BOOL) = ^(id v, NSString *key, BOOL numeric) {
            NSString *s = numeric ? SLProfDigits(v) : (([v isKindOfClass:[NSString class]]) ? v : nil);
            if (!s.length) return;
            SLProfSetStr(s, key);
            SLProfSetAuto(key, YES);
            SLProfSetStr(@"api", [key stringByAppendingString:@".src"]);
            SLProfSetStr([NSString stringWithFormat:@"%.3f", CFAbsoluteTimeGetCurrent()],
                         [key stringByAppendingString:@".apiAt"]);
        };

        put(nickObj, SLProfKeyNickname, NO);
        put(user[@"signature"], SLProfKeySignature, NO);
        put(user[@"unique_id"], SLProfKeyUID, NO);
        put(user[@"total_favorited"], SLProfKeyLike, YES);       // 获赞：原始整数
        put(user[@"following_count"], SLProfKeyFollowing, YES);
        put(user[@"follower_count"], SLProfKeyFollower, YES);
        put(user[@"aweme_count"], SLProfKeyAweme, YES);
        put(user[@"sec_uid"], SLProfKeySec, NO);
        put(user[@"uid"], SLProfKeyWant, NO);

        NSString *avatar = SLProfDictURL(user[@"avatar_larger"]) ?: SLProfDictURL(user[@"avatar_medium"])
                        ?: SLProfDictURL(user[@"avatar_thumb"]);
        if (avatar.length) SLProfSetStr(avatar, SLProfKeyAvatar);

        long long like = 0;
        SLProfNumberFromValue(user[@"total_favorited"], &like);
        NSString *msg = [NSString stringWithFormat:@"已取到「%@」%@", nick.length ? nick : @"?",
                         like > 0 ? [NSString stringWithFormat:@"· 获赞 %lld", like] : @""];
        SLLog(@"PROF| 已写入预设：昵称 %@ · 获赞 %lld · 粉丝 %@", nick ?: @"?", like,
              SLProfStr(SLProfKeyFollower) ?: @"?");
        finish(YES, msg);
    };

    SLNetSend(url, params, cb);
}

// 0.10.6：只补数字（获赞 / 粉丝 / 关注 / 作品），文本和头像仍用已抓到的那份快照。
// 走 App 自己的 AWENetworkService —— 签名、cookie、公共参数都由抖音加，不需要额外账号。
void SLProfPullNumbersFromAPI(NSString *sec, NSString *uid) {
    SLNetProbe();
    if (!sSLNetSvc) {
        SLLog(@"PROF| 接口取数跳过：这个版本找不到网络服务");
        return;
    }
    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    if (sec.length) params[@"sec_user_id"] = sec;
    else if (uid.length) params[@"user_id"] = uid;
    else return;

    SLLog(@"PROF| 接口取数：%@=%@", sec.length ? @"sec_user_id" : @"user_id", sec.length ? sec : uid);

    void (^cb)(id, id) = ^(id result, id error) {
        id json = result;
        if ([json isKindOfClass:[NSData class]]) {
            json = [NSJSONSerialization JSONObjectWithData:(NSData *)json options:0 error:NULL];
        } else if ([json isKindOfClass:[NSString class]]) {
            NSData *d = [(NSString *)json dataUsingEncoding:NSUTF8StringEncoding];
            json = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL] : nil;
        }
        NSDictionary *user = SLProfFindUserDict(json, 0);
        if (!user) {
            SLLog(@"PROF| 接口取数失败：返回里没有用户字典（%@）", error ?: @"无错误信息");
            return;
        }
        void (^putN)(id, NSString *) = ^(id v, NSString *key) {
            NSString *t = SLProfDigits(v);
            if (!t.length) return;
            SLProfSetStr(t, key);
            SLProfSetAuto(key, YES);
            SLProfSetStr(@"api", [key stringByAppendingString:@".src"]);
            SLProfSetStr([NSString stringWithFormat:@"%.3f", CFAbsoluteTimeGetCurrent()],
                         [key stringByAppendingString:@".apiAt"]);
        };
        putN(user[@"total_favorited"], SLProfKeyLike);
        putN(user[@"follower_count"],  SLProfKeyFollower);
        putN(user[@"following_count"], SLProfKeyFollowing);
        putN(user[@"aweme_count"],     SLProfKeyAweme);

        long long like = 0;
        SLProfNumberFromValue(user[@"total_favorited"], &like);
        SLLog(@"PROF| 接口已写预设：获赞 %lld · 粉丝 %@ · 关注 %@", like,
              SLProfStr(SLProfKeyFollower) ?: @"?", SLProfStr(SLProfKeyFollowing) ?: @"?");
    };

    SLNetSend(@"https://aweme.snssdk.com/aweme/v1/user/profile/other/", params, cb);
}

@implementation SLProfileEditorController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"主页伪装";
    self.navigationItem.titleView = SLPillTitleView(@"主页伪装");
    self.navigationItem.rightBarButtonItem = SLPillBarItem(@"完成", self, @selector(sl_close));
    SLApplyGlassTable(self.tableView);
    SLInstallPillBack(self);
}

- (void)sl_close {
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    SLProfPageKind();          // 顺便认出当前账号，写预设才落到正确的账号名下
    [self.tableView reloadData];
}

static char kSLFetchNoteKey;

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { (void)tv; return 5; }

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    (void)tv;
    if (s == 0) return 1;      // 总开关
    if (s == 1) return 1;      // 一键拉资料
    if (s == 2) return 3;      // 昵称 / 抖音号 / 简介
    if (s == 3) return 6;      // 作品/关注/粉丝/获赞/互关/播放倍率
    return 2;                  // 精确播放量 / TikHub Key
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    (void)tv;
    if (s == 0) return @"总开关（所有账号一起生效）";
    if (s == 1) return @"在线拉资料";
    if (s == 2) return sSLCurAcct.length ? [NSString stringWithFormat:@"资料（账号 %@）", sSLCurAcct] : @"资料";
    if (s == 3) return @"数字";
    return @"高级 · 在线数据";
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    static NSString *rid = @"slprofcell";
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:rid];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:rid];
    cell.backgroundColor = SLGlassCellColor();
    cell.textLabel.textColor = [UIColor labelColor];
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.detailTextLabel.font = [UIFont systemFontOfSize:15];
    cell.detailTextLabel.textAlignment = NSTextAlignmentRight;
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;

    if (ip.section == 0) {
        UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectZero];
        sw.tag = ip.row;
        sw.on = SLProfileEnabled();
        [sw addTarget:self action:@selector(sl_toggle:) forControlEvents:UIControlEventValueChanged];
        cell.textLabel.text = @"启用";
        cell.accessoryView = sw;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }

    if (ip.section == 1) {
        cell.textLabel.text = @"从抖音号 / 主页链接拉取";
        NSString *note = objc_getAssociatedObject(self, &kSLFetchNoteKey);
        cell.detailTextLabel.text = note.length ? note : @"点此自动填资料";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }

    if (ip.section == 2) {
        NSArray *titles = @[@"昵称", @"抖音号", @"简介"];
        cell.textLabel.text = titles[ip.row];
        NSArray *keys = @[SLProfKeyNickname, SLProfKeyUID, SLProfKeySignature];
        NSString *v = SLProfStr(keys[ip.row]);
        cell.detailTextLabel.text = v.length ? v : @"未设置";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }

    if (ip.section == 3) {
        NSArray *titles = @[@"作品", @"关注", @"粉丝", @"获赞", @"互关", @"播放倍率"];
        NSString *key = @[SLProfKeyAweme, SLProfKeyFollowing, SLProfKeyFollower,
                          SLProfKeyLike, SLProfKeyFriend, SLProfKeyPlayRate][ip.row];
        cell.textLabel.text = titles[ip.row];
        NSString *v = SLProfStr(key);
        if (ip.row == 5) {
            cell.detailTextLabel.text = v.length
                ? [NSString stringWithFormat:@"点赞 × %@", v]
                : @"点赞 × 20（默认）";
            cell.detailTextLabel.font = [UIFont systemFontOfSize:15];
            cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
        } else {
            NSString *src = SLProfStr([key stringByAppendingString:@".src"]);
            NSString *shown = v.length ? v : @"未设置";
            cell.detailTextLabel.text = [src isEqualToString:@"api"] ? [shown stringByAppendingString:@" · 接口"] : shown;
        }
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }

    // section 4：在线数据
    if (ip.row == 0) {
        UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectZero];
        sw.tag = ip.row;
        sw.on = [SLPlayAPI enabled];
        [sw addTarget:self action:@selector(sl_togglePlay:) forControlEvents:UIControlEventValueChanged];
        cell.textLabel.text = @"精确播放量（TikHub）";
        cell.accessoryView = sw;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    cell.textLabel.text = @"TikHub Key";
    NSString *k = [SLPlayAPI apiKey];
    cell.detailTextLabel.text = k.length
        ? [NSString stringWithFormat:@"已填 ····%@", k.length > 4 ? [k substringFromIndex:k.length - 4] : @""]
        : @"未填（空着就用估算）";
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)sl_toggle:(UISwitch *)sw {
    (void)sw.tag;
    // 跟环形扇那颗「伪装主页」球走同一个入口，行为不会两样
    SLProfileSetEnabled(sw.on);
}

- (void)sl_togglePlay:(UISwitch *)sw {
    [SLPlayAPI setEnabled:sw.on];
    // 0.10.8：开关状态必须留痕 —— 上次真机日志只有「TikHub 未启用（开关 关 · Key 有）」，
    // 分不清是没拨、还是拨了没落库。这里每次拨动都记一行。
    SLLog(@"PLAY| 精确播放量开关 → %@（Key %@）", sw.on ? @"开" : @"关",
          [SLPlayAPI apiKey].length ? @"有" : @"无");
    if (sw.on) [SLPlayAPI clearCache];
    [AWECAUtils showToast:sw.on ? @"精确播放量已开（失败自动回落）" : @"已关闭，改用点赞估算" duration:1.6];
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];

    if (ip.section == 0) return;

    // 在线拉资料：输入抖音号或主页链接，取回原始资料（获赞是整数，不再从界面文本抄）
    if (ip.section == 1) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"在线拉资料"
                                                                   message:@"输入对方抖音号，或粘贴个人主页分享链接"
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
            tf.placeholder = @"抖音号 / 主页链接";
            tf.clearButtonMode = UITextFieldViewModeWhileEditing;
            tf.autocorrectionType = UITextAutocorrectionTypeNo;
            tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        }];
        [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        __weak typeof(self) weakSelf = self;
        [ac addAction:[UIAlertAction actionWithTitle:@"拉取" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            NSString *text = ac.textFields.firstObject.text;
            if (!text.length) return;
            [AWECAUtils showToast:@"正在拉取…" duration:1.2];
            SLProfileFetchTarget(text, ^(BOOL ok, NSString *msg) {
                if (weakSelf) objc_setAssociatedObject(weakSelf, &kSLFetchNoteKey, msg ?: @"", OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [AWECAUtils showToast:msg.length ? msg : (ok ? @"已填好资料" : @"拉取失败") duration:2.2];
                [weakSelf.tableView reloadData];
            });
        }]];
        [self presentViewController:ac animated:YES completion:nil];
        return;
    }

    // TikHub Key
    if (ip.section == 4 && ip.row == 1) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"TikHub API Key"
                                                                   message:@"只存本机，不上传、不写日志"
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
            tf.text = [SLPlayAPI apiKey];
            tf.placeholder = @"Bearer 后面的那串";
            tf.clearButtonMode = UITextFieldViewModeWhileEditing;
            tf.autocorrectionType = UITextAutocorrectionTypeNo;
            tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        }];
        [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [ac addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            [SLPlayAPI setAPIKey:ac.textFields.firstObject.text];
            [AWECAUtils showToast:[SLPlayAPI apiKey].length ? @"Key 已保存" : @"Key 已清空" duration:1.5];
            [self.tableView reloadData];
        }]];
        [self presentViewController:ac animated:YES completion:nil];
        return;
    }
    if (ip.section == 4) return;

    NSString *title = nil, *key = nil;
    UIKeyboardType kb = UIKeyboardTypeDefault;

    if (ip.section == 2) {
        if (ip.row == 0) { title = @"昵称"; key = SLProfKeyNickname; }
        else if (ip.row == 1) { title = @"抖音号"; key = SLProfKeyUID; }
        else { title = @"简介"; key = SLProfKeySignature; }
    } else {
        if (ip.row == 0) { title = @"作品数"; key = SLProfKeyAweme; kb = UIKeyboardTypeNumberPad; }
        else if (ip.row == 1) { title = @"关注数"; key = SLProfKeyFollowing; kb = UIKeyboardTypeNumberPad; }
        else if (ip.row == 2) { title = @"粉丝数"; key = SLProfKeyFollower; kb = UIKeyboardTypeNumberPad; }
        else if (ip.row == 3) { title = @"获赞数"; key = SLProfKeyLike; kb = UIKeyboardTypeNumberPad; }
        else if (ip.row == 4) { title = @"互关数"; key = SLProfKeyFriend; kb = UIKeyboardTypeNumberPad; }
        else { title = @"播放倍率（点赞 × 这个数，空=20）"; key = SLProfKeyPlayRate; kb = UIKeyboardTypeNumberPad; }
    }
    if (!key) return;

    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                              message:nil
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = SLProfStr(key);
        tf.keyboardType = kb;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *text = ac.textFields.firstObject.text;
        text = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (text.length > 120) text = [text substringToIndex:120];
        SLProfSetStr(text, key);
        SLProfSetAuto(key, NO);        // 手填了：以后套用别人主页不许再冲掉它
        SLProfSetStr(@"", [key stringByAppendingString:@".src"]);
        [self.tableView reloadData];
        SLLog(@"PROF| 设置 %@ = %@（记为手填，套资料不再覆盖）", title, text.length ? text : @"(空)");
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

// 长按「启用」清空全部预设
- (UISwipeActionsConfiguration *)tableView:(UITableView *)tv
    trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)ip {
    (void)tv;
    if (ip.section != 0 || ip.row != 0) return nil;
    UIContextualAction *a = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                                   title:@"清空"
                                                                 handler:^(UIContextualAction *act,
                                                                           UIView *v,
                                                                           void (^done)(BOOL)) {
        SLProfileClearAll();
        [self.tableView reloadData];
        done(YES);
    }];
    return [UISwipeActionsConfiguration configurationWithActions:@[a]];
}

@end
