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
// Main window UI, restyled after the v2 design spec (docs/design-spec-v2.md).
// Layout: 48pt title row + 44pt toolbar
// row on top, canvas area on the left, 280pt (240–340) property inspector on
// the right, 32pt status bar at the bottom. Device/paper configuration moved
// into popovers; system traffic lights are restored (v1's custom lights and
// full-window drag view are gone). Printing/transport logic stays in
// PrintModel (P1LabelApp.swift) — this file is presentation only.

import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Window chrome

/// 顶栏拖拽条：hiddenTitleBar 窗口没有可拖拽的标题栏，把顶栏上的鼠标按下
/// 转发给 NSWindow.performDrag（真正的系统拖拽循环）。只覆盖顶部 chrome 两行，
/// 画布手势面不受影响 —— isMovableByWindowBackground 会劫持画布拖拽（v1
/// 已在真机验证过该坑，见 git 历史）。
/// 当 `titleBarHeight` 非空时，同时将系统红绿灯垂直居中对齐到该高度的顶栏中。
private struct WindowDragStrip: NSViewRepresentable {
    var titleBarHeight: CGFloat? = nil

    final class StripView: NSView {
        var titleBarHeight: CGFloat?
        private var observers: [NSObjectProtocol] = []

        deinit { removeObservers() }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeObservers()
            guard let window, titleBarHeight != nil else { return }
            let nc = NotificationCenter.default
            let names: [Notification.Name] = [
                NSWindow.didResizeNotification,
                NSWindow.didEndLiveResizeNotification,
                NSWindow.didExitFullScreenNotification,
                NSWindow.didBecomeKeyNotification
            ]
            for name in names {
                observers.append(nc.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    self?.alignTrafficLights()
                })
            }
            alignTrafficLights()
            DispatchQueue.main.async { [weak self] in self?.alignTrafficLights() }
        }

        override func layout() {
            super.layout()
            alignTrafficLights()
        }

        private func removeObservers() {
            for obs in observers { NotificationCenter.default.removeObserver(obs) }
            observers.removeAll()
        }

        private func alignTrafficLights() {
            guard let height = titleBarHeight,
                  let window,
                  !window.styleMask.contains(.fullScreen) else { return }
            let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton]
                .compactMap { window.standardWindowButton($0) }
            guard buttons.count == 3,
                  let titlebarView = buttons[0].superview,
                  let container = titlebarView.superview,
                  let themeFrame = container.superview else { return }

            let targetContainer = NSRect(
                x: container.frame.origin.x,
                y: themeFrame.bounds.height - height,
                width: themeFrame.bounds.width,
                height: height
            )
            if container.frame != targetContainer {
                container.frame = targetContainer
            }
            if titlebarView.frame != container.bounds {
                titlebarView.frame = container.bounds
            }

            let leftInset: CGFloat = 16
            let spacing: CGFloat = 20
            for (i, btn) in buttons.enumerated() {
                let target = NSPoint(
                    x: leftInset + CGFloat(i) * spacing,
                    y: round((titlebarView.bounds.height - btn.frame.height) / 2)
                )
                if btn.frame.origin != target {
                    btn.setFrameOrigin(target)
                }
            }
        }
    }

    func makeNSView(context: Context) -> StripView {
        let v = StripView()
        v.titleBarHeight = titleBarHeight
        return v
    }

    func updateNSView(_ nsView: StripView, context: Context) {
        nsView.titleBarHeight = titleBarHeight
    }
}

// MARK: - Popover plumbing

/// Anchor frames (window coords) of popover trigger buttons.
private struct PopoverAnchorKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private func popoverAnchor(_ id: String) -> some View {
    GeometryReader { geo in
        Color.clear.preference(key: PopoverAnchorKey.self,
                               value: [id: geo.frame(in: .global)])
    }
}

/// Popover card chrome per the spec (§4): white, radius.panel, hairline stroke,
/// double shadow (near + far), width 308, padding 14, row spacing 10.
private struct PopoverCard<Content: View>: View {
    var width: CGFloat = 308
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content
        }
        .padding(14)
        .frame(width: width, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Design.radiusPanel)
                .fill(Design.bgSidebar)
                .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                .shadow(color: .black.opacity(0.12), radius: 24, y: -4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Design.radiusPanel)
                .stroke(Design.hairline, lineWidth: 1)
        )
    }
}

