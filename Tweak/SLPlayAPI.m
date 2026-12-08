//
//  SLPlayAPI.m
//  声临 · 抖音版 —— TikTokHub 精确播放量
//

#import "SLPlayAPI.h"
#import "SLLog.h"

NSString *const SLPlayCacheDidUpdateNotification = @"SLPlayCacheDidUpdateNotification";

static NSString *const kSLPlayEnabled = @"SLPlay.enabled";
static NSString *const kSLPlayKey     = @"SLPlay.key";
static NSString *const kSLPlayCache   = @"SLPlay.cache";
static NSString *const kSLPlayBase    = @"https://api.tikhub.io/api/v1/douyin/web";

static const NSTimeInterval kSLPlayTTL   = 24 * 3600.0;   // 缓存 24 小时
static const NSUInteger     kSLPlayLimit = 30;            // 一次最多补 30 条

static dispatch_queue_t SLPlayQueue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        q = dispatch_queue_create("com.taylorchen.shenglin.playapi", DISPATCH_QUEUE_SERIAL);
    });
    return q;
}

#pragma mark - 响应解析（TikHub 各接口返回结构不完全一致，统一按「找字典」处理）

static BOOL SLPlayIsIDKey(NSString *k) {
    return [k isEqualToString:@"aweme_id"] || [k isEqualToString:@"awemeId"] ||
           [k isEqualToString:@"item_id"]  || [k isEqualToString:@"itemId"];
}

// 在任意嵌套结构里找：{ aweme_id: xxx, play_count: n }
static void SLPlayWalk(id obj, NSMutableDictionary<NSString *, NSNumber *> *out, int depth) {
    if (!obj || depth > 8) return;
    if ([obj isKindOfClass:[NSArray class]]) {
        for (id v in (NSArray *)obj) SLPlayWalk(v, out, depth + 1);
        return;
    }
    if (![obj isKindOfClass:[NSDictionary class]]) return;

    NSDictionary *d = (NSDictionary *)obj;
    NSString *aid = nil;
    for (NSString *k in d) {
        if (!SLPlayIsIDKey(k)) continue;
        id v = d[k];
        if ([v isKindOfClass:[NSString class]] && [(NSString *)v length]) { aid = (NSString *)v; break; }
        if ([v isKindOfClass:[NSNumber class]]) { aid = [(NSNumber *)v stringValue]; break; }
    }
    if (aid.length) {
        id pc = d[@"play_count"] ?: d[@"playCount"];
        long long n = 0;
        if ([pc isKindOfClass:[NSNumber class]]) n = [(NSNumber *)pc longLongValue];
        else if ([pc isKindOfClass:[NSString class]]) n = [(NSString *)pc longLongValue];
        // is_available 明确 false 的不算数（作品删除 / 私密 / 图文）
        id avail = d[@"is_available"] ?: d[@"isAvailable"];
        BOOL blocked = [avail isKindOfClass:[NSNumber class]] && ![(NSNumber *)avail boolValue];
        if (n > 0 && !blocked) out[aid] = @(n);
    }
    for (NSString *k in d) {
        id v = d[k];
        if ([v isKindOfClass:[NSDictionary class]] || [v isKindOfClass:[NSArray class]])
            SLPlayWalk(v, out, depth + 1);
    }
}

static NSDictionary *SLPlayJSON(id obj) {
    if ([obj isKindOfClass:[NSDictionary class]]) return (NSDictionary *)obj;
    if ([obj isKindOfClass:[NSArray class]])  return @{ @"list": obj };
    if ([obj isKindOfClass:[NSData class]]) {
        id j = [NSJSONSerialization JSONObjectWithData:(NSData *)obj options:0 error:NULL];
        return [j isKindOfClass:[NSDictionary class]] ? (NSDictionary *)j : nil;
    }
    if ([obj isKindOfClass:[NSString class]]) {
        NSData *d = [(NSString *)obj dataUsingEncoding:NSUTF8StringEncoding];
        id o = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL] : nil;
        return [o isKindOfClass:[NSDictionary class]] ? (NSDictionary *)o : nil;
    }
    return nil;
}

@implementation SLPlayAPI

#pragma mark - 开关 / Key

+ (BOOL)enabled {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kSLPlayEnabled];
}

+ (void)setEnabled:(BOOL)on {
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:kSLPlayEnabled];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

