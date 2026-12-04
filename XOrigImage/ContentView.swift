import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var vm = MainViewModel()
    @AppStorage("xorig.formatPolicy") private var policyRaw = FormatPolicy.auto.rawValue
    @AppStorage("xorig.autoClipboard") private var autoClipboard = true
    @AppStorage("xorig.showPreview") private var showPreview = true
    @AppStorage("xorig.includeVideos") private var includeVideos = true
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingSettings = false
    @FocusState private var inputFocused: Bool

    private var policy: FormatPolicy { FormatPolicy(rawValue: policyRaw) ?? .auto }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    inputSection

                    if let candidate = vm.clipboardCandidate {
                        clipboardChip(candidate)
                    }
                    if let error = vm.errorMessage {
                        BannerView(text: error, isError: true)
                    }
                    if let note = vm.notice {
                        BannerView(text: note, isError: false)
                    }
                    if let post = vm.post {
                        postHeader(post)
                    }
                    if !vm.items.isEmpty {
                        mediaGrid
                        actionBar
                    }
                    if vm.post == nil {
                        HelpSection()
                    }
                }
                .padding()
                .contentShape(Rectangle())
                .onTapGesture { inputFocused = false }
            }
            .navigationTitle("X 原图下载")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView()
            }
            .sheet(isPresented: $vm.showingShare) {
                ShareSheet(items: vm.exportURLs)
            }
            .onAppear {
                vm.formatPolicy = policy
                vm.includeVideos = includeVideos
                if autoClipboard { vm.checkClipboard() }
            }
            .onChange(of: policyRaw) { _, _ in
                vm.formatPolicy = policy
            }
            .onChange(of: includeVideos) { _, _ in
                vm.includeVideos = includeVideos
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active, autoClipboard { vm.checkClipboard() }
            }
            // 分享扩展 / 快捷指令入口：xorig://save?url=<编码后的链接>
            .onOpenURL { url in
                guard url.scheme == "xorig",
                      let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
                      let raw = comps.queryItems?.first(where: { $0.name == "url" })?.value else { return }
                let value = raw.removingPercentEncoding ?? raw
                inputFocused = false
                vm.input = value
                Task { await vm.resolve(text: value) }
            }
        }
    }

    // MARK: - 输入区

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("推文链接 / 图片直链").font(.headline)
            ZStack(alignment: .topLeading) {
                TextEditor(text: $vm.input)
                    .frame(minHeight: 78)
                    .padding(8)
                    .background(Color.secondary.opacity(0.07))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($inputFocused)
                    .toolbar {
                        ToolbarItem(placement: .keyboard) {
                            HStack {
                                Spacer()
                                Button("完成") { inputFocused = false }
                            }
                        }
                    }
                if vm.input.isEmpty {
                    Text("https://x.com/user/status/1234567890…")
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 16)
                        .allowsHitTesting(false)
                }
            }

            HStack(spacing: 9) {
                Button {
                    if let s = UIPasteboard.general.string {
                        vm.input = s.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                } label: {
                    Label("粘贴", systemImage: "doc.on.clipboard")
                }
                .adaptiveGlassButton()

                if !vm.input.isEmpty {
                    Button {
                        vm.input = ""
                    } label: {
                        Label("清空", systemImage: "xmark")
                    }
                    .adaptiveGlassButton()
                }

                Spacer()

                Button {
                    inputFocused = false
                    Task { await vm.resolve() }
                } label: {
                    if vm.isResolving {
                        ProgressView().scaleEffect(0.8)
                    } else {
                        Text("解析").bold()
                    }
                }
                .adaptiveGlassButton(prominent: true)
                .disabled(vm.isResolving || vm.input.isEmpty)
            }
        }
    }

    private func clipboardChip(_ value: String) -> some View {
        Button {
            inputFocused = false
            vm.input = value
            Task { await vm.resolve(text: value) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "doc.on.clipboard.fill")
                Text("检测到剪贴板链接：\(value)")
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Image(systemName: "chevron.right")
            }
            .font(.subheadline)
            .padding(12)
            .glassCard(cornerRadius: 10)
        }
        .buttonStyle(.plain)
        .tint(.blue)
    }

    // MARK: - 结果区

    private func postHeader(_ post: ResolvedPost) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let name = post.authorName {
                    Text(name).font(.subheadline.bold())
                }
                if let handle = post.authorHandle {
                    Text("@\(handle)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(vm.items.count) 项 · \(post.source)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let text = post.text, !text.isEmpty {
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 12)
    }

    private var mediaGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 12)], spacing: 12) {
            ForEach(vm.items) { item in
                MediaCard(item: item, showPreview: showPreview) {
                    Task { await vm.saveOne(id: item.id) }
                }
            }
        }
    }

    private var actionBar: some View {
        AdaptiveGlassContainer(spacing: 10) {
            VStack(spacing: 10) {
                Button {
                    Task { await vm.saveAll() }
                } label: {
                    HStack(spacing: 8) {
                        if vm.isSavingAll { ProgressView().tint(.white) }
                        Text(vm.isSavingAll
                             ? "正在保存 \(vm.doneCount)/\(vm.items.count)…"
                             : "全部保存 (\(vm.items.count))")
                            .bold()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                }
                .adaptiveGlassButton(prominent: true)
                .disabled(vm.isSavingAll || vm.doneCount == vm.items.count)

                Button {
                    Task { await vm.prepareShare() }
                } label: {
                    Label("导出为文件 / 分享原始文件", systemImage: "square.and.arrow.up")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity)
                }
                .adaptiveGlassButton()
            }
        }
    }
}
