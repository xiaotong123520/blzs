#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
// 微博实验键和文件布局来自作者 QQ1828848182：
// https://github.com/QQ1828848182/WBDuoGlass
// 提交 bf63d63ebb47c8da17c17ec6e297ad12c2f16952，GPL-3.0。
// 这里只复用本工程已有的容器发现和授权接口，不引入对方的访问实现。
NSDictionary *WeiboGlassDiscover(void);
NSDictionary *WeiboGlassInspect(NSString *container);
NSDictionary *WeiboGlassSetEnabled(NSString *container, BOOL enabled);
NSDictionary *WeiboGlassRestoreOriginal(NSString *container);
NSString *WeiboGlassBackupRoot(void);
NS_ASSUME_NONNULL_END
