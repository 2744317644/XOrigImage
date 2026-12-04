# X 原图下载 · SwiftUI iOS App

把 X（Twitter）推文里的**原始尺寸图片和最高码率视频/动图**保存到 iOS 相册。图片走 `name=orig`，视频直接落盘 MP4，全程不经过 `UIImage` 重编码。

不需要登录 X、不需要 API Key、不需要开发者账号；**不依赖任何第三方库**。

> **这是一个完整、可直接使用的项目包**：含 Xcode 工程（主 App + 分享扩展两个 target）、全部 Swift 源码、GitHub Actions workflow、本地一键构建脚本、两个 Info.plist 与 shared scheme，以及已经初始化好的 `git` 仓库（`main` 分支，一条初始提交）。解压即可打开、构建或推送，不需要再补任何文件。

---

## 一、它能做什么

| 功能 | 说明 |
| --- | --- |
| 粘贴推文链接 | 解析出全部媒体（最多 4 张图 / 视频），支持 x.com、twitter.com、fxtwitter.com 等 |
| 粘贴图片直链 | 直接粘贴 `pbs.twimg.com/media/…`，一次可粘多条 |
| 分享扩展 | **已内置 `XOrigShare` target**：在 X App 里分享 → 选它 → 主 App 自动开始解析 |
| 自动检测剪贴板 | 回到 App 时提示「检测到链接」，点一下即解析（可关） |
| 拉原图 | 把 CDN 的 `name=` 改成 `orig`，逐个候选地址重试 |
| 视频 / GIF | 取接口给出的最高码率 MP4；X 的动图本身就是无声 MP4 |
| 不二次压缩 | 图片写原始 `Data`、视频写磁盘 `fileURL`，都不重编码 |
| 显示真实信息 | ImageIO 读实际像素尺寸；视频显示分辨率、时长、文件大小 |
| 导出为文件 | 系统分享面板，可存进「文件」App / AirDrop |
| 并发控制 | 最多 3 项同时下载，避免 4 张 4K 图加视频打满内存 |
| URL Scheme | `xorig://save?url=<编码后的链接>`，供快捷指令调用 |

---

## 二、核心原理

### 1. 图片：为什么默认存下来是糊的

X 把每张上传的图在 CDN 上存成多档，默认给的是长边约 **1200px** 的展示副本：

```
https://pbs.twimg.com/media/HQ6x8ZEXMAADRwv.jpg?format=jpg&name=large
```

把 `name` 改成 `orig` 才返回上传时的原始文件：

```
https://pbs.twimg.com/media/HQ6x8ZEXMAADRwv.jpg?name=orig
```

实测对比（2025 年公开样本）：默认 1200×675 → `name=orig` 后 1920×1080；也有 4129px 宽的原图被压到 1200px 的案例。

> **坑 1**：`?format=jpg&name=orig` 里的 `format` 必须匹配原图格式，否则可能拿不到文件。所以本项目首选**不带 format** 的 `.jpg?name=orig` / `.png?name=orig`，带 format 的作为第二候选，最后还有 `name=large` 兜底。

### 2. 怎么从一条推文链接拿到所有媒体

官方 API v2 要付费加 OAuth。本项目用两条免鉴权通道：

| 通道 | 端点 | 说明 |
| --- | --- | --- |
| 主 | `https://api.fxtwitter.com/status/{推文ID}` | `tweet.media.photos[]` 已带 `?name=orig` 和真实宽高；`tweet.media.videos[]` 给最高码率 mp4 |
| 备 | `https://cdn.syndication.twimg.com/tweet-result?id={ID}&lang=en&token=…` | X 官方嵌入推文用的公开端点，主通道故障时兜底 |

视频字段在不同通道/版本里不统一，解析器做了宽松兜底：直链依次尝试 `url` → `video_url` → `variants[]` → `video_info.variants[]`（按 bitrate 选最高 mp4），封面依次尝试 `thumbnail_url` / `thumbnail` / `media_url_https`。用 `JSONSerialization` 手写取字段而不是严格 Codable，避免非官方接口悄悄改一个字段就整体解析失败。

