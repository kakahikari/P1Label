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
// Right-hand property inspector (design spec v2 §6.5): document summary when
// nothing is selected, element properties for single selection, align /
// distribute for multi-selection, and the layer list (§5.6). All writes go
// through PrintModel.editText (coalesced into the undo history) or mutate.

import SwiftUI

struct InspectorPanel: View {
    @ObservedObject var model: PrintModel
    /// Canvas scale binding — 「适应窗口」lives in the document summary.
    @Binding var scale: CGFloat
    @State private var layersExpanded = true

    /// English row labels need a little more room than the CJK ones.
    private var labelWidth: CGFloat { L10n.current == .en ? 52 : 36 }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if model.selectedIDs.count > 1 {
                        multiSection
                    } else if model.selectedElementID != nil {
                        elementSection
                    } else {
                        documentSection
                    }
                    layerSection
                        .padding(.top, 4)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 16)
            }
            Spacer(minLength: 0)
            VStack(spacing: 8) {
                printButton
                PrintSetButton(model: model)
            }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
        }
        .background(Design.bgSidebar)
    }

    // MARK: Document summary (no selection)

    @ViewBuilder
    private var documentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L.document)
                .font(.designTitle)
                .foregroundStyle(Design.textPrimary)
            summaryRow(L.paper, value: paperDescription)
            summaryRow(L.elements, value: L.elementCount(visibleCount))
            HStack(spacing: 8) {
                RowLabel(L.grid, width: labelWidth)
                Toggle("", isOn: $model.showGrid)
                    .toggleStyle(.switch)
                    .tint(Design.accent)
                    .labelsHidden()
                    .controlSize(.small)
            }
            HStack(spacing: 8) {
                RowLabel(L.zoom, width: labelWidth)
                Button {
                    model.requestFit()
                } label: {
                    Text(L.fitWindow)
                        .font(.designCaption)
                        .foregroundStyle(Design.textSecondary)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(RoundedRectangle(cornerRadius: Design.radiusControl).fill(Design.bgWindow))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Divider().overlay(Design.hairline).padding(.vertical, 2)
            // 打印参数（份数/浓度）：与打印按钮同侧（§2.1 动线说明）。
            HStack(spacing: 8) {
                RowLabel(L.copies, width: labelWidth)
                StepperField(value: Binding(get: { Double(model.copies) },
                                            set: { model.copies = Int($0.rounded()) }),
                             range: 1...50, step: 1, format: { String(format: "%.0f", $0) })
            }
            HStack(spacing: 8) {
                RowLabel(L.density, width: labelWidth)
                Slider(value: Binding(get: { Double(model.darkLevel) },
                                      set: { model.darkLevel = Int($0.rounded()) }),
                       in: 1...16)
                    .tint(Design.accent)
                valueBox("\(model.darkLevel)", width: 40)
            }
        }
    }

    private var paperDescription: String {
        model.doc.isDieCut
            ? "\(model.paperSummary) · \(L.gapSummary(String(format: "%.1f", model.doc.gapLenMM)))"
            : model.paperSummary
    }

    private var visibleCount: Int {
        model.doc.elements.filter { !$0.hidden }.count
    }

    private func summaryRow(_ label: String, value: String) -> some View {
        HStack(spacing: 8) {
            RowLabel(label, width: labelWidth)
            Text(value)
                .font(.designBody)
                .foregroundStyle(Design.textPrimary)
                .lineLimit(1)
        }
    }

    // MARK: Single element

    @ViewBuilder
    private var elementSection: some View {
        if let id = model.selectedElementID, let el = model.element(id) {
            VStack(alignment: .leading, spacing: 10) {
                Text(L.elementProperties(el.kind.label))
                    .font(.designTitle)
                    .foregroundStyle(Design.textPrimary)
                switch el.kind {
                case .text: textFields(id, el)
                case .qr: qrFields(id, el)
                case .barcode: barcodeFields(id, el)
                case .image: imageFields(id, el)
                case .shape: shapeFields(id, el)
                }
                rotationRows(id, el)
                positionRow(id, el)
                alignRow
            }
            // New identity per selected element: otherwise the text fields keep
            // their internal edit state across selection changes and show the
            // previous element's stale content (v1 pitfall, kept).
            .id(id)
        }
    }

    @ViewBuilder
    private func textFields(_ id: UUID, _ el: LabelElement) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L.content).font(.designCaption).foregroundStyle(Design.textSecondary)
            TextEditor(text: bindText(id, el))
                .font(.designBody)
                .foregroundStyle(Design.textPrimary)
                .frame(height: 64)
                .overlay(RoundedRectangle(cornerRadius: Design.radiusControl)
                    .stroke(Design.hairline, lineWidth: 1))
        }
        HStack(spacing: 8) {
            RowLabel(L.fontFamily, width: labelWidth)
            FontField(family: bindStyle(id, el, \.fontFamily)).equatable()
        }
        HStack(spacing: 8) {
            RowLabel(L.fontSize, width: labelWidth)
            Slider(value: bindFontSize(id, el), in: 12...72).tint(Design.accent)
            valueBox("\(Int(el.fontSize))", width: 44)
        }
        HStack(spacing: 8) {
            RowLabel(L.bold, width: labelWidth)
            Toggle("", isOn: bindBold(id, el))
                .toggleStyle(.switch)
                .tint(Design.accent)
                .labelsHidden()
                .controlSize(.small)
        }
        percentRow(L.tracking, bindStyle(id, el, \.tracking), range: LabelElement.trackingRange)
        percentRow(L.textHeight, bindStyle(id, el, \.textHeight), range: LabelElement.textHeightRange)
        HStack(spacing: 8) {
            RowLabel(L.wrapWidth, width: labelWidth)
            PickerField(selection: bindWrapWidth(id, el), options: wrapWidthOptions(el))
        }
    }

    /// Slider for coarse steps of 5 (so 0% / 100% are easy to hit) plus a
    /// field for exact values.
    private func percentRow(_ label: String, _ value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        HStack(spacing: 8) {
            RowLabel(label, width: labelWidth)
            Slider(value: Binding(get: { Double(value.wrappedValue) },
                                  set: { value.wrappedValue = Int(($0 / 5).rounded()) * 5 }),
                   in: Double(range.lowerBound)...Double(range.upperBound)).tint(Design.accent)
            PercentField(value: value, range: range).frame(width: 56)
        }
    }

    @ViewBuilder
    private func qrFields(_ id: UUID, _ el: LabelElement) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L.content).font(.designCaption).foregroundStyle(Design.textSecondary)
            TextField(L.qrPlaceholder, text: bindText(id, el))
                .textFieldStyle(.plain)
                .font(.designBody)
                .foregroundStyle(Design.textPrimary)
                .padding(.horizontal, 8)
                .frame(height: 28)
                .fieldFrame()
        }
        HStack(spacing: 8) {
            RowLabel(L.size, width: labelWidth)
            Slider(value: bindSize(id, el, range: 24...160), in: 24...160).tint(Design.accent)
            valueBox("\(el.size)", width: 44)
        }
        HStack(spacing: 8) {
            RowLabel(L.errorCorrection, width: labelWidth)
            PickerField(selection: bindErrorCorrection(id, el),
                        options: [(L.errorCorrectionDefault, Optional<String>.none),
                                  ("L", "L"), ("M", "M"), ("Q", "Q"), ("H", "H")])
        }
    }

    @ViewBuilder
    private func barcodeFields(_ id: UUID, _ el: LabelElement) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L.content).font(.designCaption).foregroundStyle(Design.textSecondary)
            TextField(L.barcodePlaceholder, text: bindText(id, el))
                .textFieldStyle(.plain)
                .font(.designBody)
                .foregroundStyle(Design.textPrimary)
                .padding(.horizontal, 8)
                .frame(height: 28)
                .fieldFrame()
        }
        HStack(spacing: 8) {
            RowLabel(L.height, width: labelWidth)
            Slider(value: bindSize(id, el, range: 24...160), in: 24...160).tint(Design.accent)
            valueBox("\(el.size)", width: 44)
        }
        // 条码宽度由内容推算，不可手调（§6.5）。
        summaryRow(L.width, value: L.auto)
    }

    @ViewBuilder
    private func imageFields(_ id: UUID, _ el: LabelElement) -> some View {
        let lower = CanvasResize.minImageWidth(
            aspect: el.imageAspect, turned: el.rotation != 0, paper: LabelRenderer.contentSize(model.doc))
        // A Slider needs a non-empty range even when only one width fits.
        let range = lower...max(lower + 1, ImageEditing.maxWidth(aspect: el.imageAspect, turn: el.turn, in: model.doc))
        PillButton(L.editImageButton) { model.editImage(id) }
        HStack(spacing: 8) {
            RowLabel(L.width, width: labelWidth)
            Slider(value: bindImageWidth(id, el),
                   in: Double(range.lowerBound)...Double(range.upperBound)).tint(Design.accent)
            valueBox("\(el.size)", width: 44)
        }
        HStack(spacing: 8) {
            RowLabel(L.imageStyle, width: labelWidth)
            PickerField(selection: bindDither(id, el),
                        options: [(L.imageHalftone, true), (L.imageLineArt, false)])
        }
        HStack(spacing: 8) {
            RowLabel(L.brightness, width: labelWidth)
            Slider(value: bindBrightness(id, el), in: -100...100).tint(Design.accent)
            valueBox("\(el.brightness)", width: 44)
        }
    }

    @ViewBuilder
    private func shapeFields(_ id: UUID, _ el: LabelElement) -> some View {
        let paper = LabelRenderer.contentSize(model.doc)
        let low = LabelElement.minShapeSide
        HStack(spacing: 8) {
            RowLabel(L.shape, width: labelWidth)
            PickerField(selection: bindStyle(id, el, \.shape),
                        options: ShapeKind.allCases.map { ($0.label, $0) })
        }
        HStack(spacing: 8) {
            RowLabel(L.imageStyle, width: labelWidth)
            PickerField(selection: bindStyle(id, el, \.shapeFilled),
                        options: [(L.shapeFilled, true), (L.shapeHollow, false)])
        }
        if !el.shapeFilled {
            sliderRow(L.shapeLine, value: el.shapeLine, range: LabelElement.shapeLineRange) { new in
                model.editText(id) { $0.shapeLine = new }
            }
        }
        // Width and height are independent: a square turns into a frame or a bar.
        sliderRow(L.width, value: el.size, range: low...max(low + 1, paper.width)) { new in
            model.resizeShape(id, width: new, height: el.imageHeight(width: el.size))
        }
        sliderRow(L.height, value: el.imageHeight(width: el.size), range: low...max(low + 1, paper.height)) { new in
            model.resizeShape(id, width: el.size, height: new)
        }
    }

    private func sliderRow(_ label: String, value: Int, range: ClosedRange<Int>,
                           set: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 8) {
            RowLabel(label, width: labelWidth)
            Slider(value: Binding(get: { Double(value) }, set: { set(Int($0.rounded())) }),
                   in: Double(range.lowerBound)...Double(range.upperBound)).tint(Design.accent)
            valueBox("\(value)", width: 44)
        }
    }

    @ViewBuilder
    private func rotationRows(_ id: UUID, _ el: LabelElement) -> some View {
        let degrees = Binding(get: { model.element(id)?.rotation ?? el.rotation },
                              set: { model.rotate(id, to: $0) })
        HStack(spacing: 8) {
            RowLabel(L.rotation, width: labelWidth)
            quarterTurnButtons
            Slider(value: Binding(get: { Double(degrees.wrappedValue) },
                                  set: { degrees.wrappedValue = min(355, Int(($0 / 5).rounded()) * 5) }),
                   in: 0...359).tint(Design.accent)
            PercentField(value: degrees, range: 0...359, unit: "°").frame(width: 48)
        }
        if !el.isQuarterTurn, el.kind == .qr || el.kind == .barcode {
            Text(L.tiltedCodeHint)
                .font(.designCaption)
                .foregroundStyle(Design.stateWarn)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var quarterTurnButtons: some View {
        HStack(spacing: 4) {
            miniIconButton("rotate.left", L.rotateLeft) { model.rotateSelection(by: -90) }
            miniIconButton("rotate.right", L.rotateRight) { model.rotateSelection(by: 90) }
        }
    }

    @ViewBuilder
    private func positionRow(_ id: UUID, _ el: LabelElement) -> some View {
        HStack(spacing: 8) {
            RowLabel(L.position, width: labelWidth)
            PositionField(prefix: "X", value: bindPosition(id, el, axis: \.x))
                .frame(width: 72)
            PositionField(prefix: "Y", value: bindPosition(id, el, axis: \.y))
                .frame(width: 72)
        }
    }

    @ViewBuilder
    private var alignRow: some View {
        HStack(spacing: 8) {
            RowLabel(L.align, width: labelWidth)
            alignButtons
        }
    }

    /// 与纸张对齐（单选）/ 选区对齐（多选）六键（§5.4）。
    @ViewBuilder
    private var alignButtons: some View {
        HStack(spacing: 4) {
            miniIconButton("align.horizontal.left", L.alignLeft) { model.alignSelection(.left) }
            miniIconButton("align.horizontal.center", L.alignCenterH) { model.alignSelection(.hCenter) }
            miniIconButton("align.horizontal.right", L.alignRight) { model.alignSelection(.right) }
            miniIconButton("align.vertical.top", L.alignTop) { model.alignSelection(.top) }
            miniIconButton("align.vertical.center", L.alignCenterV) { model.alignSelection(.vCenter) }
            miniIconButton("align.vertical.bottom", L.alignBottom) { model.alignSelection(.bottom) }
        }
    }

    private func miniIconButton(_ symbol: String, _ help: String,
                                action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Design.textSecondary)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 4).fill(Design.bgSidebar))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Design.hairline, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func valueBox(_ text: String, width: CGFloat) -> some View {
        Text(text)
            .font(.designValue)
            .foregroundStyle(Design.textPrimary)
            .monospacedDigit()
            .frame(width: width, height: 28)
            .fieldFrame()
    }

    // MARK: Multi-selection (≥2)

    @ViewBuilder
    private var multiSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L.selectedCount(model.selectedIDs.count))
                .font(.designTitle)
                .foregroundStyle(Design.textPrimary)
            alignRow
            HStack(spacing: 8) {
                RowLabel(L.rotation, width: labelWidth)
                quarterTurnButtons
            }
            if model.selectedIDs.count >= 3 {
                HStack(spacing: 8) {
                    RowLabel(L.distribute, width: labelWidth)
                    miniIconButton("arrow.left.and.right", L.distributeH) {
                        model.distributeSelection(horizontal: true)
                    }
                    miniIconButton("arrow.up.and.down", L.distributeV) {
                        model.distributeSelection(horizontal: false)
                    }
                }
            }
            Button {
                model.deleteSelection()
            } label: {
                Label(L.deleteSelected, systemImage: "trash")
                    .font(.designBody)
                    .foregroundStyle(Design.stateError)
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: Design.radiusControl).fill(Design.bgSidebar))
                    .overlay(RoundedRectangle(cornerRadius: Design.radiusControl).stroke(Design.hairline, lineWidth: 1))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Layer list (§5.6)

    @ViewBuilder
    private var layerSection: some View {
        Divider().overlay(Design.hairline).padding(.top, 8)
        DisclosureGroup(isExpanded: $layersExpanded) {
            // z 序：顶部在前 = 文档数组倒序。
            ForEach(model.doc.elements.reversed()) { el in
                LayerRow(el: el,
                         selected: model.selectedIDs.contains(el.id),
                         onSelect: {
                             model.commitPendingTextEdit()
                             model.setSelection([el.id], primary: el.id)
                             model.scrollToElementID = el.id
                         },
                         onToggleHidden: { model.setHidden(el.id, !el.hidden) },
                         draggingID: draggingLayerID,
                         onDragStart: { draggingLayerID = el.id },
                         onDrop: { source in
                             model.moveElement(source, to: el.id)
                             draggingLayerID = nil
                         })
            }
        } label: {
            Text(L.layers)
                .font(.designTitle)
                .foregroundStyle(Design.textPrimary)
        }
        .padding(.top, 6)
    }

    /// Currently dragged layer row (set in onDrag, consumed by performDrop).
    @State private var draggingLayerID: UUID?

    // MARK: Print button (right column bottom, 常驻可见 §2.1)

    private var printButton: some View {
        Button {
            model.print_()
        } label: {
            HStack(spacing: 6) {
                if model.printing {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                } else {
                    Image(systemName: "printer")
                        .font(.system(size: 12, weight: .medium))
                }
                Text(model.printing ? L.sending : L.print)
                    .font(.designTitle)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 8).fill(Design.accentFill))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!model.connected || model.printing)
        .opacity(model.connected ? 1 : 0.4)
    }

    // MARK: Bindings (routed through editText → coalesced history)

    private func bindText(_ id: UUID, _ el: LabelElement) -> Binding<String> {
        Binding(
            get: { model.element(id)?.text ?? el.text },
            set: { newText in model.editText(id) { $0.text = newText } }
        )
    }

    private func bindStyle<V>(_ id: UUID, _ el: LabelElement,
                              _ key: WritableKeyPath<LabelElement, V>) -> Binding<V> {
        Binding(
            get: { model.element(id)?[keyPath: key] ?? el[keyPath: key] },
            set: { newValue in model.editText(id) { $0[keyPath: key] = newValue } }
        )
    }

    private func bindFontSize(_ id: UUID, _ el: LabelElement) -> Binding<Double> {
        Binding(
            get: { Double(model.element(id)?.fontSize ?? el.fontSize) },
            set: { newSize in model.editText(id) { $0.fontSize = CGFloat(newSize) } }
        )
    }

    private func bindBold(_ id: UUID, _ el: LabelElement) -> Binding<Bool> {
        Binding(
            get: { model.element(id)?.bold ?? el.bold },
            set: { newBold in model.editText(id) { $0.bold = newBold } }
        )
    }

    private func bindWrapWidth(_ id: UUID, _ el: LabelElement) -> Binding<Int> {
        Binding(
            get: {
                let now = model.element(id) ?? el
                return now.hasAutoWrap ? 0 : now.width
            },
            set: { newWidth in
                let doc = model.doc
                model.editText(id) { $0.setWrapWidth(newWidth, in: doc) }
            }
        )
    }

    private func wrapWidthOptions(_ el: LabelElement) -> [(label: String, value: Int)] {
        var options: [(label: String, value: Int)] = [(L.auto, 0)]
        for w in stride(from: 40, through: 304, by: 8) {
            options.append(("\(w)", w))
        }
        let current = el.width
        if current > 0, !options.contains(where: { $0.value == current }) {
            options.append(("\(current)", current))
        }
        return options
    }

    private func bindSize(_ id: UUID, _ el: LabelElement, range: ClosedRange<Int>) -> Binding<Double> {
        Binding(
            get: { Double(model.element(id)?.size ?? el.size) },
            set: { newSize in model.editText(id) { $0.size = Int(newSize.rounded()) } }
        )
    }

    /// The slider spans the whole paper, so move the image back when it grows
    /// past the right or bottom edge.
    private func bindImageWidth(_ id: UUID, _ el: LabelElement) -> Binding<Double> {
        Binding(
            get: { Double(model.element(id)?.size ?? el.size) },
            set: { newSize in
                let paper = LabelRenderer.contentSize(model.doc)
                let size = min(Int(newSize.rounded()), ImageEditing.maxWidth(aspect: el.imageAspect, turn: el.turn,
                                                                               in: model.doc))
                model.editText(id) {
                    $0.size = size
                    $0.x = max(0, min($0.x, paper.width - $0.dotsWidth()))
                    $0.y = max(0, min($0.y, paper.height - $0.dotsHeight()))
                }
            }
        )
    }

    private func bindDither(_ id: UUID, _ el: LabelElement) -> Binding<Bool> {
        Binding(
            get: { model.element(id)?.dither ?? el.dither },
            set: { newDither in model.editText(id) { $0.dither = newDither } }
        )
    }

    private func bindBrightness(_ id: UUID, _ el: LabelElement) -> Binding<Double> {
        Binding(
            get: { Double(model.element(id)?.brightness ?? el.brightness) },
            set: { newValue in model.editText(id) { $0.brightness = Int(newValue.rounded()) } }
        )
    }

    private func bindErrorCorrection(_ id: UUID, _ el: LabelElement) -> Binding<String?> {
        Binding(
            get: { model.element(id)?.errorCorrection ?? el.errorCorrection },
            set: { newLevel in model.editText(id) { $0.errorCorrection = newLevel } }
        )
    }

    private func bindPosition(_ id: UUID, _ el: LabelElement,
                              axis: WritableKeyPath<LabelElement, Int>) -> Binding<Int> {
        Binding(
            get: { model.element(id)?[keyPath: axis] ?? el[keyPath: axis] },
            set: { newPos in model.editText(id) { $0[keyPath: axis] = max(0, newPos) } }
        )
    }
}

