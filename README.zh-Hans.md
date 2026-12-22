<p align="center">
  <img src="docs/images/banner.png" alt="EhShoko：快速、原生的 iPhone 与 iPad 画廊阅读器" width="100%">
</p>

<p align="center">
  <a href="https://github.com/aalberrty/EhShoko/releases/latest"><img src="https://img.shields.io/github/v/release/aalberrty/EhShoko?label=release&color=e24b30" alt="最新版本"></a>
  <img src="https://img.shields.io/badge/iOS%20%7C%20iPadOS-18%2B-1b1a26" alt="iOS 与 iPadOS 18 或更高版本">
  <img src="https://img.shields.io/badge/Swift-6-f05138" alt="Swift 6">
  <a href="https://github.com/aalberrty/EhShoko/actions/workflows/test.yml"><img src="https://github.com/aalberrty/EhShoko/actions/workflows/test.yml/badge.svg?branch=main" alt="测试状态"></a>
</p>

<p align="center"><a href="README.md">English</a> · <b>简体中文</b></p>

EhShoko 是一款非官方的 E-Hentai 画廊浏览与阅读 App，支持 iPhone 和 iPad。它用 SwiftUI 从零写成，为 iOS 26 和液态玻璃设计，在 iOS 18 上也保持原生外观。速度优先：列表顺滑，阅读器即点即开，主线程上不做重活。

> [!IMPORTANT]
> 内容来自第三方网站，仅限成年人浏览。EhShoko 与该网站没有任何隶属关系。

## 一个 App，三种设计

可以整套选用，也可以逐页混搭：底栏、首页、列表、画廊页、阅读器、搜索、书库和配色都能单独选。

<p align="center"><img src="docs/images/designs.png" alt="Shelf、Wall、Ledger 三种设计的首页" width="100%"></p>

| Shelf | Wall | Ledger |
|---|---|---|
| 标签栏加详细列表，正在看的画廊永远一点就到。 | 封面就是界面。双指缩放调整密度，其余操作都在拇指下的一条栏里。 | 把列表、收藏夹和已存搜索排成索引，行距紧凑、文字优先。 |

## 用中文看

在**设备本地**把日文页面翻译成简体中文：找到文字、识别、翻译，再嵌回气泡里。

<p align="center"><img src="docs/images/translation.png" alt="日文原页、对比、简体中文译页" width="100%"></p>

- 不经过服务器：模型下载好之后（约 1.1 GB）可离线使用。
- 在 iPhone 14 Pro Max 上每页约一秒。
- 拖动分隔线即可对比原文与译文（Wall 和 Ledger）。
- 需要 A13 或更新的芯片，启用前 App 会先检测你的设备。

## 其他功能

<p align="center"><img src="docs/images/galleries.png" alt="Shelf、Wall、Ledger 三种设计的画廊页" width="100%"></p>

- **浏览**：首页、热门、关注、排行榜和历史记录。
- **搜索**：标签联想、筛选，以及可保存的快速搜索。
- **收藏**：对应网站的十个收藏夹，显示你自己起的名字。
- **阅读**：从左到右、从右到左或整条竖向滚动；横屏双页、自动翻页；下次从上次停下的地方继续。
- **画廊**：评分、评论、标签、归档和种子。
- **ExHentai**：只要你的账号能进，就会自动使用。
- **隐私**：App 锁，以及 App 切换器模糊。
- **共享菜单**：在 Safari 里把画廊链接直接用 EhShoko 打开。
- **六种语言**：英文、日文、简体中文，以及繁体中文（通用、香港、台湾）。

## 安装

EhShoko 不在 App Store 上架。请在 [Releases](https://github.com/aalberrty/EhShoko/releases/latest) 下载未签名的 `.ipa`，用自己的 Apple ID 签名安装，例如通过 [AltStore](https://altstore.io) 或 [SideStore](https://sidestore.io)。免费 Apple ID 签名的 App 需要每 7 天续签一次。

需要 iOS 或 iPadOS 18 或更高版本。

## 自行构建

需要 Xcode 26。

```sh
swift test --package-path Packages/EhKit
xcodebuild build -project EhShoko.xcodeproj -scheme EhShoko \
  -destination 'platform=iOS Simulator,name=iPhone 17' -skipMacroValidation
```

App target 里只有界面。其余部分（解析、网络、数据库、各页面的模型、页面翻译）都在 Swift 包 `Packages/EhKit` 中，不需要模拟器就能测试。

## 许可

源码公开供阅读，你可以出于个人、非商业目的使用本 App。详见 [LICENSE](LICENSE)。

<sub>截图是真实的 App 界面，内容为本页专门制作的示例：封面、标题和漫画页均为虚构，图中译文仅作示意。</sub>
