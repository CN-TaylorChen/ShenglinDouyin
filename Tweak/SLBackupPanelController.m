//
//  SLBackupPanelController.m
//  声临 · 抖音版 —— 设置里的「备份与还原」
//

#import "SLBackupPanelController.h"
#import "SLAPIBackup.h"
#import "SLGlass.h"
#import "SLEntry.h"
#import "AWECAUtils.h"
#import "SLLog.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface SLBackupPanelController () <UIDocumentPickerDelegate>
@end

@implementation SLBackupPanelController

- (instancetype)init {
    // 二级表格页统一 insetGrouped —— 默认 Plain 会满宽贴边，和设置页其它卡片不是一个样子
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"备份与还原";
    self.navigationItem.titleView = SLPillTitleView(@"备份与还原");
    SLApplyGlassTable(self.tableView);
    self.tableView.rowHeight = 52.0;
    SLLog(@"BACKUP-PAGE open");
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    BOOL navRoot = self.navigationController.viewControllers.firstObject == self;
    if (navRoot) {
        self.navigationItem.hidesBackButton = NO;
        self.navigationItem.leftBarButtonItem = SLPillBarItem(@"完成", self, @selector(sl_closeModal));
    } else {
        self.navigationItem.leftBarButtonItem = nil;
        SLInstallPillBack(self);
    }
}

- (void)sl_closeModal {
    SLCloseHostingPanel(self);
}

#pragma mark - 表格

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv {
    (void)tv;
    return 1;
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section {
    (void)tv; (void)section;
    return 2;
}

- (void)tableView:(UITableView *)tv willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)ip {
    (void)tv; (void)ip;
    cell.backgroundColor = SLGlassCellColor();
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    // 两行的意思本身已经完整，不配副标题 —— 多一行小字只会把行撑高、上下留白对不齐。
    static NSString *cid = @"sl-backup";
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:cid];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
    cell.textLabel.font = [UIFont systemFontOfSize:16];
    cell.textLabel.textColor = [UIColor labelColor];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    cell.textLabel.text = (ip.row == 0) ? @"导出备份" : @"从文件还原";
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (ip.row == 0) [self sl_export];
    else [self sl_pick];
}

#pragma mark - 导出 / 还原

- (void)sl_export {
    NSString *err = nil;
    NSString *path = [SLAPIBackup exportToFileError:&err];
    if (!path.length) {
        [AWECAUtils showToast:[NSString stringWithFormat:@"导出失败：%@", err ?: @"未知原因"] duration:2.4];
        return;
    }
    NSURL *url = [NSURL fileURLWithPath:path];
    UIActivityViewController *ac = [[UIActivityViewController alloc] initWithActivityItems:@[url]
                                                                   applicationActivities:nil];
    if (ac.popoverPresentationController) {
        ac.popoverPresentationController.sourceView = self.view;
        ac.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds),
                                                                 CGRectGetMidY(self.view.bounds), 1, 1);
    }
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)sl_pick {
    UIDocumentPickerViewController *p =
        [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeJSON] asCopy:YES];
    p.delegate = self;
    p.allowsMultipleSelection = NO;
    [self presentViewController:p animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    (void)controller;
    NSURL *url = urls.firstObject;
    if (!url) return;

    NSString *err = nil;
    NSDictionary *snap = [SLAPIBackup readFileAtURL:url error:&err];
    if (!snap) {
        [AWECAUtils showToast:[NSString stringWithFormat:@"还原失败：%@", err ?: @"文件无法识别"] duration:2.4];
        return;
    }

    NSString *msg = [NSString stringWithFormat:@"%@\n文件里有的项会覆盖本机，没有的保持原样",
                     [SLAPIBackup summaryOfSnapshot:snap]];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"还原全部设置"
                                                               message:msg
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"还原" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSString *applyErr = nil;
        BOOL ok = [SLAPIBackup applySnapshot:snap error:&applyErr];
        if (ok) {
            // 球色 / 图标 / 语音包状态都可能被还原成另一套，当场重算一遍
            SLRefreshFloatButton();
            [weakSelf.tableView reloadData];
            [AWECAUtils showToast:@"已还原 · 设置已生效" duration:2.0];
        } else {
            [AWECAUtils showToast:[NSString stringWithFormat:@"还原失败：%@", applyErr ?: @"未知原因"] duration:2.4];
        }
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end
