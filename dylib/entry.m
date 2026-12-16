//
//  entry.m
//  ELKFileSaver - 喵喵插件
//
#import "ELKMenuHook.h"
#import "ELKFileExporter.h"
#import "ELKRuntimeHelper.h"
#import <UIKit/UIKit.h>

// ── 随机温馨提示（20条） ──
static NSString *randomTip(void) {
    NSArray *tips = @[
        @"🐱 今天也要开心搬砖哦～",
        @"☕ 咖啡续命中... 文件导出就靠我了！",
        @"📎 回形针不是文具，是生活态度",
        @"💼 打工人，打工魂，导出文件不求人",
        @"📂 文件虽多，我帮你理清",
        @"🔍 找文件？搜一下，秒定位",
        @"🎯 精准打击，一个文件都不放过",
        @"🦸 今天也是拯救文件的一天",
        @"☁️ 云盘要钱，我免费",
        @"💾 你的文件小管家已上线",
        @"📋 合同、图纸、扫描件，统统拿下",
        @"🏗️ 基建人专属文件助手",
        @"📐 CAD图纸导出无压力",
        @"📊 报表、清单、合同一键导出",
        @"🔐 加密文件？eLink解完我帮你拿",
        @"🎒 上班摸鱼？不如来导个文件",
        @"🛠️ 工具人已就位，请指示",
        @"📤 点右上角，文件就到你手里",
        @"🏃 跑得快，导得快，文件到手不等待",
        @"🐾 喵～需要什么文件？自己搜！",
    ];
    return tips[arc4random_uniform((uint32_t)tips.count)];
}

// ── 时间段问候 ──
static NSString *timeGreeting(void) {
    NSDateComponents *c = [[NSCalendar currentCalendar] components:NSCalendarUnitHour fromDate:[NSDate date]];
    NSInteger h = c.hour;
    if (h >= 6  && h < 12) return @"早上好喵～ ☀️";
    if (h >= 12 && h < 18) return @"下午好喵～ 🌤️";
    if (h >= 18 && h < 22) return @"晚上好喵～ 🌙";
    return @"夜深了喵～ 🌙";
}

// ── 异常弹窗诊断 ──
#pragma mark - Diagnostic

static NSString *filteredStack(void) {
    NSArray<NSString *> *stack = [NSThread callStackSymbols];
    NSMutableArray<NSString *> *keep = [NSMutableArray array];
    for (NSString *line in stack) {
        if ([line containsString:@"ELKFileSaver"]) continue;
        [keep addObject:line];
        if (keep.count >= 12) break;
    }
    return [keep componentsJoinedByString:@"\n"];
}

static void saveDiag(NSString *cap) {
    @try {
        [[NSUserDefaults standardUserDefaults] setObject:cap forKey:@"meow_last_alert_diag"];
        [[NSUserDefaults standardUserDefaults] synchronize];
        [ELKRuntimeHelper diagLog:@"DIAG %@", cap];
    } @catch (...) {}
}

static BOOL isSuspiciousText(NSString *text) {
    if (text.length == 0) return NO;
    NSArray<NSString *> *keys = @[@"不合法", @"非法", @"客户端", @"安全", @"校验", @"异常", @"风险",
                                  @"版本", @"封", @"禁用", @"验证", @"未授权", @"拒绝"];
    for (NSString *k in keys) {
        if ([text containsString:k]) return YES;
    }
    return NO;
}

static void collectTexts(UIView *v, NSMutableArray<NSString *> *out, NSUInteger depth) {
    if (!v || depth > 7 || out.count >= 40) return;
    if ([v isKindOfClass:[UILabel class]]) {
        NSString *t = ((UILabel *)v).text;
        if (t.length) [out addObject:t];
    } else if ([v isKindOfClass:[UITextView class]]) {
        NSString *t = ((UITextView *)v).text;
        if (t.length) [out addObject:t];
    } else if ([v isKindOfClass:[UIButton class]]) {
        NSString *t = [((UIButton *)v) titleForState:UIControlStateNormal];
        if (t.length) [out addObject:t];
    } else if ([v isKindOfClass:[UITextField class]]) {
        NSString *t = ((UITextField *)v).text;
        if (t.length) [out addObject:t];
    }
    for (UIView *sub in v.subviews) collectTexts(sub, out, depth + 1);
}