> **坑 2（实测）**：`api.fxtwitter.com/NASA/status/123/photo/1?s=20` 返回 404。必须先抽出纯数字 ID 再重新拼 `/status/{ID}`，不能把整条路径换域名。见 `TweetResolver.extractStatusID(from:)`。

### 3. 怎么保证「非压缩」不被破坏

很多下载器调用 `UIImageWriteToSavedPhotosAlbum`，系统会把图片重新编码一次，画质又损失一层。本项目：

```swift
// 图片：原始字节
request.addResource(with: .photo, data: data, options: options)
// 视频：磁盘文件，不读进内存、不转码
request.addResource(with: .video, fileURL: fileURL, options: options)
```

只需要 `NSPhotoLibraryAddUsageDescription`（仅添加、不读取相册），隐私面最小。

---

## 三、跑起来

### 方式 A：Xcode 图形界面

1. 用 **Xcode 27** 打开 `XOrigImage.xcodeproj`（Liquid Glass 需要 Xcode 26+ / iOS 26+；旧系统会自动回退到 material 样式）。
2. 两个 target 都要改 Bundle ID 并选同一个 Team：
   - `XOrigImage`：`com.example.XOrigImage`
   - `XOrigShare`：`com.example.XOrigImage.ShareExtension`
3. 选 **iOS 17.0+** 真机或模拟器，`⌘R`。分享扩展会随主 App 一起构建并嵌入。
4. 首次保存时允许「添加照片」权限。

系统框架：`SwiftUI`、`Foundation`、`Photos`、`ImageIO`、`UniformTypeIdentifiers`、`UIKit`。

### 方式 B：命令行一键构建（推荐先跑这个）

在项目根目录执行：

```bash
./scripts/build.sh             # iOS Simulator 免签名构建，最快验证能否编译
./scripts/build.sh --device    # 真机构建（需先改 Bundle ID 并选 Team）
./scripts/build.sh --open      # 直接用 Xcode 打开工程
```

脚本会先跑 `validate_project.py`，再执行与 GitHub Actions **完全相同**的 `xcodebuild … CODE_SIGNING_ALLOWED=NO clean build`；日志写到 `build/build.log`，产物在 `build/Build/Products/Debug-iphonesimulator/XOrigImage.app`。免签名的模拟器构建**不需要改 Bundle ID，也不需要开发者账号**。

只想验证工程结构（不需要 macOS）：

```bash
python3 scripts/validate_project.py
```

---

## 四、使用方法

**最常用流程**

1. 在 X App 里：分享 → **复制链接**（或直接选 `XOrigShare`）。
2. 打开本 App（自动提示剪贴板链接，或点「粘贴」）。
3. 点「解析」→ 媒体网格，图片标 `ORIG`、视频标 `VIDEO`、动图标 `GIF`。
4. 点「全部保存」，卡片显示实际像素尺寸、时长、文件大小。
5. 想存到「文件」App 而不是相册，点「导出为文件 / 分享原始文件」。

**如果解析接口挂了**

在 Safari 打开推文 → 长按图片 → 「拷贝图片地址」，把 `https://pbs.twimg.com/media/…` 直链粘进来。这条路径不依赖任何第三方接口。

**设置项**：图片格式策略（自动/JPEG/PNG）、是否包含视频与 GIF、自动检测剪贴板、是否显示缩略图预览（关掉后只拉原始文件）。

---

## 五、目录结构

