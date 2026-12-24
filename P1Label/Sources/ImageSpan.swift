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
// One picture across several labels: the printed size decides how many labels
// it covers, and each label becomes a board. Pure functions, no UI, so the unit
// tests compile them standalone. The controls are in ImageEditor.swift.
//
// The picture is turned into print dots once, as a whole, and then cut at the
// label edges. Halftoning each label on its own would show at every seam.

import CoreGraphics
import Foundation

struct ImageSpan: Equatable {
    /// Most labels in each direction.
    static let maxCount = 8

    /// Printable area of one label, in dots.
    let cellW: Int, cellH: Int
    let crop: CGRect
    /// Printed size of the cropped picture, in dots, and its limits.
    let width: Int, height: Int
    let widthRange: ClosedRange<Double>
    private let aspect: Double   // height / width before rounding to dots

    /// `fullWidth` is the wanted width (dots) of the uncropped picture, so that
    /// cropping keeps the scale; nil = the default size on a single label.
    init(source: CGSize, crop: CGRect, fullWidth: Double?, in doc: LabelDocument) {
        let cell = LabelRenderer.contentSize(doc)
        (cellW, cellH) = cell
        self.crop = crop
        let aspect = Double(crop.height * source.height / (crop.width * source.width))
        self.aspect = aspect
        let limit = Double(Self.maxCount)
        let most = max(1, min(Double(cell.width) * limit, Double(cell.height) * limit / aspect))
        let least = Double(CanvasResize.minImageWidth(aspect: aspect, turned: false, paper: cell))
        let range = min(least, most / 2)...most
        widthRange = range
        let wanted = fullWidth.map { range.clamp($0 * Double(crop.width)) }
            ?? Double(ImageEditing.defaultWidth(aspect: aspect, in: doc))
        let w = max(1, Int(wanted.rounded())), h = max(1, Int((wanted * aspect).rounded()))
        if w <= cell.width, h <= cell.height {
            // One label: a normal image element, whose height follows its whole width.
            width = max(1, min(w, Int(Double(cell.height) / aspect + 1e-6)))
            height = min(max(1, Int((Double(width) * aspect).rounded())), cell.height)
        } else {
            width = w
            height = min(h, cell.height * Self.maxCount)
        }
    }

    var columns: Int { (width + cellW - 1) / cellW }
    var rows: Int { (height + cellH - 1) / cellH }
    var count: Int { columns * rows }

    /// Where the picture sits on the labels laid side by side: in the middle.
    var frame: CGRect {
        CGRect(x: (columns * cellW - width) / 2, y: (rows * cellH - height) / 2, width: width, height: height)
    }

    // MARK: Choosing a size

    /// Sticks to a width where the picture exactly fills whole labels, so a hair
    /// too much does not cost another row or column.
    func snapped(_ wanted: Double) -> Double {
        let fills = (1...Self.maxCount).flatMap { [Double($0 * cellW), Double($0 * cellH) / aspect] }
            .filter(widthRange.contains)
        guard let near = fills.min(by: { abs($0 - wanted) < abs($1 - wanted) }),
              abs(near - wanted) < wanted * 0.02 else { return wanted }
        return near
    }

    /// The largest part of `base` that fills `columns` × `rows` labels completely.
    func filling(columns: Int, rows: Int, from base: CGRect, source: CGSize) -> (crop: CGRect, fullWidth: Double) {
        let target = CGFloat(rows * cellH) / CGFloat(columns * cellW)
        let aspect = base.height * source.height / (base.width * source.width)
        let w = base.width * min(1, aspect / target), h = base.height * min(1, target / aspect)
        return (CGRect(x: base.midX - w / 2, y: base.midY - h / 2, width: w, height: h),
                Double(columns * cellW) / Double(w))
    }

    // MARK: Output

    /// The whole picture as black and white print dots.
    func dots(_ img: CGImage, dither: Bool, brightness: Int) -> CGImage? {
        guard let ctx = LabelRenderer.grayContext(width: width, height: height) else { return nil }
        let fullW = CGFloat(width) / crop.width, fullH = CGFloat(height) / crop.height
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: -crop.minX * fullW, y: -(1 - crop.maxY) * fullH, width: fullW, height: fullH))
        LabelRenderer.toDots(ctx, dither: dither, brightness: brightness)
        return ctx.makeImage()
    }

    struct Tile {
        let row: Int, column: Int   // from 0
        let element: LabelElement
    }

    /// One element per label, row by row. They hold finished dots, so they print
    /// as line art: halftoning or lightening them again would change nothing.
    func tiles(of dots: CGImage, name: String) -> [Tile]? {
        var tiles: [Tile] = []
        for row in 0..<rows {
            for column in 0..<columns {
                let cell = CGRect(x: column * cellW, y: row * cellH, width: cellW, height: cellH)
                let part = frame.intersection(cell)
                guard let img = dots.cropping(to: part.offsetBy(dx: -frame.minX, dy: -frame.minY)),
                      let png = ImageEditing.encode(img, .png) else { return nil }
                var el = LabelElement(kind: .image, x: Int(part.minX - cell.minX), y: Int(part.minY - cell.minY),
                                      text: name, size: img.width)
                el.imageData = png
                el.imageAspect = Double(img.height) / Double(img.width)
                el.dither = false
                tiles.append(Tile(row: row, column: column, element: el))
            }
        }
        return tiles
    }
}