static void collectTextsDetailed(UIView *v, NSMutableArray<NSString *> *out, NSUInteger depth) {
    if (!v || depth > 10 || out.count >= 80) return;
    NSString *t = nil;
    if ([v isKindOfClass:[UILabel class]]) t = ((UILabel *)v).text;
    else if ([v isKindOfClass:[UITextView class]]) t = ((UITextView *)v).text;
    else if ([v isKindOfClass:[UIButton class]]) t = [((UIButton *)v) titleForState:UIControlStateNormal];
    else if ([v isKindOfClass:[UITextField class]]) t = ((UITextField *)v).text;
    if (t.length) {
        NSMutableArray<NSString *> *chain = [NSMutableArray array];
        UIView *p = v;
        for (int d = 0; p && d < 7; d++) {
            [chain addObject:NSStringFromClass([p class])];
            p = p.superview;
        }
        NSString *tt = t.length > 160 ? [t substringToIndex:160] : t;
        [out addObject:[NSString stringWithFormat:@"%@ [%@] \"%@\"", NSStringFromClass([v class]), [chain componentsJoinedByString:@"<-"], tt]];
    }
    for (UIView *sub in v.subviews) collectTextsDetailed(sub, out, depth + 1);
}

static void appendWindowLog(NSString *event) {
    @try {
        NSString *stack = filteredStack();
        NSString *entry = [NSString stringWithFormat:@"%@\n%@", event, stack];
        [ELKRuntimeHelper diagLog:@"WIN %@", entry];
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        NSMutableArray *arr = [[ud arrayForKey:@"meow_window_logs"] mutableCopy];
        if (!arr) arr = [NSMutableArray array];
        [arr addObject:entry];
        while (arr.count > 8) [arr removeObjectAtIndex:0];
        [ud setObject:arr forKey:@"meow_window_logs"];
        [ud synchronize];
    } @catch (...) {}
}


static void appendMZLog(NSString *event) {
    @try {
        [ELKRuntimeHelper diagLog:@"MZ %@", event];
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        NSMutableArray *arr = [[ud arrayForKey:@"meow_mz_logs"] mutableCopy];
        if (!arr) arr = [NSMutableArray array];
        [arr addObject:event];
        while (arr.count > 10) [arr removeObjectAtIndex:0];
        [ud setObject:arr forKey:@"meow_mz_logs"];
        [ud synchronize];
    } @catch (...) {}
}

static void showDiagScreen(NSString *text);

static Class g_mzClass = Nil;
static void (*g_orig_mzInit)(id, SEL, UIViewController *) = NULL;
static id hook_mzInit(id self, SEL _cmd, UIViewController *vc) {
    id ret = g_orig_mzInit(self, _cmd, vc);
    @try {
        NSString *cn = vc ? NSStringFromClass([vc class]) : @"nil";
        NSString *log = [NSString stringWithFormat:@"MZ init VC=%@", cn];
        NSMutableArray<NSString *> *texts = [NSMutableArray array];
        @try {
            if (vc) collectTextsDetailed(vc.view, texts, 0);
        } @catch (...) {}
        NSString *joined = [texts componentsJoinedByString:@" | "];
        if (joined.length) {
            log = [log stringByAppendingFormat:@" texts=[%@]", joined.length > 1200 ? [joined substringToIndex:1200] : joined];
        }
        NSString *full = [NSString stringWithFormat:@"%@\n%@", log, filteredStack()];
        appendMZLog(full);
        if (isSuspiciousText(joined) || isSuspiciousText(cn)) {
            saveDiag(full);
        }
    } @catch (...) {}
    return ret;
}

