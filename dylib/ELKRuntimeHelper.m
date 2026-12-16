//
//  ELKRuntimeHelper.m
//  ELKFileSaver - Method Swizzling 工具实现
//
#import "ELKRuntimeHelper.h"

static UIWindow *g_overlayWindow = nil;
static UIViewController *g_overlayVC = nil;
static UIWindow *g_prevKeyWindow = nil;

@implementation ELKRuntimeHelper

+ (void)swizzleInstanceMethod:(SEL)original
                   withMethod:(SEL)replacement
                      onClass:(Class)cls {
    Method origMethod = class_getInstanceMethod(cls, original);
    Method replMethod = class_getInstanceMethod(cls, replacement);

    if (!origMethod || !replMethod) {
        NSLog(@"[ELKFileSaver] ⚠️ Swizzle 失败: 方法不存在 (class=%@, orig=%@, repl=%@)",
              NSStringFromClass(cls),
              NSStringFromSelector(original),
              NSStringFromSelector(replacement));
        return;
    }

    // 先尝试把 replacement 方法添加到原始类
    BOOL didAdd = class_addMethod(cls,
                                  original,
                                  method_getImplementation(replMethod),
                                  method_getTypeEncoding(replMethod));

    if (didAdd) {
        // 如果成功添加，说明原方法在父类，把原方法的实现替换给 replacement
        class_replaceMethod(cls,
                           replacement,
                           method_getImplementation(origMethod),
                           method_getTypeEncoding(origMethod));
    } else {
        // 否则直接交换
        method_exchangeImplementations(origMethod, replMethod);
    }

    NSLog(@"[ELKFileSaver] ✅ Swizzle 完成: %@.%@",
          NSStringFromClass(cls), NSStringFromSelector(original));
}

+ (void)swizzleClassMethod:(SEL)original
                withMethod:(SEL)replacement
                   onClass:(Class)cls {
    Class metaCls = object_getClass(cls);
    [self swizzleInstanceMethod:original withMethod:replacement onClass:metaCls];
}

+ (UIViewController *)topViewController {
    return [self topPresentingViewController];
}

+ (UIViewController *)topPresentingViewController {
    NSArray<UIWindow *> *wins = [self allWindows];
    UIWindow *best = nil;
    for (UIWindow *w in wins) {
        if (w.isKeyWindow && w.rootViewController) { best = w; break; }
    }
    if (!best) {
        for (UIWindow *w in wins) {
            if (w.rootViewController) { best = w; break; }
        }
    }
    if (!best) return nil;
    return [self topViewControllerFrom:best.rootViewController];
}

+ (NSArray<UIWindow *> *)allWindows {
    NSMutableArray<UIWindow *> *result = [NSMutableArray array];
    void (^add)(UIWindow *) = ^(UIWindow *w) {
        if (w && ![result containsObject:w]) [result addObject:w];
    };
    @try {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                for (UIWindow *w in ((UIWindowScene *)scene).windows) add(w);
            }
        }
    } @catch (...) {}
    @try {
        for (UIWindow *w in [UIApplication sharedApplication].windows) add(w);
    } @catch (...) {}
    @try {
        add([UIApplication sharedApplication].keyWindow);
    } @catch (...) {}
    @try {
        id del = [UIApplication sharedApplication].delegate;
        if ([del respondsToSelector:@selector(window)]) {
            add((UIWindow *)[del window]);
        }
    } @catch (...) {}
    return result;
}

+ (UIViewController *)overlayPresenter {
    @try {
        if (g_overlayWindow && g_overlayVC) {
            g_overlayWindow.hidden = NO;
            [g_overlayWindow makeKeyAndVisible];
            return g_overlayVC;
        }
        for (UIWindow *w in [self allWindows]) {
            if (w.isKeyWindow) { g_prevKeyWindow = w; break; }
        }
        UIWindow *win = nil;
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                win = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
                break;
            }
        }
        if (!win) win = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
        win.windowLevel = UIWindowLevelAlert + 1;
        win.backgroundColor = [UIColor clearColor];
        UIViewController *vc = [[UIViewController alloc] init];
        vc.view.backgroundColor = [UIColor clearColor];
        win.rootViewController = vc;
        win.hidden = NO;
        [win makeKeyAndVisible];
        g_overlayWindow = win;
        g_overlayVC = vc;
        return vc;
    } @catch (...) {
        return nil;
    }
}

+ (BOOL)isOverlayWindow:(UIWindow *)w {
    return (g_overlayWindow != nil && w == g_overlayWindow);
}

+ (void)dismissOverlayWindow {
    @try {
        if (g_overlayWindow) {
            g_overlayWindow.hidden = YES;
            g_overlayWindow.rootViewController = nil;
            [g_prevKeyWindow makeKeyWindow];
            g_overlayWindow = nil;
            g_overlayVC = nil;
            g_prevKeyWindow = nil;
        }
    } @catch (...) {}
}

+ (void)diagLog:(NSString *)format, ... {
    @try {
        va_list args;
        va_start(args, format);
        NSString *msg = [[NSString alloc] initWithFormat:format arguments:args];
        va_end(args);
        NSLog(@"[喵喵] %@", msg);

        NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/meow_diag.log"];
        NSDateFormatter *df = [[NSDateFormatter alloc] init];
        df.dateFormat = @"HH:mm:ss.SSS";
        NSString *line = [NSString stringWithFormat:@"%@ %@\n", [df stringFromDate:[NSDate date]], msg];
        NSFileManager *fm = [NSFileManager defaultManager];
        if (![fm fileExistsAtPath:path]) {
            [line writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
        } else {
            NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
            if (fh) {
                @try {
                    [fh seekToEndOfFile];
                    [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
                } @finally {
                    [fh closeFile];
                }
            }
        }
    } @catch (...) {}
}

+ (UIViewController *)topViewControllerFrom:(UIViewController *)vc {
    if ([vc isKindOfClass:[UINavigationController class]]) {
        return [self topViewControllerFrom:[(UINavigationController *)vc visibleViewController]];
    }
    if ([vc isKindOfClass:[UITabBarController class]]) {
        return [self topViewControllerFrom:[(UITabBarController *)vc selectedViewController]];
    }
    if (vc.presentedViewController) {
        return [self topViewControllerFrom:vc.presentedViewController];
    }
    return vc;
}

+ (void)runAfterDelay:(NSTimeInterval)delay block:(void (^)(void))block {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), block);
}

@end
