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
// Image editing: file → stored source → optional background removal → crop →
// the grayscale picture that prints. Pure functions, no UI, so the unit tests
// compile them standalone. The editor window is ImageEditor.swift.

import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

enum ImageEditing {
    static let fullCrop = CGRect(x: 0, y: 0, width: 1, height: 1)
    /// Smallest crop, as a fraction of each side.
    static let minCrop: CGFloat = 0.05

    /// Kept with the element so a placed picture can be edited again. Larger than
    /// what prints (384 dots) so that a crop still has detail left.
    private static let maxSourcePixels = 1024
    /// For a new picture in the editor: enough for eight 40 mm labels in a row.
    private static let maxEditorPixels = 2432
    private static let maxPrintPixels = 512
    /// Above this a lossless source is a photo: store it as JPEG instead.
    private static let maxLosslessBytes = 400_000

    // MARK: Source

    /// Decode an image file into the stored source: EXIF orientation applied,
    /// transparency flattened onto white (white does not print), in color
    /// because background removal works better on color.
    static func makeSource(_ file: Data) -> Data? {
        guard let flat = flatten(file, maxPixels: maxSourcePixels), let png = encode(flat, .png) else { return nil }
        return png.count <= maxLosslessBytes ? png : encode(flat, .jpeg) ?? png
    }

    /// The same picture in more detail. Not stored: only a picture across
    /// several labels needs it, and that is cut up when it is added.
    static func makeEditorSource(_ file: Data) -> CGImage? { flatten(file, maxPixels: maxEditorPixels) }

