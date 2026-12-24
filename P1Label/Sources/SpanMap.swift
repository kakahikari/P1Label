// SPDX-License-Identifier: GPL-3.0-or-later
//
// This file is part of P1Label, a macOS label printing app for the
// Detong P1 thermal label printer.
// Copyright (C) 2026 P1Label authors
//
// P1Label is free software: you can redistribute it and/or modify it under
// the terms of the GNU General Public License as published by the Free
// Software Foundation, either version 3 of the License, or (at your option)
// any later version.
//
// This program is distributed in the hope that it will be useful, but
// WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY
// or FITNESS FOR A PARTICULAR PURPOSE. See the GNU General Public License
// for more details.
//
// You should have received a copy of the GNU General Public License along
// with this program. If not, see <https://www.gnu.org/licenses/>.
//
// Assembly map: the labels of one picture side by side, with cut lines and the
// order they print in. It is drawn from the boards, so it shows what prints and
// is still there when the file is opened again.

import SwiftUI

struct SpanMap: View {
    @ObservedObject var model: PrintModel
    @State private var images: [Int: CGImage] = [:]   // by number

    private static let area = CGSize(width: 640, height: 420)

    var body: some View {
        let parts = model.boardSet.spanBoards
        // Paper left white on the right of every label, in mm.
        let strip = parts.first.map { $0.document.widthMM - Double($0.span!.cellW) / LabelRenderer.dotsPerMM } ?? 0
        let recut = parts.contains {
            LabelRenderer.contentSize($0.document) != ($0.span!.cellW, $0.span!.cellH)
                || $0.document.widthMM != parts[0].document.widthMM
                || $0.document.leftPadDots != parts[0].document.leftPadDots
        }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L.spanMap).font(.designTitle).foregroundStyle(Design.textPrimary)
                Spacer()
                if let place = parts.first?.span {
                    Text(L.spanSummary(place.columns, place.rows)).font(.designCaption).foregroundStyle(Design.accent)
                }
            }
            if let place = parts.first?.span {
                let paper = Self.paper(place, in: Self.area)
                map(place, paper: paper, strip: recut ? 0 : strip)
                    .frame(width: Self.area.width, height: Self.area.height)
                    .background(Design.bgCanvas)
                    .clipShape(RoundedRectangle(cornerRadius: Design.radiusControl))
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { tap in
                        guard paper.contains(tap.location) else { return }
                        let c = min(place.columns - 1, Int((tap.location.x - paper.minX) / paper.width * CGFloat(place.columns)))
                        let r = min(place.rows - 1, Int((tap.location.y - paper.minY) / paper.height * CGFloat(place.rows)))
                        guard let board = parts.first(where: { $0.span?.row == r && $0.span?.column == c }) else { return }
                        model.showsSpanMap = false
                        model.selectBoard(board.id)
                    })
                    .accessibilityLabel(L.spanMap + " " + L.spanSummary(place.columns, place.rows))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(L.spanMapHint)
                if recut {
                    Text(L.spanPaperChanged).foregroundStyle(Design.stateWarn)
                } else if strip > 0, parts.first?.span?.columns ?? 1 > 1 {
                    Text(L.spanOverlapHint(String(format: "%.1f", strip)))
                }
            }
            .font(.designCaption)
            .foregroundStyle(Design.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                if model.printing {
                    ProgressView(value: model.progress).frame(width: 160)
                    Text(model.pageProgress.map { L.printPage($0.page, $0.total) } ?? "").monospacedDigit()
                } else if let result = model.printResult {
                    Text(result.text).foregroundStyle(result.ok ? Design.stateOK : Design.stateError)
                } else if !model.connected {
                    Text(L.notConnected)
                }
                Spacer()
                Button(L.close) { model.showsSpanMap = false }.keyboardShortcut(.cancelAction)
                PrintSetButton(model: model).frame(width: 200)
            }
            .font(.designCaption)
            .foregroundStyle(Design.textSecondary)
        }
        .frame(width: Self.area.width)
        .padding(20)
        .background(Design.bgSidebar)
        .task {
            // The boards cannot change while the sheet is open.
            for part in parts {
                let doc = part.document
                images[part.span!.number] = await Task.detached { Self.image(doc) }.value
            }
        }
    }

    private func map(_ place: SpanPlace, paper: CGRect, strip: Double) -> some View {
        Canvas { ctx, _ in
            ctx.fill(Path(paper), with: .color(.white))
            let w = paper.width / CGFloat(place.columns), h = paper.height / CGFloat(place.rows)
            let k = w / CGFloat(place.cellW)
            for n in 1...(place.rows * place.columns) {
                let cell = CGRect(x: paper.minX + CGFloat((n - 1) % place.columns) * w,
                                  y: paper.minY + CGFloat((n - 1) / place.columns) * h, width: w, height: h)
                if let image = images[n] {
                    // In its own size: a board whose margins were changed prints like that too.
                    var part = ctx
                    part.clip(to: Path(cell))
                    part.draw(Image(image, scale: 1, label: Text("\(n)")).interpolation(.medium),
                              in: CGRect(x: cell.minX, y: cell.minY, width: CGFloat(image.width) * k,
                                         height: CGFloat(image.height) * k))
                } else if !model.boardSet.spanBoards.contains(where: { $0.span?.number == n }) {
                    ctx.draw(Text(L.spanMissing).font(.system(size: 11)).foregroundColor(.gray),
                             at: CGPoint(x: cell.midX, y: cell.midY))
                }
            }
            // The strip of the label on the left lies under these bands.
            let seams = strip > 0 ? (1...(place.rows * place.columns)).filter { ($0 - 1) % place.columns > 0 } : []
            func corner(_ n: Int) -> CGPoint {
                CGPoint(x: paper.minX + CGFloat((n - 1) % place.columns) * w, y: paper.minY + CGFloat((n - 1) / place.columns) * h)
            }
            for n in seams {
                let band = CGRect(origin: corner(n), size: CGSize(width: CGFloat(strip * LabelRenderer.dotsPerMM) * k, height: h))
                ctx.fill(Path(band), with: .color(Design.stateWarn.opacity(0.55)))
            }
            Self.drawCuts(&ctx, paper: paper, columns: place.columns, rows: place.rows)
            for n in seams {
                let side = min(18, h * 0.4), at = CGPoint(x: corner(n).x, y: corner(n).y + h / 2)
                ctx.fill(Path(ellipseIn: CGRect(x: at.x - side / 2, y: at.y - side / 2, width: side, height: side)),
                         with: .color(Design.stateWarn))
                ctx.draw(Text(Image(systemName: "arrow.left")).font(.system(size: side * 0.6, weight: .bold))
                    .foregroundColor(.white), at: at)
            }
        }
    }

    private static func paper(_ place: SpanPlace, in area: CGSize) -> CGRect {
        let w = CGFloat(place.columns * place.cellW), h = CGFloat(place.rows * place.cellH)
        let k = min((area.width - 24) / w, (area.height - 24) / h)
        return CGRect(x: (area.width - w * k) / 2, y: (area.height - h * k) / 2, width: w * k, height: h * k)
    }

    /// Exactly the dots that print.
    nonisolated private static func image(_ doc: LabelDocument) -> CGImage? {
        let gray = LabelRenderer.renderGray(doc)
        let dots = gray.pixels.map { $0 < doc.darkThreshold ? UInt8(0) : 255 }
        guard let data = CGDataProvider(data: Data(dots) as CFData) else { return nil }
        return CGImage(width: gray.width, height: gray.height, bitsPerComponent: 8, bitsPerPixel: 8,
                       bytesPerRow: gray.width, space: CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: data,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// Label edges and numbers, also used by the preview in the image editor.
    static func drawCuts(_ ctx: inout GraphicsContext, paper: CGRect, columns: Int, rows: Int) {
        guard columns * rows > 1 else { return }
        let w = paper.width / CGFloat(columns), h = paper.height / CGFloat(rows)
        var cuts = Path()
        for c in 1..<columns {
            let x = paper.minX + CGFloat(c) * w
            cuts.move(to: CGPoint(x: x, y: paper.minY)); cuts.addLine(to: CGPoint(x: x, y: paper.maxY))
        }
        for r in 1..<rows {
            let y = paper.minY + CGFloat(r) * h
            cuts.move(to: CGPoint(x: paper.minX, y: y)); cuts.addLine(to: CGPoint(x: paper.maxX, y: y))
        }
        // White under the color: visible on dark parts of the picture too.
        ctx.stroke(cuts, with: .color(.white), lineWidth: 3)
        ctx.stroke(cuts, with: .color(Design.accent), lineWidth: 1.2)

        let side = min(20, w * 0.5, h * 0.5)
        for n in 1...(columns * rows) {
            let tag = CGRect(x: paper.minX + CGFloat((n - 1) % columns) * w + 3,
                             y: paper.minY + CGFloat((n - 1) / columns) * h + 3, width: side, height: side)
            ctx.fill(Path(roundedRect: tag, cornerRadius: 4), with: .color(Design.accentFill))
            ctx.draw(Text("\(n)").font(.system(size: side * 0.55, weight: .bold)).foregroundColor(.white),
                     at: CGPoint(x: tag.midX, y: tag.midY))
        }
    }
}

// MARK: - Print all

/// Prints the whole picture or all boards; stops the job while it runs. Absent
/// when there is only one label to print.
struct PrintSetButton: View {
    @ObservedObject var model: PrintModel

    var body: some View {
        if model.printing, model.canStop {
            button(model.stopRequested ? L.stopping : L.stopPrinting, "stop.fill") { model.stopPrinting() }
                .disabled(model.stopRequested)
        } else if let count = model.printSetCount {
            let onePaper = model.printSetHasOnePaper
            let title = model.boardSet.spanBoards.isEmpty ? L.printAllBoards(count) : L.printSpan(count)
            button(title, "square.grid.2x2") { model.printSet() }
                .disabled(!model.connected || model.printing || !onePaper)
                .opacity(model.connected && onePaper ? 1 : 0.4)
                .help(onePaper ? "" : L.mixedPapers)
        }
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                Text(title).font(.designValue).lineLimit(1)
            }
            .foregroundStyle(Design.accent)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 8).fill(Design.accentSubtle))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
