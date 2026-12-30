import Foundation
import CoreText
import UIKit

/// Everything that decides where page breaks fall (port of the Android LayoutSpec).
struct LayoutSpec {
    let pageWidth: CGFloat
    let pageHeight: CGFloat
    let marginX: CGFloat
    let marginTop: CGFloat
    let textWidth: CGFloat
    let textHeight: CGFloat
    let fontSize: CGFloat
    let spacing: CGFloat
    let fontID: String
    let bodyLineHeight: CGFloat
    let bodyFont: UIFont
    let headingFont: UIFont

    init(pageWidth: CGFloat, pageHeight: CGFloat, marginX: CGFloat, marginTop: CGFloat,
         textWidth: CGFloat, textHeight: CGFloat, fontSize: CGFloat, spacing: CGFloat, fontID: String) {
        self.pageWidth = pageWidth
        self.pageHeight = pageHeight
        self.marginX = marginX
        self.marginTop = marginTop
        self.textWidth = textWidth
        self.textHeight = textHeight
        self.fontSize = fontSize
        self.spacing = spacing
        self.fontID = fontID
        self.bodyLineHeight = fontSize * spacing
        self.bodyFont = readerFont(id: fontID, size: fontSize, bold: false)
        self.headingFont = readerFont(id: fontID, size: fontSize * 1.35, bold: true)
    }
}

/// One laid-out page: the UTF-16 range it shows, and whether it opens with a chapter heading.
struct BookPage {
    let start: Int
    let length: Int
    let startsHeading: Bool
}

func readerFont(id: String, size: CGFloat, bold: Bool) -> UIFont {
    let weight: UIFont.Weight = bold ? .bold : .regular
    switch id {
    case "Sans":
        return UIFont.systemFont(ofSize: size, weight: weight)
    case "Monospace":
        return UIFont.monospacedSystemFont(ofSize: size, weight: weight)
    default:
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        if let desc = base.fontDescriptor.withDesign(.serif), let f = UIFont(descriptor: desc, size: size) {
            return f
        }
        return base
    }
}

func alignIndex(_ page: Int, spread: Bool) -> Int {
    return spread ? page - page % 2 : page
}

/// CoreText pagination and page rendering (port of the Android Pagination.kt).
enum Paginator {

    // MARK: - Styles

    private static func paragraphAttributes(spec: LayoutSpec, heading: Bool, indentFirst: Bool, color: UIColor) -> [NSAttributedString.Key: Any] {
        let ps = NSMutableParagraphStyle()
        if heading {
            let headSize = spec.fontSize * 1.35
            let headLine = headSize * max(1.35, spec.spacing * 0.9)
            ps.alignment = .center
            ps.minimumLineHeight = headLine
            ps.maximumLineHeight = headLine
            ps.paragraphSpacing = spec.bodyLineHeight * 0.8
            ps.lineBreakMode = .byWordWrapping
            return [
                .font: spec.headingFont,
                .foregroundColor: color,
                .paragraphStyle: ps
            ]
        } else {
            let bodyLine = spec.fontSize * spec.spacing
            ps.alignment = .justified
            ps.minimumLineHeight = bodyLine
            ps.maximumLineHeight = bodyLine
            ps.lineBreakMode = .byWordWrapping
            if indentFirst {
                ps.firstLineHeadIndent = spec.fontSize * 1.5
            }
            return [
                .font: spec.bodyFont,
                .foregroundColor: color,
                .paragraphStyle: ps
            ]
        }
    }

    private static func blankAttributes(spec: LayoutSpec, color: UIColor) -> [NSAttributedString.Key: Any] {
        let ps = NSMutableParagraphStyle()
        let line = spec.bodyLineHeight * 0.6
        ps.alignment = .left
        ps.minimumLineHeight = line
        ps.maximumLineHeight = line
        ps.lineBreakMode = .byWordWrapping
        return [
            .font: spec.bodyFont,
            .foregroundColor: color,
            .paragraphStyle: ps
        ]
    }

