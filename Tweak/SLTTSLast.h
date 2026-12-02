//
//  SLTTSLast.h
//  声临 · 抖音版 —— 「这一次还没发出去的合成语音」
//
//  v1.2.2：语义改成一次性。合成完记一份，供环形扇的「生成语音」球装填；
//  一旦发送、手动卸载、60 秒超时或被语音包覆盖，记录连同音频一起销毁，
//  短按球只能重新生成 —— 不会再出现「把发过的那条又装回来」。
//
//  只记路径，不再复制文件（v1.2.1 的副本机制在重复调用时会撞同名文件）。
//    · path 装填时交给替换槽的音频（ShenglinDouyin/out/*.amr）
//    · raw  合成引擎原始输出（m4a / mp3）—— 解 PCM 只能用它，AMR 解不回来
//

#import <Foundation/Foundation.h>

@interface SLTTSLast : NSObject

/// 记下这一条。audioPath 是最终装填的那份，rawPath 是合成引擎原始输出（可传 nil）
+ (void)remember:(NSString *)audioPath
        duration:(double)dur
            text:(NSString *)text
             raw:(NSString *)rawPath;

/// {path, raw, dur, text, at}；没记过、或音频文件已经被销毁 → nil
+ (NSDictionary *)last;

/// 销毁：清记录 + 删我自己 out/ 下的产物（引擎目录不动），并顺手清 v1.2.1 的旧副本目录
+ (void)clear;

/// 「1.8 秒 · 12 字」这样的短描述，给 toast 用；nil 安全
+ (NSString *)summaryOf:(NSDictionary *)last;

@end
