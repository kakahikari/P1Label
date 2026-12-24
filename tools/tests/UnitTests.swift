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
// Standalone unit tests for pure-Swift P1Label modules (LPAPI, HistoryStack,
// PaperPreset, LabelRenderer, CanvasResize, LabelBoards). Run via `tools/run_tests.sh`.

import CoreGraphics
import CoreImage
import Foundation
import ImageIO

private var passed = 0
private var failed = 0

private func check(_ cond: Bool, _ msg: String, file: StaticString = #file, line: UInt = #line) {
    if cond {
        passed += 1
    } else {
        failed += 1
        fputs("FAIL \(file):\(line): \(msg)\n", stderr)
    }
}

private func checkEqual<T: Equatable>(_ a: T, _ b: T, _ msg: String, file: StaticString = #file, line: UInt = #line) {
    if a == b {
        passed += 1
    } else {
        failed += 1
        fputs("FAIL \(file):\(line): \(msg) — got \(a), expected \(b)\n", stderr)
    }
}

// MARK: - LPAPI protocol tests

private func testLPAPI() {
    // EBV 1-byte (< 192) and 2-byte (>= 192)
    checkEqual(LPAPI.ebv(0), [0], "ebv(0)")
    checkEqual(LPAPI.ebv(191), [191], "ebv(191)")
    checkEqual(LPAPI.ebv(192), [192, 192], "ebv(192)")
    checkEqual(LPAPI.ebv(300), [UInt8((300 >> 8) | 192), UInt8(300 & 0xFF)], "ebv(300)")

    // Frame + parsePackages round-trip (short and long payloads)
    let shortFrame = LPAPI.frame(LPAPI.deviceNameCmd, [0x50, 0x31])
    checkEqual(shortFrame, [0x1F, 121, 2, 0x50, 0x31, 0x88], "short frame wire bytes")

    let longPayload = [UInt8](repeating: 0xAB, count: 200)
    let longFrame = LPAPI.frame(LPAPI.softwareVersionCmd, longPayload)
    let stream: [UInt8] = [0x00, 0xFF] + shortFrame + longFrame + [0x1F, 121] // trailing incomplete
    let (pkgs, leftover) = LPAPI.parsePackages(stream)
    checkEqual(pkgs.count, 2, "parsed package count")
    if pkgs.count == 2 {
        checkEqual(pkgs[0].cmd, LPAPI.deviceNameCmd, "pkg 0 cmd")
        checkEqual(pkgs[0].data, [0x50, 0x31], "pkg 0 data")
        checkEqual(pkgs[1].cmd, LPAPI.softwareVersionCmd, "pkg 1 cmd")
        checkEqual(pkgs[1].data, longPayload, "pkg 1 data")
    }
    checkEqual(leftover, [0x1F, 121], "leftover incomplete frame")

    // blankLines splitting at 255
    checkEqual(LPAPI.blankLines(0), [], "blankLines(0)")
    checkEqual(LPAPI.blankLines(10), [27, 74, 10], "blankLines(10)")
    checkEqual(LPAPI.blankLines(260), [27, 74, 255, 27, 74, 5], "blankLines(260)")

    // encodeRows: blank run + repeated non-zero row + trailing zero trimming
    let blank = [UInt8](repeating: 0, count: 4)
    let ink: [UInt8] = [0xFF, 0x80, 0x00, 0x00]
    let encoded = LPAPI.encodeRows([blank, blank, ink, ink, ink])
    let expected: [UInt8] = [27, 74, 2]
        + [LPAPI.start, LPAPI.bitmapPrint, 0, 2, 0xFF, 0x80]
        + [LPAPI.start, LPAPI.bitmapRepeat, 1]
    checkEqual(encoded, expected, "encodeRows blank + repeat + trim")
}

// MARK: - HistoryStack tests

private func testHistoryStack() {
    var stack = HistoryStack()
    var d0 = LabelDocument()
    d0.widthMM = 40
    var d1 = d0; d1.widthMM = 42
    var d2 = d0; d2.widthMM = 44

    let e0 = HistoryEntry(doc: d0, selection: [])
    let e1 = HistoryEntry(doc: d1, selection: [])
    let e2 = HistoryEntry(doc: d2, selection: [])

    check(stack.undo(current: e0) == nil, "empty undo returns nil")
    check(stack.redo(current: e0) == nil, "empty redo returns nil")

    stack.record(e0)
    stack.record(e1)
    let u1 = stack.undo(current: e2)
    checkEqual(u1, e1, "first undo restores e1")
    let u0 = stack.undo(current: e1)
    checkEqual(u0, e0, "second undo restores e0")
    check(stack.undo(current: e0) == nil, "third undo returns nil")

    let r1 = stack.redo(current: e0)
    checkEqual(r1, e1, "redo restores e1")
    // Recording a new mutation clears redo tail.
    stack.record(e1)
    check(stack.redo(current: e2) == nil, "record clears redo stack")

    // Cap at 100 entries
    var capped = HistoryStack()
    for i in 0..<120 {
        var d = LabelDocument()
        d.gapLenMM = Double(i)
        capped.record(HistoryEntry(doc: d, selection: []))
    }
    checkEqual(capped.entries.count, 100, "history stack capped at 100")
    checkEqual(capped.entries.first?.doc.gapLenMM, 20.0, "oldest entries evicted first")
}

// MARK: - PaperSizes & LabelRenderer tests

private func testPaperAndRenderer() {
    let def = LabelDocument()
    let matched = PaperPreset.matching(widthMM: def.widthMM, heightMM: def.heightMM,
                                       isDieCut: def.isDieCut, gapLenMM: def.gapLenMM)
    check(matched != nil, "default 40x30 document matches a paper preset")
    checkEqual(matched?.hardwareVerified, true, "default 40x30 preset is hardwareVerified")

    let sz = LabelRenderer.contentSize(def)
    check(sz.width > 0 && sz.height > 0, "contentSize positive")
    checkEqual(sz.width % 8, 0, "contentSize width byte-aligned")

    let payload = LabelRenderer.pagePayload(def, pageKey: 1, copies: 1,
                                            gapType: 2, gapLenHundredthsMM: 200)
    check(payload.last == 0x0C, "pagePayload terminates with form feed 0x0C")
    check(payload.count > 20, "pagePayload non-trivial")
}

// MARK: - CanvasResize tests

private func testCanvasResize() {
    let doc = LabelDocument()
    let pw = LabelRenderer.paperWidthDots(doc)
    let ph = LabelRenderer.contentSize(doc).height
    let s: CGFloat = 2.0

    guard let textEl = doc.elements.first(where: { $0.kind == .text }) else {
        check(false, "default document has a text element")
        return
    }
    let w0 = textEl.displayWidth(fontSize: textEl.fontSize, size: textEl.size,
                                 x: textEl.x, width: textEl.width, printableWidth: pw)

    // Zero translation -> ratio ~ 1, unchanged fontSize
    if let p0 = CanvasResize.preview(base: textEl, translation: .zero, scale: s,
                                     printableWidth: pw, paperHeight: ph) {
        check(abs(p0.fontSize - textEl.fontSize) < 0.01, "zero drag keeps fontSize")
        checkEqual(p0.limited, false, "zero drag not limited")
    } else {
        check(false, "zero drag preview non-nil")
    }

    // Horizontal grow by +40pt (= +20 dots at s=2): rendered width should track target within 2 dots
    let dxPt: CGFloat = 40
    if let p = CanvasResize.preview(base: textEl, translation: CGSize(width: dxPt, height: 0),
                                    scale: s, printableWidth: pw, paperHeight: ph) {
        let wNew = textEl.displayWidth(fontSize: p.fontSize, size: p.size,
                                       x: textEl.x, width: p.wrapWidth, printableWidth: pw)
        let targetW = CGFloat(w0) + dxPt / s
        check(abs(CGFloat(wNew) - targetW) <= 2.0, "text resize tracks leading axis (got \(wNew), target \(targetW))")
        check(p.fontSize > textEl.fontSize, "grow increases fontSize")
    } else {
        check(false, "grow preview non-nil")
    }

    // Huge drag hits limit and stays inside paper & font bounds
    if let pMax = CanvasResize.preview(base: textEl, translation: CGSize(width: 2000, height: 2000),
                                       scale: s, printableWidth: pw, paperHeight: ph) {
        checkEqual(pMax.limited, true, "huge drag sets limited = true")
        check(pMax.fontSize <= CanvasResize.maxFontSize + 1e-6, "fontSize clamped to max")
        let wNew = textEl.displayWidth(fontSize: pMax.fontSize, size: pMax.size,
                                       x: textEl.x, width: pMax.wrapWidth, printableWidth: pw)
        check(textEl.x + wNew <= pw, "resized box stays inside paper width")
    } else {
        check(false, "huge drag preview non-nil")
    }
}