// MARK: - Layer row

private struct LayerRow: View {
    let el: LabelElement
    let selected: Bool
    let onSelect: () -> Void
    let onToggleHidden: () -> Void
    /// Layer currently being dragged (set by onDragStart on any row).
    let draggingID: UUID?
    let onDragStart: () -> Void
    let onDrop: (UUID) -> Void

    @State private var isDropTarget = false

    private var summary: String {
        switch el.kind {
        case .text:
            let t = el.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? L.untitled : String(t.prefix(8))
        case .qr: return el.text.isEmpty ? L.qrCode : String(el.text.prefix(8))
        case .barcode: return el.text.isEmpty ? L.barcode : String(el.text.prefix(8))
        case .image: return el.text.isEmpty ? L.untitled : String(el.text.prefix(8))
        case .shape: return el.shape.label
        }
    }

    private var kindSymbol: String {
        switch el.kind {
        case .text: return "t.square"
        case .qr: return "qrcode"
        case .barcode: return "barcode"
        case .image: return "photo"
        case .shape: return el.shape.symbol(filled: el.shapeFilled)
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: kindSymbol)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(iconColor)
                .frame(width: 14)
            Text("\(el.kind.label) · \(summary)")
                .font(.designBody)
                .foregroundStyle(textColor)
                .lineLimit(1)
            if el.hidden {
                Text(L.hidden)
                    .font(.designCaption)
                    .foregroundStyle(Design.textTertiary)
            }
            Spacer(minLength: 0)
            Button(action: onToggleHidden) {
                Image(systemName: el.hidden ? "eye.slash" : "eye")
                    .font(.system(size: 12))
                    .foregroundStyle(el.hidden ? Design.textTertiary : Design.textSecondary)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(el.hidden ? L.show : L.hide)
        }
        .padding(.horizontal, 8)
        .frame(height: 32)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isDropTarget ? Design.accentSubtle.opacity(0.6)
                        : selected ? Design.accentSubtle : .clear)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onDrag {
            onDragStart()
            return NSItemProvider(object: el.id.uuidString as NSString)
        }
        .onDrop(of: [.text], delegate: LayerDropDelegate(target: el.id,
                                                         draggingID: draggingID,
                                                         active: $isDropTarget,
                                                         onDrop: onDrop))
    }

    private var iconColor: Color {
        selected ? Design.accent : (el.hidden ? Design.textTertiary : Design.textSecondary)
    }

    private var textColor: Color {
        selected ? Design.accent : (el.hidden ? Design.textTertiary : Design.textPrimary)
    }
}

/// Drop delegate for layer reordering: dropping row A on row B moves A to B.
/// The source id is tracked by InspectorPanel (set in onDrag) — reading the
/// async NSItemProvider inside performDrop would need blocking.
private struct LayerDropDelegate: DropDelegate {
    let target: UUID
    let draggingID: UUID?
    @Binding var active: Bool
    let onDrop: (UUID) -> Void

    func dropEntered(info: DropInfo) { active = true }
    func dropExited(info: DropInfo) { active = false }

    func performDrop(info: DropInfo) -> Bool {
        active = false
        guard let source = draggingID else { return false }
        onDrop(source)
        return true
    }

    func validateDrop(info: DropInfo) -> Bool { draggingID != nil }
}