/// 灰轨白胶囊分段控件（设备 popover「连接方式」，设计稿定稿样式）。
private struct Segmented<T: Hashable>: View {
    @Binding var selection: T
    let options: [(label: String, value: T)]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { opt in
                let selected = selection == opt.value
                Text(opt.label)
                    .font(.system(size: 11, weight: selected ? .medium : .regular))
                    .foregroundStyle(selected ? Design.textPrimary : Design.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(selected ? Design.bgSidebar : .clear)
                            .shadow(color: selected ? .black.opacity(0.08) : .clear, radius: 1, y: 1)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { selection = opt.value }
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 6).fill(Design.bgCanvas))
    }
}

/// 行尾小徽章（「上次连接」「打印机」）。
private struct Badge: View {
    let text: String
    var tint: Color = Design.accent

    init(_ text: String, tint: Color = Design.accent) {
        self.text = text
        self.tint = tint
    }

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 4).fill(tint.opacity(0.12)))
    }
}

// MARK: - Main view

struct ContentView: View {
    @ObservedObject var model: PrintModel
    /// 画布缩放是视图状态（§5.7）：不进撤销栈、不进文档。
    @State private var scale: CGFloat = 2.0
    @State private var showDevicePopover = false
    @State private var showPaperPopover = false
    @State private var anchorFrames: [String: CGRect] = [:]
    @AppStorage("P1Label.inspectorWidth") private var inspectorWidth: Double = 280
    @State private var dividerBase: Double?
    @State private var hoveringDivider = false

