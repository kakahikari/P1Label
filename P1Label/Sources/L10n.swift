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
// Interface language: selection, persistence and system-language matching.
// The strings themselves live in Strings.swift. Pure Foundation, so the unit
// tests can compile it standalone.

import Foundation

/// Languages the interface text is available in.
enum UILanguage: String, CaseIterable {
    case en = "en"
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
}

/// What the user picked in the language menu.
enum LanguageSetting: String, CaseIterable, Identifiable {
    case system = "system"
    case en = "en"
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"

    var id: String { rawValue }

    /// Menu title. Language names are always shown in their own language.
    var title: String {
        switch self {
        case .system: return L.followSystem
        case .en: return "English"
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        }
    }
}

enum L10n {
    static let defaultsKey = "P1Label.language"

    // Strings are read from the main thread and from the detached connect/print
    // tasks (error descriptions), so the current language is lock-guarded.
    private static let lock = NSLock()
    private static var _current: UILanguage = resolve(savedSetting)

    static var current: UILanguage {
        lock.lock(); defer { lock.unlock() }
        return _current
    }

    static var savedSetting: LanguageSetting {
        UserDefaults.standard.string(forKey: defaultsKey)
            .flatMap(LanguageSetting.init(rawValue:)) ?? .system
    }

    /// Apply and remember a selection. Do not write AppleLanguages here: it also
    /// decides which CJK fallback font CoreText picks, so the interface language
    /// would change the printed glyphs. The cost is that AppKit's own menus
    /// (File, Window, …) stay in the macOS language.
    static func apply(_ setting: LanguageSetting) {
        UserDefaults.standard.set(setting.rawValue, forKey: defaultsKey)
        let language = resolve(setting)
        lock.lock(); _current = language; lock.unlock()
    }

    static func resolve(_ setting: LanguageSetting) -> UILanguage {
        UILanguage(rawValue: setting.rawValue) ?? match(Locale.preferredLanguages)
    }

    /// First supported language in a BCP 47 preference list; English if none.
    static func match(_ preferred: [String]) -> UILanguage {
        for tag in preferred {
            let parts = tag.replacingOccurrences(of: "_", with: "-").lowercased()
                .split(separator: "-").map(String.init)
            guard let base = parts.first else { continue }
            if base == "en" { return .en }
            if base == "zh" {
                if parts.contains("hant") { return .zhHant }
                if parts.contains("hans") { return .zhHans }
                return parts.contains(where: ["tw", "hk", "mo"].contains) ? .zhHant : .zhHans
            }
        }
        return .en
    }

    static func pick(_ zhHans: String, _ zhHant: String, _ en: String) -> String {
        switch current {
        case .zhHans: return zhHans
        case .zhHant: return zhHant
        case .en: return en
        }
    }
}
