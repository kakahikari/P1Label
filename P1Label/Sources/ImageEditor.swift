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
// Image editor sheet: crop and background removal, next to a preview made of
// the exact dots that will print. Opens after choosing a file and again from a
// placed image. Nothing reaches the document until it is confirmed.

import SwiftUI

/// One editing session. `original` is nil for a picture not on the label yet.
struct ImageDraft: Identifiable {
    let id = UUID()
    var element: LabelElement
    let original: LabelElement?
    let source: CGImage
}

struct ImageEditor: View {
    @ObservedObject var model: PrintModel
    let original: LabelElement?
    let source: CGImage
    @State private var el: LabelElement

    private enum Cutout {
        case none, working, ready(CGImage), noSubject, failed
    }
    @State private var cutout = Cutout.none
    @State private var preview: CGImage?

    init(model: PrintModel, draft: ImageDraft) {
        self.model = model
        original = draft.original
        source = draft.source
        _el = State(initialValue: draft.element)
    }

    /// Nil while the background is still being removed.
    private var picture: CGImage? {
        guard el.imageCutout else { return source }
        if case .ready(let img) = cutout { return img }
        return nil
    }

    /// The placed image has its background removed, but that cannot be repeated
    /// here (macOS 13, or Vision failed). Keep the printed picture, crop locked,
    /// until the user turns the switch off: applying must not bring it back.
    private var keepsPrinted: Bool {
        guard el.imageCutout, original?.imageCutout == true else { return false }
        switch cutout {
        case .noSubject, .failed: return true
        default: return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L.editImage).font(.designTitle).foregroundStyle(Design.textPrimary)
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L.cropHint).font(.designCaption).foregroundStyle(Design.textSecondary)
                    CropArea(image: picture ?? source, crop: $el.imageCrop)
                        .frame(width: 420, height: 360)
                        .disabled(keepsPrinted)
                        .opacity(keepsPrinted ? 0.4 : 1)
                        .overlay { if case .working = cutout { ProgressView() } }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(L.printPreview).font(.designCaption).foregroundStyle(Design.textSecondary)
                    ZStack {
                        Design.bgCanvas
                        if let preview {
                            Image(preview, scale: 1, label: Text(L.printPreview))
                                .interpolation(.none)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .background(Color.white)
                                .padding(12)
                        }
                    }
                    .frame(width: 260, height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: Design.radiusControl))
                    controls.padding(.top, 8)
                }
                .frame(width: 260)
            }
            HStack(spacing: 8) {
                Button(L.resetCrop) { el.imageCrop = ImageEditing.fullCrop }
                    .disabled(keepsPrinted || el.imageCrop == ImageEditing.fullCrop)
                Spacer()
                Button(L.cancel) { model.imageDraft = nil }
                    .keyboardShortcut(.cancelAction)
                Button(original == nil ? L.add : L.apply) {
                    model.commitImage(el, picture: picture, original: original)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(picture == nil && !keepsPrinted)
            }
        }
        .padding(20)
        .background(Design.bgSidebar)
        .onAppear { if el.imageCutout { startCutout() } }
        .task(id: previewKey) { await updatePreview() }
    }

    @ViewBuilder
    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(L.removeBackground, isOn: Binding(
                get: { el.imageCutout },
                set: { on in
                    el.imageCutout = on
                    if on { startCutout() }
                }))
                .toggleStyle(.switch)
                .tint(Design.accent)
                .controlSize(.small)
                .font(.designBody)
                .foregroundStyle(Design.textPrimary)
                .disabled(!ImageEditing.canRemoveBackground && !el.imageCutout)
            if let note = cutoutNote {
                Text(note).font(.designCaption).foregroundStyle(Design.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                RowLabel(L.imageStyle, width: 36)
                PickerField(selection: $el.dither,
                            options: [(L.imageHalftone, true), (L.imageLineArt, false)])
            }
            HStack(spacing: 8) {
                RowLabel(L.brightness, width: 36)
                Slider(value: Binding(get: { Double(el.brightness) },
                                      set: { el.brightness = Int($0.rounded()) }),
                       in: -100...100).tint(Design.accent)
                Text("\(el.brightness)").font(.designValue).foregroundStyle(Design.textPrimary)
                    .monospacedDigit().frame(width: 32)
            }
        }
    }

    private var cutoutNote: String? {
        if keepsPrinted { return L.cutoutKept }
        if !ImageEditing.canRemoveBackground { return L.removeBackgroundNeedsMacOS14 }
        switch cutout {
        case .working: return L.removingBackground
        case .noSubject: return L.noSubjectFound
        case .failed: return L.removeBackgroundFailed
        case .none, .ready: return nil
        }
    }

    // MARK: Background removal

    private func startCutout() {
        switch cutout {
        case .ready, .working: return   // the result does not depend on the crop
        default: break
        }
        cutout = .working
        let source = self.source
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Cutout in
                do {
                    return try ImageEditing.removeBackground(source).map(Cutout.ready) ?? .noSubject
                } catch {
                    return .failed
                }
            }.value
            cutout = result
            if case .ready = result { return }
            guard el.imageCutout else { return }   // turned off meanwhile: keep the new crop
            if let original, original.imageCutout {
                el.imageCrop = original.imageCrop   // see keepsPrinted
            } else {
                el.imageCutout = false   // back to the untouched picture, the note says why
            }
        }
    }

    // MARK: Preview

    private struct PreviewKey: Equatable {
        let crop: CGRect, dither: Bool, brightness: Int, cutout: Bool, ready: Bool, kept: Bool
    }

    private var previewKey: PreviewKey {
        PreviewKey(crop: el.imageCrop, dither: el.dither, brightness: el.brightness,
                   cutout: el.imageCutout, ready: picture != nil, kept: keepsPrinted)
    }

    /// Restarted (and the old run cancelled) by every change, so a drag only
    /// renders when the pointer pauses.
    private func updatePreview() async {
        try? await Task.sleep(nanoseconds: 40_000_000)
        guard !Task.isCancelled, picture != nil || keepsPrinted else { return }
        let picture = self.picture
        let (el, original, doc) = (self.el, self.original, model.doc)
        let image = await Task.detached(priority: .userInitiated) {
            ImageEditing.finish(el, picture: picture, original: original, in: doc)
                .flatMap { LabelRenderer.imageBitmap($0, width: $0.size) }
        }.value
        if !Task.isCancelled { preview = image }
    }
}