    private static func flatten(_ file: Data, maxPixels: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(file as CFData, nil),
              let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
              ] as CFDictionary),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: img.width, height: img.height,
                                  bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        let rect = CGRect(x: 0, y: 0, width: img.width, height: img.height)
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(rect)
        ctx.draw(img, in: rect)
        return ctx.makeImage()
    }

    static func decode(_ data: Data) -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil)
            .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }

    static func encode(_ img: CGImage, _ type: UTType) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    // MARK: Background removal

    /// Subject masks need macOS 14; the app itself runs on 13.
    static var canRemoveBackground: Bool {
        if #available(macOS 14.0, *) { return true }
        return false
    }

    /// The picture with everything but its subjects turned white. Runs on this
    /// Mac (Vision), nothing is uploaded. Nil when no subject stands out.
    /// Slow: call it off the main thread.
    static func removeBackground(_ img: CGImage) throws -> CGImage? {
        guard #available(macOS 14.0, *) else { return nil }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: img)
        try handler.perform([request])
        guard let found = request.results?.first, !found.allInstances.isEmpty else { return nil }
        let mask = try found.generateScaledMaskForImage(forInstances: found.allInstances, from: handler)
        let input = CIImage(cgImage: img)
        let blend = CIFilter.blendWithMask()
        blend.inputImage = input
        blend.backgroundImage = CIImage(color: .white).cropped(to: input.extent)
        blend.maskImage = CIImage(cvPixelBuffer: mask)
        return blend.outputImage.flatMap { CIContext().createCGImage($0, from: input.extent) }
    }

    // MARK: Crop

    /// Limits a crop read from a file to something renderable.
    static func validCrop(_ r: CGRect) -> CGRect {
        let c = r.standardized.intersection(fullCrop)
        return c.isNull || c.width < minCrop / 2 || c.height < minCrop / 2 ? fullCrop : c
    }

    /// `handle` is the grabbed point of the crop frame, 0 / 0.5 / 1 per axis:
    /// (0, 0) is the top-left corner, (1, 0.5) the right edge and (0.5, 0.5) the
    /// middle, which moves the frame. `delta` is a fraction of the picture.
    static func dragCrop(_ r: CGRect, handle: CGPoint, delta: CGSize) -> CGRect {
        if handle == CGPoint(x: 0.5, y: 0.5) {
            return CGRect(x: min(max(r.minX + delta.width, 0), 1 - r.width),
                          y: min(max(r.minY + delta.height, 0), 1 - r.height),
                          width: r.width, height: r.height)
        }
        func axis(_ lo: CGFloat, _ hi: CGFloat, _ h: CGFloat, _ d: CGFloat) -> (CGFloat, CGFloat) {
            // Whole-pixel crops of small pictures can already be below the minimum.
            let least = min(minCrop, hi - lo)
            switch h {
            case 0: return (min(max(lo + d, 0), hi - least), hi)
            case 1: return (lo, max(min(hi + d, 1), lo + least))
            default: return (lo, hi)
            }
        }
        let (x0, x1) = axis(r.minX, r.maxX, handle.x, delta.width)
        let (y0, y1) = axis(r.minY, r.maxY, handle.y, delta.height)
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    /// Grab points on the crop frame: corners and edge middles, see dragCrop.
    static let cropHandles: [CGPoint] = [
        CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 1),
        CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1), CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5),
    ]

    /// What a press at `p` grabs on a frame shown at `frame` (points).
    static func cropHandle(at p: CGPoint, in frame: CGRect) -> CGPoint? {
        let reach: CGFloat = 14, middle = CGPoint(x: 0.5, y: 0.5)
        // The middle always moves the frame, however small it has become.
        if frame.insetBy(dx: min(reach, frame.width / 4), dy: min(reach, frame.height / 4)).contains(p) {
            return middle
        }
        func distance(_ h: CGPoint) -> CGFloat {
            hypot(frame.minX + h.x * frame.width - p.x, frame.minY + h.y * frame.height - p.y)
        }
        if let near = cropHandles.min(by: { distance($0) < distance($1) }), distance(near) <= reach {
            return near
        }
        return frame.contains(p) ? middle : nil
    }

    /// The whole source pixels a crop covers, at least one.
    private static func pixels(_ crop: CGRect, of img: CGImage) -> CGRect {
        let w = CGFloat(img.width), h = CGFloat(img.height)
        // Tiny pictures: rounding must not move the start past the last pixel.
        let x = min((crop.minX * w).rounded(), w - 1), y = min((crop.minY * h).rounded(), h - 1)
        return CGRect(x: x, y: y, width: max(1, (crop.maxX * w).rounded() - x),
                      height: max(1, (crop.maxY * h).rounded() - y))
    }

    /// The crop that `pixels` really takes, as fractions again.
    private static func aligned(_ crop: CGRect, to img: CGImage) -> CGRect {
        let w = CGFloat(img.width), h = CGFloat(img.height), px = pixels(crop, of: img)
        return CGRect(x: px.minX / w, y: px.minY / h, width: px.width / w, height: px.height / h)
    }

    /// Cropped, grayscale, no larger than printing needs.
    static func render(_ img: CGImage, crop: CGRect) -> (png: Data, aspect: Double)? {
        guard let part = img.cropping(to: pixels(crop, of: img)) else { return nil }
        let k = min(1, CGFloat(maxPrintPixels) / CGFloat(max(part.width, part.height)))
        let outW = max(1, Int((CGFloat(part.width) * k).rounded()))
        let outH = max(1, Int((CGFloat(part.height) * k).rounded()))
        guard let ctx = LabelRenderer.grayContext(width: outW, height: outH) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(part, in: CGRect(x: 0, y: 0, width: outW, height: outH))
        guard let png = ctx.makeImage().flatMap({ encode($0, .png) }) else { return nil }
        return (png, Double(part.height) / Double(part.width))
    }

    // MARK: Element

    /// Largest image width (dots) whose whole picture still fits the paper.
    static func maxWidth(aspect: Double, turn: (cos: CGFloat, sin: CGFloat) = (1, 0),
                         in doc: LabelDocument) -> Int {
        let (wDots, hDots) = LabelRenderer.contentSize(doc)
        let c = Double(abs(turn.cos)), s = Double(abs(turn.sin))
        return max(CanvasResize.minImageWidth(aspect: aspect, turned: s != 0, paper: (wDots, hDots)),
                   min(Int(Double(wDots) / max(c + aspect * s, 0.001)),
                       Int(Double(hDots) / max(s + aspect * c, 0.001))))
    }

    /// 預設佔可放大範圍的六成，留空間給其他元素
    static func defaultWidth(aspect: Double, in doc: LabelDocument) -> Int {
        max(1, maxWidth(aspect: aspect, in: doc) * 6 / 10)
    }

    /// The element as it will be on the label. `draft` carries the wanted crop
    /// and settings, `picture` is its source (background removed if wanted) and
    /// `original` the element being edited, nil for a new one. Without a picture
    /// (background removal unavailable) an edited element keeps what it prints now.
    static func finish(_ draft: LabelElement, picture: CGImage?, original: LabelElement?,
                       in doc: LabelDocument) -> LabelElement? {
        guard let picture else { return original == nil ? nil : draft }
        guard let (png, aspect) = render(picture, crop: draft.imageCrop) else { return nil }
        var el = draft
        el.imageData = png
        // Remember what was really cut out, or the offsets below would not match it.
        el.imageCrop = aligned(draft.imageCrop, to: picture)
        el.imageAspect = aspect
        guard let old = original else {
            // imageFullWidth: the size chosen in the editor, if any.
            el.size = draft.imageFullWidth.map {
                min(max(1, Int(($0 * el.imageCrop.width).rounded())), maxWidth(aspect: aspect, in: doc))
            } ?? defaultWidth(aspect: aspect, in: doc)
            return el
        }
        // Labels saved by earlier builds hold unaligned crops: compare like with like.
        let oldCrop = aligned(old.imageCrop, to: picture)
        guard el.imageCrop != oldCrop else { return el }
        // A new crop keeps the printed scale, and what stays visible stays put.
        // Same limits as the resize handle and the inspector.
        func width(_ full: Double, _ crop: CGRect, _ aspect: Double) -> Int {
            let least = CanvasResize.minImageWidth(aspect: aspect, turned: el.rotation != 0,
                                                   paper: LabelRenderer.contentSize(doc))
            return min(max(least, Int((full * crop.width).rounded())), maxWidth(aspect: aspect, turn: el.turn, in: doc))
        }
        var fullW = Double(old.size) / oldCrop.width
        if let known = old.imageFullWidth, width(known, oldCrop, old.imageAspect) == old.size {
            fullW = known   // not resized since: free of rounding
        }
        let fullH = fullW * Double(picture.height) / Double(picture.width)
        el.imageFullWidth = fullW
        el.size = width(fullW, el.imageCrop, aspect)
        // Paper size, not the head's width: the paper can be narrower.
        let (wDots, hDots) = LabelRenderer.contentSize(doc)
        guard el.rotation == 0 else {
            // The same, along the turned axes and measured between the middles.
            let dx = (el.imageCrop.midX - oldCrop.midX) * fullW
            let dy = (el.imageCrop.midY - oldCrop.midY) * fullH
            let (c, s) = el.turn
            let midX = CGFloat(old.x) + CGFloat(old.dotsWidth()) / 2 + dx * c - dy * s
            let midY = CGFloat(old.y) + CGFloat(old.dotsHeight()) / 2 + dx * s + dy * c
            let (boxW, boxH) = (el.dotsWidth(), el.dotsHeight())
            el.x = max(0, min(Int((midX - CGFloat(boxW) / 2).rounded()), wDots - boxW))
            el.y = max(0, min(Int((midY - CGFloat(boxH) / 2).rounded()), hDots - boxH))
            return el
        }
        // Round each offset from the uncropped corner, not their difference:
        // otherwise every edit adds its own rounding error.
        func shift(_ new: CGFloat, _ old: CGFloat, _ full: Double) -> Int {
            Int((new * full).rounded()) - Int((old * full).rounded())
        }
        let x = old.x + shift(el.imageCrop.minX, oldCrop.minX, fullW)
        let y = old.y + shift(el.imageCrop.minY, oldCrop.minY, fullH)
        el.x = max(0, min(x, wDots - el.size))
        el.y = max(0, min(y, hDots - el.imageHeight(width: el.size)))
        return el
    }
}
