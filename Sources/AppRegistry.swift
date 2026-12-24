import SwiftUI

enum GlassModuleIconStyle: Equatable { case symbol, xBrand, asset(String) }

/// 首页一级分组：已适配（已验证正式键）/ 系统 / 实验适配（二级分组进探测页）
enum GlassModuleGroup { case verified, system, experiment }

struct GlassAppModule: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    let capabilities: [String]
    var iconStyle: GlassModuleIconStyle = .symbol
    var group: GlassModuleGroup = .verified
    let makeDestination: @MainActor () -> AnyView
}

// 新 App 只需在这里注册入口，并提供独立的界面与数据存储实现。
@MainActor
final class AppRegistry: ObservableObject {
    let modules: [GlassAppModule]

    init() {
        let qq = QQAppModel()
        let weChat = WeChatAppModel()
        let x = XAppModel()
        let jd = JDAppModel()
        let weibo = WeiboAppModel()
        let taobao = TaobaoAppModel()
        let tikTok = TikTokAppModel()
        let instagram = InstagramAppModel()
        let facebook = FacebookAppModel()
        let messenger = MessengerAppModel()
        let xhs = XHSAppModel()
        let weCom = WeComAppModel()
        let dianping = DianpingAppModel()
        let youTube = YouTubeAppModel()
        let solarium = SolariumAppModel()
        modules = [
            GlassAppModule(id: "com.tencent.mqq", title: "QQ", subtitle: "熟悉的聊天，轻盈的新样式",
                           symbol: "bubble.left.and.bubble.right.fill", tint: GlassStyle.qqBlue,
                           capabilities: ["按 QQ 号开启", "缺失资源补齐"],
                           iconStyle: .asset("QQNativeIcon"),
                           makeDestination: { AnyView(QQModuleView(model: qq).tint(GlassStyle.qqBlue)) }),
            BiliAppModel(international: false).module,
            BiliAppModel(international: true).module,
            GlassAppModule(id: TikTokGlassStore.bundle, title: "TikTok", subtitle: "让短视频底栏轻盈悬浮",
                           symbol: "music.note", tint: TikTokAppModel.tint, capabilities: ["玻璃悬浮底栏", "非全面屏适配"],
                           iconStyle: .asset("TikTokNativeIcon"),
                           makeDestination: { AnyView(TikTokModuleView(model: tikTok).tint(TikTokAppModel.tint)) }),
            GlassAppModule(id: InstagramGlassStore.bundle, title: "Instagram", subtitle: "为日常分享添一份通透",
                           symbol: "camera", tint: InstagramAppModel.tint, capabilities: ["按账号开启", "玻璃悬浮底栏"],
                           iconStyle: .asset("InstagramNativeIcon"),
                           makeDestination: { AnyView(InstagramModuleView(model: instagram).tint(InstagramAppModel.tint)) }),
            GlassAppModule(id: FacebookGlassStore.bundle, title: "Facebook", subtitle: "为动态开启原生玻璃底栏",
                           symbol: "person.2.fill", tint: FacebookAppModel.tint,
                           capabilities: ["系统原生底栏", "本地灰度覆盖"],
                           iconStyle: .asset("FacebookNativeIcon"),
                           makeDestination: { AnyView(FacebookModuleView(model: facebook).tint(FacebookAppModel.tint)) }),
            GlassAppModule(id: MessengerGlassStore.bundle, title: "Messenger", subtitle: "管理浮动底栏交互覆盖",
                           symbol: "bubble.left.and.bubble.right.fill", tint: MessengerAppModel.tint,
                           capabilities: ["本地灰度覆盖", "支持恢复设置"], iconStyle: .symbol,
                           makeDestination: { AnyView(MessengerModuleView(model: messenger).tint(MessengerAppModel.tint)) }),
            GlassAppModule(id: "com.tencent.xin", title: "WeChat", subtitle: "让日常交流多一点通透",
                           symbol: "bubble.left.and.bubble.right.fill", tint: GlassStyle.weChatGreen,
                           capabilities: ["按账号缓存开启", "Duo 搜索样式"],
                           iconStyle: .asset("WeChatNativeIcon"),
                           makeDestination: { AnyView(WeChatModuleView(model: weChat).tint(GlassStyle.weChatGreen)) }),
            GlassAppModule(id: "com.atebits.Tweetie2", title: "X", subtitle: "让时间线多一点通透",
                           symbol: "xmark", tint: .primary,
                           capabilities: ["按账号开启", "配置持久保存"],
                           iconStyle: .xBrand,
                           makeDestination: { AnyView(XModuleView(model: x).tint(.primary)) }),
            GlassAppModule(id: "com.360buy.jdmobile", title: "京东", subtitle: "让熟悉的底栏轻盈悬浮",
                           symbol: "bag.fill", tint: Color(red: 0.91, green: 0.12, blue: 0.20),
                           capabilities: ["玻璃悬浮底栏", "启动配置同步"],
                           iconStyle: .asset("JDNativeIcon"),
                           makeDestination: { AnyView(JDModuleView(model: jd).tint(Color(red: 0.91, green: 0.12, blue: 0.20))) }),
            GlassAppModule(id: "com.sina.weibo", title: "微博", subtitle: "打开本地的液态玻璃实验",
                           symbol: "text.bubble.fill", tint: Color(red: 0.98, green: 0.35, blue: 0.12),
                           capabilities: ["三个实验一起写", "AB 缓存锁定"],
                           iconStyle: .asset("WeiboNativeIcon"),
                           makeDestination: { AnyView(WeiboModuleView(model: weibo).tint(Color(red: 0.98, green: 0.35, blue: 0.12))) }),
            GlassAppModule(id: "com.taobao.taobao4iphone", title: "淘宝", subtitle: "改用系统的液态玻璃底栏",
                           symbol: "bag.fill", tint: Color(red: 1, green: 0.31, blue: 0),
                           capabilities: ["系统底栏", "启动配置同步"],
                           iconStyle: .asset("TaobaoNativeIcon"),
                           makeDestination: { AnyView(TaobaoModuleView(model: taobao).tint(Color(red: 1, green: 0.31, blue: 0))) }),
            // 以下四个模块数据层移植自 GlassForSlabs（GPL-3.0-or-later），图标暂用 SF Symbol 占位。
            GlassAppModule(id: "com.xingin.discover", title: "小红书", subtitle: "让笔记底栏轻盈悬浮",
                           symbol: "book.pages.fill", tint: Color(red: 1, green: 0.15, blue: 0.25),
                           capabilities: ["直板优化/全局版", "需 iOS 27.1+"],
                           makeDestination: { AnyView(XHSModuleView(model: xhs).tint(Color(red: 1, green: 0.15, blue: 0.25))) }),
            GlassAppModule(id: "com.tencent.ww", title: "企业微信", subtitle: "关闭旧外观回退，保留系统玻璃",
                           symbol: "briefcase.fill", tint: Color(red: 0.05, green: 0.45, blue: 0.95),
                           capabilities: ["Solarium 开关", "追加式写入"],
                           makeDestination: { AnyView(WeComModuleView(model: weCom).tint(Color(red: 0.05, green: 0.45, blue: 0.95))) }),
            GlassAppModule(id: "com.dianping.dpscope", title: "大众点评", subtitle: "点亮首页液态玻璃底栏",
                           symbol: "star.fill", tint: Color(red: 1, green: 0.45, blue: 0.05),
                           capabilities: ["Halo 配置", "冻结防写回"],
                           makeDestination: { AnyView(DianpingModuleView(model: dianping).tint(Color(red: 1, green: 0.45, blue: 0.05))) }),
            GlassAppModule(id: "com.google.ios.youtube", title: "YouTube", subtitle: "为播放器组件开启玻璃效果",
                           symbol: "play.rectangle.fill", tint: Color(red: 1, green: 0.05, blue: 0.05),
                           capabilities: ["冷配置实验标志", "clear 风格"],
                           makeDestination: { AnyView(YouTubeModuleView(model: youTube).tint(Color(red: 1, green: 0.05, blue: 0.05))) }),
            GlassAppModule(id: "system.solarium", title: "系统 Solarium", subtitle: "全局强开系统液态玻璃门控",
                           symbol: "apple.logo", tint: Color(red: 0.35, green: 0.55, blue: 0.95),
                           capabilities: ["全局三键", "备份原值", "重启生效"],
                           iconStyle: .symbol, group: .system,
                           makeDestination: { AnyView(SolariumModuleView(model: solarium).tint(Color(red: 0.35, green: 0.55, blue: 0.95))) }),
            GlassAppModule(id: "probe.experiment-keys", title: "全部 App 实验",
                           subtitle: "146 个 App 二级分组，强行写入适配所有软件",
                           symbol: "magnifyingglass", tint: ProbeModuleModel.tint,
                           capabilities: ["二级分组", "强行写入", "热更新方案"],
                           iconStyle: .symbol, group: .experiment,
                           makeDestination: { AnyView(ProbeModuleView().tint(ProbeModuleModel.tint)) })
        ]
    }
}
