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
// Rotation. `rotation` turns the content clockwise around its middle, and an
// element's box (x, y, dotsWidth, dotsHeight) is the upright box around the
// turned content. Dragging, snapping, aligning and the paper limits therefore
// work on rotated elements without knowing about it. "Content" below is the
// unturned text / code / picture.

import CoreGraphics
import Foundation

extension LabelElement {
    static func normalizedRotation(_ degrees: Int) -> Int { ((degrees % 360) + 360) % 360 }

    /// Exact at quarter turns, so those map print dots 1:1.
    var turn: (cos: CGFloat, sin: CGFloat) {
        switch rotation {
        case 0: return (1, 0)
        case 90: return (0, 1)
        case 180: return (-1, 0)
        case 270: return (0, -1)
        default:
            let a = CGFloat(rotation) * .pi / 180
            return (cos(a), sin(a))
        }
    }

    var isQuarterTurn: Bool { rotation % 90 == 0 }

    /// Upright box around `w` × `h` content.
    func turnedBox(_ w: Int, _ h: Int) -> (w: Int, h: Int) {
        guard rotation != 0 else { return (w, h) }
        let c = abs(turn.cos), s = abs(turn.sin), w = CGFloat(w), h = CGFloat(h)
        return (Int((w * c + h * s - 1e-6).rounded(.up)), Int((w * s + h * c - 1e-6).rounded(.up)))
    }

    /// Whether a point (dots, relative to the middle of the box) is on the
    /// content, `margin` dots of tolerance included.
    func contentContains(_ p: CGPoint, margin: CGFloat, printableWidth: Int) -> Bool {
        let x = p.x * turn.cos + p.y * turn.sin, y = p.y * turn.cos - p.x * turn.sin
        let (w, h) = contentSize(printableWidth: printableWidth)
        return abs(x) <= CGFloat(w) / 2 + margin && abs(y) <= CGFloat(h) / 2 + margin
    }

    // MARK: Turning

    /// Angle for a drag of the rotation handle, y pointing down. Counts how far
    /// the pointer went around `middle`, so grabbing the handle never jumps.
    func rotationForDrag(from start: CGPoint, to end: CGPoint, stepped: Bool, around middle: CGPoint) -> Int {
        // A click must not snap the angle.
        guard hypot(end.x - start.x, end.y - start.y) >= 3 else { return rotation }
        func angle(_ p: CGPoint) -> CGFloat { atan2(p.y - middle.y, p.x - middle.x) * 180 / .pi }
        var degrees = CGFloat(rotation) + angle(end) - angle(start)
        if stepped {
            degrees = (degrees / 15).rounded() * 15
        } else if abs(degrees - (degrees / 90).rounded() * 90) < 4 {
            degrees = (degrees / 90).rounded() * 90   // easy to get straight again
        }
        return Self.normalizedRotation(Int(degrees.rounded()))
    }

    /// Wrap width of turned "auto" text: the paper's length in the direction of
    /// the text. Stored in `width`, because it depends on the paper height.
    static func autoWrap(rotation: Int, in doc: LabelDocument) -> Int {
        var el = LabelElement(kind: .text)
        el.rotation = rotation
        let (w, h) = LabelRenderer.contentSize(doc)
        let length = min(CGFloat(w) / max(abs(el.turn.cos), 0.001), CGFloat(h) / max(abs(el.turn.sin), 0.001))
        return max(32, (Int(length) - 8) / 16 * 16)
    }

    var hasAutoWrap: Bool { rotation == 0 ? width == 0 : autoWidth }

    /// Wrap width chosen by hand, 0 = automatic.
    mutating func setWrapWidth(_ new: Int, in doc: LabelDocument) {
        autoWidth = new == 0 && rotation != 0
        width = autoWidth ? Self.autoWrap(rotation: rotation, in: doc) : new
    }

    /// Turned around its middle, made smaller if it no longer fits the paper and
    /// moved back inside. Call it on the element from before the gesture: the
    /// diagonal needs the most room, and a turn through it should not shrink.
    func rotated(to degrees: Int, in doc: LabelDocument) -> LabelElement {
        let degrees = Self.normalizedRotation(degrees)
        guard degrees != rotation else { return self }
        let printable = LabelRenderer.paperWidthDots(doc)
        let paper = LabelRenderer.contentSize(doc)
        let midX = CGFloat(x) + CGFloat(dotsWidth(printableWidth: printable)) / 2
        let midY = CGFloat(y) + CGFloat(dotsHeight(printableWidth: printable)) / 2
        var el = self
        el.rotation = degrees
        if kind == .text { el.setWrapWidth(hasAutoWrap ? 0 : width, in: doc) }
        func place() {
            // Half dots go to the even one: always rounding up would creep with every turn.
            let w = el.dotsWidth(printableWidth: printable)
            el.x = max(0, min(Int((midX - CGFloat(w) / 2).rounded(.toNearestOrEven)), paper.width - w))
            // After x: upright automatic text wraps depending on it.
            let h = el.dotsHeight(printableWidth: printable)
            el.y = max(0, min(Int((midY - CGFloat(h) / 2).rounded(.toNearestOrEven)), paper.height - h))
        }
        place()
        for _ in 0..<8 {
            let k = min(CGFloat(paper.width) / CGFloat(max(1, el.dotsWidth(printableWidth: printable))),
                        CGFloat(paper.height) / CGFloat(max(1, el.dotsHeight(printableWidth: printable))))
            guard k < 1 else { break }
            el.shrink(by: k)
            place()
        }
        return el
    }

    /// Down to the smallest size the inspector allows.
    private mutating func shrink(by k: CGFloat) {
        switch kind {
        case .text:
            fontSize = max(min(fontSize, CanvasResize.minFontSize), fontSize * k)
            if width > 0 { width = max(CanvasResize.minWrapWidth, Int(CGFloat(width) * k)) }
        case .qr, .barcode:
            size = max(min(size, CanvasResize.minCodeSize), Int(CGFloat(size) * k))
        case .image, .shape:
            size = max(1, Int(CGFloat(size) * k))
        }
    }
}
