#import "GlassLocalization.h"
#import "XFeatureArchive.h"
#import <dlfcn.h>

NSString *const XGlassMainKey = @"ios_liquid_glass_redesign_enabled";
NSString *const XGlassSecondKey = @"dummy_test1";
NSString *const XGlassNoHighlightsKey = @"ios_liquid_glass_tab_bar_no_highlights_enabled";
NSString *const XGlassHighlightsSettingKey = @"ios_liquid_glass_tab_bar_highlights_setting_enabled";
NSString *const XGlassQuickComposerKey = @"ios_liquid_glass_redesign_quick_composer_enabled";
NSString *const XGlassPostZoomKey = @"ios_liquid_glass_post_zoom_enabled";
NSString *const XGlassScrollStepsKey = @"ios_liquid_glass_coverage_scroll_steps_enabled";
NSString *const XGlassJetfuelKey = @"ios_jetfuel_liquid_glass_enabled";
static NSArray<NSString *> *XExtensionKeys(void) {
    return @[XGlassQuickComposerKey,XGlassPostZoomKey,XGlassScrollStepsKey,XGlassJetfuelKey];
}
static BOOL XIsBool(id value) { return value && CFGetTypeID((__bridge CFTypeRef)value)==CFBooleanGetTypeID(); }
static CFTypeID (*UIDType)(void);
static uint32_t (*UIDValue)(CFTypeRef);
static CFTypeRef (*UIDCreate)(CFAllocatorRef,uint32_t);
static BOOL XFail(NSError **error,NSString *message) {
    if(error)*error=[NSError errorWithDomain:@"XGlassArchive" code:1 userInfo:@{NSLocalizedDescriptionKey:message}];
    return NO;
}
static BOOL XUIDReady(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIDType=dlsym(RTLD_DEFAULT,"_CFKeyedArchiverUIDGetTypeID");
        UIDValue=dlsym(RTLD_DEFAULT,"_CFKeyedArchiverUIDGetValue");
        UIDCreate=dlsym(RTLD_DEFAULT,"_CFKeyedArchiverUIDCreate");
    });
    return UIDType && UIDValue && UIDCreate;
}
static BOOL XIsUID(id value) { return value && XUIDReady() && CFGetTypeID((__bridge CFTypeRef)value)==UIDType(); }
static id XUID(NSUInteger value) { return CFBridgingRelease(UIDCreate(kCFAllocatorDefault,(uint32_t)value)); }
static NSString *XSecondValue(void) {
    // 来自 X 12.49 的本地第二条件校验，字符串只作为灰度值使用。
    static NSString *value;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSData *data=[[NSData alloc] initWithBase64EncodedString:@"N2QyNUhJZlh1NmNoaGQyRUx6R0VsS0c4ckNucGowaHBfaWZfeW91X2FyZV9yZWFkaW5nX3RoaXNfeW91X2hhdmVfdG9vX211Y2hfZnJlZV90aW1lX2dldF9hX2pvYl9hbmRfZm9sbG93X21ubWl0eXVzaGtpbl9vbl94XyU+W1t8LiVgPi99OjxfO15dI0AtPiYjPiwpeyMoJF4j" options:0];
        value=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    });
    return value;
}