static void (*g_orig_mzPresent)(id, SEL, BOOL, id) = NULL;
static void hook_mzPresent(id self, SEL _cmd, BOOL animated, id completion) {
    g_orig_mzPresent(self, _cmd, animated, completion);
    @try {
        id pvc = nil;
        @try { pvc = [self valueForKey:@"presentingFSViewController"]; } @catch (...) {}
        if (!pvc) { @try { pvc = [self valueForKey:@"presentedFSViewController"]; } @catch (...) {} }
        NSString *cn = pvc ? NSStringFromClass([pvc class]) : @"nil";
        NSMutableArray<NSString *> *texts = [NSMutableArray array];
        @try {
            if ([pvc isKindOfClass:[UIViewController class]]) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{
                    NSMutableArray<NSString *> *t2 = [NSMutableArray array];
                    @try { collectTextsDetailed(((UIViewController *)pvc).view, t2, 0); } @catch (...) {}
                    NSString *j2 = [t2 componentsJoinedByString:@" | "];
                    NSString *f2 = [NSString stringWithFormat:@"MZ present(after) contentVC=%@ texts=[%@]", cn, j2];
                    appendMZLog(f2);
                });
                collectTextsDetailed(((UIViewController *)pvc).view, texts, 0);
            }
        } @catch (...) {}
        NSString *joined = [texts componentsJoinedByString:@" | "];
        NSString *log = [NSString stringWithFormat:@"MZ present contentVC=%@ texts=[%@]", cn,
                         joined.length > 1200 ? [joined substringToIndex:1200] : joined];
        NSString *full = [NSString stringWithFormat:@"%@\n%@", log, filteredStack()];
        appendMZLog(full);
        if (isSuspiciousText(joined) || isSuspiciousText(cn)) {
            saveDiag(full);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ showDiagScreen(full); });
        }
    } @catch (...) {}
}

static void installMZHooks(void) {
    if (g_mzClass) return;
    @try {
        g_mzClass = NSClassFromString(@"MZFormSheetController");
        if (!g_mzClass) return;
        Method mi = class_getInstanceMethod(g_mzClass, @selector(initWithViewController:));
        if (mi) {
            g_orig_mzInit = (void *)method_getImplementation(mi);
            method_setImplementation(mi, (IMP)hook_mzInit);
        }
        Method mp = class_getInstanceMethod(g_mzClass, NSSelectorFromString(@"presentAnimated:completionHandler:"));
        if (mp) {
            g_orig_mzPresent = (void *)method_getImplementation(mp);
            method_setImplementation(mp, (IMP)hook_mzPresent);
        }
        [ELKRuntimeHelper diagLog:@"MZ hooks installed init=%p present=%p", (void *)g_orig_mzInit, (void *)g_orig_mzPresent];
    } @catch (...) {}
}

static void (*g_orig_makeKeyAndVisible)(id, SEL) = NULL;
static void (*g_orig_setRootVC)(id, SEL, UIViewController *) = NULL;

static void hook_makeKeyAndVisible(id self, SEL _cmd) {
    @try {
        UIWindow *w = (UIWindow *)self;
        NSString *rc = w.rootViewController ? NSStringFromClass([w.rootViewController class]) : @"nil";
        if (![rc containsString:@"ELK"] && ![ELKRuntimeHelper isOverlayWindow:w]) {
            appendWindowLog([NSString stringWithFormat:@"makeKeyAndVisible win=%@ level=%.0f rootVC=%@",
                             NSStringFromClass([w class]), w.windowLevel, rc]);
        }
    } @catch (...) {}
    g_orig_makeKeyAndVisible(self, _cmd);
}