    /// Wider minimum in English, whose row labels take more room.
    private var minInspectorWidth: Double { L10n.current == .en ? 256 : 240 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                titleRow
                toolbarRow
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        BoardBar(model: model)
                        LabelCanvas(model: model,
                                    doc: Binding(
                                        get: { model.doc },
                                        // Canvas commits are whole-doc writes; funnel
                                        // through the history-recording setter.
                                        set: { model.applyCanvasWrite($0) }),
                                    selection: Binding(
                                        get: { model.selectedIDs },
                                        set: { model.setSelection($0) }),
                                    primaryID: Binding(
                                        get: { model.selectedElementID },
                                        set: { model.setPrimary($0) }),
                                    scale: $scale,
                                    spacePanning: $model.spacePanning,
                                    snapEnabled: $model.snapEnabled)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            // An image file dropped on the canvas: same as the Image button.
                            .dropDestination(for: URL.self) { urls, _ in
                                guard !model.sheetOpen, let url = urls.first(where: {
                                    $0.isFileURL && UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true
                                }) else { return false }
                                // Not inside the drop: an error alert would block the drag.
                                DispatchQueue.main.async { model.importImage(url) }
                                return true
                            }
                    }
                    inspectorDivider
                    InspectorPanel(model: model, scale: $scale)
                        .frame(width: max(inspectorWidth, minInspectorWidth))
                }
                statusBar
            }
            .background(Design.bgWindow)

            // Popover overlay: a transparent catcher dismisses on outside click.
            if showDevicePopover || showPaperPopover {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { closePopovers() }
            }
            if showDevicePopover, let f = anchorFrames["device"] {
                DevicePopover(model: model)
                    .offset(x: f.minX + f.width - 308, y: f.maxY + 6)
            }
            if showPaperPopover, let f = anchorFrames["paper"] {
                PaperPopover(model: model)
                    .offset(x: f.minX + f.width - 308, y: f.maxY + 6)
            }
        }
        .onPreferenceChange(PopoverAnchorKey.self) { anchorFrames = $0 }
        .onChange(of: showDevicePopover || showPaperPopover) { model.popoverOpen = $0 }
        .ignoresSafeArea(edges: .top)
        .sheet(item: $model.imageDraft) { ImageEditor(model: model, draft: $0) }
        .sheet(isPresented: $model.showsSpanMap) { SpanMap(model: model) }
        .onAppear {
            model.theme.apply()
            model.startGlobalMonitors()
            model.connect()
            setDefaultWindowSizeIfNeeded()
        }
    }

    private func setDefaultWindowSizeIfNeeded() {
        let key = "P1Label.didDefaultFrame"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        DispatchQueue.main.async {
            guard let window = NSApp.windows.first(where: { $0.contentView != nil }) else { return }
            window.setFrame(CGRect(origin: window.frame.origin, size: CGSize(width: 1280, height: 800)),
                            display: true)
        }
    }

    private func closePopovers() {
        showDevicePopover = false
        showPaperPopover = false
    }

    // MARK: Title row (48pt)

    private var titleRow: some View {
        HStack(spacing: 12) {
            // 系统红绿灯由 WindowDragStrip 垂直居中在 48pt 顶栏左侧（右缘 x=70）；
            // 留出 64pt 空位（加左侧 12pt padding 与 12pt spacing，标题从 x=88 起）。
            Spacer().frame(width: 64)
            Text(model.fileName)
                .font(.designTitle)
                .foregroundStyle(Design.textPrimary)
                .lineLimit(1)
                .help(model.fileURL?.path ?? "")
            if model.autosaveFailed {
                Text(L.autosaveFailed)
                    .font(.designCaption)
                    .foregroundStyle(Design.stateError)
            } else if model.hasUnsavedChanges {
                Text(L.notSaved)
                    .font(.designCaption)
                    .foregroundStyle(Design.textTertiary)
            }
            Spacer()
            paperButton
                .background(popoverAnchor("paper"))
            deviceChip
                .background(popoverAnchor("device"))
            themeMenu
            languageMenu
            IconButton(symbol: "slider.horizontal.3", help: L.printerAndConnection) {
                showDevicePopover.toggle()
                showPaperPopover = false
            }
            .padding(.trailing, 12)
        }
        .padding(.leading, 12)
        .frame(height: 48)
        .background(Design.bgSidebar)
        .background(WindowDragStrip(titleBarHeight: 48))
    }

    private var paperButton: some View {
        Button {
            showPaperPopover.toggle()
            showDevicePopover = false
        } label: {
            HStack(spacing: 6) {
                Text(L.paperButton(model.currentSavedPaper.map { L.savedPaperOption($0.name) } ?? model.paperSummary))
                    .font(.designBody)
                    .foregroundStyle(Design.textPrimary)
                    .lineLimit(1)
                    .frame(maxWidth: 240)
                    .fixedSize()
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Design.textTertiary)
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: Design.radiusControl).fill(Design.bgSidebar))
            .overlay(RoundedRectangle(cornerRadius: Design.radiusControl).stroke(Design.hairline, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Same picker as in the View menu (P1LabelApp).
    private var themeMenu: some View {
        Menu {
            ThemePicker(model: model)
        } label: {
            Image(systemName: "circle.lefthalf.filled")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Design.textSecondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: 36, height: 36)
        .help(L.theme)
        .accessibilityLabel(L.theme)
    }

    /// Globe menu; the same picker is also in the menu bar (P1LabelApp).
    private var languageMenu: some View {
        Menu {
            LanguagePicker(model: model)
        } label: {
            Image(systemName: "globe")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Design.textSecondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: 36, height: 36)
        .help(L.language)
        .accessibilityLabel(L.language)
    }

    private var deviceChip: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(model.connected ? Design.stateOK
                        : model.connecting ? Design.textTertiary
                        : model.isStateError ? Design.stateError : Design.textTertiary)
                .frame(width: 8, height: 8)
            Text(model.stateText)
                .font(.designCaption)
                .foregroundStyle(Design.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .contentShape(Rectangle())
        .onTapGesture {
            showDevicePopover.toggle()
            showPaperPopover = false
        }
        .help(L.printerAndConnection)
    }

    // MARK: Toolbar row (44pt)

    private var toolbarRow: some View {
        HStack(spacing: 8) {
            IconButton(symbol: "doc.badge.plus", help: L.newFile + " ⌘N") { model.newFile() }
            IconButton(symbol: "folder", help: L.openFile + " ⌘O") { model.chooseFileToOpen() }
            IconButton(symbol: nil, help: L.saveFile + " ⌘S") { model.saveFile() }
            Divider().frame(height: 18).overlay(Design.hairline)
            addButton("t.square", L.text) { model.addElement(.text) }
            addButton("qrcode", L.qrCode) { model.addElement(.qr) }
            addButton("barcode", L.barcode) { model.addElement(.barcode) }
            addButton("photo", L.image) { model.chooseImage() }
            shapeMenu
            IconButton(symbol: "arrow.uturn.left", help: "\(L.undo) ⌘Z",
                       disabled: !model.canUndo) { model.undo() }
            IconButton(symbol: "arrow.uturn.right", help: "\(L.redo) ⇧⌘Z",
                       disabled: !model.canRedo) { model.redo() }
            Divider().frame(height: 18).overlay(Design.hairline)
            IconButton(symbol: "doc.on.doc", help: "\(L.copy) ⌘C",
                       disabled: model.selectedIDs.isEmpty) { model.copySelection() }
            IconButton(symbol: "trash", help: "\(L.delete) ⌫",
                       disabled: model.selectedIDs.isEmpty) { model.deleteSelection() }
            Spacer()
            ZoomStepper(scale: $scale, onFit: { model.requestFit() })
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(Design.bgSidebar)
        .background(WindowDragStrip())
        .overlay(alignment: .bottom) { Divider().overlay(Design.hairline) }
    }

    private func addButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { addLabel(symbol, title) }
            .buttonStyle(.plain)
            .help(L.addElement(title))
    }

    private func addLabel(_ symbol: String, _ title: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
            Text(title)
                .font(.system(size: 12, weight: .medium))
        }
        .foregroundStyle(Design.accent)
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: Design.radiusControl).fill(Design.accentSubtle))
        .contentShape(Rectangle())
    }

    private var shapeMenu: some View {
        Menu {
            shapeItems(L.shapeFilled, filled: true)
            shapeItems(L.shapeHollow, filled: false)
        } label: {
            addLabel("square.on.circle", L.shape)
        }
        // .plain keeps the label as drawn; .borderlessButton would restyle it.
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L.addElement(L.shape))
    }

    private func shapeItems(_ title: String, filled: Bool) -> some View {
        Section(title) {
            ForEach(ShapeKind.allCases, id: \.self) { shape in
                Button { model.addShape(shape, filled: filled) } label: {
                    Label(shape.label, systemImage: shape.symbol(filled: filled)).labelStyle(.titleAndIcon)
                }
            }
        }
    }

    // MARK: Inspector divider (240–340, remembered)

    private var inspectorDivider: some View {
        ZStack {
            Rectangle().fill(Design.hairline).frame(width: 1)
            Color.clear
                .frame(width: 10)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { g in
                            let base = dividerBase ?? max(inspectorWidth, minInspectorWidth)
                            if dividerBase == nil { dividerBase = base }
                            inspectorWidth = min(340, max(minInspectorWidth, base - g.translation.width))
                        }
                        .onEnded { _ in dividerBase = nil }
                )
                .onHover { hovering in
                    if hovering && !hoveringDivider {
                        hoveringDivider = true
                        NSCursor.resizeLeftRight.push()
                    } else if !hovering && hoveringDivider {
                        hoveringDivider = false
                        NSCursor.pop()
                    }
                }
                .onDisappear {
                    if hoveringDivider {
                        hoveringDivider = false
                        NSCursor.pop()
                    }
                }
        }
        .frame(width: 9)
    }

    // MARK: Status bar (32pt, §6.4)

    private var statusBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(model.connected ? Design.stateOK
                        : model.connecting ? Design.textTertiary
                        : model.isStateError ? Design.stateError : Design.textTertiary)
                .frame(width: 6, height: 6)
            Text(bottomStateText)
                .font(.designCaption)
                .foregroundStyle(Design.textSecondary)
            Text("· \(model.paperSummary)")
                .font(.designCaption)
                .foregroundStyle(Design.textSecondary)
            if model.doc.isDieCut {
                Text("· \(L.gapSummary(String(format: "%.1f", model.doc.gapLenMM)))")
                    .font(.designCaption)
                    .foregroundStyle(Design.textSecondary)
            }
            Text("· \(L.elementCount(model.doc.elements.filter { !$0.hidden }.count))")
                .font(.designCaption)
                .foregroundStyle(Design.textSecondary)
            Spacer()
            if model.printing {
                ProgressView(value: model.progress)
                    .progressViewStyle(.linear)
                    .tint(Design.accent)
                    .frame(width: 160)
                Text(model.pageProgress.map { L.printPage($0.page, $0.total) } ?? "")
                    .font(.designCaption)
                    .foregroundStyle(Design.textSecondary)
                    .monospacedDigit()
            } else if let result = model.printResult {
                Text(result.text)
                    .font(.designCaption)
                    .foregroundStyle(result.ok ? Design.stateOK : Design.stateError)
                    .transition(.opacity)
            } else {
                Text("\(L.zoom) \(Int((scale * 100).rounded()))%")
                    .font(.designCaption)
                    .foregroundStyle(Design.textTertiary)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 32)
        .background(Design.bgSidebar)
        .overlay(alignment: .top) { Divider().overlay(Design.hairline) }
    }

    private var bottomStateText: String {
        if model.connected { return L.deviceConnectedVia(model.mode.label) }
        if model.connecting { return model.status.text }
        return model.isStateError ? L.deviceConnectFailed : L.deviceNotConnected
    }
}

