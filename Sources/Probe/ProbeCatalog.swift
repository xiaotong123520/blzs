import Foundation

// 实验键探测目录：只收录 research-apps.md 判定为「仅探测模式」的 App。
// 这些 App 没有公开已验证的液态玻璃 / 界面实验键，因此目录里不写任何键名，
// 只写名称、Bundle ID（及来源可信度）和扫描提示；命中与否以真机只读扫描为准。

/// Bundle ID 的来源可信度，照 research-apps.md 的标注原样保留，不自行补猜。
enum ProbeBundleIDSource: String, Sendable {
    /// research-apps.md 标注「公开列表」。
    case publicList
    /// research-apps.md 标注「常识待核」：值来自调研记录但未经真机 / iTunes lookup 核对，
    /// 界面必须明示待核实；定位容器时还会用容器元数据再校验一次标识。
    case commonKnowledgeUnverified
    /// research-apps.md 标注「待核实」：不填猜测值，bundleID 为 nil，核实前不可扫描。
    case unverified

    var label: String {
        switch self {
        case .publicList: return GL("Bundle ID 经 App Store 公开接口核实")
        case .commonKnowledgeUnverified: return GL("Bundle ID 常识待核，未经真机核对")
        case .unverified: return GL("Bundle ID 待核实")
        }
    }
}

/// 探测优先级，照 research-apps.md 的「高优先 / 中高优先」标注；其余为普通。
enum ProbePriority: Int, Sendable, Comparable {
    case normal = 0
    case mediumHigh = 1
    case high = 2

    static func < (lhs: ProbePriority, rhs: ProbePriority) -> Bool { lhs.rawValue < rhs.rawValue }

    var label: String? {
        switch self {
        case .high: return GL("高优先探测")
        case .mediumHigh: return GL("中高优先探测")
        case .normal: return nil
        }
    }
}

struct ProbeApp: Identifiable, Hashable, Sendable {
    /// 目录内唯一，以名称为标识（Bundle ID 可能为 nil，不能用作 id）。
    var id: String { name }
    let name: String
    /// nil 表示 research-apps.md 标注待核实，核实前不扫描、不写入。
    let bundleID: String?
    let bundleIDSource: ProbeBundleIDSource
    let priority: ProbePriority
    /// 同族扫描假设（仅决定先看哪里，不是键名实证），来自 research-apps.md 备注。
    let scanHint: String

    var canProbe: Bool { bundleID != nil }
}

enum ProbeCatalog {
    /// 探测模式的固定声明，列表页与详情页共用，避免文案漂移。
    static var disclaimer: String {
        GL("探测模式：无公开已验证键；可扫描命中，也可用实验模式自写候选键（未保证生效）")
    }