static void hook_setRootVC(id self, SEL _cmd, UIViewController *vc) {
    @try {
        UIWindow *w = (UIWindow *)self;
        NSString *rc = vc ? NSStringFromClass([vc class]) : @"nil";
        if (![rc containsString:@"ELK"] && ![ELKRuntimeHelper isOverlayWindow:w]) {
            appendWindowLog([NSString stringWithFormat:@"setRootVC win=%@ level=%.0f vc=%@",
                             NSStringFromClass([w class]), w.windowLevel, rc]);
        }
    } @catch (...) {}
    g_orig_setRootVC(self, _cmd, vc);
}

static void scanForAlert(int tick) {
    if (tick > 120) return;
    @try {
        NSArray<UIWindow *> *wins = [ELKRuntimeHelper allWindows];
        for (UIWindow *w in wins) {
            if ([ELKRuntimeHelper isOverlayWindow:w]) continue;
            NSString *rc = w.rootViewController ? NSStringFromClass([w.rootViewController class]) : @"nil";
            if ([rc containsString:@"ELKDiag"]) continue;
            NSMutableArray<NSString *> *texts = [NSMutableArray array];
            collectTextsDetailed(w, texts, 0);
            if (texts.count == 0) continue;
            NSString *joined = [texts componentsJoinedByString:@" | "];
            if ([joined containsString:@"喵喵插件"] || [joined containsString:@"上次异常诊断"]) continue;
            if (isSuspiciousText(joined)) {
                NSMutableString *cap = [NSMutableString string];
                [cap appendFormat:@"SCAN tick=%d windows=%lu\nWindow=%@ level=%.0f rootVC=%@\nTexts:\n%@\n",
                    tick, (unsigned long)wins.count, NSStringFromClass([w class]), w.windowLevel, rc, joined];
                NSArray *logs = [[NSUserDefaults standardUserDefaults] arrayForKey:@"meow_window_logs"];
                if (logs.count) {
                    [cap appendString:@"\nRecent window events:\n"];
                    NSUInteger start = logs.count > 5 ? logs.count - 5 : 0;
                    for (NSUInteger i = start; i < logs.count; i++) {
                        [cap appendFormat:@"---\n%@\n", logs[i]];
                    }
                }
                NSArray *mzlogs = [[NSUserDefaults standardUserDefaults] arrayForKey:@"meow_mz_logs"];
                if (mzlogs.count) {
                    [cap appendString:@"\nRecent MZFormSheet events:\n"];
                    NSUInteger start = mzlogs.count > 8 ? mzlogs.count - 8 : 0;
                    for (NSUInteger i = start; i < mzlogs.count; i++) {
                        [cap appendFormat:@"===\n%@\n", mzlogs[i]];
                    }
                }
                saveDiag(cap);
                return;
            }
        }
    } @catch (...) {}
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ scanForAlert(tick + 1); });
}

static UIAlertController *(*g_orig_alertController)(id, SEL, NSString *, NSString *, UIAlertControllerStyle) = NULL;
static void (*g_orig_presentVC)(id, SEL, UIViewController *, BOOL, void (^)(void)) = NULL;
static BOOL g_alertHooksInstalled = NO;

static UIAlertController *hook_alert(id self, SEL _cmd, NSString *title, NSString *message, UIAlertControllerStyle style) {
    @try {
        BOOL ours = (title.length && [title containsString:@"喵喵插件"]);
        if (!ours) {
            NSString *all = [NSString stringWithFormat:@"%@ %@", title ?: @"", message ?: @""];
            NSString *stack = filteredStack();
            NSString *cap = [NSString stringWithFormat:@"UIAlert title=[%@] message=[%@]\n%@", title ?: @"", message ?: @"", stack];
            if (isSuspiciousText(all)) {
                saveDiag(cap);
                NSString *extra = [NSString stringWithFormat:@"\n\n[诊断 v" MY_VERSION @"]\n%@", stack];
                message = message.length ? [message stringByAppendingString:extra] : extra;
            } else {
                [ELKRuntimeHelper diagLog:@"%@", cap];
            }
        }
    } @catch (...) {}
    return g_orig_alertController(self, _cmd, title, message, style);
}

