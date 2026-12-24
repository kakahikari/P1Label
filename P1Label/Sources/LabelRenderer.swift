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
// Label model + renderer: free-layout elements rendered into a 1-bit raster
// using CoreGraphics / CoreText / CoreImage.

import AppKit
import CoreImage
import CoreText
import ImageIO

// MARK: - Element model

struct LabelElement: Identifiable, Equatable, Codable {
    enum Kind: String, Codable, CaseIterable {
        case text, qr, barcode, image, shape
        var label: String {
            switch self {
            case .text: return L.text
            case .qr: return L.qrCode
            case .barcode: return L.barcode
            case .image: return L.image
            case .shape: return L.shape
            }
        }
    }

    var id = UUID()
    var kind: Kind
    var x: Int = 4            // dots from paper-left
    var y: Int = 4            // dots from paper-top
    var text: String = ""
    var fontSize: CGFloat = 24   // dots (203dpi ≈ 8 dots/mm)
    var bold: Bool = false
    /// Font family name; nil = system font.
    var fontFamily: String? = nil
    /// Extra space between characters, in % of the font size (0 = as designed).
    var tracking: Int = 0
    /// Vertical glyph scale in % (100 = as designed); the width is unaffected.
    var textHeight: Int = 100
    var size: Int = 96           // QR side / barcode height / image, shape width in dots
    var width: Int = 0           // text wrap width in dots; 0 = to paper edge
    /// Clockwise, 0..<360. See ElementRotation.swift.
    var rotation: Int = 0
    /// Turned text only: `width` was chosen automatically, see `autoWrap`.
    var autoWidth: Bool = false
    /// 图层显隐（设计规格 v2 §5.6）：隐藏元素不参与打印与命中测试。
    var hidden: Bool = false
    /// 二维码纠错等级 L/M/Q/H（渲染侧参数，不动协议）；nil = 默认 M。
    var errorCorrection: String? = nil
    /// Image elements only: the grayscale PNG that prints (ImageEditing.render).
    /// Stored inside the document so labels survive the original file moving.
    var imageData: Data? = nil
    var imageAspect: Double = 1  // height / width, also of shapes
    var dither: Bool = true      // true = halftone (photos), false = threshold (line art)
    var brightness: Int = 0      // -100 (darker) ... 100 (lighter)

    /// What `imageData` was made from, so the picture can be edited again: the
    /// uncropped color source, nil in labels saved before the image editor.
    var imageSource: Data? = nil
    var imageCrop = ImageEditing.fullCrop   // fraction of the source, top-left origin
    var imageCutout: Bool = false           // background removed
    /// Unrounded width (dots) of the uncropped picture, so repeated crops do not
    /// add up rounding errors. Only trusted while it still explains `size`.
    var imageFullWidth: Double? = nil

    /// Shape elements only.
    var shape = ShapeKind.rectangle
    var shapeFilled: Bool = true
    var shapeLine: Int = 4                  // line width in dots when hollow

    static let trackingRange = -20...100
    static let textHeightRange = 50...300
    static let imageAspectRange = 0.001...1000
    static let brightnessRange = -100...100
    /// Longest image side accepted from a file; the largest paper is 800 dots.
    static let maxImageDots = 1000.0

    enum CodingKeys: String, CodingKey {
        case id, kind, x, y, text, fontSize, bold, size, width, hidden, errorCorrection
        case fontFamily, tracking, textHeight
        case imageData, imageAspect, dither, brightness
        case imageSource, imageCrop, imageCutout, imageFullWidth
        case shape, shapeFilled, shapeLine
        case rotation, autoWidth
    }