+ (NSString *)apiKey {
    NSString *k = [[NSUserDefaults standardUserDefaults] stringForKey:kSLPlayKey];
    return [(k ?: @"") stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

+ (void)setAPIKey:(NSString *)key {
    NSString *k = [(key ?: @"") stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    [[NSUserDefaults standardUserDefaults] setObject:k forKey:kSLPlayKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

+ (BOOL)ready {
    return [self enabled] && self.apiKey.length > 0;
}

#pragma mark - 缓存

+ (void)clearCache {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kSLPlayCache];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

+ (NSNumber *)cachedPlayCountForAwemeID:(NSString *)awemeID {
    if (!awemeID.length) return nil;
    NSDictionary *all = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kSLPlayCache];
    id e = all[awemeID];
    if (![e isKindOfClass:[NSDictionary class]]) return nil;
    double ts = [((NSDictionary *)e)[@"ts"] doubleValue];
    if (ts > 0 && [[NSDate date] timeIntervalSince1970] - ts > kSLPlayTTL) return nil;
    id n = ((NSDictionary *)e)[@"c"];
    return [n isKindOfClass:[NSNumber class]] ? (NSNumber *)n : nil;
}

+ (void)storeCount:(long long)count forID:(NSString *)awemeID {
    if (!awemeID.length || count <= 0) return;
    @synchronized (self) {
        NSDictionary *old = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kSLPlayCache];
        NSMutableDictionary *d = old ? [old mutableCopy] : [NSMutableDictionary dictionary];
        d[awemeID] = @{ @"c": @(count), @"ts": @([[NSDate date] timeIntervalSince1970]) };
        // 最多留 200 条，按时间丢最旧的
        if (d.count > 200) {
            NSArray *sorted = [d.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
                double ta = [d[a][@"ts"] doubleValue], tb = [d[b][@"ts"] doubleValue];
                return ta < tb ? NSOrderedAscending : (ta > tb ? NSOrderedDescending : NSOrderedSame);
            }];
            for (NSUInteger i = 0; i + 200 < sorted.count; i++) [d removeObjectForKey:sorted[i]];
        }
        [[NSUserDefaults standardUserDefaults] setObject:d forKey:kSLPlayCache];
        [[NSUserDefaults standardUserDefaults] synchronize];
    }
}

#pragma mark - 网络

+ (NSMutableURLRequest *)requestWithPath:(NSString *)path
                                  method:(NSString *)method
                                    body:(NSData *)body {
    NSURL *u = [NSURL URLWithString:[kSLPlayBase stringByAppendingString:path]];
    if (!u) return nil;
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:u
                                                     cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                 timeoutInterval:20.0];
    r.HTTPMethod = method;
    [r setValue:[@"Bearer " stringByAppendingString:self.apiKey] forHTTPHeaderField:@"Authorization"];
    [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [r setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    if (body) r.HTTPBody = body;
    return r;
}

// 批量接口：POST 一个 aweme_id 的 JSON 数组
+ (void)fetchBatch:(NSArray<NSString *> *)ids
         completion:(void (^)(NSDictionary<NSString *, NSNumber *> *map))completion {
    NSData *body = [NSJSONSerialization dataWithJSONObject:ids options:0 error:NULL];
    NSMutableURLRequest *req = [self requestWithPath:@"/fetch_multi_video_play_count" method:@"POST" body:body];
    if (!req) { completion(@{}); return; }

    NSURLSessionDataTask *task =
    [[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSMutableDictionary *map = [NSMutableDictionary dictionary];
        if (!err && data.length) {
            NSDictionary *json = SLPlayJSON(data);
            if (json) SLPlayWalk(json, map, 0);
        }
        if (err) SLLog(@"PLAY| TikHub 批量请求失败（%@）", err.localizedDescription);
        completion(map);
    }];
    [task resume];
}

// 单条接口：GET ?aweme_id=
+ (void)fetchSingle:(NSString *)aid completion:(void (^)(NSNumber *count))completion {
    NSString *path = [NSString stringWithFormat:@"/fetch_video_play_count?aweme_id=%@",
                      [aid stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet alphanumericCharacterSet]] ?: @""];
    NSMutableURLRequest *req = [self requestWithPath:path method:@"GET" body:nil];
    if (!req) { completion(nil); return; }

    NSURLSessionDataTask *task =
    [[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSNumber *n = nil;
        if (!err && data.length) {
            NSDictionary *json = SLPlayJSON(data);
            NSMutableDictionary *map = [NSMutableDictionary dictionary];
            if (json) SLPlayWalk(json, map, 0);
            n = map[aid] ?: map.allValues.firstObject;
        }
        completion(n);
    }];
    [task resume];
}

+ (void)prefetchForAwemeIDs:(NSArray<NSString *> *)awemeIDs {
    if (!awemeIDs.count) return;
    if (![self ready]) {
        static int sNotReady = 0;
        if (sNotReady < 3) {
            sNotReady++;
            SLLog(@"PLAY| TikHub 未启用（开关 %@ · Key %@），这次只用点赞估算",
                  [self enabled] ? @"开" : @"关", self.apiKey.length ? @"有" : @"无");
        }
        return;
    }

    NSMutableArray<NSString *> *need = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (id v in awemeIDs) {
        if (![v isKindOfClass:[NSString class]]) continue;
        NSString *aid = (NSString *)v;
        if (aid.length < 8 || [seen containsObject:aid]) continue;
        [seen addObject:aid];
        if ([self cachedPlayCountForAwemeID:aid]) continue;   // 已缓存，不用再问
        [need addObject:aid];
        if (need.count >= kSLPlayLimit) break;
    }
    if (!need.count) return;

    dispatch_async(SLPlayQueue(), ^{
        __block BOOL any = NO;

        [self fetchBatch:need completion:^(NSDictionary<NSString *, NSNumber *> *map) {
            if (map.count) {
                for (NSString *aid in map) {
                    [self storeCount:[map[aid] longLongValue] forID:aid];
                    any = YES;
                }
            }
            // 批量没命中（或接口形状变了）：逐条再补一次，最多 10 条，别烧额度
            if (!map.count) {
                NSUInteger n = MIN(need.count, (NSUInteger)10);
                for (NSUInteger i = 0; i < n; i++) {
                    NSString *aid = need[i];
                    __block NSNumber *got = nil;
                    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
                    [self fetchSingle:aid completion:^(NSNumber *c) {
                        got = c;
                        dispatch_semaphore_signal(sem);
                    }];
                    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(18 * NSEC_PER_SEC)));
                    if (got) { [self storeCount:got.longLongValue forID:aid]; any = YES; }
                    [NSThread sleepForTimeInterval:0.35];
                }
            }
            if (any) {
                SLLog(@"PLAY| TikHub 已补 %lu 条播放量（本次问 %lu 条）",
                      (unsigned long)map.count, (unsigned long)need.count);
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:SLPlayCacheDidUpdateNotification object:nil];
                });
            }
        }];
    });
}

@end
