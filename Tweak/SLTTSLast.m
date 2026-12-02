//
//  SLTTSLast.m
//  声临 · 抖音版 —— 「这一次还没发出去的合成语音」
//

#import "SLTTSLast.h"
#import "SLLog.h"

static NSString *const kSLTTSLastKey = @"SLTTSLastComp";

static NSString *SLTTSLastDocs(void) {
    return [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
}

// 不再复制音频（旧版复制机制在重复调用时会撞同名文件），
// 那边的旧文件全部作废，写记录 / 销毁时顺手把整个目录删掉。
static void SLTTSLastPurgeLegacy(void) {
    NSString *dir = [SLTTSLastDocs() stringByAppendingPathComponent:@"ShenglinDouyin/合成语音"];
    [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
}

@implementation SLTTSLast

+ (void)remember:(NSString *)audioPath
        duration:(double)dur
            text:(NSString *)text
             raw:(NSString *)rawPath {
    if (![audioPath isKindOfClass:[NSString class]] || !audioPath.length) return;

    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:audioPath]) {
        SLLog(@"TTS-LAST skip: 音频不存在 %@", audioPath.lastPathComponent);
        return;
    }
    SLTTSLastPurgeLegacy();

    NSString *raw = ([rawPath isKindOfClass:[NSString class]] && rawPath.length
                     && [fm fileExistsAtPath:rawPath]) ? rawPath : audioPath;

    NSDictionary *rec = @{
        @"path": audioPath,
        @"raw":  raw,
        @"dur":  @(dur > 0 ? dur : 0),
        @"text": [text isKindOfClass:[NSString class]] ? text : @"",
        @"at":   @([[NSDate date] timeIntervalSince1970]),
    };
    [[NSUserDefaults standardUserDefaults] setObject:rec forKey:kSLTTSLastKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    SLLog(@"TTS-LAST saved %@ dur=%.2f len=%lu raw=%@",
          audioPath.lastPathComponent, dur, (unsigned long)[text length],
          [raw isEqualToString:audioPath] ? @"(同 path)" : raw.lastPathComponent);
}

+ (NSDictionary *)last {
    id obj = [[NSUserDefaults standardUserDefaults] objectForKey:kSLTTSLastKey];
    if (![obj isKindOfClass:[NSDictionary class]]) return nil;
    NSDictionary *rec = (NSDictionary *)obj;
    NSString *path = rec[@"path"];
    if (![path isKindOfClass:[NSString class]] || !path.length) return nil;
    // 文件被销毁 / 被清过 → 当没有，否则装填会静默失败
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) return nil;
    NSString *raw = rec[@"raw"];
    if (![raw isKindOfClass:[NSString class]] || ![[NSFileManager defaultManager] fileExistsAtPath:raw]) {
        NSMutableDictionary *m = [rec mutableCopy];
        m[@"raw"] = path;
        return m;
    }
    return rec;
}

+ (void)clear {
    id obj = [[NSUserDefaults standardUserDefaults] objectForKey:kSLTTSLastKey];
    NSString *path = [obj isKindOfClass:[NSDictionary class]] ? ((NSDictionary *)obj)[@"path"] : nil;

    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kSLTTSLastKey];
    [[NSUserDefaults standardUserDefaults] synchronize];

    // 只删我自己 out/ 下的产物；引擎原始输出在抖音自己的目录里，别碰
    if ([path isKindOfClass:[NSString class]]
        && [path rangeOfString:@"/ShenglinDouyin/out/"].location != NSNotFound) {
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
    }
    SLTTSLastPurgeLegacy();
    SLLog(@"TTS-LAST destroyed %@", path.lastPathComponent ?: @"-");
}

+ (NSString *)summaryOf:(NSDictionary *)last {
    if (![last isKindOfClass:[NSDictionary class]]) return @"";
    double dur = [last[@"dur"] doubleValue];
    NSUInteger len = [last[@"text"] isKindOfClass:[NSString class]] ? [last[@"text"] length] : 0;
    if (dur <= 0) return [NSString stringWithFormat:@"%lu 字", (unsigned long)len];
    return [NSString stringWithFormat:@"%.1f 秒 · %lu 字", dur, (unsigned long)len];
}

@end
