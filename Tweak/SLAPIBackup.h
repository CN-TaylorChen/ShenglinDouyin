// 全量设置备份 / 还原
//
// v0.10.0 起从「API 凭证 + 当前音色」扩到**全部 SL* 偏好**：
//   · API 凭证（火山 / Fish / TOS / 识别资源）
//   · 引擎、音色、语速音量、情绪勾选
//   · 全部开关（评论 / 私聊转换、主页伪装 …）
//   · 悬浮球位置、图标、语音包清单与当前选中的那条
//   · 主页伪装的账号预设
// 不备份音频文件本身（语音包 / 合成语音），否则备份会到几十 MB。
//
// 导出为 JSON（Documents/ShenglinDouyin/backup/sl-backup-YYYYMMDD-HHmmss.json），
// 再由系统分享面板存到「文件」/隔空投送；还原走 UIDocumentPicker 选回同一个文件。
//
// 兼容：旧版（version 1，只有凭证）文件仍可还原，文件里没有的键保持本机原值。
// 安全约束：还原只认白名单 key 和 SL 前缀键，文件里多出来的字段一律忽略。

#import <Foundation/Foundation.h>

@interface SLAPIBackup : NSObject

/// 采集当前配置（不会抛异常；没设过的项为空串/默认值）
+ (NSDictionary *)snapshot;

/// 一句话描述备份内容，用于导出/还原前的确认提示
+ (NSString *)summaryOfSnapshot:(NSDictionary *)snap;

/// 导出到 Documents/ShenglinDouyin/backup/，返回文件路径；失败返回 nil 并回传原因
+ (NSString *)exportToFileError:(NSString **)err;

/// 读取并校验备份文件（schema 不对 / 不是 JSON 都会回传原因）
+ (NSDictionary *)readFileAtURL:(NSURL *)url error:(NSString **)err;

/// 按白名单还原；成功返回 YES
+ (BOOL)applySnapshot:(NSDictionary *)snap error:(NSString **)err;

@end
