import Foundation

/// Picks "en" or "ko" from the in-app preference ("system" follows the device language).
func resolveLanguage(_ pref: String) -> String {
    if pref == "en" || pref == "ko" { return pref }
    let first = Locale.preferredLanguages.first ?? "en"
    return first.hasPrefix("ko") ? "ko" : "en"
}

/// Every visible UI label, mirroring the Android app's values/strings.xml and values-ko/strings.xml.
/// The in-app Language setting (System / English / 한국어) rebuilds this object immediately,
/// without restarting the app, so labels switch with no flicker.
struct UiStrings {
    let ko: Bool

    let appName: String
    let welcomeTitle: String
    let welcomeSubtitle: String
    let welcomeOpen: String
    let continueReading: String

    let actionOpen: String
    let cdContents: String
    let cdSearch: String
    let cdBookmarkAdd: String
    let cdBookmarkRemove: String
    let cdSettings: String

    let cdPrevPage: String
    let cdNextPage: String
    let layingOutPages: String

    let tabContents: String
    let tabBookmarks: String
    let tabRecent: String
    let emptyRecent: String
    let emptyNoBook: String
    let emptyBookmarks: String
    let emptyContents: String

    let searchHint: String
    let searchNoMatches: String
    let cdSearchPrev: String
    let cdSearchNext: String
    let cdSearchClose: String

    let settingsTitle: String
    let pageColor: String
    let themePaper: String
    let themeSepia: String
    let themeGreen: String
    let themeNight: String
    let textSize: String
    let cdSizeDown: String
    let cdSizeUp: String
    let lineSpacing: String
    let font: String
    let fontSerif: String
    let fontSans: String
    let fontMono: String
    let options: String
    let twoPagesOn: String
    let twoPagesOff: String
    let animateOn: String
    let animateOff: String
    let joinAuto: String
    let joinOn: String
    let joinOff: String
    let cdJoinHint: String
    let cdEncodingHint: String
    let encAuto: String
    let encUtf8: String
    let encUtf16le: String
    let encUtf16be: String
    let encCp949: String
    let encSjis: String
    let encGbk: String
    let language: String
    let langSystem: String
    let langEnglish: String
    let langKorean: String

    let msgCantOpenTitle: String
    let msgEmptyTitle: String
    let msgEmpty: String
    let ok: String