private func testL10n() {
    checkEqual(L10n.match(["zh-Hant-TW", "en"]), .zhHant, "zh-Hant-TW -> Traditional")
    checkEqual(L10n.match(["zh-TW"]), .zhHant, "zh-TW -> Traditional")
    checkEqual(L10n.match(["zh_HK"]), .zhHant, "zh_HK -> Traditional")
    checkEqual(L10n.match(["zh-Hans-HK"]), .zhHans, "explicit script wins over region")
    checkEqual(L10n.match(["zh-Hans-CN"]), .zhHans, "zh-Hans-CN -> Simplified")
    checkEqual(L10n.match(["zh"]), .zhHans, "bare zh -> Simplified")
    checkEqual(L10n.match(["en-GB", "zh-Hant"]), .en, "first supported language wins")
    checkEqual(L10n.match(["ja-JP", "zh-Hant-TW"]), .zhHant, "unsupported language is skipped")
    checkEqual(L10n.match(["ja-JP"]), .en, "no supported language -> English")
    checkEqual(L10n.match([]), .en, "empty preferences -> English")
    checkEqual(L10n.resolve(.zhHant), .zhHant, "explicit setting ignores the system")
}

// MARK: - Image element tests

/// PNG whose pixels come from `gray(x, y)`; alpha 0 where it returns nil.
private func makePNG(_ w: Int, _ h: Int, _ gray: (Int, Int) -> UInt8?) -> Data {
    var px = [UInt8](repeating: 0, count: w * h * 4)
    for y in 0..<h {
        for x in 0..<w {
            guard let g = gray(x, y) else { continue }
            let o = (y * w + x) * 4
            px[o] = g; px[o + 1] = g; px[o + 2] = g; px[o + 3] = 255
        }
    }
    let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let out = NSMutableData()
    let dest = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    CGImageDestinationFinalize(dest)
    return out as Data
}

private func imageElement(_ file: Data, size: Int) -> LabelElement? {
    guard let source = ImageEditing.makeSource(file), let img = ImageEditing.decode(source),
          let (png, aspect) = ImageEditing.render(img, crop: ImageEditing.fullCrop) else { return nil }
    var el = LabelElement(kind: .image, x: 10, y: 20, size: size)
    el.imageSource = source
    el.imageData = png
    el.imageAspect = aspect
    return el
}