    /// 已适配 App（有公开已验证键的正式模块），也纳入强行写入适配（实验候选键同样可写，备份还原）。
    /// 计数口径：界面总数一律用 allApps.count 动态计算（当前 = 已适配 16 + 仅探测 130 = 146，
    /// 热更新 extraProbeApps 还会再加），不要在文案里写死 130/146。
    static let verifiedApps: [ProbeApp] = [
        ("QQ","com.tencent.mqq"),("哔哩哔哩","tv.danmaku.bilianime"),("bilibili 国际版","com.bilibili.inter"),
        ("TikTok","com.zhiliaoapp.musically"),("Instagram","com.burbn.instagram"),("Facebook","com.facebook.Facebook"),
        ("Messenger","com.facebook.Messenger"),("WeChat","com.tencent.xin"),("X","com.atebits.Tweetie2"),
        ("京东","com.360buy.jdmobile"),("微博","com.sina.weibo"),("淘宝","com.taobao.taobao4iphone"),
        ("小红书","com.xingin.discover"),("企业微信","com.tencent.ww"),("大众点评","com.dianping.dpscope"),
        ("YouTube","com.google.ios.youtube")
    ].map { ProbeApp(name: $0.0, bundleID: $0.1, bundleIDSource: .publicList, priority: .high,
                     scanHint: "已验证正式键见首页模块；此处强行写入实验候选键") }
    static var allApps: [ProbeApp] { verifiedApps + apps + HotUpdateStore.shared.extraProbeApps }
    /// 130 个「仅探测模式」App：前 39 个与 research-apps.md 一致，后 91 个为 2.3.0 新增（Bundle ID 经 iTunes Search API 核实，2026-12-24）。
    static let apps: [ProbeApp] = [
        ProbeApp(name: "抖音", bundleID: "com.ss.iphone.ugc.Aweme", bundleIDSource: .publicList,
                 priority: .high,
                 scanHint: "字节同栈参照 TikTok：先留意 AWEStorage / Libra 类存储（本模式只扫 plist/JSON，未命中不等于不存在）"),
        ProbeApp(name: "拼多多", bundleID: "com.xunmeng.pinduoduo", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "无公开键名，通用关键词扫描"),
        ProbeApp(name: "快手", bundleID: "com.jiangjia.gif", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "无公开键名，通用关键词扫描"),
        ProbeApp(name: "知乎", bundleID: "com.zhihu.ios", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "无公开键名，通用关键词扫描"),
        ProbeApp(name: "网易云音乐", bundleID: "com.netease.cloudmusic", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "已适配 Duo 大屏，可能存在 foldable/glass 配置可扫"),
        ProbeApp(name: "酷狗音乐", bundleID: "com.kugou.kugou1002", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "无玻璃适配实证"),
        ProbeApp(name: "美团", bundleID: "com.meituan.imeituan", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "大众点评（美团系）已验证 Halo 配置，美团主 App 是否同栈未知，仅作扫描假设"),
        ProbeApp(name: "饿了么", bundleID: "me.ele.ios.eleme", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "阿里系，先扫 orange 类配置目录（假设）"),
        ProbeApp(name: "高德地图", bundleID: "com.autonavi.amap", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "已深度适配 Duo 分栏布局，玻璃键未公开"),
        ProbeApp(name: "百度地图", bundleID: "com.baidu.map", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "无玻璃实证"),
        ProbeApp(name: "滴滴", bundleID: "com.xiaojukeji.didi", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "无玻璃实证"),
        ProbeApp(name: "闲鱼", bundleID: "com.taobao.fleamarket", bundleIDSource: .publicList,
                 priority: .high, scanHint: "阿里电商栈，先扫 Documents/orange_storage/（淘宝同族假设）"),
        ProbeApp(name: "豆瓣", bundleID: "com.douban.frodo", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "无玻璃实证"),
        ProbeApp(name: "虎扑", bundleID: "com.hupu.games.pro", bundleIDSource: .publicList,
                 priority: .mediumHigh, scanHint: "有用户帖称 Duo 适配含液态玻璃细节，客户端可能已有玻璃路径与门控配置"),
        ProbeApp(name: "得物", bundleID: "com.siwuai.duapp", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "无玻璃实证"),
        ProbeApp(name: "唯品会", bundleID: "com.vipshop.iphone", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "无玻璃实证"),
        ProbeApp(name: "苏宁易购", bundleID: "SuningEMall", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "无玻璃实证"),
        ProbeApp(name: "携程", bundleID: "ctrip.com", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "无玻璃实证"),
        ProbeApp(name: "飞猪", bundleID: "com.taobao.travel", bundleIDSource: .publicList,
                 priority: .high, scanHint: "阿里系，先扫 orange 类配置（假设）"),
        ProbeApp(name: "去哪儿", bundleID: "com.qunar.iphoneclient8", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "无玻璃实证"),
        ProbeApp(name: "BOSS直聘", bundleID: "com.hpbr.bosszhipin", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "无玻璃实证"),
        ProbeApp(name: "脉脉", bundleID: "com.taou.NeiTui", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "无玻璃实证"),
        ProbeApp(name: "钉钉", bundleID: "com.laiwang.DingTalk", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "阿里系扫描假设；企业级 App 灰度可能走服务端强校验，写入前评估风控"),
        ProbeApp(name: "飞书", bundleID: "com.bytedance.ee.lark", bundleIDSource: .publicList,
                 priority: .high, scanHint: "字节系，先扫 AWEStorage/Libra 类存储（假设）；已深度适配 Duo 分栏"),
        ProbeApp(name: "腾讯会议", bundleID: "com.tencent.meeting", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "腾讯系，先扫 MMKV/UnitedConfig（假设；本模式只扫 plist/JSON）"),
        ProbeApp(name: "WPS", bundleID: "com.kingsoft.www.office.wpsoffice", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "已适配 Duo 大屏布局，玻璃键未公开"),
        ProbeApp(name: "夸克", bundleID: "com.quark.browser", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "阿里/UC 系扫描假设"),
        ProbeApp(name: "UC浏览器", bundleID: "com.ucweb.iphone.lowversion", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "无玻璃实证"),
        ProbeApp(name: "百度", bundleID: "com.baidu.BaiduMobile", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "无玻璃实证"),
        ProbeApp(name: "QQ音乐", bundleID: "com.tencent.QQMusic", bundleIDSource: .publicList,
                 priority: .mediumHigh, scanHint: "腾讯系，先扫 MMKV/UnitedConfig 及偏好 plist（QQ 已验证模式为参照）"),
        ProbeApp(name: "哔哩哔哩漫画", bundleID: "com.bilibili.bilicomic", bundleIDSource: .publicList,
                 priority: .mediumHigh,
                 scanHint: "先查是否存在与主站相同的 Library/Preferences/dd_core_data.plist 及 dd.adaptive_layout.*（同族假设，非实证）"),
        ProbeApp(name: "腾讯视频", bundleID: "com.tencent.live4iphone", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "腾讯系扫描假设；已适配 Duo 全场景，玻璃键未公开"),
        ProbeApp(name: "爱奇艺", bundleID: "com.qiyi.iphone", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "苹果首批 Duo 适配名单内，玻璃键未公开"),
        ProbeApp(name: "优酷", bundleID: "com.youku.YouKu", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "阿里系扫描假设"),
        ProbeApp(name: "芒果TV", bundleID: "com.hunantv.imgotv", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "无玻璃实证"),
        ProbeApp(name: "今日头条", bundleID: "com.ss.iphone.article.News", bundleIDSource: .publicList,
                 priority: .high, scanHint: "字节系，先扫 Library/AWEStorage/（TikTok 已验证存储为参照）"),
        ProbeApp(name: "微博国际版", bundleID: "com.weibo.international", bundleIDSource: .publicList,
                 priority: .high,
                 scanHint: "先查是否同微博主站的 WBAB2*.plist（同族假设，须真机只读核对后才能升级为已验证；键存在不等于有效果）"),
        ProbeApp(name: "微信读书", bundleID: "com.tencent.weread", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "腾讯系扫描假设"),
        ProbeApp(name: "QQ浏览器", bundleID: "com.tencent.mttlite", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "腾讯系扫描假设"),
        ProbeApp(name: "Telegram", bundleID: "ph.telegra.Telegraph", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "Meta 同类参照：先扫偏好 plist 与 Application Support（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "WhatsApp", bundleID: "net.whatsapp.WhatsApp", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "Meta 系参照 Instagram/Facebook 的 mc_overrides 假设（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Signal", bundleID: "org.whispersystems.signal", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Discord", bundleID: "com.hammerandchisel.discord", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Reddit", bundleID: "com.reddit.Reddit", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Snapchat", bundleID: "com.toyopagroup.picaboo", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Threads", bundleID: "com.burbn.barcelona", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "Meta 系参照 Instagram mc_overrides 假设（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "LinkedIn", bundleID: "com.linkedin.LinkedIn", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Pinterest", bundleID: "pinterest", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Twitch", bundleID: "tv.twitch", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Spotify", bundleID: "com.spotify.client", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Netflix", bundleID: "com.netflix.Netflix", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "ChatGPT", bundleID: "com.openai.chat", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Claude", bundleID: "com.anthropic.claude", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Gemini", bundleID: "com.google.gemini", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "Google 系参照 YouTube coldConfig 假设（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "DeepSeek", bundleID: "com.deepseek.chat", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Notion", bundleID: "notion.id", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Slack", bundleID: "com.tinyspeck.chatlyio", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Microsoft Teams", bundleID: "com.microsoft.skype.teams", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Outlook", bundleID: "com.microsoft.Office.Outlook", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Gmail", bundleID: "com.google.Gmail", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "Google 系扫描假设（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Google Maps", bundleID: "com.google.Maps", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "Google 系扫描假设（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Chrome", bundleID: "com.google.chrome.ios", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "Google 系扫描假设（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Firefox", bundleID: "org.mozilla.ios.Firefox", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Edge", bundleID: "com.microsoft.msedge", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "1Password", bundleID: "com.1password.1password", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "GitHub", bundleID: "com.github.stormbreaker.prod", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Zoom", bundleID: "us.zoom.videomeetings", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Airbnb", bundleID: "com.airbnb.app", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Uber", bundleID: "com.ubercab.UberClient", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Booking.com", bundleID: "cn.booking.GuestApp", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "亚马逊购物", bundleID: "com.amazon.AmazonCN", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "eBay", bundleID: "com.ebay.iphone", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Duolingo", bundleID: "com.duolingo.DuolingoMobile", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Kindle", bundleID: "com.amazon.Lassen", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "盒马", bundleID: "com.wdk.hmxs", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "阿里系，先扫 orange 类配置（假设）（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "叮咚买菜", bundleID: "com.mmbang.neighborhood", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "朴朴超市", bundleID: "com.pupumall.customer", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "永辉线上超市", bundleID: "cn.yonghui.hyd", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "大润发优鲜", bundleID: "com.feiniu.FNFresh", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "山姆会员商店", bundleID: "cn.samsclub.iphone", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "宜家", bundleID: "com.ingka.ikea.app.cn.prod", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "海外版疑似官方适配，中国版未核实（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "迪卡侬", bundleID: "com.domyos.connected.china", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "优衣库", bundleID: "com.uniqlo.cn", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "转转", bundleID: "com.wuba.zhuanzhuan", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "58 系扫描假设（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "汽车之家", bundleID: "com.autohome", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "懂车帝", bundleID: "com.ss.ios.auto", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "字节系，先扫 AWEStorage 类存储（假设）（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "哈啰", bundleID: "com.jingyao.EasyBike", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "曹操出行", bundleID: "com.caocao.customer", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "马蜂窝", bundleID: "cn.mafengwo.www", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "途牛旅游", bundleID: "com.tuniu.app", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "同程旅行", bundleID: "com.tongcheng.iphone", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "华住会", bundleID: "com.htinns.iphone", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "亚朵", bundleID: "com.atour.atourlife", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "智行火车票", bundleID: "cn.suanya.zhixingHC", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "航旅纵横", bundleID: "com.travelsky.umetrip", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "飞常准", bundleID: "com.Feeyo.VeryZhunLITE", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "天猫", bundleID: "com.taobao.tmall", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "阿里电商栈，先扫 Documents/orange_storage/（淘宝同族假设）（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "瑞幸咖啡", bundleID: "com.bjlc.luckycoffee", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "喜茶GO", bundleID: "com.heytea.heyteago", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "蜜雪冰城", bundleID: "com.mxbc.mxsa", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "肯德基", bundleID: "com.yum.kfc.brand", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "麦当劳", bundleID: "com.mcdonalds.gma.cn", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "链家", bundleID: "com.exmart.HomeLink", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "贝壳系扫描假设（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "贝壳找房", bundleID: "com.lianjia.beike", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "58同城", bundleID: "com.taofang.iphone", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "智联招聘", bundleID: "cn.com.zhaopin.zhilianzhaopin", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "猎聘", bundleID: "com.lietou.insw-c-ios-iphone", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Keep", bundleID: "com.gotokeep.keep", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "咕咚", bundleID: "com.codoon.gps", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "薄荷健康", bundleID: "com.boohee.food", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "丁香医生", bundleID: "cn.dxy.aspirinpro", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "好大夫在线", bundleID: "com.haodf.newPatient", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "平安好医生", bundleID: "com.pajk.pajkuser", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "京东健康", bundleID: "com.jd.jdhealth", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "京东系参照京东三文件联动假设（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "作业帮", bundleID: "com.baidu.homework", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "百度系扫描假设（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "网易有道词典", bundleID: "youdaoPro", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "网易系扫描假设（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "百词斩", bundleID: "com.chaoui.jiongji100CN", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "得到", bundleID: "com.luojilab.LuoJiFM-IOS", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "喜马拉雅", bundleID: "com.gemd.iting", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "番茄小说", bundleID: "com.dragon.read", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "字节系，先扫 AWEStorage 类存储（假设）；插件型玻璃非配置键（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "七猫小说", bundleID: "com.yueyou.cyreader", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "起点读书", bundleID: "m.qidian.QDReaderAppStore", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "阅文/腾讯系扫描假设（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "QQ阅读", bundleID: "com.tencent.qqreaderiphone", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "腾讯系，先扫 MMKV/UnitedConfig（假设）（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "掌阅", bundleID: "com.zhangyue.zyiReader.iReader", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "腾讯动漫", bundleID: "com.tencent.ied.app.comic", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "腾讯系扫描假设（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "虎牙直播", bundleID: "com.yy.kiwi", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "斗鱼", bundleID: "tv.douyu.live", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "陌陌", bundleID: "com.wemomo.momoappdemo1", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "探探", bundleID: "com.yaymedialabs.putong", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）"),
        ProbeApp(name: "Soul", bundleID: "com.soulapp.cn", bundleIDSource: .publicList,
                 priority: .normal, scanHint: "通用关键词扫描（2.3.0 自写深度探测：字符串化 JSON 下钻 + MMKV/SQLite 原始字节只读扫描；无公开实证键）")
    ]