static void hook_presentVC(id self, SEL _cmd, UIViewController *vc, BOOL animated, void (^completion)(void)) {
    @try {
        NSString *cn = vc ? NSStringFromClass([vc class]) : @"nil";
        if (vc && ![cn containsString:@"UIAlertController"] && ![cn containsString:@"ELKDiag"] && ![cn containsString:@"ELKFile"]) {
            NSString *stack = filteredStack();
            [ELKRuntimeHelper diagLog:@"present VC=%@\n%@", cn, stack];
            __weak UIViewController *weakVC = vc;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                UIViewController *svc = weakVC;
                if (!svc) return;
                @try {
                    NSMutableArray<NSString *> *texts = [NSMutableArray array];
                    collectTexts(svc.view, texts, 0);
                    if (texts.count) {
                        NSString *joined = [texts componentsJoinedByString:@" | "];
                        if (joined.length > 800) joined = [joined substringToIndex:800];
                        NSString *cap = [NSString stringWithFormat:@"present %@ texts=[%@]\n%@", cn, joined, stack];
                        if (isSuspiciousText(joined)) saveDiag(cap);
                        else [ELKRuntimeHelper diagLog:@"%@", cap];
                    }
                } @catch (...) {}
            });
        }
    } @catch (...) {}
    g_orig_presentVC(self, _cmd, vc, animated, completion);
}

static void installAlertHooks(void) {
    if (g_alertHooksInstalled) return;
    g_alertHooksInstalled = YES;
    @try {
        Method m = class_getClassMethod([UIAlertController class],
                                        @selector(alertControllerWithTitle:message:preferredStyle:));
        if (m) {
            g_orig_alertController = (void *)method_getImplementation(m);
            method_setImplementation(m, (IMP)hook_alert);
        }
    } @catch (...) {}
    @try {
        Method pm = class_getInstanceMethod([UIViewController class],
                                            @selector(presentViewController:animated:completion:));
        if (pm) {
            g_orig_presentVC = (void *)method_getImplementation(pm);
            method_setImplementation(pm, (IMP)hook_presentVC);
        }
    } @catch (...) {}
    @try {
        Method mk = class_getInstanceMethod([UIWindow class], @selector(makeKeyAndVisible));
        if (mk) {
            g_orig_makeKeyAndVisible = (void *)method_getImplementation(mk);
            method_setImplementation(mk, (IMP)hook_makeKeyAndVisible);
        }
    } @catch (...) {}
    @try {
        Method sr = class_getInstanceMethod([UIWindow class], @selector(setRootViewController:));
        if (sr) {
            g_orig_setRootVC = (void *)method_getImplementation(sr);
            method_setImplementation(sr, (IMP)hook_setRootVC);
        }
    } @catch (...) {}
}