private func testImageElement() {
    check(ImageEditing.makeSource(Data("not an image".utf8)) == nil, "garbage file rejected")

    // Left half black, right half transparent (must flatten to white), 2:1.
    let half = makePNG(200, 100) { x, _ in x < 100 ? 0 : nil }
    guard var el = imageElement(half, size: 80) else { return check(false, "PNG imports") }
    checkEqual(el.dotsWidth(), 80, "image width")
    checkEqual(el.dotsHeight(), 40, "image height keeps aspect")

    var doc = LabelDocument()
    doc.elements = [el]
    let (px, w, _) = LabelRenderer.renderGray(doc)
    let ink = px.indices.filter { px[$0] < doc.darkThreshold }
    checkEqual(ink.count, 40 * 40, "exactly the black half prints")
    check(ink.allSatisfy { (10..<50).contains($0 % w) && (20..<60).contains($0 / w) },
          "ink lands at the element position, right way round")
    check(px.allSatisfy { $0 == 0 || $0 == 255 }, "image raster is pure black/white")

    // Vertical orientation: only the top half is black.
    if let top = imageElement(makePNG(100, 100) { _, y in y < 50 ? 0 : 255 }, size: 40) {
        doc.elements = [top]
        let rows = Set(LabelRenderer.renderGray(doc).pixels.enumerated()
            .filter { $0.element < 128 }.map { $0.offset / w })
        checkEqual(rows, Set(20..<40), "top of the picture prints at the top")
    } else { check(false, "top-half PNG imports") }

    // Mid gray: halftone keeps ~50% ink, threshold is all-or-nothing.
    if var gray = imageElement(makePNG(64, 64) { _, _ in 127 }, size: 64) {
        func inkRatio(_ e: LabelElement) -> Double {
            var d = LabelDocument(); d.elements = [e]
            return Double(LabelRenderer.renderGray(d).pixels.filter { $0 < 128 }.count) / (64 * 64)
        }
        let mid = inkRatio(gray)
        check(abs(mid - 0.5) < 0.05, "dithered mid gray ≈ 50% ink (got \(mid))")
        gray.brightness = 60
        check(inkRatio(gray) < mid - 0.1, "brighter = less ink")
        gray.brightness = 0; gray.dither = false
        checkEqual(inkRatio(gray), 1, "threshold mode is solid")
    } else { check(false, "gray PNG imports") }

    // White background stays clean however dark the setting.
    if var white = imageElement(makePNG(50, 50) { _, _ in 255 }, size: 50) {
        white.brightness = -100
        doc.elements = [white]
        check(LabelRenderer.renderGray(doc).pixels.allSatisfy { $0 == 255 }, "white never picks up dots")
    }

    // Archive round-trip, and archives without the image fields still load.
    el.dither = false; el.brightness = -20
    let data = try! JSONEncoder().encode(el)
    checkEqual(try? JSONDecoder().decode(LabelElement.self, from: data), el, "image element round-trips")
    let legacy = Data(#"{"kind":"qr","text":"a","size":80}"#.utf8)
    check((try? JSONDecoder().decode(LabelElement.self, from: legacy))?.imageData == nil, "legacy element loads")

    // Resize: tracks the pointer, keeps aspect, stops at the paper edge.
    let pw = LabelRenderer.paperWidthDots(doc), ph = LabelRenderer.contentSize(doc).height
    let grown = CanvasResize.preview(base: el, translation: CGSize(width: 200, height: 0), scale: 2,
                                     printableWidth: pw, paperHeight: ph)
    checkEqual(grown?.size, 180, "image resize follows the pointer past the QR limit")
    if let huge = CanvasResize.preview(base: el, translation: CGSize(width: 4000, height: 4000), scale: 2,
                                       printableWidth: pw, paperHeight: ph) {
        check(huge.limited && el.x + huge.size <= pw && el.y + el.imageHeight(width: huge.size) <= ph,
              "image resize stays inside the paper")
    } else { check(false, "huge image drag preview non-nil") }

    // A 1:40 picture has to shrink below 8 dots to fit the height.
    if let tall = imageElement(makePNG(10, 400) { _, _ in 0 }, size: 6) {
        let small = CanvasResize.preview(base: tall, translation: .zero, scale: 2, printableWidth: pw, paperHeight: ph + 20)
        checkEqual(small?.size, 6, "tall image keeps its narrow width")
        checkEqual(CanvasResize.minImageWidth(aspect: 10, turned: false, paper: (304, 16)), 1, "large margins leave little height")
        checkEqual(CanvasResize.minImageWidth(aspect: 1, turned: false, paper: (304, 240)), 8, "normal pictures keep 8 dots")
    } else { check(false, "tall PNG imports") }
}

private func testImageEditing() {
    // Dragging the crop frame: sides stop at the picture and never cross.
    let full = ImageEditing.fullCrop
    func drag(_ r: CGRect, _ hx: CGFloat, _ hy: CGFloat, _ dx: CGFloat, _ dy: CGFloat) -> CGRect {
        ImageEditing.dragCrop(r, handle: CGPoint(x: hx, y: hy), delta: CGSize(width: dx, height: dy))
    }
    let half = drag(full, 0, 0, 0.5, 0.25)
    checkEqual(half, CGRect(x: 0.5, y: 0.25, width: 0.5, height: 0.75), "corner drag")
    checkEqual(drag(full, 1, 0.5, -0.5, 0.3), CGRect(x: 0, y: 0, width: 0.5, height: 1), "edge drag moves one side")
    checkEqual(drag(half, 0.5, 0.5, 9, -9), CGRect(x: 0.5, y: 0, width: 0.5, height: 0.75), "moving stops at the edges")
    check(abs(drag(full, 1, 1, -9, -9).width - ImageEditing.minCrop) < 1e-9, "crop keeps a minimum size")
    checkEqual(drag(half, 0, 0, -9, -9), full, "corner cannot leave the picture")
    let sliver = CGRect(x: 0.25, y: 0, width: 1.0 / 32, height: 1)   // one pixel of 32
    checkEqual(drag(sliver, 1, 0.5, 0, 0), sliver, "pressing a handle changes nothing")
    checkEqual(drag(sliver, 0, 0.5, 0, 0), sliver, "pressing the left handle changes nothing")

    let small = CGRect(x: 100, y: 100, width: 17, height: 17), large = CGRect(x: 0, y: 0, width: 300, height: 200)
    checkEqual(ImageEditing.cropHandle(at: CGPoint(x: 108, y: 108), in: small), CGPoint(x: 0.5, y: 0.5), "small frame can be moved")
    checkEqual(ImageEditing.cropHandle(at: CGPoint(x: 100, y: 100), in: small), CGPoint(x: 0, y: 0), "small frame can be resized")
    checkEqual(ImageEditing.cropHandle(at: CGPoint(x: 295, y: 108), in: large), CGPoint(x: 1, y: 0.5), "edge handle")
    checkEqual(ImageEditing.cropHandle(at: CGPoint(x: 150, y: 100), in: large), CGPoint(x: 0.5, y: 0.5), "middle moves")
    check(ImageEditing.cropHandle(at: CGPoint(x: 400, y: 100), in: large) == nil, "outside grabs nothing")

    checkEqual(ImageEditing.validCrop(CGRect(x: -5, y: 3, width: 1, height: 1)), full, "crop outside the picture is dropped")
    checkEqual(ImageEditing.validCrop(CGRect(x: 0.5, y: 0.5, width: 9, height: 9)),
               CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5), "crop is cut to the picture")

    // Top-left quarter black: cropping to it prints solid, the opposite one blank.
    let file = makePNG(200, 100) { x, y in x < 100 && y < 50 ? 0 : 255 }
    guard let source = ImageEditing.makeSource(file), let img = ImageEditing.decode(source) else {
        return check(false, "source decodes")
    }
    var doc = LabelDocument()
    var draft = LabelElement(kind: .image)
    draft.imageSource = source
    func inked(_ el: LabelElement?) -> Int {
        guard let el else { return -1 }
        var d = LabelDocument(); d.elements = [el]
        return LabelRenderer.renderGray(d).pixels.filter { $0 < 128 }.count
    }
    guard var placed = ImageEditing.finish(draft, picture: img, original: nil, in: doc) else {
        return check(false, "new image finishes")
    }
    checkEqual(placed.imageAspect, 0.5, "aspect from the source")
    placed.x = 20; placed.y = 40; placed.size = 160   // whole picture: 160×80 dots
    doc.elements = [placed]

    var edit = placed
    edit.imageCrop = CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
    let black = ImageEditing.finish(edit, picture: img, original: placed, in: doc)
    checkEqual(black.map { [$0.x, $0.y, $0.size, $0.dotsHeight()] }, [20, 40, 80, 40], "crop keeps the printed scale")
    checkEqual(inked(black), 80 * 40, "cropped part prints")

    edit.imageCrop = CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
    let white = ImageEditing.finish(edit, picture: img, original: placed, in: doc)
    checkEqual(white.map { [$0.x, $0.y, $0.size] }, [100, 80, 80], "what stays visible stays put")
    checkEqual(inked(white), 0, "cropped-away part does not print")

    // Editing again starts from the whole picture, so a crop can be undone.
    if let black {
        var back = black
        back.imageCrop = full
        var restored = ImageEditing.finish(back, picture: img, original: black, in: doc)
        checkEqual(restored?.imageFullWidth, 160, "full width is remembered")
        restored?.imageFullWidth = nil
        checkEqual(restored, placed, "resetting the crop restores the image")
        let data = try! JSONEncoder().encode(black)
        checkEqual(try? JSONDecoder().decode(LabelElement.self, from: data), black, "crop and source round-trip")
    }

    // Files from before the editor.
    let old = Data(#"{"kind":"image","size":80,"imageAspect":1,"dither":true}"#.utf8)
    let loaded = try? JSONDecoder().decode(LabelElement.self, from: old)
    check(loaded?.imageCrop == full && loaded?.imageSource == nil && loaded?.imageCutout == false, "older image loads")

    // Sizes that do not divide evenly survive any number of crops.
    var odd = placed
    odd.size = 89; odd.x = 31; odd.y = 7
    var cropped = odd
    for crop in [CGRect(x: 0, y: 0, width: 0.05, height: 1), CGRect(x: 0.4, y: 0.3, width: 0.37, height: 0.61), full] {
        var next = cropped
        next.imageCrop = crop
        guard let done = ImageEditing.finish(next, picture: img, original: cropped, in: doc) else {
            check(false, "repeated crop finishes"); break
        }
        cropped = done
    }
    checkEqual([cropped.size, cropped.x, cropped.y], [89, 31, 7], "cropping back and forth does not drift")

    // Neither do positions when the frame keeps moving the same way.
    cropped = odd
    for x in [0.05, 0.10, 0.15, 0.20, 0.0] {
        var next = cropped
        next.imageCrop = CGRect(x: x, y: x, width: x == 0 ? 1 : 0.5, height: x == 0 ? 1 : 0.5)
        cropped = ImageEditing.finish(next, picture: img, original: cropped, in: doc) ?? cropped
    }
    checkEqual([cropped.size, cropped.x, cropped.y], [89, 31, 7], "moving the frame does not drift")

    // Tiny pictures: a crop covers whole pixels, so offsets match what is drawn.
    if let tiny = ImageEditing.makeSource(makePNG(8, 8) { _, _ in 0 }).flatMap(ImageEditing.decode) {
        var strip = LabelElement(kind: .image, x: 0, y: 0)
        strip.imageCrop = CGRect(x: 0, y: 0, width: 0.05, height: 1)
        if var first = ImageEditing.finish(strip, picture: tiny, original: nil, in: doc) {
            first.x = 0; first.y = 0; first.size = 10
            var lower = first
            lower.imageCrop = CGRect(x: first.imageCrop.minX, y: 0.5, width: first.imageCrop.width, height: 0.5)
            let done = ImageEditing.finish(lower, picture: tiny, original: first, in: doc)
            checkEqual(done.map { [$0.size, $0.dotsHeight(), $0.y] }, [10, 40, 40], "half of a tiny strip moves by half")
            // Saved before crops were aligned to pixels: other edits keep the size.
            var older = first
            older.imageCrop = CGRect(x: 0, y: 0, width: 0.05, height: 1)
            var lighter = older
            lighter.brightness = 20
            checkEqual(ImageEditing.finish(lighter, picture: tiny, original: older, in: doc)?.size, 10,
                       "editing only the brightness keeps the size")
        } else { check(false, "tiny strip finishes") }
    } else { check(false, "tiny image imports") }

    // A crop too small for the resize controls is enlarged, and still undoable.
    for size in [8, 80] {
        var whole = placed
        whole.size = size; whole.x = 0; whole.y = 0
        var part = whole
        part.imageCrop = CGRect(x: 0.5, y: 0.5, width: 0.05, height: 0.1)
        guard let small = ImageEditing.finish(part, picture: img, original: whole, in: doc) else {
            check(false, "small crop finishes"); continue
        }
        checkEqual(small.size, 8, "small crop stays within the resize range (\(size))")
        var back = small
        back.imageCrop = full
        checkEqual(ImageEditing.finish(back, picture: img, original: small, in: doc)?.size, size,
                   "small crop can be undone (\(size))")
    }

    // Background removal unavailable: other edits keep the printed picture.
    var cut = placed
    cut.imageCutout = true
    var lighterCut = cut
    lighterCut.brightness = 30
    checkEqual(ImageEditing.finish(lighterCut, picture: nil, original: cut, in: doc), lighterCut, "stored cutout is kept")
    check(ImageEditing.finish(draft, picture: nil, original: nil, in: doc) == nil, "a new image needs a picture")

    // Paper narrower than the head (20 mm = 160 dots): growing the crop must not
    // push the picture past the paper's edge.
    var narrow = LabelDocument()
    narrow.widthMM = 20
    var right = placed
    right.imageCrop = CGRect(x: 0, y: 0, width: 0.5, height: 1); right.size = 50; right.imageAspect = 1; right.x = 100
    var wider = right
    wider.imageCrop = full
    if let grown = ImageEditing.finish(wider, picture: img, original: right, in: narrow) {
        checkEqual(grown.size, 100, "grown crop keeps the scale")
        check(grown.x + grown.size <= 160, "picture stays on narrow paper (x \(grown.x))")
    } else { check(false, "grown crop finishes") }

    // Tiny pictures: the last sliver still holds a pixel.
    if let tiny = ImageEditing.makeSource(makePNG(8, 8) { _, _ in 0 }).flatMap(ImageEditing.decode) {
        check(ImageEditing.render(tiny, crop: CGRect(x: 0.95, y: 0.95, width: 0.05, height: 0.05)) != nil,
              "crop at the far edge of a tiny picture renders")
    } else { check(false, "tiny image imports") }

    // Noise does not compress: stored as JPEG, within 1024 px.
    var seed: UInt32 = 1
    let noise = makePNG(1500, 900) { _, _ in seed = seed &* 1_664_525 &+ 1_013_904_223; return UInt8(seed >> 24) }
    if let big = ImageEditing.makeSource(noise), let i = ImageEditing.decode(big) {
        check(big.starts(with: [0xFF, 0xD8]), "photo source is JPEG")
        checkEqual([i.width, i.height], [1024, 614], "source is scaled down")
    } else { check(false, "large image imports") }
}

// MARK: - Text style tests

private func inkDots(_ el: LabelElement) -> [(x: Int, y: Int)] {
    var doc = LabelDocument()
    doc.elements = [el]
    let (px, w, _) = LabelRenderer.renderGray(doc)
    return px.indices.filter { px[$0] < 128 }.map { ($0 % w, $0 / w) }
}

private func testTextStyle() {
    let base = LabelElement(kind: .text, x: 40, y: 60, text: "標籤 ABC", fontSize: 30)
    let w0 = base.dotsWidth(), h0 = base.dotsHeight()

    // Font family
    var el = base
    el.fontFamily = "Courier"
    check(inkDots(el).map(\.x) != inkDots(base).map(\.x), "font family changes the print")
    el.fontFamily = "No Such Font"
    checkEqual(inkDots(el).map(\.x), inkDots(base).map(\.x), "missing font falls back to the system font")
    el.fontFamily = "Zapfino"   // no bold face: the switch still has to thicken it
    let thin = inkDots(el).count
    el.bold = true
    check(inkDots(el).count > thin, "bold works for single-weight families")

    // Tracking: 6 characters, 5 gaps; the box follows without trailing space.
    for t in [-20, 50, 80] {
        el = base
        el.tracking = t
        let expected = w0 + 5 * 30 * t / 100
        check(abs(el.dotsWidth() - expected) <= 1, "tracking \(t)% width (got \(el.dotsWidth()), want \(expected))")
        checkEqual(el.dotsHeight(), h0, "tracking \(t)% keeps one line")
        checkEqual(Set(inkDots(el).map(\.y)), Set(inkDots(base).map(\.y)), "tracking \(t)% keeps glyph height")
        let right = inkDots(el).map(\.x).max() ?? 0
        let slack = 40 + w0 - (inkDots(base).map(\.x).max() ?? 0)
        check(abs(40 + el.dotsWidth() - right - slack) <= 1, "tracking \(t)% does not cut the last character")
    }

    // Text height: twice as tall, exactly as wide, box top stays at y.
    el = base
    el.textHeight = 200
    checkEqual(el.dotsWidth(), w0, "text height keeps the width")
    checkEqual(el.dotsHeight(), h0 * 2, "text height scales the box")
    let a = inkDots(base), b = inkDots(el)
    let (aTop, aBottom) = (a.map(\.y).min()! - 60, a.map(\.y).max()! - 60)
    let (bTop, bBottom) = (b.map(\.y).min()! - 60, b.map(\.y).max()! - 60)
    check(abs(bTop - aTop * 2) <= 2 && abs(bBottom - aBottom * 2) <= 2, "ink is stretched from the box top")
    check(abs(a.map(\.x).max()! - b.map(\.x).max()!) <= 1, "ink width unchanged")

    // Preview = print, including wrapping and glyphs reaching outside the box.
    for family in [nil, "Courier", "Zapfino", "Songti TC"] as [String?] {
        for (tracking, height, wrap) in [(0, 100, 0), (-20, 100, 90), (40, 100, 90), (40, 250, 90), (0, 60, 0)] {
            el = base
            el.text = "標籤機 fox jump"
            el.fontFamily = family; el.tracking = tracking; el.textHeight = height; el.width = wrap
            el.fontSize = 20
            guard let img = LabelRenderer.textPreviewImage(el, width: el.wrapWidth(printableWidth: 304), pixelScale: 1)
            else { check(false, "preview renders"); continue }
            var doc = LabelDocument()
            let (cw, ch) = LabelRenderer.contentSize(doc)
            let ctx = CGContext(data: nil, width: cw, height: ch, bitsPerComponent: 8, bytesPerRow: cw,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: cw, height: ch))
            let bleed = LabelRenderer.textBleed(el)
            ctx.draw(img, in: CGRect(x: el.x - bleed, y: ch - (el.y - bleed) - img.height,
                                     width: img.width, height: img.height))
            doc.elements = [el]
            let printed = LabelRenderer.renderGray(doc).pixels
            let shown = ctx.data!.assumingMemoryBound(to: UInt8.self)
            let ink = printed.filter { $0 < 128 }.count
            let diff = printed.indices.filter { (printed[$0] < 128) != (shown[$0] < 128) }.count
            check(ink > 0 && diff * 50 <= ink,
                  "preview matches print: \(family ?? "system") \(tracking)% \(height)% (\(diff) of \(ink) dots differ)")
        }
    }

    // Archive round-trip, older archives, out-of-range values.
    el.fontFamily = "Songti TC"; el.tracking = 35; el.textHeight = 150
    let data = try! JSONEncoder().encode(el)
    checkEqual(try? JSONDecoder().decode(LabelElement.self, from: data), el, "text style round-trips")
    func decode(_ json: String) -> LabelElement? {
        try? JSONDecoder().decode(LabelElement.self, from: Data(json.utf8))
    }
    let legacy = decode(#"{"kind":"text","text":"a"}"#)
    check(legacy?.fontFamily == nil && legacy?.tracking == 0 && legacy?.textHeight == 100, "legacy text keeps its look")
    checkEqual(decode(#"{"kind":"text","textHeight":0}"#)?.textHeight, 50, "text height clamped on load")

    // Corner resize still tracks the pointer with every setting active.
    let r = CanvasResize.preview(base: el, translation: CGSize(width: 20, height: 0), scale: 2,
                                 printableWidth: 304, paperHeight: 240)
    if let r {
        let w = el.displayWidth(fontSize: r.fontSize, size: 0, x: el.x, width: r.wrapWidth, printableWidth: 304)
        check(abs(w - (el.dotsWidth() + 10)) <= 2 || r.limited, "resize tracks styled text")
    } else { check(false, "styled resize preview non-nil") }
}

// MARK: - Saved papers and shapes

private func testSavedPaper() {
    var doc = LabelDocument()
    doc.widthMM = 30; doc.heightMM = 50; doc.isDieCut = false; doc.leftPadDots = 80; doc.marginTopMM = 1
    let paper = SavedPaper(name: "a", from: doc)
    var other = LabelDocument()
    let elements = other.elements
    paper.apply(to: &other)
    check(paper.matches(other), "applied paper matches")
    checkEqual(other.leftPadDots, 80, "calibration is part of the paper")
    checkEqual(other.elements, elements, "elements are left alone")
    other.gapLenMM = 5
    check(!paper.matches(other), "an edited value no longer matches")
    checkEqual(try! JSONDecoder().decode(SavedPaper.self, from: JSONEncoder().encode(paper)), paper, "round trip")
}

/// Black dots of a label holding one element: count and bounds.
private func ink(_ el: LabelElement, _ base: LabelDocument = LabelDocument()) -> (count: Int, box: CGRect) {
    var doc = base
    doc.elements = [el]
    let g = LabelRenderer.renderGray(doc)
    var n = 0, box = CGRect.null
    for y in 0..<g.height {
        for x in 0..<g.width where g.pixels[y * g.width + x] < 128 {
            n += 1
            box = box.union(CGRect(x: x, y: y, width: 1, height: 1))
        }
    }
    return (n, box)
}

private func testShapes() {
    for kind in ShapeKind.allCases {
        for filled in [true, false] {
            var el = LabelElement(shape: kind, filled: filled)
            (el.x, el.y, el.size, el.imageAspect, el.shapeLine) = (20, 30, 120, 0.5, 12)
            let box = CGRect(x: 20, y: 30, width: 120, height: 60), black = ink(el)
            check(black.count > 0 && box.contains(black.box), "\(kind) stays in its box")
            // Sharp tips fade out within a few dots.
            check(box.insetBy(dx: 8, dy: 8).intersection(black.box) == box.insetBy(dx: 8, dy: 8), "\(kind) fills its box")
        }
        var solid = LabelElement(shape: kind, filled: true), hollow = solid
        solid.size = 100; hollow.size = 100; hollow.shapeFilled = false
        check(ink(hollow).count < ink(solid).count, "\(kind) outline is hollow")
    }
    var rect = LabelElement(shape: .rectangle, filled: false)
    (rect.size, rect.shapeLine) = (50, 3)
    checkEqual(ink(rect).count, 50 * 50 - 44 * 44, "line width in dots")

    let shaped = BoardSet(document: { var d = LabelDocument(); d.elements = [rect]; return d }())
    let data = try! BoardFile.encode(shaped)
    check(String(decoding: data, as: UTF8.self).contains("\"version\":2"), "shapes need version 2")
    checkEqual(try! BoardFile.decode(data), shaped, "shape round trip")
    check(String(decoding: try! BoardFile.encode(BoardSet(document: LabelDocument())), as: UTF8.self)
        .contains("\"version\":1"), "other files stay readable for older apps")

    // Growing a tall shape to the paper edge must not round past it.
    var tall = LabelElement(shape: .rectangle, filled: true)
    (tall.x, tall.y, tall.size, tall.imageAspect) = (0, 80, 8, 12.5)
    let p = CanvasResize.preview(base: tall, translation: CGSize(width: 0, height: 500), scale: 1,
                                 printableWidth: 304, paperHeight: 240)!
    check(tall.imageHeight(width: p.size) <= 160, "resize stops at the paper edge")
}

// MARK: - Rotation tests

private func raster(_ el: LabelElement, _ base: LabelDocument) -> (px: [Bool], w: Int, h: Int) {
    var doc = base
    doc.elements = [el]
    let g = LabelRenderer.renderGray(doc)
    let w = el.dotsWidth(), h = el.dotsHeight()
    var px: [Bool] = []
    for y in 0..<h { for x in 0..<w { px.append(g.pixels[(el.y + y) * g.width + el.x + x] < 128) } }
    return (px, w, h)
}

/// What a scanner reads from the printed dots.
private func scanQR(_ el: LabelElement, _ base: LabelDocument) -> String? {
    var doc = base
    doc.elements = [el]
    let g = LabelRenderer.renderGray(doc), k = 4
    let ctx = LabelRenderer.grayContext(width: g.width * k, height: g.height * k)!
    ctx.setFillColor(gray: 0, alpha: 1)
    for y in 0..<g.height {
        for x in 0..<g.width where g.pixels[y * g.width + x] < 128 {
            ctx.fill(CGRect(x: x * k, y: (g.height - 1 - y) * k, width: k, height: k))
        }
    }
    let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: nil)!
    return (detector.features(in: CIImage(cgImage: ctx.makeImage()!)).first as? CIQRCodeFeature)?.messageString
}

private func testRotation() {
    var doc = LabelDocument()
    doc.elements = []
    let paper = LabelRenderer.contentSize(doc)

    var shape = LabelElement(shape: .triangle, filled: true)
    (shape.x, shape.y, shape.size, shape.imageAspect) = (60, 60, 81, 0.5)
    let qr = LabelElement(kind: .qr, x: 70, y: 60, text: "https://example.com/abc", size: 100)
    let barcode = LabelElement(kind: .barcode, x: 40, y: 80, text: "12345678", size: 48)
    var photo = LabelElement(kind: .image, x: 60, y: 60, size: 120)
    photo.imageData = makePNG(8, 4) { x, _ in x < 4 ? 0 : 255 }
    photo.imageAspect = 0.5
    let text = LabelElement(kind: .text, x: 40, y: 60, text: "Label 標籤", fontSize: 30)

    // A quarter turn moves the very same dots.
    for el in [shape, qr, barcode] {
        let a = raster(el, doc), b = raster(el.rotated(to: 90, in: doc), doc)
        check(b.w == a.h && b.h == a.w, "\(el.kind) box swaps sides")
        var same = 0
        for y in 0..<b.h { for x in 0..<b.w where b.px[y * b.w + x] == a.px[(a.h - 1 - x) * a.w + y] { same += 1 } }
        // Curved and slanted edges may round differently.
        check(Double(same) >= Double(b.px.count) * (el.kind == .shape ? 0.98 : 1), "\(el.kind) turns clockwise")
    }
    // Left half black: after 90° clockwise the top half is.
    let turned = raster(photo.rotated(to: 90, in: doc), doc)
    check(turned.px[10 * turned.w + 30] && !turned.px[110 * turned.w + 30], "image turns clockwise")

    for el in [shape, qr, barcode, photo, text] {
        for degrees in [15, 45, 90, 137, 180, 270, 359] {
            let r = el.rotated(to: degrees, in: doc), black = ink(r, doc)
            let box = CGRect(x: r.x, y: r.y, width: r.dotsWidth(), height: r.dotsHeight())
            check(black.count > 100 && box.insetBy(dx: -1, dy: -1).contains(black.box), "\(el.kind) \(degrees)° stays in its box")
            check(r.x >= 0 && r.y >= 0 && Int(box.maxX) <= paper.width && Int(box.maxY) <= paper.height,
                  "\(el.kind) \(degrees)° stays on the paper")
        }
        var back = el
        for _ in 0..<4 { back = back.rotated(to: back.rotation + 90, in: doc) }
        check(abs(back.x - el.x) <= 1 && abs(back.y - el.y) <= 1 && back.size == el.size && back.width == el.width
              && back.fontSize == el.fontSize && back.rotation == 0, "\(el.kind) four quarter turns come back")
    }
    for degrees in [0, 45, 90, 180, 270] {
        checkEqual(scanQR(qr.rotated(to: degrees, in: doc), doc), qr.text, "QR code scans at \(degrees)°")
    }

    // Too large for the new direction: made smaller, and again from the original.
    var wide = LabelElement(shape: .rectangle, filled: false)
    (wide.x, wide.y, wide.size, wide.imageAspect) = (0, 0, 304, 0.2)
    let up = wide.rotated(to: 90, in: doc)
    check(up.dotsHeight() <= paper.height && up.dotsHeight() > paper.height - 8, "shrinks just enough")
    checkEqual(wide.rotated(to: 180, in: doc).size, 304, "no shrinking where it fits")

    // Long text wraps at the paper's length in its direction.
    let long = LabelElement(kind: .text, x: 100, y: 20, text: String(repeating: "很長的文字", count: 8), fontSize: 24)
    let column = long.rotated(to: 90, in: doc)
    check(column.hasAutoWrap && column.dotsHeight() <= paper.height, "turned text wraps on the paper")
    checkEqual(column.rotated(to: 0, in: doc).width, 0, "automatic wrapping comes back upright")

    var fixed = long
    fixed.width = LabelElement.autoWrap(rotation: 90, in: doc)
    checkEqual(fixed.rotated(to: 90, in: doc).rotated(to: 0, in: doc).width, fixed.width, "a chosen width is not automatic")

    // Turning upright is limited by the paper too.
    var tall = LabelElement(shape: .rectangle, filled: true)
    (tall.rotation, tall.size, tall.imageAspect) = (90, 100, 2.8)
    let upright = tall.rotated(to: 0, in: doc)
    check(upright.dotsHeight() <= paper.height && upright.dotsWidth() <= paper.width, "turning upright fits the paper")
    let columnAgain = column.rotated(to: 0, in: doc)
    check(columnAgain.y + columnAgain.dotsHeight(printableWidth: paper.width) <= paper.height, "upright text fits the paper")

    // A new crop of a turned picture: same scale, what stays visible stays put.
    let source = ImageEditing.decode(makePNG(200, 100) { x, _ in x < 100 ? 0 : 255 })!
    var draft = LabelElement(kind: .image)
    draft.imageSource = Data([1])
    var placed = ImageEditing.finish(draft, picture: source, original: nil, in: doc)!
    placed.size = 160
    placed = placed.rotated(to: 90, in: doc)
    (placed.x, placed.y) = (60, 40)
    var half = placed
    half.imageCrop = CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
    let cropped = ImageEditing.finish(half, picture: source, original: placed, in: doc)!
    checkEqual([cropped.x, cropped.y, cropped.dotsWidth(), cropped.dotsHeight()], [60, 120, 80, 80], "turned crop stays put")

    var narrow = LabelDocument()
    (narrow.widthMM, narrow.heightMM) = (20, 100)
    let page = LabelRenderer.contentSize(narrow)
    var strip = LabelElement(kind: .image, size: 80)
    (strip.imageSource, strip.imageAspect, strip.rotation) = (Data([1]), 2, 90)
    var slice = strip
    slice.imageCrop = CGRect(x: 0.4, y: 0, width: 0.05, height: 1)
    let portrait = ImageEditing.decode(makePNG(100, 200) { _, _ in 0 })!
    let sliced = ImageEditing.finish(slice, picture: portrait, original: strip, in: narrow)!
    check(sliced.dotsWidth() <= page.width && sliced.dotsHeight() <= page.height, "a thin turned crop fits the paper")

    // Grabbing the handle of a picture longer than the paper is wide.
    var roll = LabelElement(kind: .image, x: 0, y: 0, size: 500)
    (roll.imageAspect, roll.rotation) = (0.5, 90)
    checkEqual(CanvasResize.preview(base: roll, translation: .zero, scale: 1, printableWidth: 320, paperHeight: 800)?.size,
               500, "no jump when grabbed")

    // The resize handle keeps the turned box on the paper.
    for el in [shape, qr, photo, text] {
        for degrees in [30, 90, 200] {
            var r = el.rotated(to: degrees, in: doc)
            let p = CanvasResize.preview(base: r, translation: CGSize(width: 900, height: 700), scale: 1,
                                         printableWidth: 304, paperHeight: 240)!
            (r.fontSize, r.size) = (p.fontSize, p.size)
            if r.kind == .text { r.width = p.wrapWidth }
            check(r.x + r.dotsWidth() <= 304 && r.y + r.dotsHeight() <= 240, "\(el.kind) \(degrees)° resize stays on paper")
        }
    }

    // Rotation handle: from above the middle, clockwise on screen.
    func dragged(_ el: LabelElement, _ degrees: Double, stepped: Bool = false) -> Int {
        let a = degrees * .pi / 180
        return el.rotationForDrag(from: CGPoint(x: 100, y: 40), to: CGPoint(x: 100 + 90 * sin(a), y: 100 - 90 * cos(a)),
                                  stepped: stepped, around: CGPoint(x: 100, y: 100))
    }
    checkEqual(dragged(qr, 0), 0, "grabbing does not turn")
    let tilted = qr.rotated(to: 88, in: doc), knob = CGPoint(x: 100, y: 10)
    checkEqual(tilted.rotationForDrag(from: knob, to: knob, stepped: true, around: CGPoint(x: 100, y: 100)), 88,
               "a click does not snap")
    checkEqual(dragged(qr, 30), 30, "clockwise drag")
    checkEqual(dragged(qr, -30), 330, "counterclockwise drag")
    checkEqual(dragged(qr, 87), 90, "sticks near a quarter turn")
    checkEqual(dragged(qr, 230), 230, "past the lower half")
    checkEqual(dragged(qr, 38, stepped: true), 45, "15° steps")
    checkEqual(dragged(qr.rotated(to: 350, in: doc), 20), 10, "continues from the current angle")

    // Files.
    checkEqual(LabelElement.normalizedRotation(-90), 270, "negative angles")
    doc.elements = [qr.rotated(to: 30, in: doc)]
    let data = try! BoardFile.encode(BoardSet(document: doc))
    check(String(decoding: data, as: UTF8.self).contains("\"version\":2"), "rotation needs version 2")
    checkEqual(try! BoardFile.decode(data).document, doc, "rotation round trip")
}

// MARK: - Boards, file format and session tests

// MARK: - Picture across several labels

private func testImageSpan() {
    let doc = LabelDocument()   // 304 × 240 printable dots
    let full = ImageEditing.fullCrop
    let square = CGSize(width: 600, height: 600)
    func span(_ size: CGSize, _ width: Double?, _ crop: CGRect = full) -> ImageSpan {
        ImageSpan(source: size, crop: crop, fullWidth: width, in: doc)
    }
    checkEqual(span(square, nil).count, 1, "starts on one label")
    checkEqual(span(square, nil).width, 144, "starts at the usual size")
    checkEqual([span(square, 240).columns, span(square, 240).rows], [1, 1], "exact fit needs no second row")
    checkEqual([span(square, 241).columns, span(square, 241).rows], [1, 2], "one dot more does")
    checkEqual([span(square, 1216).columns, span(square, 1216).rows], [4, 6], "size decides the labels")
    checkEqual(span(square, 1e9).rows, ImageSpan.maxCount, "size is limited")
    checkEqual(span(square, 1216, CGRect(x: 0, y: 0, width: 0.5, height: 0.5)).width, 608, "crop keeps the scale")
    checkEqual(span(square, 100).snapped(305), 304, "snaps to a full label")
    checkEqual(span(square, 100).snapped(270), 270, "does not snap from afar")

    // The exact shape counts, not the one rounded to dots.
    let wide = CGSize(width: 1500, height: 1000)
    checkEqual(span(wide, span(wide, nil).snapped(359)).rows, 1, "snapping does not cost a row")

    // On one label the preview has the size of the element that is added.
    let thin = CGSize(width: 10, height: 1000)
    checkEqual([span(thin, 2.4).width, span(thin, 2.4).height], [2, 200], "thin picture on one label")

    // Every combination can be asked for, whatever the picture's shape.
    for size in [square, CGSize(width: 2400, height: 300), CGSize(width: 333, height: 1777)] {
        for columns in 1...ImageSpan.maxCount {
            for rows in 1...ImageSpan.maxCount {
                let base = CGRect(x: 0.1, y: 0.2, width: 0.7, height: 0.6)
                let fit = span(size, nil).filling(columns: columns, rows: rows, from: base, source: size)
                let s = span(size, fit.fullWidth, fit.crop)
                guard s.columns == columns, s.rows == rows, s.width == columns * 304, s.height == rows * 240,
                      base.insetBy(dx: -1e-9, dy: -1e-9).contains(fit.crop) else {
                    check(false, "fills \(columns)×\(rows) from \(size)"); continue
                }
            }
        }
    }

    // The tiles laid side by side print exactly the dots of the whole picture.
    let file = makePNG(300, 200) { x, y in UInt8((x + y) * 255 / 500) }
    guard let img = ImageEditing.makeEditorSource(file) else { return check(false, "editor source decodes") }
    let s = span(CGSize(width: img.width, height: img.height), 700)
    guard let dots = s.dots(img, dither: true, brightness: 10), let tiles = s.tiles(of: dots, name: "圖"),
          let whole = LabelRenderer.grayContext(width: s.columns * s.cellW, height: s.rows * s.cellH) else {
        return check(false, "span renders")
    }
    whole.draw(dots, in: CGRect(x: s.frame.minX, y: CGFloat(whole.height) - s.frame.maxY,
                                width: s.frame.width, height: s.frame.height))
    let expected = whole.data!.assumingMemoryBound(to: UInt8.self)
    checkEqual(tiles.map { [$0.row, $0.column] }, [[0, 0], [0, 1], [0, 2], [1, 0], [1, 1], [1, 2]], "tiles row by row")
    var wrong = 0
    for tile in tiles {
        var label = doc
        label.elements = [tile.element]
        let out = LabelRenderer.renderGray(label)
        for y in 0..<s.cellH {
            for x in 0..<s.cellW
            where out.pixels[y * out.width + x] != expected[(tile.row * s.cellH + y) * whole.width + tile.column * s.cellW + x] {
                wrong += 1
            }
        }
    }
    checkEqual(wrong, 0, "tiles print the preview's dots")

    // Top-left black quarter ends up on the top-left labels only.
    if let img = ImageEditing.makeEditorSource(makePNG(400, 400) { x, y in x < 200 && y < 200 ? 0 : 255 }) {
        let fit = span(square, nil).filling(columns: 2, rows: 2, from: full, source: square)
        let s = span(square, fit.fullWidth, fit.crop)
        let tiles = s.dots(img, dither: false, brightness: 0).flatMap { s.tiles(of: $0, name: "") } ?? []
        let ink = tiles.map { tile -> Int in
            var label = doc
            label.elements = [tile.element]
            return LabelRenderer.renderGray(label).pixels.filter { $0 < 128 }.count
        }
        checkEqual(ink, [304 * 240, 0, 0, 0], "each part lands on its label")
    }

    // Boards: a label with content stays as it is, an empty one is used.
    var set = BoardSet(document: doc)
    set.addBlank()
    let last = set.activeID
    set.select(set.boards[0].id)
    let before = set.boards[0]
    set.addSpan(tiles)
    checkEqual(set.boards.count, 8, "one board per label")
    checkEqual(set.boards[0], before, "existing label is untouched")
    checkEqual(set.boards[1].name, L.boardSpanName(1, 1, "圖"), "named by position")
    checkEqual(set.activeIndex, 1, "first part becomes active")
    checkEqual(set.boards[7].id, last, "later boards stay behind")
    set.select(last)
    set.addSpan(s.tiles(of: dots, name: "圖") ?? [])   // new element ids
    checkEqual(set.boards.count, 13, "empty board takes the first part")
    checkEqual(set.activeID, last, "and keeps its id")
    check((try? BoardFile.decode(BoardFile.encode(set))) == set, "tiles round-trip")

    // Printing order and assembly map: the parts of the active picture only.
    checkEqual(set.spanBoards.map(\.span!.number), Array(1...6), "parts in printing order")
    checkEqual(set.spanBoards[4].span.map { [$0.row, $0.column, $0.rows, $0.columns] }, [1, 1, 2, 3], "place is kept")
    checkEqual(set.spanBoards[0].span.map { [$0.cellW, $0.cellH] }, [304, 240], "cut size is kept")
    checkEqual(set.printSet, set.spanBoards, "prints the active picture")
    let removed = set.spanBoards[1].id
    set.remove(removed)
    checkEqual(set.spanBoards.map(\.span!.number), [1, 3, 4, 5, 6], "a deleted part leaves a gap")
    set.duplicate(set.activeID)
    check(set.spanBoards.isEmpty, "a copy is a normal board")
    set.addBlank()
    checkEqual(set.printSet.count, 13, "otherwise prints every board with content")
    let bad = SpanPlace(id: UUID(), row: 9, column: 0, rows: 2, columns: 0, cellW: 304, cellH: 240)
    let badSet = BoardSet(boards: [LabelBoard(name: "x", document: doc, span: bad)], activeID: nil)!
    checkEqual((try? BoardFile.decode(BoardFile.encode(badSet)))?.boards[0].span, nil, "impossible place is dropped")
    let place = SpanPlace(id: UUID(), row: 0, column: 0, rows: 2, columns: 2, cellW: 304, cellH: 240)
    let twice = BoardSet(boards: [place, place].map { LabelBoard(name: "x", document: doc, span: $0) }, activeID: nil)!
    checkEqual((try? BoardFile.decode(BoardFile.encode(twice)))?.boards.map(\.span), [place, nil], "one board per place")

    // Right inset: old files keep the old one, 0 reaches the last head dot.
    var wide0 = doc
    wide0.rightInsetDots = 0
    checkEqual(LabelRenderer.contentSize(wide0).width, 316, "no inset prints 12 dots more")
    var black = LabelElement(kind: .shape, x: 0, y: 0, size: 316)
    black.shapeFilled = true
    wide0.elements = [black]
    let raster = LabelRenderer.rasterRows(LabelRenderer.renderGray(wide0), wide0)
    checkEqual(raster[20].count, 48, "row stays 384 dots")
    checkEqual(raster[20].last, 0xFF, "last head dots are used")
    let old = try? JSONDecoder().decode(LabelDocument.self, from: Data("{\"widthMM\":40}".utf8))
    checkEqual(old?.rightInsetDots, 12, "old files keep the inset")
    func version(_ d: LabelDocument) -> Int? {
        struct Header: Decodable { let version: Int }
        return (try? BoardFile.encode(BoardSet(document: d))).flatMap { try? JSONDecoder().decode(Header.self, from: $0).version }
    }
    checkEqual([version(doc), version(wide0)], [1, 3], "older apps refuse another inset")
    checkEqual((try? BoardFile.decode(BoardFile.encode(BoardSet(document: wide0))))?.document.rightInsetDots, 0, "inset round-trips")
    var narrow = doc
    SavedPaper(name: "p", from: wide0).apply(to: &narrow)
    checkEqual(narrow.rightInsetDots, 0, "saved paper keeps the inset")
}

private func testBoards() {
    var set = BoardSet(document: LabelDocument())
    let first = set.activeID
    set.document.widthMM = 44
    set.document.leftPadDots = 70
    set.addBlank()
    checkEqual(set.boards.count, 2, "board added")
    check(set.activeID != first, "new board becomes active")
    check(set.document.elements.isEmpty, "new board is empty")
    checkEqual(set.document.widthMM, 44, "new board keeps the paper")
    checkEqual(set.document.leftPadDots, 70, "new board keeps the calibration")

    set.document.heightMM = 50
    set.select(first)
    checkEqual(set.document.heightMM, 30, "editing one board leaves the other alone")
    set.select(UUID())
    checkEqual(set.activeID, first, "unknown id is ignored")
    set.selectNeighbour(-1)
    checkEqual(set.activeIndex, 1, "previous wraps around")
    set.selectNeighbour(1)
    checkEqual(set.activeIndex, 0, "next wraps around")

    set.duplicate(first)
    checkEqual(set.boards.map(\.name), [L.boardName(1), L.boardCopyName(L.boardName(1)), L.boardName(2)], "copy sits next to its source")
    check(Set(set.boards[0].document.elements.map(\.id))
        .isDisjoint(with: set.boards[1].document.elements.map(\.id)), "copied elements get new ids")
    set.rename(first, to: "  地址  ")
    set.rename(first, to: "   ")
    checkEqual(set.boards[0].name, "地址", "rename trims, blank name is ignored")

    for id in set.boards.map(\.id) { set.remove(id) }
    checkEqual(set.boards.count, 1, "last board cannot be removed")
    checkEqual(set.boards[0].id, set.activeID, "a removed active board hands over")
}

private func testBoardFile() {
    // Round-trip with an image element on the second board.
    guard var image = imageElement(makePNG(20, 10) { x, _ in x < 10 ? 0 : 255 }, size: 40) else {
        return check(false, "PNG imports")
    }
    image.brightness = 15
    var styled = LabelElement(kind: .text, text: "字體")
    styled.fontFamily = "PingFang TC"; styled.tracking = 25; styled.textHeight = 150
    var set = BoardSet(document: LabelDocument())
    set.addBlank()
    set.document.elements = [image, styled]
    let data = try! BoardFile.encode(set)
    checkEqual(try? BoardFile.decode(data), set, "file round-trips boards, image, text style and active board")

    // Older file without newer fields; newer file with fields we do not know.
    func file(_ version: Int, _ element: String, paper: String = "") -> Data {
        Data(#"{"format":"p1label","version":\#(version),"future":1,"boards":[{"id":"\#(UUID().uuidString)","name":"A","document":{\#(paper)"elements":[\#(element)]}}]}"#.utf8)
    }
    let old = try? BoardFile.decode(file(1, #"{"kind":"text","text":"hi","futureFont":"X"}"#))
    checkEqual(old?.document.elements.first?.text, "hi", "missing and unknown fields are fine")
    checkEqual(old?.document.elements.first?.fontSize, 24, "missing field gets its default")

    func error(_ data: Data) -> BoardFileError? {
        do { _ = try BoardFile.decode(data); return nil } catch { return error as? BoardFileError }
    }
    checkEqual(error(file(99, "")), .newerVersion, "newer version refused")
    checkEqual(error(Data("junk".utf8)), .notABoardFile, "junk refused")
    checkEqual(error(Data(#"{"widthMM":40}"#.utf8)), .notABoardFile, "foreign JSON refused")
    checkEqual(error(Data(#"{"format":"p1label","version":1,"boards":[]}"#.utf8)), .notABoardFile,
               "file without boards refused")

    // Absurd numbers must not crash the renderer.
    let min = Int.min, max = Int.max
    let wild = file(1, #"{"kind":"text","text":"hi","x":\#(min),"y":\#(max),"width":\#(max),"fontSize":-5},{"kind":"qr","text":"a","size":\#(max)}"#,
                    paper: #""widthMM":1e300,"heightMM":-1e300,"leftPadDots":\#(max),"rasterWidth":-8,"#)
    if let doc = (try? BoardFile.decode(wild))?.document {
        check(!LabelRenderer.renderGray(doc).pixels.isEmpty, "out-of-range file renders")
    } else { check(false, "out-of-range file is clamped, not refused") }

    // Image size: width and height are each in range, the bitmap must be too.
    for (size, aspect) in [("1000", "1000"), ("300", "1e100"), ("300", "-1")] {
        let bad = file(1, #"{"kind":"image","size":\#(size),"imageAspect":\#(aspect),"brightness":\#(max)}"#)
        if let el = (try? BoardFile.decode(bad))?.document.elements.first {
            check(el.size >= 1 && el.size * el.imageHeight(width: el.size) <= 1_000_000, "image \(size)×\(aspect) is limited")
            checkEqual(el.brightness, 100, "brightness is limited")
        } else { check(false, "bad image size is clamped, not refused") }
    }
}

private func testBoardSession() {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let url = dir.appendingPathComponent("nested/session.json")
    defer { try? FileManager.default.removeItem(at: dir) }

    // Upgrade: the single label from UserDefaults becomes board 1.
    var legacy = LabelDocument()
    legacy.elements[0].text = "舊內容"
    let legacyData = try! JSONEncoder().encode(legacy)
    var session = BoardSession.load(from: url, legacyDocument: legacyData)
    checkEqual(session.set.boards.count, 1, "legacy label becomes one board")
    checkEqual(session.set.document, legacy, "legacy label content is kept")
    check(session.hasUnsavedChanges, "legacy label counts as unsaved")

    // The session file wins over the legacy label afterwards.
    session.set.addBlank()
    session.fileURL = URL(fileURLWithPath: "/tmp/標籤.p1label")
    session.hasUnsavedChanges = false
    session.fileModified = Date()
    try! session.write(to: url)
    let restored = BoardSession.load(from: url, legacyDocument: legacyData)
    checkEqual(restored.set, session.set, "session restores every board")
    checkEqual(restored.fileURL?.path, "/tmp/標籤.p1label", "session remembers its file")
    check(abs(restored.fileModified!.timeIntervalSince(session.fileModified!)) < 0.001, "session remembers the file date")
    check(!restored.hasUnsavedChanges, "session remembers the saved state")

    // A damaged session is set aside, not overwritten.
    try! Data("junk".utf8).write(to: url)
    checkEqual(BoardSession.load(from: url, legacyDocument: legacyData).set.document, legacy,
               "damaged session falls back to the legacy label")
    let left = try! FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
    check(left.count == 1 && left[0].hasPrefix("session-unreadable-"), "damaged session is kept")

    check(!BoardSession.load(from: url, legacyDocument: nil).hasUnsavedChanges, "first launch is clean")
}

@main
struct P1LabelUnitTests {
    static func main() {
        testLPAPI()
        testHistoryStack()
        testPaperAndRenderer()
        testCanvasResize()
        testL10n()
        testImageElement()
        testImageEditing()
        testImageSpan()
        testTextStyle()
        testSavedPaper()
        testShapes()
        testRotation()
        testBoards()
        testBoardFile()
        testBoardSession()

        print("P1Label unit tests: \(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