    init(kind: Kind, x: Int = 4, y: Int = 4, text: String = "", fontSize: CGFloat = 24,
         bold: Bool = false, size: Int = 96, width: Int = 0,
         hidden: Bool = false, errorCorrection: String? = nil) {
        self.kind = kind; self.x = x; self.y = y; self.text = text
        self.fontSize = fontSize; self.bold = bold; self.size = size; self.width = width
        self.hidden = hidden; self.errorCorrection = errorCorrection
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try c.decode(Kind.self, forKey: .kind)
        x = try c.decodeIfPresent(Int.self, forKey: .x) ?? 4
        y = try c.decodeIfPresent(Int.self, forKey: .y) ?? 4
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        fontSize = try c.decodeIfPresent(CGFloat.self, forKey: .fontSize) ?? 24
        bold = try c.decodeIfPresent(Bool.self, forKey: .bold) ?? false
        fontFamily = try c.decodeIfPresent(String.self, forKey: .fontFamily)
        tracking = Self.trackingRange.clamp(try c.decodeIfPresent(Int.self, forKey: .tracking) ?? 0)
        textHeight = Self.textHeightRange.clamp(try c.decodeIfPresent(Int.self, forKey: .textHeight) ?? 100)
        size = try c.decodeIfPresent(Int.self, forKey: .size) ?? 96
        width = try c.decodeIfPresent(Int.self, forKey: .width) ?? 0
        hidden = try c.decodeIfPresent(Bool.self, forKey: .hidden) ?? false
        errorCorrection = try c.decodeIfPresent(String.self, forKey: .errorCorrection)
        imageData = try c.decodeIfPresent(Data.self, forKey: .imageData)
        imageAspect = Self.imageAspectRange.clamp(try c.decodeIfPresent(Double.self, forKey: .imageAspect) ?? 1)
        dither = try c.decodeIfPresent(Bool.self, forKey: .dither) ?? true
        brightness = Self.brightnessRange.clamp(try c.decodeIfPresent(Int.self, forKey: .brightness) ?? 0)
        imageSource = try c.decodeIfPresent(Data.self, forKey: .imageSource)
        imageCrop = ImageEditing.validCrop(
            try c.decodeIfPresent(CGRect.self, forKey: .imageCrop) ?? ImageEditing.fullCrop)
        imageCutout = try c.decodeIfPresent(Bool.self, forKey: .imageCutout) ?? false
        imageFullWidth = (try c.decodeIfPresent(Double.self, forKey: .imageFullWidth))
            .map { min(max($0, 1), Self.maxImageDots / Double(ImageEditing.minCrop) * 2) }
        rotation = Self.normalizedRotation(try c.decodeIfPresent(Int.self, forKey: .rotation) ?? 0)
        autoWidth = try c.decodeIfPresent(Bool.self, forKey: .autoWidth) ?? false
        shape = try c.decodeIfPresent(ShapeKind.self, forKey: .shape) ?? .rectangle
        shapeFilled = try c.decodeIfPresent(Bool.self, forKey: .shapeFilled) ?? true
        shapeLine = Self.shapeLineRange.clamp(try c.decodeIfPresent(Int.self, forKey: .shapeLine) ?? 4)
        // Limit width and height together: each may be in range while their
        // product is a bitmap of a billion pixels.
        if kind == .image || kind == .shape {
            size = min(max(size, 1), max(1, Int(Self.maxImageDots / max(imageAspect, 1))))
        }
    }

    /// Image height in dots for a given width; aspect ratio is always kept.
    func imageHeight(width: Int) -> Int {
        max(1, Int((Double(width) * imageAspect).rounded()))
    }

    // printableWidth defaults to the full head width (legacy behavior); callers
    // that know the document pass the doc's actual printable width so auto wrap
    // and clamps match what the raster will keep.
    func dotsHeight(printableWidth: Int = LabelDocument.paperWidthDots) -> Int {
        displayHeight(fontSize: fontSize, size: size, x: x, printableWidth: printableWidth)
    }

    func dotsWidth(printableWidth: Int = LabelDocument.paperWidthDots) -> Int {
        displayWidth(fontSize: fontSize, size: size, x: x, printableWidth: printableWidth)
    }

    /// Size before rotation.
    func contentSize(printableWidth: Int) -> (w: Int, h: Int) {
        (contentWidth(fontSize: fontSize, size: size, x: x, width: width, printableWidth: printableWidth),
         contentHeight(fontSize: fontSize, size: size, x: x, width: width, printableWidth: printableWidth))
    }

    func wrapWidth(printableWidth: Int = LabelDocument.paperWidthDots) -> Int {
        wrapWidth(at: x, printableWidth: printableWidth)
    }

    func wrapWidth(at xPos: Int, width overrideWidth: Int? = nil,
                   printableWidth: Int = LabelDocument.paperWidthDots) -> Int {
        let w = overrideWidth ?? width
        if w > 0 { return w }
        // bucket auto width to 16-dot steps: x changes every frame while dragging,
        // and an exact width would defeat the CoreText measurement cache
        // Turned text has its real auto width in `width`, see LabelElement.autoWrap.
        let raw = max(32, printableWidth - (rotation == 0 ? xPos : 0) - 8)
        return max(32, (raw / 16) * 16)
    }