    init(language: String) {
        let isKo = language == "ko"
        ko = isKo

        appName = "Textviewer"
        welcomeTitle = isKo ? "텍스트 파일을 열어 읽기를 시작하세요" : "Open a text file to start reading"
        welcomeSubtitle = isKo ? ".txt 파일을 선택하세요. 읽던 위치는 책마다 자동으로 저장됩니다." : "Choose a .txt file. Your place is saved in every book."
        welcomeOpen = isKo ? "텍스트 파일(.txt) 열기" : "Open a .txt file"
        continueReading = isKo ? "최근 읽은 책" : "Continue reading"

        actionOpen = isKo ? "책 열기" : "Open"
        cdContents = isKo ? "목차, 책갈피, 최근 읽은 책" : "Contents, bookmarks and recent books"
        cdSearch = isKo ? "검색" : "Search"
        cdBookmarkAdd = isKo ? "이 페이지에 책갈피 꽂기" : "Bookmark this page"
        cdBookmarkRemove = isKo ? "책갈피 지우기" : "Remove bookmark"
        cdSettings = isKo ? "글자 및 페이지 설정" : "Text and page settings"

        cdPrevPage = isKo ? "이전 페이지" : "Previous page"
        cdNextPage = isKo ? "다음 페이지" : "Next page"
        layingOutPages = isKo ? "페이지를 나누는 중…" : "Laying out pages…"

        tabContents = isKo ? "목차" : "Contents"
        tabBookmarks = isKo ? "책갈피" : "Bookmarks"
        tabRecent = isKo ? "최근" : "Recent"
        emptyRecent = isKo ? "연 책이 여기에 표시됩니다." : "Books you open will be listed here."
        emptyNoBook = isKo ? "먼저 책을 열어 주세요." : "Open a book first."
        emptyBookmarks = isKo ? "아직 책갈피가 없습니다. 책갈피 버튼을 눌러 현재 페이지를 표시하세요." : "No bookmarks yet. Tap the bookmark button to mark the page you’re on."
        emptyContents = isKo ? "이 파일에서 장 제목을 찾지 못했습니다." : "No chapter headings were found in this file."

        searchHint = isKo ? "책에서 검색" : "Search in book"
        searchNoMatches = isKo ? "검색 결과 없음" : "No matches"
        cdSearchPrev = isKo ? "이전 결과" : "Previous match"
        cdSearchNext = isKo ? "다음 결과" : "Next match"
        cdSearchClose = isKo ? "검색 닫기" : "Close search"

        settingsTitle = isKo ? "글자 및 페이지 설정" : "Text and page settings"
        pageColor = isKo ? "페이지 색상" : "Page color"
        themePaper = isKo ? "종이" : "Paper"
        themeSepia = isKo ? "세피아" : "Sepia"
        themeGreen = isKo ? "그린" : "Green"
        themeNight = isKo ? "야간" : "Night"
        textSize = isKo ? "글자 크기" : "Text size"
        cdSizeDown = isKo ? "작게" : "Smaller"
        cdSizeUp = isKo ? "크게" : "Larger"
        lineSpacing = isKo ? "줄 간격" : "Line spacing"
        font = isKo ? "글꼴" : "Font"
        fontSerif = isKo ? "명조" : "Serif"
        fontSans = isKo ? "고딕" : "Sans"
        fontMono = isKo ? "고정폭" : "Monospace"
        options = isKo ? "옵션" : "Options"
        twoPagesOn = isKo ? "두 페이지 보기: 켬" : "Two pages side by side: on"
        twoPagesOff = isKo ? "두 페이지 보기: 끔" : "Two pages side by side: off"
        animateOn = isKo ? "넘김 효과: 켬" : "Page-turn animation: on"
        animateOff = isKo ? "넘김 효과: 끔" : "Page-turn animation: off"
        joinAuto = isKo ? "끊긴 줄 합치기: 자동" : "Join broken lines: auto"
        joinOn = isKo ? "끊긴 줄 합치기: 켬" : "Join broken lines: on"
        joinOff = isKo ? "끊긴 줄 합치기: 끔" : "Join broken lines: off"
        cdJoinHint = isKo ? "70자 안팎마다 줄이 끊긴 파일은 문단으로 합치면 더 읽기 좋습니다" : "Files saved with a line break every 70 or so characters read better joined into paragraphs"
        cdEncodingHint = isKo ? "글자가 깨져 보이면 바꿔 보세요" : "Change this if letters look garbled"
        encAuto = isKo ? "자동 감지" : "Auto detect"
        encUtf8 = "UTF-8"
        encUtf16le = "UTF-16 LE"
        encUtf16be = "UTF-16 BE"
        encCp949 = isKo ? "한국어 (CP949 / EUC-KR)" : "Korean (CP949 / EUC-KR)"
        encSjis = isKo ? "일본어 (Shift-JIS)" : "Japanese (Shift-JIS)"
        encGbk = isKo ? "중국어 (GBK)" : "Chinese (GBK)"
        self.language = isKo ? "언어" : "Language"
        langSystem = isKo ? "시스템" : "System"
        langEnglish = "English"
        langKorean = "한국어"

        msgCantOpenTitle = isKo ? "파일을 열 수 없습니다" : "Couldn’t open file"
        msgEmptyTitle = isKo ? "텍스트 없음" : "No text"
        msgEmpty = isKo ? "이 파일에는 읽을 텍스트가 없습니다." : "This file has no text in it."
        ok = isKo ? "확인" : "OK"
    }

    func pageOf(which: String, count: Int, pct: Int) -> String {
        ko ? "페이지 \(which) / \(count) (\(pct)%)" : "Page \(which) of \(count) (\(pct)%)"
    }

    func pageOnly(page: Int) -> String {
        ko ? "\(page)쪽" : "Page \(page)"
    }

    func recentProgress(pct: Int) -> String {
        ko ? "\(pct)% 읽음" : "\(pct)% read"
    }

    func searchCount(current: Int, total: Int) -> String {
        "\(current) / \(total)"
    }

    func encodingValue(name: String) -> String {
        ko ? "인코딩: \(name)" : "Encoding: \(name)"
    }

    func msgCantOpen(detail: String) -> String {
        (ko ? "이 파일을 열 수 없습니다.\n\n" : "This file couldn’t be opened.\n\n") + detail
    }

    func msgReadError(detail: String) -> String {
        (ko ? "이 파일을 다시 읽을 수 없습니다.\n\n" : "This file couldn’t be read again.\n\n") + detail
    }

    func themeName(_ id: String) -> String {
        switch id {
        case "Sepia": return themeSepia
        case "Green": return themeGreen
        case "Night": return themeNight
        default: return themePaper
        }
    }

    func fontName(_ id: String) -> String {
        switch id {
        case "Sans": return fontSans
        case "Monospace": return fontMono
        default: return fontSerif
        }
    }

    func encodingLabel(_ codePage: Int) -> String {
        switch codePage {
        case 65001: return encUtf8
        case 1200: return encUtf16le
        case 1201: return encUtf16be
        case 949: return encCp949
        case 932: return encSjis
        case 936: return encGbk
        default: return encAuto
        }
    }

    var encodingChoices: [(Int, String)] {
        [
            (0, encAuto),
            (65001, encUtf8),
            (1200, encUtf16le),
            (1201, encUtf16be),
            (949, encCp949),
            (932, encSjis),
            (936, encGbk)
        ]
    }

    func languageLabel(_ pref: String) -> String {
        switch pref {
        case "en": return langEnglish
        case "ko": return langKorean
        default: return langSystem
        }
    }
}
