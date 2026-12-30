# Textviewer — iOS (SwiftUI)

Native SwiftUI iOS app for **Textviewer**, matching the Android v1.0.1 feature set: a `.txt` book reader with encoding auto-detection (UTF-8 / UTF-16 / Korean CP949·EUC-KR / Japanese Shift-JIS / Chinese GBK), chapter heading detection, reflow pagination, bookmarks, saved reading position per book, search with highlights, 4 page themes (Paper / Sepia / Green / Night), text size / line spacing / font (Serif · Sans · Monospace), two-page spread on wide screens, page-turn animation, broken-line joining, instant KO/EN switching, and a bottom AdMob banner.

## Identifiers

| Item | Value |
| --- | --- |
| Apple Developer Team | `LK6D22CWRJ` (Individual — Hosung Na) |
| Bundle ID | `com.hosungna.textviewer` |
| App Store Connect App ID | 6854234156 (`Textviewer - Book Reader`) |
| Deployment target | iOS 16.0 |
| Version | 1.0.0 (Build 1) |
| AdMob publisher | `pub-2947983745736162` (hosungna.cpa@gmail.com) |
| AdMob iOS App ID | `ca-app-pub-2947983745736162~4294238578` |
| AdMob iOS Banner unit | `ca-app-pub-2947983745736162/9414703317` |

## Project layout

```
project.yml                     XcodeGen spec (project source of truth)
Textviewer.xcodeproj/           Committed Xcode project + shared scheme (used by Codemagic)
Textviewer/
  TextviewerApp.swift           @main App entry
  ContentView.swift             ReaderModel + all screens (welcome, top/bottom bar, search, sheets)
  BookParser.swift              Encoding detection, clean-up, hard-wrap join, heading detection
  Pagination.swift              CoreText pagination + page attributed strings + search highlights
  PageView.swift                CoreText page renderer (UIViewRepresentable) + SpreadView
  ReaderState.swift             Codable settings/books persistence (UserDefaults + cached book copies)
  Theme.swift                   Paper / Sepia / Green / Night palettes
  Strings.swift                 English / 한국어 labels (instant in-app switch)
  Ads.swift                     ATT request → MobileAds.shared.start(), banner view
  Info.plist                    GADApplicationIdentifier, 50 SKAdNetworkItems, ATT usage text
  Assets.xcassets/AppIcon       1024×1024 App Icon (no alpha)
codemagic.yaml                  Codemagic workflows: iOS Release -> TestFlight, Simulator build
```
