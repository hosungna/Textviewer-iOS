import SwiftUI
import UIKit
import CoreText

/// Reader area geometry derived from the host view size and the reading preferences
/// (port of the Android SizeBook / Relayout math).
struct ReaderGeometry {
    let spread: Bool
    let pageW: CGFloat
    let pageH: CGFloat
    let marginX: CGFloat
    let marginTop: CGFloat
    let textW: CGFloat
    let textH: CGFloat
    let hasLayout: Bool
}

enum PageSide {
    case left, right, single
}

/// SwiftUI wrapper that draws one page of text with CoreText.
struct PageTextView: UIViewRepresentable {
    let attributed: NSAttributedString

    func makeUIView(context: Context) -> PageDrawView {
        let v = PageDrawView()
        v.backgroundColor = .clear
        v.isOpaque = false
        v.contentMode = .redraw
        return v
    }

    func updateUIView(_ uiView: PageDrawView, context: Context) {
        uiView.attributed = attributed
        uiView.setNeedsDisplay()
    }
}

final class PageDrawView: UIView {
    var attributed: NSAttributedString?

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), let attributed = attributed, attributed.length > 0 else { return }
        ctx.textMatrix = .identity
        ctx.translateBy(x: 0, y: bounds.height)
        ctx.scaleBy(x: 1, y: -1)
        let ctRect = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height)
        let path = CGPath(rect: ctRect, transform: nil)
        let framesetter = CTFramesetterCreateWithAttributedString(attributed as CFAttributedString)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)
        CTFrameDraw(frame, ctx)
    }
}

/// Bookmark ribbon: a small notched strip hanging from the top of the page.
struct RibbonShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - 8))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// One page spread: paper, cover, page edge, running title, page number and bookmark ribbon.
struct SpreadView: View {
    @ObservedObject var model: ReaderModel
    let index: Int
    let spread: Bool

    var body: some View {
        let theme = themeFor(model.themeName)
        let g = model.geometry
        let spec = model.layoutSpec(for: g)
        let coverH: CGFloat = 9
        let coverV: CGFloat = 7
        let totalW = spec.pageWidth * (spread ? 2 : 1) + coverH * 2
        let totalH = spec.pageHeight + coverV * 2

        ZStack {
            RoundedRectangle(cornerRadius: 5)
                .fill(theme.cover.color)
                .shadow(color: Color.black.opacity(0.35), radius: 8, x: 0, y: 5)
            RoundedRectangle(cornerRadius: 2)
                .fill(theme.pageEdge.color)
                .padding(.horizontal, coverH - 4)
                .padding(.vertical, coverV - 1)
            if spread {
                HStack(spacing: 0) {
                    pageView(index: index, side: .left, theme: theme, spec: spec)
                    pageView(index: index + 1, side: .right, theme: theme, spec: spec)
                }
            } else {
                pageView(index: index, side: .single, theme: theme, spec: spec)
            }
        }
        .frame(width: totalW, height: totalH)
    }

    @ViewBuilder
    private func pageView(index i: Int, side: PageSide, theme: ReaderTheme, spec: LayoutSpec) -> some View {
        let hasPage = i >= 0 && i < model.pages.count
        ZStack(alignment: .topLeading) {
            theme.paper.color
            if hasPage {
                let page = model.pages[i]
                let attr = makePageAttributed(page: page, theme: theme, spec: spec)
                PageTextView(attributed: attr)
                    .frame(width: spec.textWidth, height: spec.textHeight)
                    .offset(x: spec.marginX, y: spec.marginTop)
                if !page.startsHeading {
                    Text(model.book?.title ?? "")
                        .font(.system(size: 12))
                        .foregroundColor(theme.muted.color)
                        .lineLimit(1)
                        .frame(width: max(20, spec.textWidth - 30), alignment: .center)
                        .offset(x: spec.marginX + 15, y: spec.marginTop * 0.42)
                }
                Text("\(i + 1)")
                    .font(.system(size: 12))
                    .foregroundColor(theme.muted.color)
                    .frame(width: spec.pageWidth, alignment: .center)
                    .offset(y: spec.pageHeight - spec.marginTop * 0.62 - 15)
                if isBookmarked(i) {
                    RibbonShape()
                        .fill(theme.accent.color)
                        .frame(width: 16, height: 44)
                        .offset(x: side == .left ? 22 : spec.pageWidth - 38, y: 0)
                }
            }
            spineGradient(side: side, theme: theme, spec: spec)
        }
        .frame(width: spec.pageWidth, height: spec.pageHeight)
        .clipped()
    }

    @ViewBuilder
    private func spineGradient(side: PageSide, theme: ReaderTheme, spec: LayoutSpec) -> some View {
        let strong: Double = theme.dark ? 0.43 : 0.24
        let soft: Double = theme.dark ? 0.16 : 0.06
        let gw: CGFloat = min(70, spec.pageWidth * 0.14) * (side == .single ? 0.45 : 1.0)
        let atRight = (side == .left)
        LinearGradient(gradient: Gradient(stops: [
            Gradient.Stop(color: Color.black.opacity(strong), location: 0),
            Gradient.Stop(color: Color.black.opacity(soft), location: 0.4),
            Gradient.Stop(color: Color.black.opacity(0), location: 1)
        ]), startPoint: .leading, endPoint: .trailing)
        .frame(width: gw, height: spec.pageHeight)
        .offset(x: atRight ? spec.pageWidth - gw : 0)
    }

    private func makePageAttributed(page: BookPage, theme: ReaderTheme, spec: LayoutSpec) -> NSAttributedString {
        guard let book = model.book else { return NSAttributedString() }
        let textLen = (book.text as NSString).length
        let nextHeading = Paginator.nextHeadingStart(after: page.start, in: book.headingStarts)
        let blockEnd = nextHeading ?? textLen
        let renderEnd = max(page.start, min(blockEnd, min(textLen, page.start + page.length + 4000)))
        let out = Paginator.buildAttributed(text: book.text, range: page.start..<renderEnd,
                                            headingOffsets: book.headingOffsets, spec: spec,
                                            color: theme.ink.uiColor)
        let qLen = (model.query as NSString).length
        Paginator.applyHighlights(out, origin: page.start, matches: model.matches, queryLength: qLen,
                                  currentMatch: model.currentMatch,
                                  matchColor: theme.match.uiColor, currentColor: theme.currentMatch.uiColor)
        return out
    }

    private func isBookmarked(_ i: Int) -> Bool {
        guard let book = model.book, let rec = model.currentRecord, i >= 0, i < model.pages.count else { return false }
        let start = model.pages[i].start
        let textLen = (book.text as NSString).length
        let end = i + 1 < model.pages.count ? model.pages[i + 1].start : textLen
        return rec.bookmarks.contains { $0.offset >= start && $0.offset < end }
    }
}
