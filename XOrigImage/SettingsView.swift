import SwiftUI

struct SettingsView: View {
    @AppStorage("xorig.formatPolicy") private var policyRaw = FormatPolicy.auto.rawValue
    @AppStorage("xorig.autoClipboard") private var autoClipboard = true
    @AppStorage("xorig.showPreview") private var showPreview = true
    @AppStorage("xorig.includeVideos") private var includeVideos = true
    @Environment(\.dismiss) private var dismiss

    private var policy: FormatPolicy { FormatPolicy(rawValue: policyRaw) ?? .auto }

    var body: some View {
        NavigationStack {
            Form {
                Section("原图格式") {
                    Picker("格式策略", selection: $policyRaw) {
                        ForEach(FormatPolicy.allCases) { item in
                            Text(item.rawValue).tag(item.rawValue)
                        }
                    }
                    Text(policy.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("通用") {
                    Toggle("包含视频 / GIF", isOn: $includeVideos)
                    Toggle("自动检测剪贴板", isOn: $autoClipboard)
                    Toggle("显示缩略图预览", isOn: $showPreview)
                    Text("关掉预览可以完全跳过压缩版请求，只拉原始文件。视频封面仍会用缩略图。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("解析通道") {
                    Text("主通道：FxTwitter（api.fxtwitter.com）；失败时自动回退到 X 官方的 syndication 嵌入端点。两者都无需登录、无需 API Key，只能读取公开推文。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("视频直链取接口给出的最高码率 MP4；若主接口只给多码率列表，则按 bitrate 选最高的 mp4。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("如果两个通道都失效，可在浏览器里「拷贝图片地址」，把 pbs.twimg.com/media/… 直链粘进首页。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("合规提示") {
                    Text("请仅保存自己有权保存的内容，尊重原作者版权与平台服务条款，不要用于批量抓取或商业分发。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .buttonStyle(AdaptiveGlassButtonStyle())
                }
            }
        }
    }
}