@interface XArchiveGraph : NSObject
@property(nonatomic,strong) NSMutableDictionary *plist;
@property(nonatomic,strong) NSMutableArray *objects;
@property(nonatomic,strong) NSMutableDictionary *root;
@property(nonatomic,strong) NSDictionary *config;
@property(nonatomic,strong) NSDictionary *overrides;
@property(nonatomic,strong) NSDictionary<NSString *,id> *configValues;
@property(nonatomic,strong) NSDictionary<NSString *,id> *overrideValues;
@property(nonatomic,copy) NSString *account;
- (id)resolve:(id)reference;
- (id)add:(id)object;
- (NSDictionary *)referencesInDictionary:(id)reference error:(NSError **)error;
- (instancetype)initWithData:(NSData *)data error:(NSError **)error;
@end
@implementation XArchiveGraph
- (id)resolve:(id)reference {
    if(!XIsUID(reference))return nil;
    uint32_t index=UIDValue((__bridge CFTypeRef)reference);
    return index<self.objects.count?self.objects[index]:nil;
}
- (id)add:(id)object { [self.objects addObject:object];return XUID(self.objects.count-1); }
- (NSString *)className:(NSDictionary *)object {
    id type=[self resolve:object[@"$class"]];
    return [type isKindOfClass:NSDictionary.class]?type[@"$classname"]:nil;
}
- (NSDictionary *)referencesInDictionary:(id)reference error:(NSError **)error {
    id value=[self resolve:reference];
    if(![value isKindOfClass:NSDictionary.class] ||
       ![@[@"NSDictionary",@"NSMutableDictionary"] containsObject:[self className:value]]) {
        XFail(error,GLText(@"X 灰度字典类型不支持"));return nil;
    }
    NSArray *keys=value[@"NS.keys"],*values=value[@"NS.objects"];
    if(![keys isKindOfClass:NSArray.class] || ![values isKindOfClass:NSArray.class] || keys.count!=values.count) {
        XFail(error,GLText(@"X 灰度字典引用不完整"));return nil;
    }
    NSMutableDictionary *result=[NSMutableDictionary dictionary];
    for(NSUInteger i=0;i<keys.count;i++) {
        id key=[self resolve:keys[i]],object=[self resolve:values[i]];
        if(![key isKindOfClass:NSString.class] || !object || result[key]) {
            XFail(error,GLText(@"X 灰度字典含有无效或重复的键"));return nil;
        }
        result[key]=values[i];
    }
    return result;
}
- (instancetype)initWithData:(NSData *)data error:(NSError **)error {
    if(!(self=[super init]))return nil;
    if(!XUIDReady()){XFail(error,GLText(@"当前系统无法保留 X 归档引用"));return nil;}
    if(!data.length || data.length>16*1024*1024){XFail(error,GLText(@"X 灰度文件为空或过大"));return nil;}
    id p=[NSPropertyListSerialization propertyListWithData:data options:NSPropertyListMutableContainersAndLeaves format:NULL error:error];
    if(![p isKindOfClass:NSDictionary.class] || ![p[@"$archiver"] isEqual:@"NSKeyedArchiver"] ||
       ![p[@"$objects"] isKindOfClass:NSArray.class] || [p[@"$objects"] count]>100000 || ![p[@"$top"] isKindOfClass:NSDictionary.class]) {
        XFail(error,GLText(@"不是支持的 X 灰度归档"));return nil;
    }
    self.plist=p;self.objects=p[@"$objects"];
    id root=[self resolve:p[@"$top"][@"root"]];
    if(![root isKindOfClass:NSDictionary.class] ||
       ![@[@"TFSFeatureSwitches",@"TFSFeatureSwitchesPersistable"] containsObject:[self className:root]]) {
        XFail(error,GLText(@"X 灰度归档的根类型不支持"));return nil;
    }
    self.root=root;
    self.account=[self resolve:root[@"accountID"]];
    self.config=[self resolve:root[@"config"]];
    if(![self.account isKindOfClass:NSString.class] || !self.account.length ||
       ![self.config isKindOfClass:NSDictionary.class] || ![[self className:self.config] isEqual:@"TFSFeatureSwitchesConfig"]) {
        XFail(error,GLText(@"X 账号或灰度配置不完整"));return nil;
    }
    self.configValues=[self referencesInDictionary:self.config[@"values"] error:error];
    if(!self.configValues)return nil;
    id overrides=[self resolve:root[@"overrideConfig"]];
    if(overrides && ![overrides isEqual:@"$null"]) {
        if(![overrides isKindOfClass:NSDictionary.class] || ![[self className:overrides] isEqual:@"TFSFeatureSwitchesConfig"]) {
            XFail(error,GLText(@"X 覆盖配置的类型不支持"));return nil;
        }
        self.overrides=overrides;
        self.overrideValues=[self referencesInDictionary:overrides[@"values"] error:error];
        if(!self.overrideValues)return nil;
    } else self.overrideValues=@{};
    return self;
}
- (id)rawValueForKey:(NSString *)key error:(NSError **)error {
    id reference=self.overrideValues[key] ?: self.configValues[key];
    if(!reference)return nil;
    id wrapper=[self resolve:reference];
    if(![wrapper isKindOfClass:NSDictionary.class] || ![[self className:wrapper] isEqual:@"TFSFeatureSwitchesValue"]) {
        XFail(error,GLText(@"X 目标开关的值类型不支持"));return nil;
    }
    id raw=[self resolve:wrapper[@"value"]];
    if(([key isEqual:XGlassMainKey] && ![raw isKindOfClass:NSNumber.class]) ||
       ([key isEqual:XGlassSecondKey] && ![raw isKindOfClass:NSString.class]) ||
       (([key isEqual:XGlassNoHighlightsKey] || [key isEqual:XGlassHighlightsSettingKey] || [XExtensionKeys() containsObject:key]) && !XIsBool(raw))) {
        XFail(error,GLText(@"X 目标开关的原始值无法识别"));return nil;
    }
    return raw;
}
- (id)classReference:(NSString *)name {
    for(NSUInteger i=0;i<self.objects.count;i++) {
        id object=self.objects[i];
        if([object isKindOfClass:NSDictionary.class] && [object[@"$classname"] isEqual:name])return XUID(i);
    }
    return [self add:@{@"$classname":name,@"$classes":@[name,@"NSObject"]}];
}
- (void)replaceOverrides:(NSDictionary<NSString *,id> *)references {
    NSMutableArray *keys=[NSMutableArray array],*values=[NSMutableArray array];
    for(NSString *key in [references.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        [keys addObject:[self add:key]];[values addObject:references[key]];
    }
    id dictionary=[self add:@{@"NS.keys":keys,@"NS.objects":values,@"$class":[self classReference:@"NSDictionary"]}];
    NSMutableDictionary *config=self.overrides?[self.overrides mutableCopy]:[NSMutableDictionary dictionary];
    if(!self.overrides) {
        config[@"$class"]=self.config[@"$class"];
        for(NSString *field in @[@"embeddedDarkmoded",@"featureSwitchesVersion",@"ceolAllowlist",@"createdOn",@"featureSetToken",@"experimentsVersion",@"settingsVersion"])config[field]=XUID(0);
    }
    config[@"values"]=dictionary;
    self.root[@"overrideConfig"]=[self add:config];
}
// 导入原始目标值的引用闭包，避免归档重新编号后恢复到错误对象。
- (id)importObject:(id)object from:(XArchiveGraph *)source mapping:(NSMutableDictionary *)mapping depth:(NSUInteger)depth {
    if(depth>100)return nil;
    if(XIsUID(object)) {
        NSNumber *index=@(UIDValue((__bridge CFTypeRef)object));
        if(mapping[index])return mapping[index];
        id original=[source resolve:object];if(!original)return nil;
        id reference=[self add:@"$null"];mapping[index]=reference;
        id copied=[self importObject:original from:source mapping:mapping depth:depth+1];
        if(!copied)return nil;
        self.objects[UIDValue((__bridge CFTypeRef)reference)]=copied;return reference;
    }
    if([object isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *copy=[NSMutableDictionary dictionary];
        for(NSString *key in object){id v=[self importObject:object[key] from:source mapping:mapping depth:depth+1];if(!v)return nil;copy[key]=v;}
        return copy;
    }
    if([object isKindOfClass:NSArray.class]) {
        NSMutableArray *copy=[NSMutableArray array];
        for(id entry in object){id v=[self importObject:entry from:source mapping:mapping depth:depth+1];if(!v)return nil;[copy addObject:v];}
        return copy;
    }
    return object;
}
- (NSData *)encoded:(NSError **)error {
    NSData *data=[NSPropertyListSerialization dataWithPropertyList:self.plist format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    if(data && ![[XArchiveGraph alloc] initWithData:data error:error])return nil;
    return data;
}
@end

@implementation XFeatureArchive
+ (NSDictionary *)stateFromData:(NSData *)data error:(NSError **)error {
    XArchiveGraph *g=[[XArchiveGraph alloc] initWithData:data error:error];if(!g)return nil;
    NSError *failure=nil;id main=[g rawValueForKey:XGlassMainKey error:&failure],second=[g rawValueForKey:XGlassSecondKey error:&failure];
    id noHighlights=[g rawValueForKey:XGlassNoHighlightsKey error:&failure],highlightSetting=[g rawValueForKey:XGlassHighlightsSettingKey error:&failure];
    BOOL extensionsReady=YES;
    for(NSString *key in XExtensionKeys()) {
        id raw=[g rawValueForKey:key error:&failure];
        if(!g.overrideValues[key] || ![raw boolValue])extensionsReady=NO;
    }
    if(failure){if(error)*error=failure;return nil;}
    BOOL primary=[main boolValue],secondary=[second isEqual:XSecondValue()];
    BOOL highlightsReady=g.overrideValues[XGlassNoHighlightsKey] && g.overrideValues[XGlassHighlightsSettingKey] &&
        [noHighlights boolValue] && [highlightSetting boolValue];
    BOOL baseOverridesReady=g.overrideValues[XGlassMainKey] && g.overrideValues[XGlassSecondKey] && primary && secondary;
    return @{@"account":g.account,@"mainEnabled":@(primary),@"secondEnabled":@(secondary),@"enabled":@(primary&&secondary),
             @"highlightsOverridesReady":@(highlightsReady),@"extensionsOverridesReady":@(extensionsReady),
             @"configurationReady":@(baseOverridesReady&&highlightsReady&&extensionsReady)};
}
+ (NSData *)patchData:(NSData *)data enabled:(BOOL)enabled error:(NSError **)error {
    if(![self stateFromData:data error:error])return nil;
    XArchiveGraph *g=[[XArchiveGraph alloc] initWithData:data error:error];
    NSMutableDictionary *references=[g.overrideValues mutableCopy];
    NSMutableDictionary *targets=[@{XGlassMainKey:@(enabled)} mutableCopy];
    if(enabled) {
        targets[XGlassSecondKey]=XSecondValue();
        // 两项同为 true 才开放官方高光入口；实际高光由本机偏好决定。
        targets[XGlassNoHighlightsKey]=@YES;
        targets[XGlassHighlightsSettingKey]=@YES;
        for(NSString *key in XExtensionKeys())targets[key]=@YES;
    }
    BOOL changed=NO;
    for(NSString *key in targets) {
        id current=[g rawValueForKey:key error:NULL],target=targets[key];
        if(references[key] && [current isEqual:target] && (![target isKindOfClass:NSNumber.class] || XIsBool(current)))continue;
        // 新建包装对象，避免改动其他键共享的布尔引用。
        references[key]=[g add:@{@"value":[g add:target],@"$class":[g classReference:@"TFSFeatureSwitchesValue"]}];
        changed=YES;
    }
    if(!changed)return data;
    [g replaceOverrides:references];return [g encoded:error];
}
+ (NSData *)restoreData:(NSData *)data original:(NSData *)original error:(NSError **)error {
    return [self restoreData:data original:original highlightsOriginal:original error:error];
}
+ (NSData *)restoreData:(NSData *)data original:(NSData *)original highlightsOriginal:(NSData *)highlightsOriginal error:(NSError **)error {
    return [self restoreData:data original:original highlightsOriginal:highlightsOriginal extensionsOriginal:original error:error];
}
+ (NSData *)restoreData:(NSData *)data original:(NSData *)original highlightsOriginal:(NSData *)highlightsOriginal extensionsOriginal:(NSData *)extensionsOriginal error:(NSError **)error {
    XArchiveGraph *g=[[XArchiveGraph alloc] initWithData:data error:error],*old=[[XArchiveGraph alloc] initWithData:original error:error];
    XArchiveGraph *highlights=[[XArchiveGraph alloc] initWithData:highlightsOriginal error:error];
    XArchiveGraph *extensions=[[XArchiveGraph alloc] initWithData:extensionsOriginal error:error];
    if(!g||!old||!highlights||!extensions)return nil;
    if(![g.account isEqual:old.account] || ![g.account isEqual:highlights.account] || ![g.account isEqual:extensions.account]){XFail(error,GLText(@"X 备份与当前账号不匹配"));return nil;}
    NSMutableDictionary *references=[g.overrideValues mutableCopy],*mapping=[NSMutableDictionary dictionary],*highlightMapping=[NSMutableDictionary dictionary],*extensionMapping=[NSMutableDictionary dictionary];
    NSArray *keys=[@[XGlassMainKey,XGlassSecondKey,XGlassNoHighlightsKey,XGlassHighlightsSettingKey] arrayByAddingObjectsFromArray:XExtensionKeys()];
    for(NSString *key in keys) {
        BOOL highlight=[key isEqual:XGlassNoHighlightsKey] || [key isEqual:XGlassHighlightsSettingKey];
        BOOL extension=[XExtensionKeys() containsObject:key];
        XArchiveGraph *source=highlight?highlights:extension?extensions:old;
        id value=source.overrideValues[key];
        if(!value){[references removeObjectForKey:key];continue;}
        id copy=[g importObject:value from:source mapping:highlight?highlightMapping:extension?extensionMapping:mapping depth:0];
        if(!copy){XFail(error,GLText(@"X 原始开关的引用无法恢复"));return nil;}
        references[key]=copy;
    }
    if(!references.count&&!old.overrides)[g.root removeObjectForKey:@"overrideConfig"];
    else [g replaceOverrides:references];
    NSData *out=[g encoded:error];
    return out && [self stateFromData:out error:error]?out:nil;
}
@end