    // Preview-aware display helpers (used by the canvas during live drags).
    // `width` overrides the stored wrap width so an in-flight edge-handle drag
    // previews its pending value without touching the document.
    func displayWidth(fontSize: CGFloat, size: Int, x xPos: Int, width: Int? = nil,
                      printableWidth: Int = LabelDocument.paperWidthDots) -> Int {
        let w = contentWidth(fontSize: fontSize, size: size, x: xPos, width: width, printableWidth: printableWidth)
        guard rotation != 0 else { return w }
        return turnedBox(w, contentHeight(fontSize: fontSize, size: size, x: xPos, width: width,
                                          printableWidth: printableWidth)).w
    }

    func displayHeight(fontSize: CGFloat, size: Int, x xPos: Int, width: Int? = nil,
                       printableWidth: Int = LabelDocument.paperWidthDots) -> Int {
        let h = contentHeight(fontSize: fontSize, size: size, x: xPos, width: width, printableWidth: printableWidth)
        guard rotation != 0 else { return h }
        return turnedBox(contentWidth(fontSize: fontSize, size: size, x: xPos, width: width,
                                      printableWidth: printableWidth), h).h
    }

    private func contentWidth(fontSize: CGFloat, size: Int, x xPos: Int, width: Int?, printableWidth: Int) -> Int {
        switch kind {
        case .qr, .image, .shape: return size
        case .barcode: return LabelRenderer.barcodeWidth(text: text, height: size)
        case .text:
            let w = wrapWidth(at: xPos, width: width, printableWidth: printableWidth)
            // 框宽贴合墨迹（v1 行为）：换行宽只影响排版，不撑大选区。
            return min(w, LabelRenderer.measureText(self, fontSize: fontSize, width: w).1)
        }
    }

    private func contentHeight(fontSize: CGFloat, size: Int, x xPos: Int, width: Int?, printableWidth: Int) -> Int {
        switch kind {
        case .qr, .barcode: return size
        case .image, .shape: return imageHeight(width: size)
        case .text:
            return LabelRenderer.measureText(self, fontSize: fontSize,
                                             width: wrapWidth(at: xPos, width: width,
                                                              printableWidth: printableWidth)).0
        }
    }
}

extension ClosedRange {
    func clamp(_ v: Bound) -> Bound { Swift.min(Swift.max(v, lowerBound), upperBound) }
}

// MARK: - Label document (paper + elements)

struct LabelDocument: Codable, Equatable {
    /// PaperPreset the paper values came from; nil = hand-edited ("自定义").
    /// Optional + default keeps archives saved before presets decodable.
    var presetID: String? = nil
    var widthMM: Double = 40
    var heightMM: Double = 30
    /// Paper type + gap live in the document (not app state) so they survive
    /// relaunch — printing with a stale type sends gap-feed commands to the
    /// wrong paper and misprints on real hardware.
    var isDieCut: Bool = true
    var gapLenMM: Double = 3
    var marginTopMM: Double = 0
    var marginBottomMM: Double = 0
    var darkThreshold: UInt8 = 128
    var rasterWidth: Int = 384
    var leftPadDots: Int = 68
    /// Dots at the right end of the head that stay unused.
    var rightInsetDots: Int = LabelDocument.defaultRightInset
    var elements: [LabelElement] = LabelDocument.defaultElements()

    enum CodingKeys: String, CodingKey {
        case presetID, widthMM, heightMM, isDieCut, gapLenMM
        case marginTopMM, marginBottomMM, darkThreshold, rasterWidth, leftPadDots
        case rightInsetDots, elements
    }

    init() {}

