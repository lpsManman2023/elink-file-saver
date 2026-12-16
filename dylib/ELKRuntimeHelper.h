//
//  ELKRuntimeHelper.h
//  ELKFileSaver - Method Swizzling 工具
//
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <UIKit/UIKit.h>

@interface ELKRuntimeHelper : NSObject

/// 交换实例方法
+ (void)swizzleInstanceMethod:(SEL)original
                   withMethod:(SEL)replacement
                      onClass:(Class)cls;

/// 交换类方法
+ (void)swizzleClassMethod:(SEL)original
                withMethod:(SEL)replacement
                   onClass:(Class)cls;

/// 获取当前最顶层的 ViewController
+ (UIViewController *)topViewController;

/// 获取当前用于展示的顶层 ViewController（系统版本兼容）
+ (UIViewController *)topPresentingViewController;

/// 兼容 iOS 13~27 获取所有窗口
+ (NSArray<UIWindow *> *)allWindows;

/// 自建透明覆盖窗口的 rootVC（App 窗口 API 全失效时的兜底弹窗载体）
+ (UIViewController *)overlayPresenter;

/// 关闭并释放自建覆盖窗口
+ (void)dismissOverlayWindow;

/// 判断是否是我们自建的覆盖窗口
+ (BOOL)isOverlayWindow:(UIWindow *)w;

/// 诊断日志：同时写 NSLog 和 Documents/meow_diag.log
+ (void)diagLog:(NSString *)format, ... NS_FORMAT_FUNCTION(1,2);

/// 在主线程延迟执行 block
+ (void)runAfterDelay:(NSTimeInterval)delay block:(void (^)(void))block;

@end
