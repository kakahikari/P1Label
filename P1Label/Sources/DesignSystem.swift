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
// Design tokens v2 (docs/design-spec-v2.md §3.2) and the small set of shared
// controls that survive the v1 → v2 migration. The v1 `Design` enum lived in
// MainWindow.swift; tokens are now app-wide so the canvas layers can use the
// same palette without importing UI concepts. Discipline: no new bare
// Color(red:green:blue:) outside this file.

import SwiftUI

// MARK: - Design tokens v2

enum Design {
    // Color
    // Light / dark pairs; the label paper and what sits on it use fixed colors.
    static let accent = Color(light: 0x4C6FFF, dark: 0x6684FF)
    static let accentSubtle = Color(light: 0xEEF1FF, dark: 0x2B3354)
    static let bgWindow = Color(light: 0xF2F2F4, dark: 0x1E1E20)
    static let bgSidebar = Color(light: 0xFFFFFF, dark: 0x2A2A2D)
    static let bgCanvas = Color(light: 0xE4E5E9, dark: 0x161618)
    static let canvasGrid = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.04, darkAlpha: 0.07)
    static let textPrimary = Color(light: 0x1C1C1E, dark: 0xF2F2F4)
    static let textSecondary = Color(light: 0x6C6C70, dark: 0xB0B0B6)
    static let textTertiary = Color(light: 0x9A9AA0, dark: 0x85858C)
    static let hairline = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.14)
    /// Filled buttons with white text; the same in both themes for contrast.
    static let accentFill = Color(hex: 0x4C6FFF)
    static let stateOK = Color(hex: 0x34C759)
    static let stateWarn = Color(hex: 0xFF9F0A)
    static let stateError = Color(hex: 0xFF3B30)
    static let guideSnap = Color(hex: 0xFF2D92)

    // Shape
    static let radiusControl: CGFloat = 6
    static let radiusPanel: CGFloat = 10
    static let radiusPaper: CGFloat = 2

    // Shadow — only these two tiers; everything else is a hairline stroke.
    static let shadowCard = Color.black.opacity(0.06)
    static let shadowPaper = Color.black.opacity(0.18)
}

/// Hex-only color initializer so token values stay readable (#RRGGBB).
private extension Color {
    init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / CGFloat(255),
                  green: CGFloat((hex >> 8) & 0xFF) / CGFloat(255),
                  blue: CGFloat(hex & 0xFF) / CGFloat(255))
    }

    /// Resolved each time it is drawn, so views follow a theme change by themselves.
    init(light: UInt32, dark: UInt32, lightAlpha: Double = 1, darkAlpha: Double = 1) {
        let (day, night) = (NSColor(Color(hex: light).opacity(lightAlpha)),
                            NSColor(Color(hex: dark).opacity(darkAlpha)))
        self.init(nsColor: NSColor(name: nil) {
            $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? night : day
        })
    }
}

// MARK: - Theme

/// What the user picked in the appearance menu.
enum ThemeSetting: String, CaseIterable, Identifiable {
    case system, light, dark

    static let defaultsKey = "P1Label.theme"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return L.followSystem
        case .light: return L.themeLight
        case .dark: return L.themeDark
        }
    }

    static var saved: ThemeSetting {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(ThemeSetting.init(rawValue:)) ?? .system
    }

    /// App-wide, so alerts and file panels match the window. Nil = follow macOS.
    @MainActor func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

// MARK: - Typography helpers (system font, PingFang SC fallback)

extension Font {
    /// 面板标题、按钮主文案 (13 semibold).
    static let designTitle = Font.system(size: 13, weight: .semibold)
    /// 正文、控件标签 (12 regular).
    static let designBody = Font.system(size: 12)
    /// 辅助说明、状态条 (11 regular).
    static let designCaption = Font.system(size: 11)
    /// 控件值 (12 medium).
    static let designValue = Font.system(size: 12, weight: .medium)
}

// MARK: - Field chrome

extension View {
    /// White bordered field chrome (h28, radius.control, hairline stroke).
    func fieldFrame(height: CGFloat = 28, radius: CGFloat = Design.radiusControl) -> some View {
        self
            .background(RoundedRectangle(cornerRadius: radius).fill(Design.bgSidebar))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Design.hairline, lineWidth: 1))
    }
}

/// Row label inside the inspector / popovers (11, text.secondary).
struct RowLabel: View {
    let text: String
    var width: CGFloat
    var color: Color = Design.textSecondary

    init(_ text: String, width: CGFloat, color: Color = Design.textSecondary) {
        self.text = text
        self.width = width
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(.designCaption)
            .foregroundStyle(color)
            .frame(width: width, alignment: .leading)
    }
}

// MARK: - StepperField
//
// Carried over from v1 (design-verified): value text + stacked chevrons inside
// a bordered field. The spec's alternative (native Stepper + TextField) renders
// the +/- buttons outside the field and does not match the mockups.

