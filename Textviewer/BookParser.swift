import Foundation

/// One chapter heading found in the text. `offset` is a UTF-16 offset (NSString / NSRange units).
struct Heading {
    let offset: Int
    let title: String
}

/// A loaded text file: decoded, cleaned up, with chapter headings found.
struct ParsedBook {
    let title: String
    let text: String
    let encodingName: String
    let joined: Bool
    let headings: [Heading]
    let headingOffsets: Set<Int>
    let headingStarts: [Int]
}

/// Port of the Android Textviewer BookParser (itself a port of BookReader's Book.cs):
/// encoding auto-detection (UTF-8 / UTF-16 / Korean CP949 / Japanese Shift-JIS / Chinese GBK),
/// text clean-up, line splitting, hard-wrap detection and joining, and chapter heading
/// detection (Latin and Asian chapter titles). All offsets are UTF-16 code units so they can
/// be used directly with NSString / NSRange / CoreText.
enum BookParser {

    struct Line {
        let start: Int
        let length: Int
        let blank: Bool
        let indented: Bool
    }

    // MARK: - Encodings

    static let encCP949 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(0x0422)))
    static let encEUCKR = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(0x0941)))
    static let encSJIS = String.Encoding.shiftJIS
    static let encGB18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(0x0632)))

    struct EncodingChoice {
        let encoding: String.Encoding
        let name: String
    }

    /// Manual encoding override menu (0 = detect automatically).
    static func charsetForCodePage(_ codePage: Int) -> EncodingChoice? {
        switch codePage {
        case 65001: return EncodingChoice(encoding: .utf8, name: "UTF-8")
        case 1200: return EncodingChoice(encoding: .utf16LittleEndian, name: "UTF-16LE")
        case 1201: return EncodingChoice(encoding: .utf16BigEndian, name: "UTF-16BE")
        case 949: return EncodingChoice(encoding: encCP949, name: "CP949")
        case 932: return EncodingChoice(encoding: encSJIS, name: "SHIFT_JIS")
        case 936: return EncodingChoice(encoding: encGB18030, name: "GBK")
        default: return nil
        }
    }

    // MARK: - Whitespace helpers (UTF-16 units)

    private static func isWs(_ u: UInt16) -> Bool {
        if u == 0x20 || u == 0x09 || u == 0x0A || u == 0x0D || u == 0x0B || u == 0x0C { return true }
        guard let scalar = UnicodeScalar(UInt32(u)) else { return false }
        return CharacterSet.whitespaces.contains(scalar) || CharacterSet.newlines.contains(scalar)
    }

    private static func isBlank(_ t: [UInt16], _ from: Int, _ to: Int) -> Bool {
        if from >= to { return true }
        var i = from
        while i < to {
            let c = t[i]
            if !isWs(c) && c != 0x200B { return false }
            i += 1
        }
        return true
    }

    /// Moves past empty lines. Returns the text length when nothing is left.
    private static func skipBlank(_ t: [UInt16], _ start: Int) -> Int {
        var pos = start
        let n = t.count
        while pos < n {
            var end = pos
            while end < n && t[end] != 0x0A { end += 1 }
            if !isBlank(t, pos, end) { return pos }
            pos = min(end + 1, n)
        }
        return n
    }

    // MARK: - Clean-up

    /// Normalizes line breaks and control characters exactly like Book.cs Clean().
    static func clean(_ s: String) -> String {
        let r = s.replacingOccurrences(of: "\r\n", with: "\n")
        var out = String()
        out.reserveCapacity(r.utf8.count)
        let nl = UnicodeScalar(0x0A)!
        let sp = UnicodeScalar(0x20)!
        for sc in r.unicodeScalars {
            let v = sc.value
            if v == 0x0D || v == 0x0C || v == 0x0B || v == 0x2028 || v == 0x2029 || v == 0x0085 {
                out.unicodeScalars.append(nl)
            } else if v == 0xFEFF {
                // dropped
            } else if v < 0x20 && v != 0x0A && v != 0x09 {
                out.unicodeScalars.append(sp)
            } else {
                out.unicodeScalars.append(sc)
            }
        }
        return out
    }

    // MARK: - Lines and paragraphs

    private static func splitLines(_ t: [UInt16]) -> [Line] {
        var list: [Line] = []
        let n = t.count
        var start = 0
        var i = 0
        while i <= n {
            if i < n && t[i] != 0x0A {
                i += 1
                continue
            }
            var end = i
            while end > start && isWs(t[end - 1]) { end -= 1 }
            list.append(Line(start: start, length: end - start, blank: end == start, indented: end > start && isWs(t[start])))
            start = i + 1
            i += 1
        }
        return list
    }

    private static func wrapWidth(_ lines: [Line]) -> Int {
        let lens = lines.filter { !$0.blank }.map { $0.length }.sorted()
        if lens.isEmpty { return 0 }
        let idx = Int(Double(lens.count - 1) * 0.95)
        return lens[max(0, min(lens.count - 1, idx))]
    }

    /// True when the file was saved with a line break every ~70 characters.
    private static func looksHardWrapped(_ lines: [Line]) -> Bool {
        let width = wrapWidth(lines)
        if width < 30 || width > 100 { return false }
        var followed = 0
        var full = 0
        var tooLong = 0
        var count = 0
        for i in 0..<lines.count {
            let l = lines[i]
            if l.blank { continue }
            count += 1
            if Double(l.length) > Double(width) * 1.4 { tooLong += 1 }
            if i + 1 < lines.count && !lines[i + 1].blank {
                followed += 1
                if Double(l.length) >= Double(width) * 0.7 { full += 1 }
            }
        }
        return count >= 12 && followed >= 6 && Double(full) > Double(followed) * 0.6 && Double(tooLong) < Double(count) * 0.02
    }

    private static func isHanOrKana(_ c: UInt16) -> Bool {
        return (c >= 0x3001 && c <= 0x30FF) || (c >= 0x3400 && c <= 0x9FFF) || (c >= 0xFF00 && c <= 0xFF60)
    }

    private static func joinLines(_ t: inout [UInt16], _ lines: [Line], _ heading: [Bool]) {
        guard lines.count > 1 else { return }
        let width = min(wrapWidth(lines), 100)
        for i in 0..<(lines.count - 1) {
            let a = lines[i]
            let b = lines[i + 1]
            if a.blank || b.blank || b.indented || heading[i] || heading[i + 1] { continue }
            if Double(a.length) < Double(width) * 0.55 { continue }
            if a.length <= 0 || b.length <= 0 { continue }
            let cjk = isHanOrKana(t[a.start + a.length - 1]) && isHanOrKana(t[b.start])
            if b.start - 1 >= 0 {
                t[b.start - 1] = cjk ? 0x200B : 0x20
            }
        }
    }

    // MARK: - Chapter headings

    private static let numberPattern = #"(?:\d+|[IVXLCDMivxlcdm]+|(?i:one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|first|second|third|last)(?:[- ](?i:one|two|three|four|five|six|seven|eight|nine))?)"#

    private static let latinRx: NSRegularExpression? = try? NSRegularExpression(pattern:
        #"^(?:(?:CHAPTER|Chapter|PART|Part|BOOK|Book|VOLUME|Volume|SECTION|Section|ACT|Act|SCENE|Scene)\s+"# + numberPattern +
        #"(?:\s*$|\s*[.:\-–—].*$|\s+[A-Z"'“‘].*$)|(?:PROLOGUE|Prologue|EPILOGUE|Epilogue|INTRODUCTION|Introduction|PREFACE|Preface|FOREWORD|Foreword|AFTERWORD|Afterword|APPENDIX|Appendix)(?:\s*$|\s*[.:\-–—].*$))"#)

    private static let asianRx: NSRegularExpression? = try? NSRegularExpression(pattern:
        #"^(?:제\s*\d+\s*[장화부편권절회](?:$|[\s.:\-\[(<].*$)|\d+\s*[장화](?:$|[\s.:\-\[(<].*$)"# +
        #"|第\s*[0-9０-９一二三四五六七八九十百千零〇两]+\s*[章回节節卷部話话](?:$|[\s\u3000.:：\-].*$)"# +
        #"|(?:프롤로그|에필로그|서장|종장|序章|終章|终章|プロローグ|エピローグ)(?:$|[\s.:\-].*$))"#)

    private static let wsDotRx: NSRegularExpression? = try? NSRegularExpression(pattern: #"[\s.]+"#)

    private static func matches(_ rx: NSRegularExpression?, _ s: String) -> Bool {
        guard let rx = rx else { return false }
        let range = NSRange(location: 0, length: (s as NSString).length)
        return rx.firstMatch(in: s, options: [], range: range) != nil
    }

    private static func stringFrom(_ t: [UInt16], _ start: Int, _ length: Int) -> String {
        if length <= 0 { return "" }
        let lo = max(0, start)
        let hi = min(t.count, start + length)
        if hi <= lo { return "" }
        return String(decoding: t[lo..<hi], as: UTF16.self)
    }

    private static func keyOf(_ t: [UInt16], _ l: Line) -> String {
        let s = stringFrom(t, l.start, l.length)
        let range = NSRange(location: 0, length: (s as NSString).length)
        let cleaned = wsDotRx?.stringByReplacingMatches(in: s, options: [], range: range, withTemplate: "") ?? s
        return cleaned.uppercased()
    }

    /// Returns mark[] (real headings) together with looksLike[] (any heading-looking line).
    private static func findHeadingLines(_ t: [UInt16], _ lines: [Line]) -> ([Bool], [Bool]) {
        var mark = [Bool](repeating: false, count: lines.count)
        var looksLike = [Bool](repeating: false, count: lines.count)
        for i in 0..<lines.count {
            let ln = lines[i]
            if ln.blank || ln.length > 90 { continue }
            let s = stringFrom(t, ln.start, ln.length).trimmingCharacters(in: .whitespacesAndNewlines)
            if s.isEmpty || s.count > 70 || s.hasSuffix(",") || s.hasSuffix(";") { continue }
            let blankBefore = i == 0 || lines[i - 1].blank
            let asian = matches(asianRx, s)
            looksLike[i] = asian || matches(latinRx, s)
            mark[i] = asian || (blankBefore && looksLike[i])
        }

        // Three or more headings in a row with no text between them is a printed
        // table of contents, not real chapters.
        var members: [Int] = []
        for i in 0...lines.count {
            if i < lines.count && lines[i].blank { continue }
            if i < lines.count && looksLike[i] {
                members.append(i)
                continue
            }
            if members.count >= 3 {
                let last = members[members.count - 1]
                let key = keyOf(t, lines[last])
                var lastIsReal = false
                for m in 0..<(members.count - 1) {
                    if keyOf(t, lines[members[m]]).hasPrefix(key) {
                        lastIsReal = true
                        break
                    }
                }
                for m in members {
                    if m != last || !lastIsReal { mark[m] = false }
                }
            }
            members.removeAll()
        }
        return (mark, looksLike)
    }

    // MARK: - Encoding detection

    private static func strictDecode(_ data: Data, _ enc: String.Encoding) -> String? {
        return String(data: data, encoding: enc)
    }

    private static func share(_ s: String, _ test: (UInt32) -> Bool) -> Double {
        var total = 0
        var hit = 0
        for sc in s.unicodeScalars {
            if sc.value < 0x80 { continue }
            total += 1
            if test(sc.value) { hit += 1 }
        }
        return total == 0 ? 0.0 : Double(hit) / Double(total)
    }

    static func detect(data: Data) -> EncodingChoice {
        let b = [UInt8](data)
        let n = b.count
        if n >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF { return EncodingChoice(encoding: .utf8, name: "UTF-8") }
        if n >= 2 && b[0] == 0xFF && b[1] == 0xFE { return EncodingChoice(encoding: .utf16LittleEndian, name: "UTF-16LE") }
        if n >= 2 && b[0] == 0xFE && b[1] == 0xFF { return EncodingChoice(encoding: .utf16BigEndian, name: "UTF-16BE") }

        let sample = min(n, 200000)
        var zeroEven = 0
        var zeroOdd = 0
        var high = 0
        var highPaired = 0
        var i = 0
        while i < sample {
            let v = Int(b[i])
            if v == 0 {
                if i % 2 == 0 { zeroEven += 1 } else { zeroOdd += 1 }
            }
            if v >= 0x80 {
                high += 1
                let prevHigh = i > 0 && Int(b[i - 1]) >= 0x80
                let nextHigh = i + 1 < sample && Int(b[i + 1]) >= 0x80
                if prevHigh || nextHigh { highPaired += 1 }
            }
            i += 1
        }
        if zeroOdd > sample / 20 && zeroOdd > zeroEven * 4 { return EncodingChoice(encoding: .utf16LittleEndian, name: "UTF-16LE") }
        if zeroEven > sample / 20 && zeroEven > zeroOdd * 4 { return EncodingChoice(encoding: .utf16BigEndian, name: "UTF-16BE") }

        if strictDecode(data, .utf8) != nil { return EncodingChoice(encoding: .utf8, name: "UTF-8") }

        if Double(highPaired) > Double(high) * 0.8 {
            if let s = strictDecode(data, encSJIS), share(s, { $0 >= 0x3041 && $0 <= 0x30FE }) > 0.3 {
                return EncodingChoice(encoding: encSJIS, name: "SHIFT_JIS")
            }
            if let s = strictDecode(data, encCP949), share(s, { $0 >= 0xAC00 && $0 <= 0xD7A3 }) > 0.75 {
                return EncodingChoice(encoding: encCP949, name: "CP949")
            }
            if let s = strictDecode(data, encGB18030), share(s, { $0 >= 0x4E00 && $0 <= 0x9FFF }) > 0.5 {
                return EncodingChoice(encoding: encGB18030, name: "GBK")
            }
        }
        // Fallback: UTF-8, with replacement characters for invalid bytes.
        return EncodingChoice(encoding: .utf8, name: "UTF-8")
    }

    private static func decode(_ data: Data, _ codePage: Int) -> (String, String) {
        if codePage != 0, let chosen = charsetForCodePage(codePage) {
            let s = String(data: data, encoding: chosen.encoding) ?? String(decoding: data, as: UTF8.self)
            return (s, chosen.name)
        }
        let d = detect(data: data)
        let s = String(data: data, encoding: d.encoding) ?? String(decoding: data, as: UTF8.self)
        return (s, d.name)
    }

    // MARK: - Parse

    static func parse(data: Data, title: String, codePage: Int, joinMode: Int) -> ParsedBook {
        let (raw, encodingName) = decode(data, codePage)
        let cleaned = clean(raw)
        var t = Array(cleaned.utf16)
        let lines = splitLines(t)
        let (isHeading, looksLike) = findHeadingLines(t, lines)
        let joined = joinMode == 1 || (joinMode == 0 && looksHardWrapped(lines))
        if joined { joinLines(&t, lines, looksLike) }
        let finalText = String(decoding: t, as: UTF16.self)

        var headings: [Heading] = []
        var offsets = Set<Int>()
        for i in 0..<lines.count where isHeading[i] {
            let ln = lines[i]
            let headingTitle = stringFrom(t, ln.start, ln.length).trimmingCharacters(in: .whitespacesAndNewlines)
            headings.append(Heading(offset: ln.start, title: headingTitle))
            offsets.insert(ln.start)
        }
        let starts = headings.map { $0.offset }
        return ParsedBook(title: title, text: finalText, encodingName: encodingName, joined: joined,
                          headings: headings, headingOffsets: offsets, headingStarts: starts)
    }

    /// True when the text has nothing but whitespace (the "No text" message case).
    static func isEmpty(_ text: String) -> Bool {
        let t = Array(text.utf16)
        return skipBlank(t, 0) >= t.count
    }

    /// UTF-16 length of a string (the unit used by every offset in this app).
    static func utf16Length(_ s: String) -> Int {
        return (s as NSString).length
    }
}