    /// decodeIfPresent throughout: archives written before a field existed
    /// fall back to the defaults above instead of failing the whole document.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        presetID = try c.decodeIfPresent(String.self, forKey: .presetID)
        widthMM = try c.decodeIfPresent(Double.self, forKey: .widthMM) ?? 40
        heightMM = try c.decodeIfPresent(Double.self, forKey: .heightMM) ?? 30
        isDieCut = try c.decodeIfPresent(Bool.self, forKey: .isDieCut) ?? true
        gapLenMM = try c.decodeIfPresent(Double.self, forKey: .gapLenMM) ?? 3
        marginTopMM = try c.decodeIfPresent(Double.self, forKey: .marginTopMM) ?? 0
        marginBottomMM = try c.decodeIfPresent(Double.self, forKey: .marginBottomMM) ?? 0
        darkThreshold = try c.decodeIfPresent(UInt8.self, forKey: .darkThreshold) ?? 128
        rasterWidth = try c.decodeIfPresent(Int.self, forKey: .rasterWidth) ?? 384
        leftPadDots = try c.decodeIfPresent(Int.self, forKey: .leftPadDots) ?? 68
        rightInsetDots = try c.decodeIfPresent(Int.self, forKey: .rightInsetDots) ?? Self.defaultRightInset
        elements = try c.decodeIfPresent([LabelElement].self, forKey: .elements)
                ?? LabelDocument.defaultElements()
    }

    static let paperWidthDots = 384
    /// 12 is what every label printed with so far. On 40 mm paper the head still
    /// covers the paper there, so 0 should print closer to the right edge; not
    /// yet confirmed on a real printer.
    static let defaultRightInset = 12
    static let maxRightInset = 40

    static func defaultElements() -> [LabelElement] {
        [
            LabelElement(kind: .text, x: 6, y: 8, text: "HELLO P1", fontSize: 30, bold: true),
            LabelElement(kind: .qr, x: 210, y: 40, text: "https://example.com", size: 80),
        ]
    }
}

// MARK: - Renderer

enum LabelRenderer {
    static let dotsPerMM = 8.0 // 203 dpi ≈ 8 dots/mm

    // MARK: Measurement / image caches (dragging re-renders every frame)
    private static let cacheLock = NSLock()
    private static var textCache: [String: (h: Int, w: Int)] = [:]
    private static var textPreviewCache: [String: CGImage?] = [:]
    /// A zoomed-in preview can take 100 MB, so this cache is limited by size.
    /// A single larger preview is still kept: re-rendering it on every canvas
    /// redraw would cost more than holding that one image.
    private static var textPreviewBytes = 0
    static let maxTextPreviewBytes = 128 << 20
    private static var barWCache: [String: Int] = [:]
    private static var qrImageCache: [String: CGImage?] = [:]
    private static var barcodeImageCache: [String: CGImage?] = [:]

    private static func trimCaches() {
        guard textCache.count > 256 || barWCache.count > 256
                || qrImageCache.count > 128 || barcodeImageCache.count > 128
                || textPreviewCache.count > 128 else { return }
        textCache.removeAll(); barWCache.removeAll()
        qrImageCache.removeAll(); barcodeImageCache.removeAll()
        textPreviewCache.removeAll(); textPreviewBytes = 0
    }

    static func paperWidthDots(_ doc: LabelDocument) -> Int {
        doc.rasterWidth - doc.leftPadDots - doc.rightInsetDots
    }

    /// Bitmap canvas size in dots.
    static func contentSize(_ doc: LabelDocument) -> (width: Int, height: Int) {
        let w = min(Int((doc.widthMM * dotsPerMM).rounded()), paperWidthDots(doc))
        let h = Int(((doc.heightMM - doc.marginTopMM - doc.marginBottomMM) * dotsPerMM).rounded())
        return (w, max(h, 8))
    }

    /// Render the label to grayscale pixels (0 = black, 255 = white), row-major,
    /// memory row 0 = top of the label (matches raster order).
    static func renderGray(_ doc: LabelDocument) -> (pixels: [UInt8], width: Int, height: Int) {
        let (w, h) = contentSize(doc)
        let printable = paperWidthDots(doc)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return ([UInt8](repeating: 255, count: w * h), w, h) }

