import UIKit
import UniformTypeIdentifiers

/// 可选的分享扩展：在 X App 里点「分享 → 用 X 原图下载打开」，
/// 会把链接通过 xorig://save?url=... 交给主 App 直接开始解析。
///
/// 注意：这个文件不参与主 target 编译。按 README 的步骤在 Xcode 里
/// 新建一个 Share Extension target 后，把它加进那个 target 即可。
final class ShareViewController: UIViewController {

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        handleInput()
    }

    private func handleInput() {
        guard let item = extensionContext?.inputItems.first as? NSExtensionItem,
              let provider = item.attachments?.first else {
            close()
            return
        }

        let urlType = UTType.url.identifier
        if provider.hasItemConformingToTypeIdentifier(urlType) {
            provider.loadItem(forTypeIdentifier: urlType, options: nil) { [weak self] item, _ in
                DispatchQueue.main.async {
                    if let url = item as? URL {
                        self?.launch(url.absoluteString)
                    } else if let text = item as? String {
                        self?.launch(text)
                    } else {
                        self?.close()
                    }
                }
            }
            return
        }

        let textType = UTType.plainText.identifier
        if provider.hasItemConformingToTypeIdentifier(textType) {
            provider.loadItem(forTypeIdentifier: textType, options: nil) { [weak self] item, _ in
                DispatchQueue.main.async {
                    if let text = item as? String {
                        self?.launch(text)
                    } else {
                        self?.close()
                    }
                }
            }
            return
        }

        close()
    }

    private func launch(_ value: String) {
        guard var comps = URLComponents(string: "xorig://save") else { close(); return }
        comps.queryItems = [URLQueryItem(name: "url", value: value)]
        if let url = comps.url {
            extensionContext?.open(url, completionHandler: nil)
        }
        close()
    }

    private func close() {
        extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
    }
}
