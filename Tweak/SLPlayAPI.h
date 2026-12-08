//
//  SLPlayAPI.h
//  声临 · 抖音版 —— TikTokHub 精确播放量（可选模块）
//
//  只做一件事：拿 aweme_id 去问第三方要公开播放量，命中就缓存。
//  开关关着 / 没填 Key / 请求失败 / 返回 is_available=false，一律返回 nil，
//  调用方继续走原来的「点赞 × 倍率」估算，页面上一个字都不会变。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const SLPlayCacheDidUpdateNotification;

@interface SLPlayAPI : NSObject

/// 总开关（设置页「精确播放量」）。默认关。
+ (BOOL)enabled;
+ (void)setEnabled:(BOOL)on;

/// TikHub API Key。只存本机 NSUserDefaults，不写日志、不上传。
+ (NSString *)apiKey;
+ (void)setAPIKey:(nullable NSString *)key;

/// 开关开着且 Key 非空，才允许发请求。
+ (BOOL)ready;

/// 清掉全部缓存（换了 Key 或刚打开开关时用，避免一直拿旧估算值顶着）。
+ (void)clearCache;

/// 缓存命中返回播放量；没命中 / 过期返回 nil。24 小时有效。
+ (nullable NSNumber *)cachedPlayCountForAwemeID:(nullable NSString *)awemeID;

/// 后台补齐这批作品的播放量（去重、跳过已缓存、最多 30 条）。
/// 完成后发 SLPlayCacheDidUpdateNotification。
+ (void)prefetchForAwemeIDs:(nullable NSArray<NSString *> *)awemeIDs;

@end

NS_ASSUME_NONNULL_END