// MARK: - Language picker

/// Shared by the title-row globe menu and the menu bar.
struct LanguagePicker: View {
    @ObservedObject var model: PrintModel

    var body: some View {
        Picker(L.language, selection: $model.language) {
            ForEach(LanguageSetting.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }
}

// MARK: - Theme picker

/// Shared by the title-row menu and the menu bar.
struct ThemePicker: View {
    @ObservedObject var model: PrintModel

    var body: some View {
        Picker(L.theme, selection: $model.theme) {
            ForEach(ThemeSetting.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }
}

// MARK: - Device popover (§6.2)

private struct DevicePopover: View {
    @ObservedObject var model: PrintModel

    var body: some View {
        PopoverCard {
            Text(L.printerAndConnection)
                .font(.designTitle)
                .foregroundStyle(Design.textPrimary)

            HStack(spacing: 8) {
                Circle()
                    .fill(model.connected ? Design.stateOK
                            : model.connecting ? Design.textTertiary
                            : model.isStateError ? Design.stateError : Design.textTertiary)
                    .frame(width: 8, height: 8)
                Text(model.stateText)
                    .font(.designValue)
                    .foregroundStyle(model.isStateError && !model.connecting
                                     ? Design.stateError : Design.textPrimary)
                Spacer(minLength: 0)
                if model.connected, let info = model.deviceInfo {
                    Text(info.text)
                        .font(.designCaption)
                        .foregroundStyle(Design.textTertiary)
                        .lineLimit(1)
                } else if !model.connected, !model.connecting {
                    PillButton(model.mode == .ble && !model.hasSavedBLEDevice ? L.scan : L.reconnect) {
                        if model.mode == .ble && !model.hasSavedBLEDevice {
                            model.scanForPrinters()
                        } else {
                            model.connect()
                        }
                    }
                    .disabled(model.connecting || model.printing)
                }
            }
            if let detail = model.connectionError {
                DisclosureGroup {
                    Text(detail)
                        .font(.designCaption)
                        .foregroundStyle(Design.stateError)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Text(L.details)
                        .font(.designCaption)
                        .foregroundStyle(Design.textSecondary)
                }
            }

            Divider().overlay(Design.hairline)

            VStack(alignment: .leading, spacing: 8) {
                Text(L.connectionType)
                    .font(.designCaption)
                    .foregroundStyle(Design.textSecondary)
                Segmented(selection: Binding(get: { model.mode },
                                             set: { model.switchMode($0) }),
                          options: [("USB", TransportMode.usb), (L.bluetooth, TransportMode.ble)])
                    .disabled(model.printing || model.connecting)
            }

            if model.mode == .usb {
                Text(L.usbHint)
                    .font(.designCaption)
                    .foregroundStyle(Design.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                bleSection
            }
        }
    }

    @ViewBuilder
    private var bleSection: some View {
        if model.hasSavedBLEDevice {
            HStack(spacing: 8) {
                Text(L.p1Printer)
                    .font(.designValue)
                    .foregroundStyle(Design.accent)
                Badge(L.lastConnected)
                Spacer(minLength: 0)
                PillButton(L.connect) { model.connectSavedBLE() }
                    .disabled(model.connecting || model.printing)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(height: 36)
            .background(RoundedRectangle(cornerRadius: Design.radiusControl).fill(Design.accentSubtle))
        }

        if !model.bleDevices.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(L.nearbyDevices)
                    .font(.designCaption)
                    .foregroundStyle(Design.textSecondary)
                ForEach(model.bleDevices) { d in
                    deviceRow(d)
                }
            }
        }

        Text(L.bleSingleConnectionHint)
            .font(.designCaption)
            .foregroundStyle(Design.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// 附近设备行（32pt）：已识别 accent 点 + 「打印机」badge；未识别灰点。
    private func deviceRow(_ d: P1BLE.DeviceInfo) -> some View {
        let name = d.name.isEmpty ? L.unnamedDevice : d.name
        return HStack(spacing: 8) {
            Circle()
                .fill(d.matchesPrinter ? Design.accent : Design.textTertiary)
                .frame(width: 6, height: 6)
            Text(name)
                .font(.designBody)
                .foregroundStyle(d.matchesPrinter ? Design.textPrimary : Design.textTertiary)
                .lineLimit(1)
            Spacer(minLength: 0)
            if d.matchesPrinter {
                Badge(L.printer)
            }
        }
        .frame(height: 32)
        .contentShape(Rectangle())
        .onTapGesture { model.selectBLEDevice(d) }
        .opacity(model.connecting || model.connected ? 0.5 : 1)
    }
}

// MARK: - Paper popover (§6.3)

private struct PaperPopover: View {
    @ObservedObject var model: PrintModel

    // Picking a preset applies its calibrated defaults; editing width/height
    // by hand demotes the document to "自定义" (presetID = nil) so the picker
    // never claims values that were changed since (v1 semantics preserved).
    private var paperSelection: Binding<String> {
        Binding(
            get: { model.currentSavedPaper?.id ?? selectedPreset?.id ?? PaperPreset.customID },
            set: { id in
                if let p = PaperPreset.byID(id) {
                    model.applyPreset(p)
                } else if let paper = model.savedPapers.first(where: { $0.id == id }) {
                    model.applySavedPaper(paper)
                } else {
                    model.editPaper { $0.presetID = nil }
                }
            }
        )
    }

    private var paperWidthBinding: Binding<Double> {
        Binding(
            get: { model.doc.widthMM },
            set: { newValue in
                model.editPaper { $0.presetID = nil; $0.widthMM = newValue.rounded() }
            }
        )
    }

    private var paperHeightBinding: Binding<Double> {
        Binding(
            get: { model.doc.heightMM },
            set: { newValue in
                model.editPaper { $0.presetID = nil; $0.heightMM = newValue.rounded() }
            }
        )
    }

    private var leftPadBinding: Binding<Double> {
        Binding(
            get: { Double(model.doc.leftPadDots) },
            set: { newValue in model.editPaper { $0.leftPadDots = Int(newValue.rounded()) } }
        )
    }

    private var selectedPreset: PaperPreset? {
        model.doc.presetID.flatMap { PaperPreset.byID($0) }
    }

    private var marginLabelWidth: CGFloat { L10n.current == .en ? 82 : 56 }

    /// 仅自定义/未验证纸张显示警告条（§6.3）。
    private var unverified: Bool {
        if let selectedPreset { return !selectedPreset.hardwareVerified }
        // A saved copy of a verified paper is as good as the catalog entry.
        let doc = model.doc
        return PaperPreset.matching(widthMM: doc.widthMM, heightMM: doc.heightMM,
                                    isDieCut: doc.isDieCut, gapLenMM: doc.gapLenMM)
            .map { !$0.hardwareVerified || $0.leftPadDots != doc.leftPadDots } ?? true
    }

    var body: some View {
        PopoverCard {
            Text(L.paperAndCalibration)
                .font(.designTitle)
                .foregroundStyle(Design.textPrimary)

            HStack(spacing: 8) {
                RowLabel(L.size, width: 36)
                PickerField(selection: paperSelection,
                            options: PaperPreset.all.map { ($0.name, $0.id) }
                                    + model.savedPapers.map { (L.savedPaperOption($0.name), $0.id) }
                                    + [(L.custom, PaperPreset.customID)])
            }

            if unverified {
                Text(L.unverifiedPaper)
                    .font(.designCaption)
                    .foregroundStyle(Design.stateWarn)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Design.radiusControl)
                        .fill(Design.stateWarn.opacity(0.12)))
            }

            HStack(spacing: 8) {
                RowLabel(L.widthShort, width: 16)
                StepperField(value: paperWidthBinding, range: 20...48, step: 1,
                             format: { String(format: "%.0f mm", $0) })
                RowLabel(L.heightShort, width: 16)
                StepperField(value: paperHeightBinding, range: 10...100, step: 1,
                             format: { String(format: "%.0f mm", $0) })
            }

            HStack(spacing: 8) {
                RowLabel(L.paperType, width: 36)
                PickerField(selection: Binding(
                                get: { model.doc.isDieCut },
                                set: { newValue in model.editPaper { $0.isDieCut = newValue } }),
                            options: [(L.dieCutOption, true), (L.continuousOption, false)])
            }

            if model.doc.isDieCut {
                HStack(spacing: 8) {
                    RowLabel(L.gap, width: 36)
                    StepperField(value: Binding(
                                     get: { model.doc.gapLenMM },
                                     set: { newValue in model.editPaper { $0.gapLenMM = newValue } }),
                                 range: 1...10, step: 0.5,
                                 format: { String(format: "%.1f mm", $0) })
                }
            }

            Divider().overlay(Design.hairline)

            Text(L.calibrationAndMargins)
                .font(.designCaption)
                .foregroundStyle(Design.textSecondary)

            HStack(spacing: 8) {
                RowLabel(L.horizontalOffset, width: marginLabelWidth)
                StepperField(value: leftPadBinding, range: 0...120, step: 1,
                             format: { L.dots(String(format: "%.0f", $0)) },
                             warnValue: unverified)
            }
            HStack(spacing: 8) {
                RowLabel(L.rightInset, width: marginLabelWidth)
                StepperField(value: Binding(
                                 get: { Double(model.doc.rightInsetDots) },
                                 set: { newValue in model.editPaper { $0.rightInsetDots = Int(newValue.rounded()) } }),
                             range: 0...Double(LabelDocument.maxRightInset), step: 1,
                             format: { L.dots(String(format: "%.0f", $0)) })
            }
            HStack(spacing: 8) {
                RowLabel(L.marginTop, width: marginLabelWidth)
                StepperField(value: Binding(
                                 get: { model.doc.marginTopMM },
                                 set: { newValue in model.editPaper { $0.marginTopMM = newValue } }),
                             range: 0...10, step: 0.5,
                             format: { String(format: "%.1f mm", $0) })
            }
            HStack(spacing: 8) {
                RowLabel(L.marginBottom, width: marginLabelWidth)
                StepperField(value: Binding(
                                 get: { model.doc.marginBottomMM },
                                 set: { newValue in model.editPaper { $0.marginBottomMM = newValue } }),
                             range: 0...10, step: 0.5,
                             format: { String(format: "%.1f mm", $0) })
            }

            Divider().overlay(Design.hairline)
            savedSection
        }
    }

    // MARK: Saved papers

    @ViewBuilder
    private var savedSection: some View {
        HStack {
            Text(L.savedPapers)
                .font(.designCaption)
                .foregroundStyle(Design.textSecondary)
            Spacer(minLength: 0)
            PillButton(L.saveCurrentPaper) { model.saveCurrentPaper() }
        }
        if model.savedPapers.isEmpty {
            Text(L.noSavedPapers)
                .font(.designCaption)
                .foregroundStyle(Design.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            let rows = VStack(spacing: 2) {
                ForEach(model.savedPapers) { savedRow($0) }
            }
            // A few rows show in full, a long list scrolls.
            if model.savedPapers.count <= 4 { rows } else { ScrollView { rows }.frame(height: 134) }
        }
    }

    private func savedRow(_ paper: SavedPaper) -> some View {
        let active = model.currentSavedPaper?.id == paper.id
        return HStack(spacing: 6) {
            Button { model.applySavedPaper(paper) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Design.accent)
                        .opacity(active ? 1 : 0)
                    Text(paper.name)
                        .font(.designBody)
                        .foregroundStyle(active ? Design.accent : Design.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if paper.name != paper.summary {
                        Text(paper.summary)
                            .font(.designCaption)
                            .foregroundStyle(Design.textTertiary)
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                }
                .frame(height: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(active ? .isSelected : [])
            Button { model.confirmDeletingPaper(paper) } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11))
                    .foregroundStyle(Design.textSecondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L.delete)
            .accessibilityLabel(L.deletePaper(paper.name))
        }
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: Design.radiusControl)
            .fill(active ? Design.accentSubtle : .clear))
    }
}