        ctx.setFillColor(gray: 1.0, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        for el in doc.elements where !el.hidden {
            let ew = el.dotsWidth(printableWidth: printable)
            let eh = el.dotsHeight(printableWidth: printable)
            // element top-left (el.x, el.y) in top-down dots → CG bottom-left rect
            var rect = CGRect(x: CGFloat(el.x), y: CGFloat(h - el.y - eh),
                              width: CGFloat(ew), height: CGFloat(eh))
            // Turn the page around the middle of the box, then draw upright.
            // Pictures come with the rotation already in their bitmap.
            let turned = el.rotation != 0 && el.kind != .image
            if turned {
                let (c, s) = el.turn, size = el.contentSize(printableWidth: printable)
                ctx.saveGState()
                ctx.concatenate(CGAffineTransform(a: c, b: -s, c: s, d: c, tx: rect.midX, ty: rect.midY))
                rect = CGRect(x: -CGFloat(size.w) / 2, y: -CGFloat(size.h) / 2,
                              width: CGFloat(size.w), height: CGFloat(size.h))
            }
            defer { if turned { ctx.restoreGState() } }
            // Off the dot grid: turn a finer code image, without its white box.
            let codeScale: CGFloat = el.isQuarterTurn ? 1 : 4
            switch el.kind {
            case .text:
                drawText(el, in: rect, ctx: ctx)
            case .qr:
                if let qr = qrImage(text: el.text, size: el.size, pixelScale: codeScale,
                                    correction: el.errorCorrection) {
                    ctx.draw(qr, in: rect)
                }
            case .barcode:
                if let bar = barcodeImage(text: el.text, height: el.size, pixelScale: codeScale) {
                    ctx.draw(bar, in: rect)
                }
            case .image:
                // Already 1-bit at print resolution: copy dots 1:1, no resampling.
                if let img = imageBitmap(el, width: el.size) {
                    ctx.saveGState()
                    ctx.interpolationQuality = .none
                    ctx.draw(img, in: rect)
                    ctx.restoreGState()
                }
            case .shape:
                ctx.saveGState()
                ctx.translateBy(x: rect.minX, y: rect.maxY)
                ctx.scaleBy(x: 1, y: -1)   // the path has y pointing down
                ctx.addPath(el.shapePath(width: Int(rect.width), height: Int(rect.height)))
                ctx.setFillColor(gray: 0, alpha: 1)
                ctx.fillPath()
                ctx.restoreGState()
            }
        }

        guard let data = ctx.data else { return ([UInt8](repeating: 255, count: w * h), w, h) }
        let ptr = data.bindMemory(to: UInt8.self, capacity: w * h)
        var pixels = [UInt8](repeating: 0, count: w * h)
        for i in 0..<(w * h) { pixels[i] = ptr[i] }
        return (pixels, w, h)
    }

    // MARK: Text

    /// Resolved through descriptors (not NSFontManager) because printing renders
    /// off the main thread. nil = the family is not installed on this Mac.
    static func familyFont(_ family: String, size: CGFloat, bold: Bool) -> NSFont? {
        let regular = NSFontDescriptor(fontAttributes: [.family: family])
        // Many CJK families have a single weight: fall back to it, see attributedText.
        return (bold ? NSFont(descriptor: regular.withSymbolicTraits(.bold), size: size) : nil)
            ?? NSFont(descriptor: regular, size: size)
    }

    static func font(_ el: LabelElement) -> NSFont {
        el.fontFamily.flatMap { familyFont($0, size: el.fontSize, bold: el.bold) }
            ?? NSFont.systemFont(ofSize: el.fontSize, weight: el.bold ? .bold : .regular)
    }

    private static func kern(_ el: LabelElement) -> CGFloat {
        el.fontSize * CGFloat(el.tracking) / 100
    }