```
XOrigImage/
├── .github/workflows/ios-build.yml       GitHub Actions：macOS runner 上的 xcodebuild
├── scripts/
│   ├── build.sh                          本地一键构建（macOS）
│   └── validate_project.py               工程预检（pbxproj / plist / scheme 一致性）
├── XOrigImage.xcodeproj/
│   ├── project.pbxproj                   两个 target + Embed App Extensions + shared scheme
│   └── xcshareddata/xcschemes/XOrigImage.xcscheme
├── XOrigImage/                           主 App target
│   ├── Assets.xcassets/                  AppIcon（X 标志，1024×1024）
│   ├── XOrigImageApp.swift               @main 入口
│   ├── ContentView.swift                 主界面、输入区、结果区、onOpenURL
│   ├── Components.swift                  MediaCard / 提示条 / 帮助 / 分享面板
│   ├── SettingsView.swift                格式策略、视频开关、剪贴板、预览
│   ├── MainViewModel.swift               解析、并发保存、导出分享
│   ├── Models.swift                      统一媒体模型与错误定义
│   ├── TwimgURL.swift                    ★ 原图 URL 规范化（核心）
│   ├── TweetResolver.swift                ★ 推文 ID 提取 + 双通道图片/视频解析
│   ├── ImageDownloader.swift             ★ 图片字节下载、候选重试、尺寸读取
│   ├── VideoDownloader.swift             ★ 视频流式下载、落盘 mp4
│   ├── PhotoLibrarySaver.swift           ★ 原始字节 / 视频文件写入相册
│   └── Info.plist                        URL Scheme + 相册权限
└── ShareExtension/                       分享扩展 target（已加入工程，非可选）
    ├── ShareViewController.swift
    └── Info.plist
```

---

## 六、分享扩展与快捷指令

`XOrigShare` 已经是工程里的第二个 target（`com.apple.product-type.app-extension`），配好了 `PBXCopyFilesBuildPhase`（`dstSubfolderSpec = 13`）和 target dependency，**不需要再手动新建 target**。它通过 `xorig://save?url=…` 把链接交给主 App，主 App 在 `ContentView.onOpenURL` 里接收并直接开始解析。

不想用扩展的话，也可以建一个「接收 URL → URL 编码 → 打开 URL」的快捷指令：

```
xorig://save?url=<URL 编码后的推文链接>
```

---

## 七、用 GitHub 构建

仓库里已经放好 `.github/workflows/ios-build.yml`：

- **触发**：push / PR 到 `main`，或手动 `workflow_dispatch`
- **Runner**：`xcode-27`（macOS 27 / Xcode 27，仅 Apple Silicon）
- **第一步**：`python3 scripts/validate_project.py`（不依赖 Xcode，先验证工程结构）
- **第二步**：`xcodebuild -scheme XOrigImage -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO clean build`，同时构建主 App 和分享扩展
- **失败时**：上传 `build.log` 与 `.xcactivitylog` 作为 artifact

**包内已包含 `.git`**（`main` 分支、一条初始提交、20+ 文件），解压后可直接推送，推送即触发第一次构建：

```bash
cd XOrigImage
gh auth login                              # 或配置 GITHUB_TOKEN
gh repo create XOrigImage --public --source=. --push
gh run list                                 # 查看构建
gh run watch                                # 跟随日志
```

或者先在网页上建空仓库，再：

```bash
git remote add origin https://github.com/<你的用户名>/XOrigImage.git
git push -u origin main
```

> 想完全从零开始的话，删掉 `.git` 目录再 `git init -b main` 即可，工程本身不依赖 git 历史。

> **构建验证**：仓库已推送到 `https://github.com/2744317644/XOrigImage`，GitHub Actions（`iOS Build`）在 `xcode-27` runner（macOS 27 / Xcode 27.1，Apple Silicon）上跑通 `xcodebuild`，主 App 与分享扩展均构建成功（`** BUILD SUCCEEDED **`）。工程已接入 1024×1024 X 图标，并在 iOS 26+ 使用原生 Liquid Glass（`.glassEffect()` / 玻璃按钮），旧系统回退到 material。此前两条 Swift 6 并发警告已修复。

### 未签名 Release 包

`.github/workflows/release-unsigned.yml` 支持手动触发或打 `v*` tag，用 Release 配置做免签名构建，产出两个 artifact：

