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
// Built-in shapes. The canvas and the print raster fill the same path, so the
// preview matches the print.

import CoreGraphics

enum ShapeKind: String, Codable, CaseIterable {
    case rectangle, roundedRectangle, ellipse, triangle, diamond, hexagon, star

    var label: String {
        switch self {
        case .rectangle: return L.shapeRectangle
        case .roundedRectangle: return L.shapeRoundedRectangle
        case .ellipse: return L.shapeEllipse
        case .triangle: return L.shapeTriangle
        case .diamond: return L.shapeDiamond
        case .hexagon: return L.shapeHexagon
        case .star: return L.shapeStar
        }
    }

    /// SF Symbol for menus and the layer list.
    func symbol(filled: Bool) -> String {
        let name: String
        switch self {
        case .rectangle: name = "square"
        case .roundedRectangle: name = "app"
        case .ellipse: name = "circle"
        case .triangle: name = "triangle"
        case .diamond: name = "diamond"
        case .hexagon: name = "hexagon"
        case .star: name = "star"
        }
        return filled ? name + ".fill" : name
    }

    /// Outline touching all four sides of a `width` × `height` box, y pointing down.
    fileprivate func path(width w: CGFloat, height h: CGFloat) -> CGPath {
        let box = CGRect(x: 0, y: 0, width: w, height: h)
        let points: [(CGFloat, CGFloat)]
        switch self {
        case .rectangle: return CGPath(rect: box, transform: nil)
        case .ellipse: return CGPath(ellipseIn: box, transform: nil)
        case .roundedRectangle:
            let r = min(w, h) * 0.2
            return CGPath(roundedRect: box, cornerWidth: r, cornerHeight: r, transform: nil)
        case .triangle: points = [(0.5, 0), (1, 1), (0, 1)]
        case .diamond: points = [(0.5, 0), (1, 0.5), (0.5, 1), (0, 0.5)]
        case .hexagon: points = [(0.25, 0), (0.75, 0), (1, 0.5), (0.75, 1), (0.25, 1), (0, 0.5)]
        case .star:
            // Five points, inner radius of a regular pentagram, stretched to the box.
            let raw = (0..<10).map { i -> CGPoint in
                let a = CGFloat(i) * .pi / 5, r: CGFloat = i % 2 == 0 ? 1 : 0.381966
                return CGPoint(x: r * sin(a), y: -r * cos(a))
            }
            let (x0, x1) = (raw.map(\.x).min()!, raw.map(\.x).max()!)
            let (y0, y1) = (raw.map(\.y).min()!, raw.map(\.y).max()!)
            points = raw.map { (($0.x - x0) / (x1 - x0), ($0.y - y0) / (y1 - y0)) }
        }
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0 * w, y: $0.1 * h) })
        path.closeSubpath()
        return path
    }
}

extension LabelElement {
    static let shapeLineRange = 1...40
    static let minShapeSide = 8

    init(shape: ShapeKind, filled: Bool) {
        self.init(kind: .shape, size: 80)
        self.shape = shape
        self.shapeFilled = filled
    }

    /// Area to fill with black for a box of this size, top-left origin. The line
    /// of a hollow shape lies fully inside the box, so its width never makes the
    /// shape larger than its selection frame.
    func shapePath(width: Int, height: Int) -> CGPath {
        let outline = shape.path(width: CGFloat(width), height: CGFloat(height))
        guard !shapeFilled else { return outline }
        return outline.copy(strokingWithWidth: CGFloat(shapeLine) * 2, lineCap: .butt,
                            lineJoin: .miter, miterLimit: 20)
            .intersection(outline)
    }
}
