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
// Boards (畫版): one file holds several labels, each with its own paper and
// elements. Pure model + JSON format, no UI, so the unit tests compile it
// standalone.
//
// File format (.p1label): JSON, see BoardFile. Rules for changing it:
// - A new LabelElement/LabelDocument field needs `decodeIfPresent` + default in
//   its init(from:); old files then keep opening. No version bump.
// - Bump `BoardFile.currentVersion` only when an older app would misread the
//   file; older apps then refuse it instead of showing wrong content.

import Foundation

// MARK: - Boards

struct LabelBoard: Identifiable, Equatable, Codable {
    var id = UUID()
    var name: String
    var document: LabelDocument
}

/// The open boards. Always holds at least one, and `activeID` always names one
/// of them, so `document` is safe to read and write at any time.
struct BoardSet: Equatable {
    private(set) var boards: [LabelBoard]
    private(set) var activeID: UUID

    init(document: LabelDocument) {
        let board = LabelBoard(name: L.boardName(1), document: document)
        boards = [board]
        activeID = board.id
    }

    /// Nil when there is no board to show.
    init?(boards: [LabelBoard], activeID: UUID?) {
        guard let first = boards.first else { return nil }
        self.boards = boards
        self.activeID = boards.first { $0.id == activeID }?.id ?? first.id
    }

    var activeIndex: Int { boards.firstIndex { $0.id == activeID }! }

    /// The label being edited (and printed).
    var document: LabelDocument {
        get { boards[activeIndex].document }
        set { boards[activeIndex].document = newValue }
    }

    mutating func select(_ id: UUID) {
        if boards.contains(where: { $0.id == id }) { activeID = id }
    }

    /// Select the neighbour, wrapping around at the ends.
    mutating func selectNeighbour(_ step: Int) {
        activeID = boards[(activeIndex + step + boards.count) % boards.count].id
    }

    /// Empty label on the same paper, after the active board.
    mutating func addBlank() {
        var doc = document
        doc.elements = []
        let names = Set(boards.map(\.name))
        var n = boards.count + 1
        while names.contains(L.boardName(n)) { n += 1 }
        insert(LabelBoard(name: L.boardName(n), document: doc))
    }

    mutating func duplicate(_ id: UUID) {
        guard let source = boards.first(where: { $0.id == id }) else { return }
        select(id)
        var doc = source.document
        // Fresh ids: a late inspector write must never reach the other board.
        for i in doc.elements.indices { doc.elements[i].id = UUID() }
        insert(LabelBoard(name: L.boardCopyName(source.name), document: doc))
    }

    /// One board per label of a picture across several, on the same paper. An
    /// empty active board takes the first one, otherwise all come after it.
    mutating func addSpan(_ tiles: [ImageSpan.Tile]) {
        var paper = document
        paper.elements = []
        var new = tiles.map { tile -> LabelBoard in
            var doc = paper
            doc.elements = [tile.element]
            return LabelBoard(name: L.boardSpanName(tile.row + 1, tile.column + 1, tile.element.text), document: doc)
        }
        guard !new.isEmpty else { return }
        let i = activeIndex, reuse = document.elements.isEmpty
        if reuse { new[0].id = activeID }
        boards.replaceSubrange((reuse ? i : i + 1)..<(i + 1), with: new)
        activeID = new[0].id
    }

    private mutating func insert(_ board: LabelBoard) {
        boards.insert(board, at: activeIndex + 1)
        activeID = board.id
    }

    mutating func rename(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let i = boards.firstIndex(where: { $0.id == id }) else { return }
        boards[i].name = trimmed
    }

    /// The last remaining board cannot be removed.
    mutating func remove(_ id: UUID) {
        guard boards.count > 1, let i = boards.firstIndex(where: { $0.id == id }) else { return }
        boards.remove(at: i)
        if activeID == id { activeID = boards[min(i, boards.count - 1)].id }
    }

    mutating func updateDocuments(_ body: (inout LabelDocument) -> Void) {
        for i in boards.indices { body(&boards[i].document) }
    }
}

// MARK: - File format

private extension LabelElement {
    var needsFileVersion2: Bool { kind == .shape || rotation != 0 }
}

enum BoardFileError: LocalizedError {
    case notABoardFile, newerVersion

    var errorDescription: String? {
        switch self {
        case .notABoardFile: return L.notABoardFile
        case .newerVersion: return L.newerVersion
        }
    }
}

/// On-disk layout of a .p1label file.
struct BoardFile: Codable {
    static let fileExtension = "p1label"
    /// 2 = has shapes or rotated elements. Written only when needed, so that other files still open
    /// in version 1 apps.
    static let currentVersion = 2
    private static let formatName = "p1label"