    /// 二级分组分类（实验适配内再分）：热更新 config 可覆盖 category。
    /// 抽屉只按 categoryOrder 渲染，故远程分类必须先归一化：已知分类（去首尾空白后）
    /// 原样采用，未知分类归入「其他」显示，避免远程新增/写错分类时 App 静默消失；
    /// 空白视为未指定，继续走下方本地分类表。
    static func category(of app: ProbeApp) -> String {
        if let raw = HotUpdateStore.shared.scheme(for: app.bundleID)?.category {
            let c = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !c.isEmpty { return categoryOrder.contains(c) ? c : "其他" }
        }
        let n = app.name
        let table: [(String, [String])] = [
            ("音乐音频", ["网易云","QQ音乐","酷狗","Spotify","喜马拉雅","得到"]),
            ("视频直播", ["抖音","快手","腾讯视频","爱奇艺","优酷","芒果","Netflix","Twitch","虎牙","斗鱼","哔哩哔哩漫画","腾讯动漫"]),
            ("社交聊天", ["Telegram","WhatsApp","Signal","Discord","Reddit","Snapchat","Threads","LinkedIn","Pinterest","微博国际","陌陌","探探","Soul","知乎","豆瓣","虎扑"]),
            ("购物生活", ["拼多多","美团","饿了么","闲鱼","得物","唯品会","苏宁","天猫","亚马逊","eBay","盒马","叮咚","朴朴","永辉","大润发","山姆","宜家","迪卡侬","优衣库","转转","瑞幸","喜茶","蜜雪","肯德基","麦当劳"]),
            ("出行地图", ["高德","百度地图","滴滴","携程","飞猪","去哪儿","Google Maps","Uber","Airbnb","Booking","马蜂窝","途牛","同程","华住","亚朵","智行","航旅","飞常准","哈啰","曹操","汽车之家","懂车帝"]),
            ("办公工具", ["钉钉","飞书","腾讯会议","WPS","夸克","UC","百度","QQ浏览器","Chrome","Firefox","Edge","1Password","GitHub","Zoom","Notion","Slack","Teams","Outlook","Gmail","有道"]),
            ("AI", ["ChatGPT","Claude","Gemini","DeepSeek"]),
            ("阅读教育", ["微信读书","Kindle","Duolingo","作业帮","百词斩","番茄小说","七猫","起点","QQ阅读","掌阅"]),
            ("求职房产", ["BOSS","脉脉","链家","贝壳","58同城","智联","猎聘"]),
            ("健康运动", ["Keep","咕咚","薄荷","丁香","好大夫","平安好医生","京东健康"]),
        ]
        for (cat, keys) in table where keys.contains(where: { n.contains($0) }) { return cat }
        return "其他"
    }
    static let categoryOrder = ["音乐音频","视频直播","社交聊天","购物生活","出行地图","办公工具","AI","阅读教育","求职房产","健康运动","其他"]

    static var probeableCount: Int { apps.filter(\.canProbe).count }
    static var unverifiedCount: Int { apps.filter { $0.bundleID == nil }.count }
}