    static func attributedText(_ el: LabelElement) -> NSAttributedString {
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byWordWrapping
        let font = font(el)
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: NSColor.black, .paragraphStyle: para,
        ]
        if el.tracking != 0 { attrs[.kern] = kern(el) }
        // The family has no bold face: thicken the outline instead, so the
        // bold switch always does something (negative = stroke and fill).
        if el.bold, !font.fontDescriptor.symbolicTraits.contains(.bold) { attrs[.strokeWidth] = -4 }
        return NSAttributedString(string: el.text, attributes: attrs)
    }

    private static func cacheKey(_ el: LabelElement, width: Int) -> String {
        "\(el.text)|\(el.fontSize)|\(el.bold)|\(el.fontFamily ?? "")|\(el.tracking)|\(el.textHeight)|\(width)"
    }

    /// Measure wrapped text height (and used width) in dots. `fontSize`
    /// overrides the element's own during live resizes.
    static func measureText(_ element: LabelElement, fontSize: CGFloat? = nil, width: Int) -> (Int, Int) {
        guard !element.text.isEmpty else { return (0, 0) }
        var el = element
        if let fontSize { el.fontSize = fontSize }
        let key = cacheKey(el, width: width)
        cacheLock.lock(); defer { cacheLock.unlock() }
        if let hit = textCache[key] { return hit }
        let attr = attributedText(el)
        let framesetter = CTFramesetterCreateWithAttributedString(attr)
        // CoreText also adds the kern after the last character of a line. Lay
        // out with that much extra room and leave it out of the box, otherwise
        // wide spacing pads the box and tight spacing cuts the last character.
        let kern = kern(el)
        let size = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter, CFRange(location: 0, length: attr.length), nil,
            CGSize(width: max(1, CGFloat(width) + kern), height: .greatestFiniteMagnitude), nil)
        var height = max(Int(size.height.rounded(.up)), Int(el.fontSize))
        if el.textHeight != 100 {
            height = max(1, Int((Double(height * el.textHeight) / 100).rounded(.up)))
        }
        let result = (height, Int((size.width - kern).rounded(.up)))
        textCache[key] = result
        trimCaches()
        return result
    }

    /// Room around the text box, in dots, for glyphs that reach outside their
    /// metrics (script and display fonts). The system font needs none, which
    /// also keeps its print raster byte-identical.
    static func textBleed(_ el: LabelElement) -> Int {
        el.fontFamily == nil ? 0 : Int((el.fontSize * CGFloat(max(100, el.textHeight)) / 100).rounded(.up))
    }

    static func drawText(_ el: LabelElement, in rect: CGRect, ctx: CGContext) {
        guard !el.text.isEmpty else { return }
        let attr = attributedText(el)
        let framesetter = CTFramesetterCreateWithAttributedString(attr)
        let bleed = CGFloat(textBleed(el))
        ctx.saveGState()
        ctx.clip(to: CGRect(x: rect.minX - bleed, y: rect.minY - bleed,
                            width: rect.width + bleed * 2, height: rect.height + bleed + 2000))
        // Text height: stretch the drawing upward from the bottom of the box,
        // so line breaks and widths stay those of the unscaled layout.
        let stretch = CGFloat(el.textHeight) / 100
        if stretch != 1 {
            ctx.translateBy(x: 0, y: rect.minY)
            ctx.scaleBy(x: 1, y: stretch)
            ctx.translateBy(x: 0, y: -rect.minY)
        }
        // grow the frame downward without limit so nothing clips
        let path = CGPath(rect: CGRect(x: rect.minX, y: rect.minY - 2000,
                                       width: max(1, rect.width + kern(el)),
                                       height: rect.height / stretch + 2000), transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attr.length), path, nil)
        CTFrameDraw(frame, ctx)
        ctx.restoreGState()
    }

    /// Canvas-preview text rendered by the SAME CoreText framesetter pipeline
    /// as the print raster (design spec v2 §6.5, G4 "预览=打印"). SwiftUI Text
    /// breaks lines differently for CJK long copy — this replaces it.
    ///
    /// Returns a transparent-backed black-on-clear bitmap of `width`-dot
    /// wrapped text at `pixelScale` px/dot, covering the text box plus
    /// `textBleed` on every side. `pixelScale` is bucketed by the caller so
    /// zooming doesn't thrash the cache.
    static func textPreviewImage(_ el: LabelElement, width: Int, pixelScale: CGFloat) -> CGImage? {
        guard !el.text.isEmpty, width > 0, pixelScale > 0 else { return nil }
        cacheLock.lock()
        let key = "\(cacheKey(el, width: width))|\(pixelScale)"
        if let hit = textPreviewCache[key] { cacheLock.unlock(); return hit }
        cacheLock.unlock()

        let (hDots, measuredW) = measureText(el, width: width)
        let wDots = min(width, measuredW)   // same box as the print raster
        guard wDots > 0, hDots > 0 else { return nil }
        let bleed = textBleed(el)
        let pw = max(1, Int((CGFloat(wDots + bleed * 2) * pixelScale).rounded(.up)))
        let ph = max(1, Int((CGFloat(hDots + bleed * 2) * pixelScale).rounded(.up)))
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8,
                                  bytesPerRow: pw * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.scaleBy(x: pixelScale, y: pixelScale)
        drawText(el, in: CGRect(x: bleed, y: bleed, width: wDots, height: hDots), ctx: ctx)
        guard let img = ctx.makeImage() else { return nil }

        cacheLock.lock()
        let bytes = img.bytesPerRow * img.height
        if textPreviewBytes + bytes > maxTextPreviewBytes {
            textPreviewCache.removeAll(); textPreviewBytes = 0
        }
        textPreviewCache[key] = img
        textPreviewBytes += bytes
        trimCaches()
        cacheLock.unlock()
        return img
    }

    // MARK: Raster + page encoding

    /// Threshold grayscale into 1-bit raster rows (MSB first, 1 = black),
    /// applying the calibrated left padding so content lands on the paper.
    static func rasterRows(_ gray: (pixels: [UInt8], width: Int, height: Int), _ doc: LabelDocument) -> [[UInt8]] {
        let (px, w, h) = gray
        let byteWidth = (doc.rasterWidth + 7) / 8
        var rows: [[UInt8]] = []
        for y in 0..<h {
            var row = [UInt8](repeating: 0, count: byteWidth)
            for x in 0..<w {
                if px[y * w + x] < doc.darkThreshold {
                    let sx = x + doc.leftPadDots
                    if sx < doc.rasterWidth {
                        row[sx / 8] |= UInt8(0x80) >> UInt8(sx % 8)
                    }
                }
            }
            rows.append(row)
        }
        return rows
    }

    /// Full LPAPI page payload, repeated `copies` times with distinct page keys.
    static func pagePayload(_ doc: LabelDocument, pageKey: Int, copies: Int,
                            gapType: UInt8, gapLenHundredthsMM: Int) -> [UInt8] {
        let gray = renderGray(doc)
        let rows = rasterRows(gray, doc)
        let byteWidth = (doc.rasterWidth + 7) / 8
        // Row body is byte-identical for every copy (only the page key differs),
        // so encode it once.
        let body = LPAPI.encodeRows(rows)
        var out: [UInt8] = []
        for i in 0..<max(copies, 1) {
            out += LPAPI.frame(LPAPI.pageStart, [UInt8(((pageKey + i) >> 8) & 0xFF), UInt8((pageKey + i) & 0xFF)])
            if gapType > 0 {
                out += LPAPI.frame(LPAPI.gapTypeCmd, [gapType])
                out += LPAPI.frame(LPAPI.gapLenCmd, LPAPI.ebv(gapLenHundredthsMM))
            }
            out += LPAPI.frame(LPAPI.pageWidth, LPAPI.ebv(byteWidth))
            out += body
            out += [0x0C]
        }
        return out
    }

    // MARK: Images

    /// White-filled 8-bit grayscale bitmap context.
    static func grayContext(width: Int, height: Int) -> CGContext? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx
    }

    /// Keyed by the full data (not its hash): Data only hashes a prefix.
    private struct ImageKey: Hashable {
        let data: Data
        let width: Int, height: Int
        let dither: Bool
        let brightness: Int
        let rotation: Int
    }
    private static var imageCache: [ImageKey: CGImage] = [:]

    /// Pure black-on-clear bitmap, one pixel per print dot. The canvas and the
    /// print raster both draw this, so the preview shows the exact dots.
    /// `width` is that of the upright picture; a rotated one comes back turned,
    /// in the size of its box, because turning finished dots would garble them.
    static func imageBitmap(_ el: LabelElement, width: Int) -> CGImage? {
        guard let data = el.imageData, width > 0 else { return nil }
        let height = el.imageHeight(width: width)
        let key = ImageKey(data: data, width: width, height: height,
                           dither: el.dither, brightness: el.brightness, rotation: el.rotation)
        cacheLock.lock()
        if let hit = imageCache[key] { cacheLock.unlock(); return hit }
        cacheLock.unlock()

        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil),
              let ctx = grayContext(width: el.turnedBox(width, height).w,
                                    height: el.turnedBox(width, height).h) else { return nil }
        ctx.interpolationQuality = .high
        if el.rotation == 0 {
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: width, height: height))
        } else {
            let (c, s) = el.turn
            ctx.concatenate(CGAffineTransform(a: c, b: -s, c: s, d: c,
                                              tx: CGFloat(ctx.width) / 2, ty: CGFloat(ctx.height) / 2))
            ctx.draw(img, in: CGRect(x: -CGFloat(width) / 2, y: -CGFloat(height) / 2,
                                     width: CGFloat(width), height: CGFloat(height)))
        }
        toDots(ctx, dither: el.dither, brightness: el.brightness)
        guard let mono = ctx.makeImage(), let result = blackOnClear(mono) else { return nil }
        cacheLock.lock()
        if imageCache.count > 64 { imageCache.removeAll() }
        imageCache[key] = result
        cacheLock.unlock()
        return result
    }

    /// Turn a `grayContext` into pure black and white, one pixel per print dot.
    static func toDots(_ ctx: CGContext, dither: Bool, brightness: Int) {
        let (cols, rows) = (ctx.width, ctx.height)
        guard let base = ctx.data else { return }
        let px = base.assumingMemoryBound(to: UInt8.self)

        // Gamma rather than an offset: pure black and white stay pure, so a
        // white background never picks up stray dots.
        let gamma = pow(2, -Double(brightness) / 50)
        let levels = (0...255).map { Float(pow(Double($0) / 255, gamma) * 255) }
        var g = (0..<(cols * rows)).map { levels[Int(px[$0])] }
        for y in 0..<rows {
            for x in 0..<cols {
                let i = y * cols + x
                let out: Float = g[i] < 128 ? 0 : 255
                if dither {   // Floyd–Steinberg error diffusion
                    let err = g[i] - out
                    if x + 1 < cols { g[i + 1] += err * 7 / 16 }
                    if y + 1 < rows {
                        if x > 0 { g[i + cols - 1] += err * 3 / 16 }
                        g[i + cols] += err * 5 / 16
                        if x + 1 < cols { g[i + cols + 1] += err / 16 }
                    }
                }
                px[i] = UInt8(out)
            }
        }
    }

    // MARK: CoreImage generators

    /// `pixelScale` > 1 renders a hi-res source for the canvas preview (the
    /// 1× default keeps the print raster byte-identical), and converts the
    /// output to black-on-clear so elements stack without an opaque white box.
    static func qrImage(text: String, size: Int, pixelScale: CGFloat = 1,
                        correction: String? = nil) -> CGImage? {
        guard !text.isEmpty else { return nil }
        let level = correction?.uppercased() ?? "M"
        cacheLock.lock()
        if let hit = qrImageCache["\(text)|\(size)|\(pixelScale)|\(level)"] { cacheLock.unlock(); return hit }
        cacheLock.unlock()
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue(level, forKey: "inputCorrectionLevel")
        guard let out = filter.outputImage,
              var img = ciToCG(out, size: CGSize(width: size, height: size), pixelScale: pixelScale) else {
            return nil
        }
        if pixelScale > 1 { img = Self.blackOnClear(img) ?? img }
        cacheLock.lock(); qrImageCache["\(text)|\(size)|\(pixelScale)|\(level)"] = img; trimCaches(); cacheLock.unlock()
        return img
    }

    /// See qrImage for the pixelScale contract.
    static func barcodeImage(text: String, height: Int, pixelScale: CGFloat = 1) -> CGImage? {
        guard !text.isEmpty else { return nil }
        cacheLock.lock()
        if let hit = barcodeImageCache["\(text)|\(height)|\(pixelScale)"] { cacheLock.unlock(); return hit }
        cacheLock.unlock()
        guard let filter = CIFilter(name: "CICode128BarcodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue(2.0, forKey: "inputQuietSpace")
        guard let out = filter.outputImage,
              var img = ciToCG(out, size: CGSize(width: 800, height: height), pixelScale: pixelScale) else {
            return nil
        }
        if pixelScale > 1 { img = Self.blackOnClear(img) ?? img }
        cacheLock.lock(); barcodeImageCache["\(text)|\(height)|\(pixelScale)"] = img; trimCaches(); cacheLock.unlock()
        return img
    }

    static func barcodeWidth(text: String, height: Int) -> Int {
        guard let cg = barcodeImage(text: text, height: height) else { return height }
        return max(cg.width * height / max(cg.height, 1), height / 2)
    }

    /// CIContext creation is expensive — share one (it is thread-safe for rendering).
    private static let ciContext = CIContext()

    /// Convert a hi-res black-on-white code image to black-on-clear: alpha =
    /// 255 − gray, RGB = 0. Done in CoreGraphics — CIColorMatrix poisons the
    /// render (its extent goes infinite and createCGImage returns nil).
    private static func blackOnClear(_ gray: CGImage) -> CGImage? {
        let w = gray.width, h = gray.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.draw(gray, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let base = ctx.data else { return nil }
        let g = base.assumingMemoryBound(to: UInt8.self)
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let o = (y * w + x) * 4
                rgba[o + 3] = 255 - g[y * w + x]   // dark → opaque black
            }
        }
        return rgba.withUnsafeBytes { raw in
            guard let prov = CGDataProvider(data: Data(bytes: raw.baseAddress!, count: w * h * 4) as CFData)
            else { return nil }
            return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                           bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                           provider: prov, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
    }

    private static func ciToCG(_ ci: CIImage, size: CGSize, pixelScale: CGFloat = 1) -> CGImage? {
        let target = CGSize(width: size.width * pixelScale, height: size.height * pixelScale)
        let scale = min(target.width / ci.extent.width, target.height / ci.extent.height)
        if !scale.isFinite || scale <= 0 { return nil }
        let scaled = ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let snap = CGRect(x: 0, y: 0, width: scaled.extent.width.rounded(), height: scaled.extent.height.rounded())
        return ciContext.createCGImage(scaled, from: snap)
    }
}