    var format = formatName
    var version = currentVersion
    var activeBoardID: UUID?
    var boards: [LabelBoard]

    static func encode(_ set: BoardSet) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let needsV2 = set.boards.contains { $0.document.elements.contains(where: \.needsFileVersion2) }
        return try encoder.encode(BoardFile(version: needsV2 ? 2 : 1, activeBoardID: set.activeID,
                                            boards: set.boards))
    }

    static func decode(_ data: Data) throws -> BoardSet {
        // Read the header alone first: a newer version may not decode as ours.
        struct Header: Decodable { var format: String; var version: Int }
        guard let header = try? JSONDecoder().decode(Header.self, from: data),
              header.format == formatName else { throw BoardFileError.notABoardFile }
        guard header.version <= currentVersion else { throw BoardFileError.newerVersion }
        guard let file = try? JSONDecoder().decode(BoardFile.self, from: data),
              let set = BoardSet(boards: sanitized(file.boards), activeID: file.activeBoardID)
        else { throw BoardFileError.notABoardFile }
        return set
    }

    /// Files come from outside the app. Pull every number into the range the
    /// editor can produce (absurd values overflow or crash the renderer, and the
    /// autosaved session would then crash every launch) and drop duplicate ids.
    private static func sanitized(_ boards: [LabelBoard]) -> [LabelBoard] {
        func clamp<T: Comparable>(_ v: inout T, _ r: ClosedRange<T>) {
            v = min(max(v, r.lowerBound), r.upperBound)
        }
        var seen = Set<UUID>()
        return boards.map { board in
            var board = board
            if !seen.insert(board.id).inserted { board.id = UUID() }
            clamp(&board.document.widthMM, 20...48)
            clamp(&board.document.heightMM, 10...100)
            clamp(&board.document.gapLenMM, 1...10)
            clamp(&board.document.marginTopMM, 0...10)
            clamp(&board.document.marginBottomMM, 0...10)
            clamp(&board.document.leftPadDots, 0...120)
            board.document.rasterWidth = LabelDocument.paperWidthDots
            for i in board.document.elements.indices {
                if !seen.insert(board.document.elements[i].id).inserted {
                    board.document.elements[i].id = UUID()
                }
                clamp(&board.document.elements[i].x, 0...1000)
                clamp(&board.document.elements[i].y, 0...1000)
                clamp(&board.document.elements[i].fontSize, 1...200)
                clamp(&board.document.elements[i].size, 1...1000)
                clamp(&board.document.elements[i].width, 0...1000)
                // imageAspect / brightness: limited in LabelElement.init(from:),
                // which also covers the clipboard.
            }
            return board
        }
    }
}

// MARK: - Autosaved session

/// What the app reopens with. Kept in a file, not UserDefaults: boards with
/// pictures outgrow what a preferences plist is meant to hold.
struct BoardSession {
    var set: BoardSet
    /// The .p1label file these boards were opened from / last saved to.
    var fileURL: URL?
    var hasUnsavedChanges: Bool
    /// Modification date of that file when it was last read or written here.
    var fileModified: Date? = nil

    static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("P1Label/session.json")
    }

    private struct Stored: Codable {
        var content: Data        // a complete BoardFile
        var filePath: String?
        var hasUnsavedChanges: Bool
        var fileModified: Date?
    }

    func write(to url: URL) throws {
        let stored = Stored(content: try BoardFile.encode(set), filePath: fileURL?.path,
                            hasUnsavedChanges: hasUnsavedChanges, fileModified: fileModified)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try JSONEncoder().encode(stored).write(to: url, options: .atomic)
    }

    /// Restore order: session file → `legacyDocument` (the single label older
    /// versions kept in UserDefaults) → the sample label.
    static func load(from url: URL, legacyDocument: Data?) -> BoardSession {
        if let data = try? Data(contentsOf: url) {
            if let stored = try? JSONDecoder().decode(Stored.self, from: data),
               let set = try? BoardFile.decode(stored.content) {
                return BoardSession(set: set, fileURL: stored.filePath.map(URL.init(fileURLWithPath:)),
                                    hasUnsavedChanges: stored.hasUnsavedChanges,
                                    fileModified: stored.fileModified)
            }
            // Unreadable: keep it for recovery, the next autosave would replace it.
            let backup = url.deletingLastPathComponent()
                .appendingPathComponent("session-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: url, to: backup)
        }
        if let legacyDocument,
           let doc = try? JSONDecoder().decode(LabelDocument.self, from: legacyDocument) {
            return BoardSession(set: BoardSet(document: doc), fileURL: nil, hasUnsavedChanges: true)
        }
        return BoardSession(set: BoardSet(document: LabelDocument()), fileURL: nil,
                            hasUnsavedChanges: false)
    }
}