@interface ELKDiagViewController : UIViewController
@property (nonatomic, copy) NSString *logText;
@end
@implementation ELKDiagViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.title = @"上次异常诊断";
    UITextView *tv = [[UITextView alloc] initWithFrame:CGRectMake(0, 0, 0, 0)];
    tv.translatesAutoresizingMaskIntoConstraints = NO;
    tv.editable = NO;
    tv.selectable = YES;
    tv.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    tv.text = self.logText.length ? self.logText : @"无记录";
    [self.view addSubview:tv];
    [NSLayoutConstraint activateConstraints:@[
        [tv.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [tv.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [tv.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [tv.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(closeAction)];
}
- (void)closeAction {
    [self dismissViewControllerAnimated:YES completion:nil];
}
@end

static void showDiagScreen(NSString *text) {
    @try {
        UIViewController *host = [ELKRuntimeHelper overlayPresenter];
        if (!host) return;
        ELKDiagViewController *d = [[ELKDiagViewController alloc] init];
        d.logText = text;
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:d];
        nav.modalPresentationStyle = UIModalPresentationFullScreen;
        nav.navigationBar.barStyle = UIBarStyleBlack;
        [host presentViewController:nav animated:YES completion:nil];
    } @catch (...) {}
}

static void tryShowPopup(int attempt) {
    // ── 一天内静音检测 ──
    NSTimeInterval last = [[NSUserDefaults standardUserDefaults] doubleForKey:@"meow_last_dismiss"];
    if ([[NSDate date] timeIntervalSince1970] - last < 86400) {
        [ELKRuntimeHelper diagLog:@"弹窗跳过: 24h静音中"];
        return;
    }

    UIViewController *top = [ELKRuntimeHelper topPresentingViewController];
    NSString *source = @"app";
    if (!top) {
        top = [ELKRuntimeHelper overlayPresenter];
        source = @"overlay";
    }
    [ELKRuntimeHelper diagLog:@"弹窗尝试#%d windows=%lu top=%@ src=%@",
        attempt, (unsigned long)[ELKRuntimeHelper allWindows].count,
        top ? NSStringFromClass([top class]) : @"nil", source];

    if (!top || top.presentedViewController) {
        if (attempt < 5) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ tryShowPopup(attempt + 1); });
        }
        return;
    }

    UIAlertController *a = [UIAlertController
        alertControllerWithTitle:[NSString stringWithFormat:@"🐱 喵喵插件  v" MY_VERSION]
        message:[NSString stringWithFormat:@"%@\n\n━━━━━━━━━━━━━━━━━━━━\n%@\n━━━━━━━━━━━━━━━━━━━━\n\n✅ 注入成功\n长按导航栏标题 1.5 秒激活工具箱", timeGreeting(), randomTip()]
        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"喵～" style:UIAlertActionStyleDefault handler:^(UIAlertAction *_) {
        [ELKRuntimeHelper dismissOverlayWindow];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"一天内别说了 🐱" style:UIAlertActionStyleCancel handler:^(UIAlertAction *_) {
        [[NSUserDefaults standardUserDefaults] setDouble:[[NSDate date] timeIntervalSince1970] forKey:@"meow_last_dismiss"];
        [ELKRuntimeHelper dismissOverlayWindow];
    }]];

    NSString *lastDiag = [[NSUserDefaults standardUserDefaults] stringForKey:@"meow_last_alert_diag"];
    if (lastDiag.length > 0) {
        [a addAction:[UIAlertAction actionWithTitle:@"🩺 上次异常诊断" style:UIAlertActionStyleDefault handler:^(UIAlertAction *_) {
            @try {
                UIViewController *host = [ELKRuntimeHelper overlayPresenter];
                if (!host) return;
                ELKDiagViewController *d = [[ELKDiagViewController alloc] init];
                d.logText = lastDiag;
                UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:d];
                nav.modalPresentationStyle = UIModalPresentationFullScreen;
                [host presentViewController:nav animated:YES completion:nil];
            } @catch (...) {}
        }]];
    }

    [top presentViewController:a animated:YES completion:^{
        [ELKRuntimeHelper diagLog:@"弹窗已弹出 src=%@", source];
    }];
}

__attribute__((constructor))
static void ELKFileSaverInit(void) {
    [ELKRuntimeHelper diagLog:@"constructor 执行 v" MY_VERSION];
    installAlertHooks();
    installMZHooks();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [ELKRuntimeHelper diagLog:@"主线程初始化 v" MY_VERSION];
        @try {
            UINotificationFeedbackGenerator *haptic = [[UINotificationFeedbackGenerator alloc] init];
            [haptic prepare];
            [haptic notificationOccurred:UINotificationFeedbackTypeSuccess];
        } @catch (...) {}
        installMZHooks();
        [ELKMenuHook install];

        // 后台预加载文件列表（更新按钮角标）
        [ELKFileExporter preloadFileList];

        scanForAlert(0);
        NSString *lastDiag = [[NSUserDefaults standardUserDefaults] stringForKey:@"meow_last_alert_diag"];
        if (lastDiag.length > 0) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                showDiagScreen(lastDiag);
            });
        } else {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                tryShowPopup(1);
            });
        }
    });
}
