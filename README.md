<p align="center">
  <img src="docs/images/banner.png" alt="EhShoko, a fast, native gallery reader for iPhone and iPad" width="100%">
</p>

<p align="center">
  <a href="https://github.com/aalberrty/EhShoko/releases/latest"><img src="https://img.shields.io/github/v/release/aalberrty/EhShoko?label=release&color=e24b30" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/iOS%20%7C%20iPadOS-18%2B-1b1a26" alt="iOS and iPadOS 18 or later">
  <img src="https://img.shields.io/badge/Swift-6-f05138" alt="Swift 6">
  <a href="https://github.com/aalberrty/EhShoko/actions/workflows/test.yml"><img src="https://github.com/aalberrty/EhShoko/actions/workflows/test.yml/badge.svg?branch=main" alt="Test status"></a>
</p>

<p align="center"><b>English</b> · <a href="README.zh-Hans.md">简体中文</a></p>

EhShoko is an unofficial iPhone and iPad app for browsing and reading E-Hentai galleries. It is built from the ground up in SwiftUI for iOS 26 and Liquid Glass, with a native look on iOS 18. Speed comes first: smooth lists, a reader that opens at once, and nothing heavy on the main thread.

> [!IMPORTANT]
> The content comes from a third-party site and is for adults. EhShoko is not affiliated with that site.

## Three designs, one app

Pick a design as a whole, or mix them page by page: bottom bar, first screen, lists, gallery page, reader, search, library and colours.

<p align="center"><img src="docs/images/designs.png" alt="The first screen in Shelf, Wall and Ledger" width="100%"></p>

| Shelf | Wall | Ledger |
|---|---|---|
| Tabs, detailed rows, and the gallery you were reading always one tap away. | The covers are the interface. Pinch for density; one bar under the thumb does the rest. | An index of lists, folders and saved searches with dense, text-first rows. |

## Read in your language

Translate Japanese pages into Simplified Chinese **on the device**: EhShoko finds the text, reads it, translates it and letters it back into the balloons.

<p align="center"><img src="docs/images/translation.png" alt="A page in Japanese, compared, and in Simplified Chinese" width="100%"></p>

- No server: once the models are downloaded (about 1.1 GB), it works offline.
- About a second a page on an iPhone 14 Pro Max.
- Compare the original and the translation by dragging a divider (Wall and Ledger).
- Needs an A13 chip or newer. The app checks your device before it turns translation on.

## Everything else

<p align="center"><img src="docs/images/galleries.png" alt="A gallery page in Shelf, Wall and Ledger" width="100%"></p>

- **Browse** the front page, popular, watched, top lists and your history.
- **Search** by tag with suggestions, filters and saved quick searches.
- **Favourites** in the site's ten folders, with your own folder names.
- **Read** left to right, right to left or as one long scroll, with two pages side by side in landscape and auto-play. Continue where you stopped.
- **Galleries** with ratings, comments, tags, archives and torrents.
- **ExHentai** is used on its own whenever your account can open it.
- **Privacy**: app lock, and a blurred app switcher.
- **Share sheet**: open a gallery link from Safari in EhShoko.
- **Six languages**: English, 日本語, 简体中文, and 繁體中文 (general, Hong Kong, Taiwan).

## Install

EhShoko is not on the App Store. Download the unsigned `.ipa` from [Releases](https://github.com/aalberrty/EhShoko/releases/latest) and sign it with your own Apple ID, for example with [AltStore](https://altstore.io) or [SideStore](https://sidestore.io). With a free Apple ID the app has to be refreshed every 7 days.

Requires iOS or iPadOS 18 or later.

## Build it yourself

You need Xcode 26.

```sh
swift test --package-path Packages/EhKit
xcodebuild build -project EhShoko.xcodeproj -scheme EhShoko \
  -destination 'platform=iOS Simulator,name=iPhone 17' -skipMacroValidation
```

The app target holds only views. Everything else (parsing, networking, the database, the models behind each screen, page translation) is in the Swift package `Packages/EhKit` and is tested without a simulator.

## Licence

The source is published to be read, and you may use the app privately and non-commercially. See [LICENSE](LICENSE).

<sub>The screenshots show the real app with sample content made for this page: every cover, title and comic page is invented, and the translated text in them is illustrative.</sub>