- `XOrigImage-unsigned.ipa`：`Payload/XOrigImage.app`，内含 `PlugIns/XOrigShare.appex`（分享扩展）
- `XOrigImage-unsigned-simulator.app.zip`：模拟器版 `.app`

```bash
gh workflow run release-unsigned.yml
gh run download <run-id>
```

IPA **未签名**，不能直接安装到真机；如需真机使用，需先改 Bundle ID 并用自己的证书重签名。

---

## 八、验证记录

**接口实测（2026-11-14 / 2026-12-03）**

| 请求 | 结果 |
| --- | --- |
| `api.fxtwitter.com/NASA/status/2093806790651592877` | 200，`photos[0].url = …/HQ6x8ZEXMAADRwv.jpg?name=orig`，标注 1515×2048 |
| `api.fxtwitter.com/status/{ID}` | 200（纯 ID 形式有效，代码采用这个） |
| `api.fxtwitter.com/{ID}` | 302（不能省 `/status/`） |
| `api.fxtwitter.com/NASA/status/…/photo/1?s=20` | 404（必须先抽 ID） |
| `cdn.syndication.twimg.com`、`pbs.twimg.com`、`video.twimg.com` | 沙箱网络到 `*.twimg.com` 不通，真机可用；备用通道按 best-effort 处理 |

**代码验证（2026-12-03 / 12-04）**

- 下载了官方 **Swift 6.0.3** 工具链，对全部 12 个 `.swift` 文件跑 `swiftc -parse`：**全部通过**（语法层面）。
- `scripts/validate_project.py`：pbxproj UUID 引用、两个 target、Embed 阶段、dependency、plist、shared scheme 一致性校验，**10 项全绿**。
- 两个 `Info.plist` 用 `plistlib` 解析通过，`xcscheme` 用 XML 解析通过，workflow YAML 解析通过。
- `scripts/build.sh` 通过 `bash -n` 语法检查；**打包后重新解压复验**：预检通过、`git log` 可读、脚本可执行权限保留。

> 受限于 Linux 缺少 iOS SDK，**完整的类型检查 / 编译 / 链接只能由 macOS 上的 `xcodebuild` 完成**，也就是 `scripts/build.sh` 或 GitHub Actions 那一步。语法和工程结构已先验过一遍。

> 视频部分：FxTwitter / syndication 的视频字段名依据公开文档与多来源交叉验证实现，并做了多字段名兜底；沙箱里没能拿到一条真实的公开视频推文做端到端下载实测。若你的网络能访问 `video.twimg.com`，在真机上跑一次即可确认。

---

## 九、限制与合规

- **只支持公开推文**。受保护账号、已删除推文、登录可见内容都拿不到。
- 两个解析端点都是**非官方公开接口，没有 SLA**，可能变更或限流。请只做个人低频使用，不要高频轮询；图片直链通道是永久可用的兜底。
- 视频直链可能带时效性参数，过期后需重新解析推文。
- 请仅保存自己有权保存的内容，尊重原作者版权与平台服务条款，勿用于批量抓取或商业分发。
- 若计划上架 App Store，需评估平台条款与审核指南（此类下载工具常被要求说明用途、去除批量下载能力）。

---

## 十、参考

- [How to Download Pictures from Twitter at Full Quality](https://twitterapi.io/blog/download-pictures-from-twitter)
- [How to Get Image URLs from X Tweets via API in 2026](https://www.twitterapis.com/blogs/get-image-urls-from-x-tweets-api)
- [Fetch Twitter Origin Image（format / name 参数说明）](https://gist.github.com/Colerar/80da426728e38a907cc811ac821bf307)
- [X/Twitter Content Extraction — FxTwitter API 字段](https://github.com/broomva/skills/blob/main/skills/publishing/content-creation/references/x-content-extraction.md)
- [The X.com embed disaster（syndication 端点逆向）](https://samwize.com/2025/08/10/the-x-com-embed-disaster-still-broken-but-we-have-a-reverse-engineered-solution)
- [FixTweet / FxTwitter](https://github.com/FixTweet/FixTweet)
