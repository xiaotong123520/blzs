import SwiftUI

// 详情页图标：仓库里只有 imageset 空壳、PNG 未入库，Image(name) 显示蓝色占位。
// 改为按 Bundle ID 在线拉真实图标（热更新 config iconURLs 优先），包内 asset 仅作离线回退。
struct NativeAppIcon: View {
    let name: String
    var size: CGFloat = 62
    static let bundleByAsset: [String: String] = [
        "QQNativeIcon": "com.tencent.mqq",
        "BiliNativeIcon": "tv.danmaku.bilianime",
        "BiliIntlNativeIcon": "com.bilibili.inter",
        "TikTokNativeIcon": "com.zhiliaoapp.musically",
        "InstagramNativeIcon": "com.burbn.instagram",
        "FacebookNativeIcon": "com.facebook.Facebook",
        "WeChatNativeIcon": "com.tencent.xin",
        "JDNativeIcon": "com.360buy.jdmobile",
        "WeiboNativeIcon": "com.sina.weibo",
        "TaobaoNativeIcon": "com.taobao.taobao4iphone",
    ]
    var body: some View {
        RemoteAppIcon(bundleID: Self.bundleByAsset[name], size: size,
                      placeholderSymbol: "app.fill", tint: .secondary, fallbackAsset: name)
    }
}
