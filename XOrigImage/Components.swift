import SwiftUI
import UIKit

// MARK: - 输入框（原生键盘工具栏，完成按钮靠右上角）

struct AccessoryTextEditor: UIViewRepresentable {
    @Binding var text: String
    @Binding var focused: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.delegate = context.coordinator
        tv.font = UIFont.preferredFont(forTextStyle: .body)
        tv.adjustsFontForContentSizeCategory = true
        tv.backgroundColor = .clear
        tv.textColor = .label
        tv.textContainerInset = .zero
        tv.textContainer.lineFragmentPadding = 0
        tv.autocorrectionType = .no
        tv.autocapitalizationType = .none
        tv.text = text

        let toolbar = UIToolbar(frame: CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 44))
        toolbar.autoresizingMask = [.flexibleWidth]
        let space = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        let done = UIBarButtonItem(title: "完成", style: .plain, target: context.coordinator,
                                   action: #selector(Coordinator.doneTapped))
        done.tintColor = .systemBlue
        toolbar.items = [space, done]
        toolbar.sizeToFit()
        tv.inputAccessoryView = toolbar
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        if tv.text != text { tv.text = text }
        if focused != tv.isFirstResponder {
            if focused { tv.becomeFirstResponder() } else { tv.resignFirstResponder() }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: AccessoryTextEditor
        init(_ parent: AccessoryTextEditor) { self.parent = parent }

        func textViewDidChange(_ tv: UITextView) { parent.text = tv.text }
        func textViewDidBeginEditing(_ tv: UITextView) { parent.focused = true }
        func textViewDidEndEditing(_ tv: UITextView) { parent.focused = false }

        @objc func doneTapped() { parent.focused = false }
    }
}

// MARK: - 媒体卡片（图片 / 视频 / GIF 共用）

struct MediaCard: View {
    let item: MediaItem
    let showPreview: Bool
    let onSave: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                preview
                    .frame(maxWidth: .infinity, minHeight: 140, maxHeight: 140)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay {
                        if item.kind.isVideo {
                            Image(systemName: "play.circle.fill")
                                .font(.largeTitle)
                                .foregroundStyle(.white)
                                .shadow(radius: 3)
                        }
                    }

                Text(item.kind.badge)
                    .font(.caption2.bold())
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .padding(6)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(item.dimensionText)
                    if let d = item.durationText { Text(d) }
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if let bytes = item.byteCount {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Text(item.media?.id ?? item.id)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            statusView

            Button(action: onSave) {
                HStack(spacing: 5) {
                    Image(systemName: item.phase.isDone ? "checkmark.circle.fill" : "arrow.down.circle")
                    Text(item.phase.isDone ? "已保存" : buttonTitle)
                }
                .font(.caption)
                .frame(maxWidth: .infinity)
            }
            .adaptiveGlassButton()
            .disabled(item.phase.isDone || isBusy)
        }
        .padding(9)
        .glassCard(cornerRadius: 14)
    }

    private var buttonTitle: String {
        if case .failed = item.phase { return "重试" }
        return item.kind.saveTitle
    }

    private var isBusy: Bool {
        switch item.phase {
        case .downloading, .saving: return true
        default: return false
        }
    }

    private var previewURL: URL? {
        if item.kind == .photo {
            return item.media.flatMap { TwimgURL.previewURL(for: $0) }
        }
        return item.thumbnailURL
    }

    @ViewBuilder
    private var preview: some View {
        if showPreview, let url = previewURL {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                case .failure:
                    placeholder(systemName: "photo.badge.exclamationmark")
                default:
                    ZStack {
                        Color.secondary.opacity(0.1)
                        ProgressView()
                    }
                }
            }
        } else {
            placeholder(systemName: item.kind.isVideo ? "play.rectangle" : "photo")
        }
    }

    private func placeholder(systemName: String) -> some View {
        ZStack {
            Color.secondary.opacity(0.1)
            Image(systemName: systemName)
                .font(.title2)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var statusView: some View {
        switch item.phase {
        case .idle:
            EmptyView()
        case .downloading(let progress):
            ProgressView(value: progress)
                .tint(.blue)
        case .saving:
            HStack(spacing: 6) {
                ProgressView().scaleEffect(0.7)
                Text("写入相册…").font(.caption2).foregroundStyle(.secondary)
            }
        case .done:
            Label("原始文件已写入相册", systemImage: "checkmark.circle.fill")
                .font(.caption2)
                .foregroundStyle(.green)
        case .failed(let message):
            Text(message)
                .font(.caption2)
                .foregroundStyle(.red)
                .lineLimit(2)
        }
    }
}

// MARK: - 错误 / 提示条

struct BannerView: View {
    let text: String
    let isError: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .foregroundStyle(isError ? .red : .blue)
            Text(text)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .glassCard(cornerRadius: 10)
        .tint(isError ? .red : .blue)
    }
}

// MARK: - 使用说明

struct HelpSection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("怎么用").font(.headline)

            VStack(alignment: .leading, spacing: 9) {
                Label("在 X 里点「分享 → 复制链接」，回到本 App 点粘贴", systemImage: "1.circle.fill")
                Label("也可从分享菜单选 XOrigShare，或用 pbs.twimg.com 直链", systemImage: "2.circle.fill")
                Label("点「解析」，再点「全部保存」写入相册", systemImage: "3.circle.fill")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)

            Divider()

            Text("原理").font(.headline)
            Text("图片：X 默认给的是长边约 1200px 的展示副本。把 CDN 地址的 name 参数改成 orig，才返回上传时的原始文件：")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Text("pbs.twimg.com/media/ID.jpg?name=orig")
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 8))

            Text("视频 / GIF：从解析接口拿最高码率的 MP4 直链（video.twimg.com），X 的动图本身就是无声 MP4。")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Text("图片与视频都直接把原始字节写进相册，不经过 UIImage 重编码，因此不会二次压缩。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .glassCard(cornerRadius: 14)
    }
}

// MARK: - Liquid Glass 适配（iOS 26+ 原生材质，旧系统保留 material 兜底）

struct GlassCardModifier: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            content.background(.regularMaterial,
                               in: RoundedRectangle(cornerRadius: cornerRadius))
        }
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 12) -> some View {
        modifier(GlassCardModifier(cornerRadius: cornerRadius))
    }
}

/// 直接给现有 Button 设置样式，不重建 Button（重建会造成双层玻璃重影）。
struct AdaptiveGlassButtonModifier: ViewModifier {
    var prominent = false

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if prominent {
                content.buttonStyle(.glassProminent)
            } else {
                content.buttonStyle(.glass)
            }
        } else {
            if prominent {
                content.buttonStyle(.borderedProminent)
            } else {
                content.buttonStyle(.bordered)
            }
        }
    }
}

extension View {
    func adaptiveGlassButton(prominent: Bool = false) -> some View {
        modifier(AdaptiveGlassButtonModifier(prominent: prominent))
    }
}

/// 把多个玻璃元素放进同一个容器，让它们正确融合、形变。
struct AdaptiveGlassContainer<Content: View>: View {
    let spacing: CGFloat
    let content: Content

    init(spacing: CGFloat = 12, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

// MARK: - 系统分享面板

struct ShareSheet: UIViewControllerRepresentable {
    let items: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items as [Any], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