// MARK: - Crop area

/// The whole picture with a draggable crop frame. As on the label canvas, one
/// gesture surface covers everything and never moves during a drag.
private struct CropArea: View {
    let image: CGImage
    @Binding var crop: CGRect
    /// Frame and grabbed handle when the drag began; nil handle = missed.
    @State private var drag: (base: CGRect, handle: CGPoint?)?

    var body: some View {
        GeometryReader { geo in
            let fit = fitted(in: geo.size)
            let frame = CGRect(x: fit.minX + crop.minX * fit.width, y: fit.minY + crop.minY * fit.height,
                               width: crop.width * fit.width, height: crop.height * fit.height)
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Design.bgCanvas))
                ctx.draw(Image(image, scale: 1, label: Text(L.image)), in: fit)
                var outside = Path(fit)
                outside.addRect(frame)
                ctx.fill(outside, with: .color(.black.opacity(0.5)), style: FillStyle(eoFill: true))
                ctx.stroke(Path(frame), with: .color(Design.accent), lineWidth: 1.5)
                for h in ImageEditing.cropHandles {
                    let p = point(h, frame)
                    let dot = Path(roundedRect: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10),
                                   cornerRadius: 2.5)
                    ctx.fill(dot, with: .color(.white))
                    ctx.stroke(dot, with: .color(Design.accent), lineWidth: 1.2)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    let d = drag ?? (crop, ImageEditing.cropHandle(at: g.startLocation, in: frame))
                    drag = d
                    guard let h = d.handle else { return }
                    crop = ImageEditing.dragCrop(d.base, handle: h, delta: CGSize(
                        width: g.translation.width / fit.width,
                        height: g.translation.height / fit.height))
                }
                .onEnded { _ in drag = nil })
        }
        .clipShape(RoundedRectangle(cornerRadius: Design.radiusControl))
    }

    /// Picture rect inside the area, with room for the handles.
    private func fitted(in size: CGSize) -> CGRect {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let k = min((size.width - 24) / w, (size.height - 24) / h)
        return CGRect(x: (size.width - w * k) / 2, y: (size.height - h * k) / 2,
                      width: w * k, height: h * k)
    }

    private func point(_ h: CGPoint, _ r: CGRect) -> CGPoint {
        CGPoint(x: r.minX + h.x * r.width, y: r.minY + h.y * r.height)
    }
}
