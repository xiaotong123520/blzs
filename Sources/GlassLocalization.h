#import <Foundation/Foundation.h>

// 仅处理提示文案，不改变底层接口、配置键、路径或错误码。
NS_INLINE NSString *GLText(NSString *key) {
    NSArray<NSString *> *supported = @[@"zh-Hans", @"zh-Hant", @"en", @"ja", @"ko"];
    NSString *selection = [NSUserDefaults.standardUserDefaults stringForKey:@"GlassAppLanguage"];
    NSString *language = selection;
    if (![supported containsObject:selection ?: @""]) {
        NSArray *preferences = [NSLocale.preferredLanguages arrayByAddingObject:@"en"];
        language = [NSBundle preferredLocalizationsFromArray:supported forPreferences:preferences].firstObject ?: @"en";
    }
    NSString *path = [NSBundle.mainBundle pathForResource:language ofType:@"lproj"];
    NSBundle *bundle = path ? [NSBundle bundleWithPath:path] : NSBundle.mainBundle;
    return [bundle localizedStringForKey:key value:key table:@"Localizable"];
}