    private static func isBlankString(_ s: String) -> Bool {
        for sc in s.unicodeScalars {
            if sc.value == 0x200B { continue }
            if !CharacterSet.whitespacesAndNewlines.contains(sc) { return false }
        }
        return true
    }

    private static func startsWithWhitespace(_ s: String) -> Bool {
        guard let first = s.unicodeScalars.first else { return false }
        if first.value == 0x200B { return false }
        return CharacterSet.whitespacesAndNewlines.contains(first)
    }

    // MARK: - Attributed string builders

    /// Builds the styled text for a UTF-16 range: headings centered and bold, body paragraphs
    /// justified with a first-line indent, blank lines as 0.6-line gaps.
    static func buildAttributed(text: String, range: Range<Int>, headingOffsets: Set<Int>, spec: LayoutSpec, color: UIColor) -> NSMutableAttributedString {
        let ns = text as NSString
        let out = NSMutableAttributedString()
        let total = ns.length
        let end = min(range.upperBound, total)
        var pos = max(0, range.lowerBound)
        while pos < end {
            let searchRange = NSRange(location: pos, length: end - pos)
            let nlRange = ns.range(of: "\n", options: [], range: searchRange)
            let hasNl = nlRange.location != NSNotFound
            let paraEnd = hasNl ? nlRange.location : end
            let len = paraEnd - pos
            let paraText = len > 0 ? ns.substring(with: NSRange(location: pos, length: len)) : ""
            let prevIsNl = pos == 0 || ns.character(at: pos - 1) == 0x0A
            let isHeading = prevIsNl && headingOffsets.contains(pos)
            let blank = isBlankString(paraText)
            let attrs: [NSAttributedString.Key: Any]
            if blank {
                attrs = blankAttributes(spec: spec, color: color)
            } else if isHeading {
                attrs = paragraphAttributes(spec: spec, heading: true, indentFirst: false, color: color)
            } else {
                let indentFirst = prevIsNl && !startsWithWhitespace(paraText)
                attrs = paragraphAttributes(spec: spec, heading: false, indentFirst: indentFirst, color: color)
            }
            let chunk = hasNl ? paraText + "\n" : paraText
            out.append(NSAttributedString(string: chunk, attributes: attrs))
            pos = hasNl ? paraEnd + 1 : end
        }
        return out
    }