struct StepperField: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double
    var format: (Double) -> String
    /// Highlight the value in the warn color (unverified-paper calibration hint).
    var warnValue = false

    var body: some View {
        HStack(spacing: 0) {
            Text(format(value))
                .font(.designValue)
                .foregroundStyle(warnValue ? Design.stateWarn : Design.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .padding(.leading, 10)
            Spacer(minLength: 0)
            VStack(spacing: 0) {
                chevron("chevron.up") { bump(+1) }
                chevron("chevron.down") { bump(-1) }
            }
            .padding(.trailing, 5)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 28)
        .fieldFrame()
    }

    private func chevron(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 7, weight: .semibold))
                .foregroundStyle(Design.textSecondary)
                .frame(width: 16, height: 14)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func bump(_ direction: Double) {
        let v = value + direction * step
        value = min(max(v, range.lowerBound), range.upperBound)
    }
}

// MARK: - PickerField
//
// Dropdown styled like the design's value fields with a trailing chevron.
// The chevron is an overlay (hit-test disabled): .borderlessButton menus
// center their own label and swallow in-label decorations. Carried from v1,
// restyled to h28 / 12 medium.

private extension View {
    func dropdownFieldStyle() -> some View {
        self
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(height: 28)   // borderless menus otherwise render ~30
            .frame(maxWidth: .infinity)
            .fieldFrame()
            .overlay(alignment: .trailing) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Design.textTertiary)
                    .padding(.trailing, 8)
                    .allowsHitTesting(false)
            }
    }
}

struct PickerField<T: Hashable>: View {
    @Binding var selection: T
    let options: [(label: String, value: T)]
    /// Highlight the value in the warn color (unverified-paper calibration hint).
    var warnValue = false

    var body: some View {
        Menu {
            ForEach(options, id: \.value) { opt in
                Button(opt.label) { selection = opt.value }
            }
        } label: {
            HStack(spacing: 4) {
                Text(options.first(where: { $0.value == selection })?.label ?? "—")
                    .font(.designValue)
                    .foregroundStyle(warnValue ? Design.stateWarn : Design.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, 10)
            .padding(.trailing, 18)   // long names stop before the chevron
            .frame(height: 28)
            .contentShape(Rectangle())
        }
        .dropdownFieldStyle()
    }
}

// MARK: - PositionField
//
// Editable x/y numeric field. String-backed (not TextField(value:format:))
// because a failed parse there leaves the field showing the stale typed text
// (e.g. empty) with no way back to the real value until it changes. Carried
// from v1 (spec §4 keeps it verbatim), restyled h28 with the X/Y prefix.

struct PositionField: View {
    var prefix: String
    @Binding var value: Int
    @State private var text = ""

    var body: some View {
        HStack(spacing: 4) {
            Text(prefix)
                .font(.designCaption)
                .foregroundStyle(Design.textTertiary)
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .font(.designValue)
                .foregroundColor(Design.textPrimary)
                .monospacedDigit()
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .fieldFrame()
        .onAppear { text = "\(value)" }
        .onChange(of: value) { text = "\($0)" }
        .onChange(of: text) { new in
            if let v = Int(new), v >= 0, v != value { value = v }
        }
        .onSubmit { text = "\(value)" }
    }
}

// MARK: - PercentField

/// Editable percentage (or another whole number with a unit). Out-of-range input is not written while typing ("1"
/// on the way to "120") and is clamped once editing ends.
struct PercentField: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    var unit = "%"
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 2) {
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .font(.designValue)
                .foregroundColor(Design.textPrimary)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .focused($focused)
            Text(unit)
                .font(.designCaption)
                .foregroundStyle(Design.textTertiary)
        }
        .padding(.horizontal, 6)
        .frame(height: 28)
        .fieldFrame()
        .onAppear { text = "\(value)" }
        .onChange(of: value) { new in
            if Int(text) != new { text = "\(new)" }
        }
        .onChange(of: text) { new in
            if focused, let v = Int(new), range.contains(v), v != value { value = v }
        }
        .onChange(of: focused) { if !$0 { finish() } }
        .onSubmit { finish() }
    }

    private func finish() {
        if let v = Int(text), v != value { value = range.clamp(v) }
        text = "\(value)"
    }
}

// MARK: - FontField

/// Font family menu, families with Traditional Chinese glyphs first.
/// Equatable: the menu has hundreds of items and must not be rebuilt on every
/// tick of a neighbouring slider.
struct FontField: View, Equatable {
    @Binding var family: String?
    /// Part of the identity, so switching the language redraws the menu.
    var language = L10n.current

    static func == (a: FontField, b: FontField) -> Bool {
        a.family == b.family && a.language == b.language
    }

    private struct Entry {
        let family: String
        let label: String
    }