    /// Adds background highlights for search matches that touch [origin, origin + out.length).
    static func applyHighlights(_ out: NSMutableAttributedString, origin: Int, matches: [Int], queryLength: Int, currentMatch: Int, matchColor: UIColor, currentColor: UIColor) {
        if queryLength <= 0 || matches.isEmpty { return }
        let total = out.length
        if total <= 0 { return }
        let rangeStart = origin
        let rangeEnd = origin + total
        var lo = 0
        var hi = matches.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if matches[mid] + queryLength <= rangeStart { lo = mid + 1 } else { hi = mid }
        }
        var i = lo
        while i < matches.count && matches[i] < rangeEnd {
            let a = max(matches[i], rangeStart) - rangeStart
            let b = min(matches[i] + queryLength, rangeEnd) - rangeStart
            if b > a && b <= total {
                let color = (i == currentMatch) ? currentColor : matchColor
                out.addAttribute(.backgroundColor, value: color, range: NSRange(location: a, length: b - a))
            }
            i += 1
        }
    }

    // MARK: - Pagination

    /// Lays out the whole book page by page: chapters open on a fresh page and a line that
    /// does not fit starts the next page.
    static func paginate(text: String, headingOffsets: Set<Int>, spec: LayoutSpec, color: UIColor) -> [BookPage] {
        let ns = text as NSString
        let total = ns.length
        if total <= 0 || spec.textWidth <= 0 || spec.textHeight <= 0 { return [] }

        // Chapter blocks: the book start plus every heading start.
        var boundaries = [0]
        for h in headingOffsets.sorted() where h > 0 && h < total {
            boundaries.append(h)
        }
        boundaries.append(total)

        let textRect = CGRect(x: 0, y: 0, width: spec.textWidth, height: spec.textHeight)
        let path = CGPath(rect: textRect, transform: nil)

        var pages: [BookPage] = []
        for bi in 0..<(boundaries.count - 1) {
            let bStart = boundaries[bi]
            let bEnd = boundaries[bi + 1]
            if bStart >= bEnd { continue }
            var start = bStart
            if bi == 0 {
                start = skipLeadingBlank(ns, from: start, to: bEnd)
                if start >= bEnd { continue }
            }
            let attr = buildAttributed(text: text, range: start..<bEnd, headingOffsets: headingOffsets, spec: spec, color: color)
            if attr.length == 0 { continue }
            let framesetter = CTFramesetterCreateWithAttributedString(attr as CFAttributedString)
            var rel = 0
            let blockLen = bEnd - start
            while rel < blockLen {
                let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: rel, length: 0), path, nil)
                let vis = CTFrameGetVisibleStringRange(frame)
                if vis.length <= 0 {
                    pages.append(BookPage(start: start + rel, length: blockLen - rel,
                                          startsHeading: rel == 0 && headingOffsets.contains(start)))
                    break
                }
                pages.append(BookPage(start: start + rel, length: vis.length,
                                      startsHeading: rel == 0 && headingOffsets.contains(start)))
                rel += vis.length
            }
        }
        // Drop any zero-length pages (defensive).
        return pages.filter { $0.length > 0 }
    }

    private static func skipLeadingBlank(_ ns: NSString, from: Int, to: Int) -> Int {
        var pos = from
        while pos < to {
            let nl = ns.range(of: "\n", options: [], range: NSRange(location: pos, length: to - pos))
            let end = nl.location == NSNotFound ? to : nl.location
            if !isBlankNs(ns, pos, end) { return pos }
            pos = min(end + 1, to)
        }
        return to
    }

    private static func isBlankNs(_ ns: NSString, _ from: Int, _ to: Int) -> Bool {
        var i = from
        while i < to {
            let u = ns.character(at: i)
            if u == 0x200B { i += 1; continue }
            guard let scalar = UnicodeScalar(UInt32(u)) else { return false }
            if !CharacterSet.whitespacesAndNewlines.contains(scalar) { return false }
            i += 1
        }
        return true
    }

    // MARK: - Lookups and search

    /// Page index whose start is at or before `offset`.
    static func pageIndex(for offset: Int, in pages: [BookPage]) -> Int {
        if pages.isEmpty { return 0 }
        var lo = 0
        var hi = pages.count - 1
        var ans = 0
        while lo <= hi {
            let mid = (lo + hi) / 2
            if pages[mid].start <= offset {
                ans = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return ans
    }

    /// The first chapter heading offset strictly after `offset`, if any.
    static func nextHeadingStart(after offset: Int, in starts: [Int]) -> Int? {
        var lo = 0
        var hi = starts.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if starts[mid] <= offset { lo = mid + 1 } else { hi = mid }
        }
        return lo < starts.count ? starts[lo] : nil
    }

    /// All occurrences of `query` in `text`, case-insensitive (UTF-16 offsets).
    static func findMatches(text: String, query: String) -> [Int] {
        if query.isEmpty { return [] }
        let ns = text as NSString
        let qLen = (query as NSString).length
        if qLen <= 0 || ns.length == 0 { return [] }
        var list: [Int] = []
        var from = 0
        while from < ns.length {
            let r = ns.range(of: query, options: [.caseInsensitive], range: NSRange(location: from, length: ns.length - from))
            if r.location == NSNotFound { break }
            list.append(r.location)
            from = r.location + max(qLen, 1)
        }
        return list
    }
}