    /// Built on first use; fonts installed later show up after a relaunch.
    private static let families: (chinese: [Entry], other: [Entry]) = {
        let probe = CharacterSet(charactersIn: "標籤機體")
        var chinese: [Entry] = [], other: [Entry] = []
        for family in NSFontManager.shared.availableFontFamilies {
            guard let font = LabelRenderer.familyFont(family, size: 12, bold: false) else { continue }
            let entry = Entry(family: family,
                              label: NSFontManager.shared.localizedName(forFamily: family, face: nil))
            if font.coveredCharacterSet.isSuperset(of: probe) { chinese.append(entry) } else { other.append(entry) }
        }
        let byLabel = { (a: Entry, b: Entry) in a.label.localizedStandardCompare(b.label) == .orderedAscending }
        return (chinese.sorted(by: byLabel), other.sorted(by: byLabel))
    }()

    private var currentLabel: String {
        guard let family else { return L.systemFont }
        let all = Self.families
        return (all.chinese + all.other).first { $0.family == family }?.label ?? L.fontNotInstalled(family)
    }

    var body: some View {
        Menu {
            Button(L.systemFont) { family = nil }
            Section(L.chineseFonts) { items(Self.families.chinese) }
            Section(L.otherFonts) { items(Self.families.other) }
        } label: {
            HStack(spacing: 4) {
                Text(currentLabel)
                    .font(.designValue)
                    .foregroundStyle(Design.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, 10)
            .frame(height: 28)
            .contentShape(Rectangle())
        }
        .dropdownFieldStyle()
    }

    private func items(_ entries: [Entry]) -> some View {
        ForEach(entries, id: \.family) { entry in
            Button(entry.label) { family = entry.family }
        }
    }
}

// MARK: - Buttons

/// Small white pill button (扫描 / 重连 / 连接): white bg, hairline stroke,
/// 11 medium accent label.
struct PillButton: View {
    let title: String
    var action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Design.accent)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(RoundedRectangle(cornerRadius: Design.radiusControl).fill(Design.bgSidebar))
                .overlay(RoundedRectangle(cornerRadius: Design.radiusControl).stroke(Design.hairline, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Floppy disk, the usual "save" icon; SF Symbols has none.
struct FloppyShape: Shape {
    func path(in rect: CGRect) -> Path {
        let u = min(rect.width, rect.height) / 16
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * u, y: rect.minY + y * u) }
        var path = Path()
        // Body with the cut corner, the shutter on top, the paper label below.
        path.addLines([p(1.5, 1.5), p(11.5, 1.5), p(14.5, 4.5), p(14.5, 14.5), p(1.5, 14.5)])
        path.closeSubpath()
        path.addLines([p(4.5, 1.5), p(4.5, 5.5), p(10.5, 5.5), p(10.5, 1.5)])
        path.addLines([p(4, 14.5), p(4, 9), p(12, 9), p(12, 14.5)])
        return path
    }
}

/// 36×36 toolbar icon button; hover paints a bg.window rounded square.
/// `symbol` nil draws the floppy disk.
struct IconButton: View {
    let symbol: String?
    var help: String = ""
    var disabled = false
    var action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Group {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                } else {
                    FloppyShape().stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                        .frame(width: 16, height: 16)
                }
            }
                .foregroundStyle(disabled ? Design.textTertiary : Design.textSecondary)
                .frame(width: 36, height: 36)
                .background(
                    RoundedRectangle(cornerRadius: Design.radiusControl)
                        .fill(hovered && !disabled ? Design.bgWindow : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: - Zoom stepper ("− / 100% / ＋")
//
// One rounded container segmented by hairlines; the percentage segment opens
// 50% / 200% / 适应窗口 in its context menu (spec §5.7).

struct ZoomStepper: View {
    @Binding var scale: CGFloat
    var onFit: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            zoomButton("minus") { zoom(by: 1 / 1.25) }
            Divider().frame(height: 18).overlay(Design.hairline)
            Menu {
                Button("50%") { scale = 0.5 }
                Button("200%") { scale = 2.0 }
                Button(L.fitWindow) { onFit() }
            } label: {
                Text("\(Int((scale * 100).rounded()))%")
                    .font(.designCaption)
                    .foregroundStyle(Design.textPrimary)
                    .monospacedDigit()
                    .frame(width: 44)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(height: 28)
            Divider().frame(height: 18).overlay(Design.hairline)
            zoomButton("plus") { zoom(by: 1.25) }
        }
        .background(RoundedRectangle(cornerRadius: Design.radiusControl).fill(Design.bgSidebar))
        .overlay(RoundedRectangle(cornerRadius: Design.radiusControl).stroke(Design.hairline, lineWidth: 1))
        .fixedSize()
    }

    private func zoomButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Design.textSecondary)
                .frame(width: 26, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func zoom(by factor: Double) {
        scale = CGFloat(max(0.5, min(6, Double(scale) * factor)))
    }
}
