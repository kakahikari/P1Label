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
// P1 Label — Mac app for the DeTong P1 label printer (USB/BLE).
// v2 editor: snapshot undo/redo, multi-select, clipboard, keyboard editing
// (design spec v2 §5). All document writes funnel through `mutate` (§5.3).
// Printing/transport logic is unchanged from v1 — the byte stream must stay
// byte-identical (AGENTS.md discipline).

import SwiftUI
import AppKit
import UniformTypeIdentifiers
import os

/// Print/transport errors only — never log label content.
private let printLog = Logger(subsystem: "local.p1label", category: "print")
private let storageLog = Logger(subsystem: "local.p1label", category: "storage")

// MARK: - App entry

@main
struct P1LabelApp: App {
    @StateObject private var model = PrintModel()

    var body: some Scene {
        WindowGroup("P1Label") {
            ContentView(model: model)
                .frame(minWidth: 1080, minHeight: 700)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            // Disabled while the image editor is open: a sheet does not block menus.
            // Replaces "New Window" too: two windows would share one model.
            CommandGroup(replacing: .newItem) {
                Group {
                    Button(L.newFile) { model.newFile() }
                        .keyboardShortcut("n", modifiers: .command)
                    Button(L.openFile) { model.chooseFileToOpen() }
                        .keyboardShortcut("o", modifiers: .command)
                    Divider()
                    Button(L.saveFile) { model.saveFile() }
                        .keyboardShortcut("s", modifiers: .command)
                    Button(L.saveFileAs) { model.saveFileAs() }
                        .keyboardShortcut("s", modifiers: [.command, .shift])
                    Divider()
                }
                .disabled(model.sheetOpen)
            }
            CommandMenu(L.boards) {
                Group {
                    Button(L.newBoard) { model.addBoard() }
                        .keyboardShortcut("t", modifiers: .command)
                    Button(L.duplicateBoard) { model.duplicateBoard(model.boardSet.activeID) }
                    Button(L.renameBoard) { model.renameBoard(model.boardSet.activeID) }
                    Button(L.deleteBoard) { model.deleteBoard(model.boardSet.activeID) }
                        .disabled(model.boardSet.boards.count == 1)
                    Divider()
                    Button(L.previousBoard) { model.selectNeighbourBoard(-1) }
                        .keyboardShortcut("[", modifiers: [.command, .shift])
                    Button(L.nextBoard) { model.selectNeighbourBoard(1) }
                        .keyboardShortcut("]", modifiers: [.command, .shift])
                }
                .disabled(model.sheetOpen)
            }
            // ⌘Z / ⇧⌘Z / ⌘C / ⌘V / ⌘D / ⌘A route through the field editor when
            // a text field has focus, so copying out of inspector fields keeps
            // working (AppKit menus fire before the responder chain).
            CommandGroup(replacing: .undoRedo) {
                Group {
                    Button(L.undo) { model.editCommand(.undo) }
                        .keyboardShortcut("z", modifiers: .command)
                    Button(L.redo) { model.editCommand(.redo) }
                        .keyboardShortcut("z", modifiers: [.command, .shift])
                }
                .disabled(model.sheetOpen)
            }
            CommandGroup(replacing: .pasteboard) {
                Group {
                    Button(L.copy) { model.editCommand(.copy) }
                        .keyboardShortcut("c", modifiers: .command)
                    Button(L.paste) { model.editCommand(.paste) }
                        .keyboardShortcut("v", modifiers: .command)
                    Button(L.duplicate) { model.editCommand(.duplicate) }
                        .keyboardShortcut("d", modifiers: .command)
                    Button(L.selectAll) { model.editCommand(.selectAll) }
                        .keyboardShortcut("a", modifiers: .command)
                }
                .disabled(model.sheetOpen)
            }
            // Into the system View menu: a CommandMenu of our own would show up
            // next to it as a second menu with the same name.
            CommandGroup(before: .toolbar) {
                Group {
                    Button(L.zoomIn) { model.zoomCommand = .zoomIn }
                        .keyboardShortcut("=", modifiers: .command)
                    Button(L.zoomOut) { model.zoomCommand = .zoomOut }
                        .keyboardShortcut("-", modifiers: .command)
                    Button(L.fitWindow) { model.requestFit() }
                        .keyboardShortcut("0", modifiers: .command)
                }
                .disabled(model.sheetOpen)
                Divider()
                Menu(L.theme) { ThemePicker(model: model) }
                Divider()
            }
            CommandMenu(L.language) {
                LanguagePicker(model: model)
            }
        }
    }
}

// MARK: - Print model

enum TransportMode: String {
    case usb = "USB"
    case ble = "蓝牙"   // persisted value — keep as is; shown text is `label`

    var label: String { self == .usb ? "USB" : L.bluetooth }
}

/// What the device/print status line says. Kept as a case rather than as text
/// so it follows a language change and callers never compare display strings.
enum DeviceStatus {
    case notConnected
    case connecting(TransportMode)
    case connected
    case switching
    case scanning
    case bluetoothDropped
    case multipleFound
    case noPrinterFound
    case noDeviceFound
    case choosePrinter
    case connectFailed(Error)
    case sending
    case sent(Int)
    case printFailed(Error)

    var text: String {
        switch self {
        case .notConnected: return L.notConnected
        case .connecting(let mode): return mode == .ble ? L.connectingBluetooth : L.connecting
        case .connected: return L.connected
        case .switching: return L.switching
        case .scanning: return L.scanningBluetooth
        case .bluetoothDropped: return L.bluetoothDropped
        case .multipleFound: return L.multiplePrintersFound
        case .noPrinterFound: return L.noBluetoothPrinter
        case .noDeviceFound: return L.noBluetoothDevice
        case .choosePrinter: return L.chooseAPrinter
        case .connectFailed(let error): return L.connectFailedDetail(String(describing: error))
        case .sending: return L.sending
        case .sent(let n): return L.sent(n)
        case .printFailed(let error): return L.printFailedDetail(String(describing: error))
        }
    }

    /// Connection attempts that ended without a usable printer.
    var isConnectError: Bool {
        switch self {
        case .connectFailed, .noPrinterFound, .noDeviceFound, .multipleFound: return true
        default: return false
        }
    }
}

/// Printer facts read when the connection opens.
struct DeviceInfo {
    let dpi: Int
    let widthDots: Int
    let firmware: String

    var text: String {
        L.deviceInfo(dpi, widthDots) + (firmware.isEmpty ? "" : " · \(L.firmware(firmware))")
    }
}

/// Bottom-bar print result summary; the view fades it out after 5 s.
enum PrintResult: Equatable {
    case sent(Int)
    case failed
    case failedAt(String, Int, of: Int)   // board name; one of several labels

    var ok: Bool { if case .sent = self { return true } else { return false } }

    var text: String {
        switch self {
        case .sent(let n): return L.sent(n)
        case .failed: return L.printFailed
        case .failedAt(let name, let n, let total): return L.printFailedAt(name, n, total)
        }
    }
}

@MainActor
final class PrintModel: ObservableObject {
    /// All open boards; the single source of truth for label content.
    @Published private(set) var boardSet: BoardSet {
        didSet {
            // Switching boards is not an edit.
            if boardSet.boards != oldValue.boards { hasUnsavedChanges = true }
            schedulePersist()
        }
    }
    /// The active board's label: what the canvas, inspector and printing use.
    var doc: LabelDocument {
        get { boardSet.document }
        set { boardSet.document = newValue }
    }
    /// The .p1label file ⌘S writes to; nil = never saved to a file.
    @Published private(set) var fileURL: URL?
    /// Relative to that file. The boards themselves are always autosaved.
    @Published private(set) var hasUnsavedChanges: Bool
    /// File date when last opened or saved here; see `fileChangedOnDisk`.
    private var fileModified: Date?
    /// Shown in the title row until an autosave succeeds again.
    @Published private(set) var autosaveFailed = false
    @Published var selectedElementID: UUID?
    @Published var selectedIDs: Set<UUID> = []
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    /// Interface language. Every view observes this model, so changing it
    /// re-renders the whole window and the menu bar.
    @Published var language = L10n.savedSetting {
        didSet { L10n.apply(language) }
    }
    @Published var theme = ThemeSetting.saved {
        didSet {
            UserDefaults.standard.set(theme.rawValue, forKey: ThemeSetting.defaultsKey)
            theme.apply()
        }
    }
    @Published var copies = 1
    @Published var darkLevel = 8             // 1..16
    @Published var status: DeviceStatus = .notConnected
    @Published var connected = false
    @Published var connecting = false
    @Published var deviceInfo: DeviceInfo?
    @Published var printing = false
    @Published var progress: Double = 0
    @Published var pageProgress: (page: Int, total: Int)?   // while printing
    @Published var printResult: PrintResult?
    @Published var mode: TransportMode
    @Published var bleDevices: [P1BLE.DeviceInfo] = []
    /// 画布内联文本编辑（§5.5）；nil = 非编辑态。挂在 model 上以便键盘监听
    /// （Esc 取消）与画布、Inspector 共享。
    @Published var inlineEditingID: UUID?
    /// Lives here so switching boards or saving can commit it first.
    @Published var inlineDraft = ""
    /// 空格按下 → 画布手势临时变为平移（§5.7）。
    @Published var spacePanning = false
    /// 吸附对齐开关（画布右下角浮动按钮）。
    @Published var snapEnabled: Bool {
        didSet { UserDefaults.standard.set(snapEnabled, forKey: "P1Label.snap") }
    }
    /// 画布 8pt 网格点阵开关（无选择 Inspector）。
    @Published var showGrid: Bool {
        didSet { UserDefaults.standard.set(showGrid, forKey: "P1Label.grid") }
    }
    /// "滚动画布到该元素" 请求（图层列表单击触发，画布消费）。
    @Published var scrollToElementID: UUID?
    /// "适应窗口" 请求（缩放控件 / 无选择 Inspector，画布消费）。
    @Published var fitRequested = false
    /// ⌘= / ⌘- 快捷键触发的缩放命令（画布消费后置回 nil）。
    @Published var zoomCommand: ZoomCommand?

    enum ZoomCommand { case zoomIn, zoomOut }

    func requestFit() {
        fitRequested = true
    }

    let usb = P1USB()
    let ble = P1BLE()
    private let defaultsKey = "P1Label.document"
    private let modeKey = "P1Label.transport"
    private let bleDeviceKey = "P1Label.blePeripheral"
    private let sessionURL: URL
    /// Undo stacks per board, so undo never changes a board you cannot see.
    private var histories: [UUID: HistoryStack] = [:]
    private var history: HistoryStack {
        get { histories[boardSet.activeID] ?? HistoryStack() }
        set { histories[boardSet.activeID] = newValue }
    }

    var hasSavedBLEDevice: Bool {
        UserDefaults.standard.string(forKey: bleDeviceKey) != nil
    }

    init(sessionURL: URL = BoardSession.defaultURL) {
        self.sessionURL = sessionURL
        // The old key is only read, never written or removed: it stays as a
        // backup of the label from before boards existed.
        var session = BoardSession.load(
            from: sessionURL, legacyDocument: UserDefaults.standard.data(forKey: defaultsKey))
        session.set.updateDocuments(Self.normalizeLoaded)
        boardSet = session.set
        fileURL = session.fileURL
        hasUnsavedChanges = session.hasUnsavedChanges
        fileModified = session.fileModified
        let snap = UserDefaults.standard.object(forKey: "P1Label.snap")
        snapEnabled = snap == nil ? true : UserDefaults.standard.bool(forKey: "P1Label.snap")
        let grid = UserDefaults.standard.object(forKey: "P1Label.grid")
        showGrid = grid == nil ? true : UserDefaults.standard.bool(forKey: "P1Label.grid")
        mode = UserDefaults.standard.string(forKey: modeKey) == TransportMode.ble.rawValue ? .ble : .usb
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.commitEdits()
                self?.persistNow()
            }
        }
        ble.onDisconnect = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.connected else { return }
                self.connected = false
                self.status = .bluetoothDropped
                self.deviceInfo = nil
            }
        }
    }

    /// Fix-ups for every label read from disk (session, old archive or file).
    private static func normalizeLoaded(_ doc: inout LabelDocument) {
        // Archives saved before presets carry no presetID; adopt one only when
        // every calibrated value matches (the default 40×30 document is an
        // exact hit), so the picker never mislabels hand-tuned settings.
        if doc.presetID == nil,
           let p = PaperPreset.matching(widthMM: doc.widthMM, heightMM: doc.heightMM,
                                        isDieCut: doc.isDieCut, gapLenMM: doc.gapLenMM) {
            doc.presetID = p.id
        }
        // Pull invisible elements back inside the paper. Archives saved with the
        // old drag clamp may hold off-paper elements that rendered invisible
        // yet still counted ("空画布却有 N 个元素"). Partly visible ones stay:
        // a file must reopen with the layout it was saved with.
        let paper = LabelRenderer.contentSize(doc)
        var clamped = doc
        clampedIntoPaper(&clamped)
        for i in doc.elements.indices
        where doc.elements[i].x >= paper.width || doc.elements[i].y >= paper.height {
            doc.elements[i] = clamped.elements[i]
        }
    }

    // MARK: Boards

    func selectBoard(_ id: UUID) {
        guard id != boardSet.activeID else { return }
        changeBoards { $0.select(id) }
    }

    func selectNeighbourBoard(_ step: Int) { changeBoards { $0.selectNeighbour(step) } }
    func addBoard() { changeBoards { $0.addBlank() } }
    func duplicateBoard(_ id: UUID) { changeBoards { $0.duplicate(id) } }

    func renameBoard(_ id: UUID) {
        guard let board = boardSet.boards.first(where: { $0.id == id }),
              let name = askForName(L.renameBoardTitle, initial: board.name) else { return }
        boardSet.rename(id, to: name)
        publishHistoryFlags()   // see SpanStep
    }

    /// Nil when cancelled.
    private func askForName(_ title: String, initial: String) -> String? {
        let field = NSTextField(string: initial)
        field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)
        let alert = NSAlert()
        alert.messageText = title
        alert.accessoryView = field
        alert.addButton(withTitle: L.ok)
        alert.addButton(withTitle: L.cancel).keyEquivalent = "\u{1b}"
        alert.window.initialFirstResponder = field
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }

    /// Asks first: a deleted board cannot be brought back with undo.
    func deleteBoard(_ id: UUID) {
        guard boardSet.boards.count > 1,
              let board = boardSet.boards.first(where: { $0.id == id }) else { return }
        let alert = NSAlert()
        alert.messageText = L.deleteBoardTitle(board.name)
        alert.informativeText = L.deleteBoardDetail
        alert.addButton(withTitle: L.delete).hasDestructiveAction = true
        alert.addButton(withTitle: L.cancel).keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        removeBoard(id)
    }

    func removeBoard(_ id: UUID) {
        changeBoards { $0.remove(id) }
        histories[id] = nil
        publishHistoryFlags()
    }

    /// Every change of the active board goes through here: finish the edit in
    /// progress on the old board, then drop state that refers to its elements.
    private func changeBoards(_ body: (inout BoardSet) -> Void) {
        commitEdits()
        let oldID = boardSet.activeID
        let oldPaper = LabelRenderer.contentSize(doc)
        var updated = boardSet
        body(&updated)
        guard updated != boardSet else { return }
        boardSet = updated
        publishHistoryFlags()   // also when another board changed, see SpanStep
        guard updated.activeID != oldID else { return }
        setSelection([])
        // Same paper: keep the user's zoom and scroll position.
        if LabelRenderer.contentSize(doc) != oldPaper { requestFit() }
    }

    /// Finish inline and coalesced text edits.
    private func commitEdits() {
        if inlineEditingID != nil { endInlineEdit(commit: inlineDraft) }
        commitPendingTextEdit()
    }

    // MARK: Files

    private static let fileType = UTType(filenameExtension: BoardFile.fileExtension) ?? .json

    /// Shown in the title row.
    var fileName: String {
        fileURL?.deletingPathExtension().lastPathComponent ?? L.untitled
    }

    /// One empty label on the current paper.
    func newFile() {
        guard confirmDiscardingChanges() else { return }
        var blank = doc
        blank.elements = []
        replaceBoards(BoardSet(document: blank), fileURL: nil)
    }

    func chooseFileToOpen() {
        guard confirmDiscardingChanges() else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [Self.fileType]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try openFile(url)
        } catch {
            showAlert(L.openFailed, error)
        }
    }

    /// Leaves the current boards untouched when the file cannot be read.
    func openFile(_ url: URL) throws {
        let modified = Self.modificationDate(url)
        var opened = try BoardFile.decode(try Data(contentsOf: url))
        opened.updateDocuments(Self.normalizeLoaded)
        replaceBoards(opened, fileURL: url)
        fileModified = modified
    }

    private func replaceBoards(_ set: BoardSet, fileURL url: URL?) {
        histories = [:]
        changeBoards { $0 = set }
        spanStep = nil
        histories = [:]   // committing the last edit may have recorded an entry
        setSelection([])  // reopening the same file keeps the active board's id
        publishHistoryFlags()
        fileURL = url
        fileModified = nil
        hasUnsavedChanges = false
        schedulePersist()
    }

    private static func modificationDate(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// Another app or a sync service wrote the file after we last read or wrote
    /// it. The boards come back from the autosaved session, so without this
    /// check ⌘S would replace the newer file with older content.
    var fileChangedOnDisk: Bool {
        guard let fileURL, let current = Self.modificationDate(fileURL) else { return false }
        // Sessions written before this date was recorded: unknown, so ask once.
        guard let fileModified else { return true }
        return abs(current.timeIntervalSince(fileModified)) > 0.001
    }

    /// Returns false when nothing was saved (cancelled or failed).
    @discardableResult
    func saveFile() -> Bool {
        guard let fileURL else { return saveFileAs() }
        if fileChangedOnDisk {
            let alert = NSAlert()
            alert.messageText = L.changedOnDiskTitle(fileName)
            alert.informativeText = L.changedOnDiskDetail
            alert.addButton(withTitle: L.saveFileAs)
            alert.addButton(withTitle: L.cancel).keyEquivalent = "\u{1b}"
            alert.addButton(withTitle: L.overwrite).hasDestructiveAction = true
            switch alert.runModal() {
            case .alertFirstButtonReturn: return saveFileAs()
            case .alertThirdButtonReturn: break
            default: return false
            }
        }
        return write(to: fileURL)
    }

    @discardableResult
    func saveFileAs() -> Bool {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [Self.fileType]
        panel.nameFieldStringValue = fileName
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        return write(to: url)
    }

    private func write(to url: URL) -> Bool {
        do {
            try saveFile(to: url)
            return true
        } catch {
            showAlert(L.saveFailed, error)
            return false
        }
    }

    func saveFile(to url: URL) throws {
        commitEdits()
        try BoardFile.encode(boardSet).write(to: url, options: .atomic)
        fileURL = url
        fileModified = Self.modificationDate(url)
        hasUnsavedChanges = false
        schedulePersist()
    }

    /// Returns true when the current boards may be replaced.
    private func confirmDiscardingChanges() -> Bool {
        commitEdits()
        guard hasUnsavedChanges else { return true }
        let alert = NSAlert()
        alert.messageText = L.unsavedTitle(fileName)
        alert.informativeText = L.unsavedDetail
        alert.addButton(withTitle: L.saveFile)
        alert.addButton(withTitle: L.cancel).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: L.dontSave).hasDestructiveAction = true
        switch alert.runModal() {
        case .alertFirstButtonReturn: return saveFile()
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    private func showAlert(_ title: String, _ error: Error) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }

    // MARK: History / mutate (§5.3)

    /// The single write path for document edits. Records a snapshot of the
    /// pre-mutation document + selection, skips no-op writes, and keeps
    /// `schedulePersist` (debounced, doc didSet) out of the history stack.
    /// Drag/resize commits and every discrete Inspector/keyboard/paper edit
    /// go through here. Per-keystroke text edits use `editText` coalescing.
    func mutate(_ body: (inout LabelDocument) -> Void) {
        commitPendingTextEdit()
        let baseline = HistoryEntry(doc: doc, selection: selectedIDs)
        var updated = doc
        body(&updated)
        guard updated != doc else { return }
        doc = updated
        record(baseline)
        publishHistoryFlags()
    }

    /// Live (per-frame) write used by slider drags and text typing — no
    /// history entry per frame; bracketed by begin/endLiveEdit or coalesced
    /// by `editText` instead.
    private func writeRaw(_ body: (inout LabelDocument) -> Void) {
        var updated = doc
        body(&updated)
        doc = updated
    }

    private func publishHistoryFlags() {
        canUndo = !history.entries.isEmpty || canUndoSpan
        canRedo = !history.redo.isEmpty || canRedoSpan
    }

    private func record(_ entry: HistoryEntry) {
        if spanStep?.undone == true { spanStep = nil }   // a new edit ends redo
        history.record(entry)
    }

    /// Adding a picture across several labels creates boards, which the stacks
    /// per board cannot undo. The last such step is kept whole, stacks included,
    /// and is undone or redone only while the boards are exactly as it left them.
    private struct SpanStep {
        struct State {
            let set: BoardSet
            var histories: [UUID: HistoryStack]
            var depth: Int { histories.values.reduce(0) { $0 + $1.entries.count } }
        }
        var before: State, after: State
        var undone = false
    }
    private var spanStep: SpanStep?
    private var canUndoSpan: Bool { spanStep.map { !$0.undone && isCurrent($0.after) } ?? false }
    private var canRedoSpan: Bool { spanStep.map { $0.undone && isCurrent($0.before) } ?? false }

    /// The depth tells an edit that was made and then reversed by hand from no
    /// edit at all: those edits are undone first.
    private func isCurrent(_ state: SpanStep.State) -> Bool {
        state.set.boards == boardSet.boards
            && state.depth == SpanStep.State(set: boardSet, histories: histories).depth
    }

    private func toggleSpan() {
        guard var step = spanStep else { return }
        let target = step.undone ? step.after : step.before
        // Keep what the stacks can still redo.
        if step.undone { step.before.histories = histories } else { step.after.histories = histories }
        step.undone.toggle()
        changeBoards { $0 = target.set }
        histories = target.histories
        spanStep = step
        setSelection([])
        publishHistoryFlags()
    }

    func undo() {
        commitPendingTextEdit()
        if canUndoSpan { return toggleSpan() }
        guard let prev = history.undo(current: HistoryEntry(doc: doc, selection: selectedIDs)) else { return }
        doc = prev.doc
        applyRestoredSelection(prev.selection)
        publishHistoryFlags()
    }

    func redo() {
        commitPendingTextEdit()
        if canRedoSpan { return toggleSpan() }
        guard let next = history.redo(current: HistoryEntry(doc: doc, selection: selectedIDs)) else { return }
        doc = next.doc
        applyRestoredSelection(next.selection)
        publishHistoryFlags()
    }

    private func applyRestoredSelection(_ ids: Set<UUID>) {
        selectedIDs = ids.filter { id in doc.elements.contains { $0.id == id } }
        selectedElementID = topmostID(in: selectedIDs)
    }

    // MARK: Live-edit coalescing (slider drags, text typing)

    private var pendingTextEdit: (id: UUID, baseline: HistoryEntry)?
    private var textEditTask: Task<Void, Never>?

    /// Inspector text/position edits: write live, coalesce an idle burst into
    /// ONE history entry (typing "120" = 1 undo step, not 3).
    func editText(_ id: UUID, _ body: (inout LabelElement) -> Void) {
        rotationBase = nil
        if pendingTextEdit?.id != id {
            commitPendingTextEdit()
            pendingTextEdit = (id, HistoryEntry(doc: doc, selection: selectedIDs))
        }
        writeRaw { d in
            if let i = d.elements.firstIndex(where: { $0.id == id }) {
                body(&d.elements[i])
                if d.elements[i].rotation != 0 { Self.keepOnPaper(&d.elements[i], in: d) }
            }
        }
        textEditTask?.cancel()
        textEditTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { self?.commitPendingTextEdit() }
        }
    }

    /// Flush the coalesced text edit into the history stack. Called before
    /// undo/redo/mutate, on submit, and on selection changes.
    func commitPendingTextEdit() {
        textEditTask?.cancel()
        textEditTask = nil
        rotationBase = nil
        guard let pending = pendingTextEdit else { return }
        pendingTextEdit = nil
        guard pending.baseline.doc != doc else { return }
        record(pending.baseline)
        publishHistoryFlags()
    }

    // MARK: Element writes

    func element(_ id: UUID) -> LabelElement? {
        doc.elements.first { $0.id == id }
    }

    var selectedElement: Binding<LabelElement>? {
        guard let id = selectedElementID,
              doc.elements.contains(where: { $0.id == id }) else { return nil }
        // Bind by element ID, not by array index: inspector controls can flush
        // writes in the same SwiftUI transaction that removes the element, and a
        // captured index would then read/write out of range (crash, 坑 2).
        return Binding(
            get: { self.doc.elements.first(where: { $0.id == id }) ?? LabelElement(kind: .text) },
            set: { updated in self.editText(id) { $0 = updated } }
        )
    }

    private func topmostID(in ids: Set<UUID>) -> UUID? {
        doc.elements.last(where: { ids.contains($0.id) })?.id
    }

    /// Canvas primary-selection updates (click on an element). The id must
    /// exist; selecting nil only clears the primary focus, not the set.
    func setPrimary(_ id: UUID?) {
        guard let id, doc.elements.contains(where: { $0.id == id }) else {
            if id == nil { selectedElementID = nil }
            return
        }
        selectedElementID = id
        selectedIDs.insert(id)
    }

    /// Whole-document write from the canvas gesture surface (drag/resize
    /// commit, delete button, inline editor, layer eye). One write per gesture
    /// = one undo entry (§5.3).
    func applyCanvasWrite(_ newDoc: LabelDocument) {
        guard newDoc != doc else { return }
        commitPendingTextEdit()
        record(HistoryEntry(doc: doc, selection: selectedIDs))
        doc = newDoc
        // Dropped/removed elements must not linger in the selection.
        selectedIDs = selectedIDs.filter { id in newDoc.elements.contains { $0.id == id } }
        if let id = selectedElementID, !newDoc.elements.contains(where: { $0.id == id }) {
            selectedElementID = topmostID(in: selectedIDs)
        }
        publishHistoryFlags()
    }

    func setSelection(_ ids: Set<UUID>, primary: UUID? = nil) {
        let valid = ids.filter { id in doc.elements.contains { $0.id == id } }
        selectedIDs = valid
        if let primary, valid.contains(primary) {
            selectedElementID = primary
        } else {
            selectedElementID = topmostID(in: valid)
        }
    }

    /// Multi-select toggle for ⇧-click.
    func toggleSelection(_ id: UUID) {
        if selectedIDs.contains(id) {
            let rest = selectedIDs.subtracting([id])
            setSelection(rest)
        } else {
            setSelection(selectedIDs.union([id]), primary: id)
        }
    }

    func addElement(_ kind: LabelElement.Kind) {
        let el: LabelElement
        switch kind {
        case .text:
            el = LabelElement(kind: .text, text: L.newText, fontSize: 24)
        case .qr:
            el = LabelElement(kind: .qr, text: L.newQRContent, size: 80)
        case .barcode:
            el = LabelElement(kind: .barcode, text: "12345678", size: 48)
        case .image, .shape:
            return   // see chooseImage() and addShape()
        }
        insertCentered(el)
    }

    func addShape(_ shape: ShapeKind, filled: Bool) {
        var el = LabelElement(shape: shape, filled: filled)
        let paper = LabelRenderer.contentSize(doc)
        el.size = min(el.size, paper.width, paper.height)
        insertCentered(el)
    }

    /// 添加后元素出现在画布中心（§2.1）。
    private func insertCentered(_ el: LabelElement) {
        let printable = LabelRenderer.paperWidthDots(doc)
        // The paper can be narrower than what the head prints.
        let (wDots, hDots) = LabelRenderer.contentSize(doc)
        var placed = el
        placed.x = max(0, (wDots - el.dotsWidth(printableWidth: printable)) / 2)
        placed.y = max(0, (hDots - el.dotsHeight(printableWidth: printable)) / 2)
        mutate { d in d.elements.append(placed) }
        setSelection([placed.id], primary: placed.id)
    }

    // MARK: Images

    /// Open image editor; nil = closed.
    @Published var imageDraft: ImageDraft?
    @Published var showsSpanMap = false
    var sheetOpen: Bool { imageDraft != nil || showsSpanMap }

    /// 「圖片」按鈕：從 Mac 選一張圖片，開啟編輯視窗，確認後才加到標籤
    func chooseImage() {
        let panel = NSOpenPanel()
        panel.message = L.chooseImageMessage
        panel.prompt = L.choose
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff, .gif, .bmp, .webP]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importImage(url)
    }

    func importImage(_ url: URL) {
        guard let file = try? Data(contentsOf: url), let data = ImageEditing.makeSource(file),
              let source = ImageEditing.decode(data) else { return showImageUnreadable() }
        var el = LabelElement(kind: .image, text: url.deletingPathExtension().lastPathComponent)
        el.imageSource = data
        imageDraft = ImageDraft(element: el, original: nil, source: source,
                                detail: ImageEditing.makeEditorSource(file))
    }

    /// Reopen the editor for a placed image. Labels saved before the editor
    /// existed have no source; their printed picture serves as one.
    func editImage(_ id: UUID) {
        commitPendingTextEdit()
        guard var el = element(id), el.kind == .image else { return }
        let original = el
        el.imageSource = el.imageSource ?? el.imageData
        guard let source = el.imageSource.flatMap(ImageEditing.decode) else { return showImageUnreadable() }
        imageDraft = ImageDraft(element: el, original: original, source: source)
    }

    /// Confirmed in the editor: one undo step, whether new or edited.
    func commitImage(_ draft: LabelElement, picture: CGImage?, original: LabelElement?) {
        imageDraft = nil
        guard let el = ImageEditing.finish(draft, picture: picture, original: original, in: doc)
        else { return showImageUnreadable() }
        guard original != nil else { return insertCentered(el) }
        mutate { d in
            guard let i = d.elements.firstIndex(where: { $0.id == el.id }) else { return }
            d.elements[i] = el
            Self.clampedIntoPaper(&d)
        }
    }

    /// A picture across several labels, confirmed in the editor: one board per
    /// label, one undo step.
    func commitSpan(_ span: ImageSpan, _ draft: LabelElement, picture: CGImage) {
        imageDraft = nil
        guard let tiles = span.dots(picture, dither: draft.dither, brightness: draft.brightness)
            .flatMap({ span.tiles(of: $0, name: draft.text) }) else { return showImageUnreadable() }
        commitEdits()
        let before = SpanStep.State(set: boardSet, histories: histories)
        changeBoards { $0.addSpan(tiles) }
        // A reused empty board starts over: its old undo and redo steps would
        // replace the picture.
        histories[boardSet.activeID] = nil
        spanStep = SpanStep(before: before, after: .init(set: boardSet, histories: histories))
        setSelection([])
        publishHistoryFlags()
    }

    private func showImageUnreadable() {
        let alert = NSAlert()
        alert.messageText = L.imageUnreadable
        alert.informativeText = L.imageUnreadableHint
        alert.runModal()
    }

    /// Inspector sliders: moves the shape back when it grows past the paper edge.
    func resizeShape(_ id: UUID, width: Int, height: Int) {
        guard let el = element(id) else { return }
        let paper = LabelRenderer.contentSize(doc)
        func fits(_ w: Int, _ h: Int) -> Bool {
            let box = el.turnedBox(w, h)
            return box.w <= paper.width && box.h <= paper.height
        }
        // The slider ranges only fit an upright shape: stop a turned one at the edge.
        var (w, h) = (width, height)
        let (w0, h0) = (el.size, el.imageHeight(width: el.size))
        while !fits(w, h), w > w0 || h > h0 {
            if w > w0 { w -= 1 }
            if h > h0 { h -= 1 }
        }
        editText(id) {
            $0.size = w
            $0.imageAspect = Double(h) / Double(max(w, 1))
            Self.keepOnPaper(&$0, in: doc)
        }
    }

    func deleteSelection() {
        guard !selectedIDs.isEmpty else { return }
        mutate { d in d.elements.removeAll { selectedIDs.contains($0.id) } }
        setSelection([])
    }

    /// Toggle 图层显隐 (§5.6). Hidden elements print nothing and skip hit tests.
    func setHidden(_ id: UUID, _ hidden: Bool) {
        mutate { d in
            if let i = d.elements.firstIndex(where: { $0.id == id }) { d.elements[i].hidden = hidden }
        }
    }

    /// Layer list drag = reorder z (§5.6). `to` is the target element's id;
    /// the dragged row lands at its index.
    func moveElement(_ id: UUID, to target: UUID) {
        mutate { d in
            guard let from = d.elements.firstIndex(where: { $0.id == id }),
                  let toIdx = d.elements.firstIndex(where: { $0.id == target }), from != toIdx
            else { return }
            let el = d.elements.remove(at: from)
            let insertAt = d.elements.firstIndex(where: { $0.id == target }) ?? toIdx
            d.elements.insert(el, at: insertAt)
        }
    }

    // MARK: Paper (§6.3) — paper edits are undoable like element edits (§5.3)

    /// Apply a paper preset's calibrated defaults and record its id so the
    /// picker reflects it. Hand edits to width/height afterwards demote the
    /// document to "自定义" (presetID = nil).
    func applyPreset(_ p: PaperPreset) {
        changePaper { d in
            d.presetID = p.id
            d.widthMM = p.widthMM
            d.heightMM = p.heightMM
            d.leftPadDots = p.leftPadDots
            d.rightInsetDots = LabelDocument.defaultRightInset
            d.isDieCut = p.isDieCut
            d.gapLenMM = p.gapLenMM
        }
    }

    /// Papers the user named, shared by all labels.
    @Published private(set) var savedPapers = SavedPaper.load() {
        didSet { SavedPaper.store(savedPapers) }
    }

    /// The saved paper this label uses; nil once any of its values was edited.
    var currentSavedPaper: SavedPaper? {
        savedPapers.first { $0.id == doc.presetID && $0.matches(doc) }
    }

    func applySavedPaper(_ paper: SavedPaper) {
        changePaper { paper.apply(to: &$0) }
    }

    /// Name the current paper setup. An existing name is replaced after asking,
    /// which is also how a saved paper gets updated.
    func saveCurrentPaper() {
        let base = savedPapers.first { $0.id == doc.presetID }
        guard let input = askForName(L.savePaperTitle, initial: base?.name ?? paperSummary) else { return }
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if savedPapers.contains(where: { $0.name == name }) {
            let alert = NSAlert()
            alert.messageText = L.replacePaperTitle(name)
            alert.informativeText = L.replacePaperDetail
            alert.addButton(withTitle: L.replace)
            alert.addButton(withTitle: L.cancel).keyEquivalent = "\u{1b}"
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        storePaper(named: name)
    }

    func storePaper(named name: String) {
        var paper = SavedPaper(name: name, from: doc)
        if let i = savedPapers.firstIndex(where: { $0.name == name }) {
            paper.id = savedPapers[i].id
            savedPapers[i] = paper
        } else {
            savedPapers.append(paper)
        }
        mutate { $0.presetID = paper.id }
    }

    func confirmDeletingPaper(_ paper: SavedPaper) {
        let alert = NSAlert()
        alert.messageText = L.deleteBoardTitle(paper.name)
        alert.informativeText = L.deletePaperDetail
        alert.addButton(withTitle: L.delete).hasDestructiveAction = true
        alert.addButton(withTitle: L.cancel).keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        deletePaper(paper.id)
    }

    func deletePaper(_ id: String) {
        savedPapers.removeAll { $0.id == id }
    }

    /// Hand edits to paper geometry demote to 自定义 and re-clamp elements.
    func editPaper(_ body: (inout LabelDocument) -> Void) {
        changePaper(body)
    }

    private func changePaper(_ body: (inout LabelDocument) -> Void) {
        mutate { d in
            let old = LabelRenderer.contentSize(d)
            body(&d)
            if LabelRenderer.contentSize(d) != old {
                // Upright automatic text follows the paper by itself, turned text not.
                for i in d.elements.indices where d.elements[i].rotation != 0 && d.elements[i].hasAutoWrap {
                    d.elements[i].setWrapWidth(0, in: d)
                }
            }
            Self.clampedIntoPaper(&d)
        }
    }

    /// Clamp every element fully inside the current paper (pure; see
    /// LabelCanvas.commit). 幂等纯函数 — 跨纸张尺寸变更撤销安全（§5.3）。
    static func clampedIntoPaper(_ d: inout LabelDocument) {
        let printable = LabelRenderer.paperWidthDots(d)
        let (_, hDots) = LabelRenderer.contentSize(d)
        for i in d.elements.indices {
            let el = d.elements[i]
            let maxX = max(0, printable - el.dotsWidth(printableWidth: printable))
            let maxY = max(0, hDots - el.dotsHeight(printableWidth: printable))
            d.elements[i].x = max(0, min(el.x, maxX))
            d.elements[i].y = max(0, min(el.y, maxY))
        }
    }

    private static func keepOnPaper(_ el: inout LabelElement, in d: LabelDocument) {
        let printable = LabelRenderer.paperWidthDots(d)
        let paper = LabelRenderer.contentSize(d)
        el.x = max(0, min(el.x, paper.width - el.dotsWidth(printableWidth: printable)))
        el.y = max(0, min(el.y, paper.height - el.dotsHeight(printableWidth: printable)))
    }

    // MARK: Rotation

    /// The element before the current run of rotation edits, see `rotated(to:in:)`.
    private var rotationBase: LabelElement?

    /// Inspector slider and field; one undo step per run, like other sliders.
    func rotate(_ id: UUID, to degrees: Int) {
        guard let current = element(id) else { return }
        if pendingTextEdit != nil, rotationBase?.id != id { commitPendingTextEdit() }
        let base = rotationBase ?? current
        editText(id) { [doc] in $0 = base.rotated(to: degrees, in: doc) }
        rotationBase = base
    }

    /// Quarter-turn buttons: every selected element around its own middle.
    func rotateSelection(by degrees: Int) {
        mutate { d in
            for i in d.elements.indices where selectedIDs.contains(d.elements[i].id) {
                d.elements[i] = d.elements[i].rotated(to: d.elements[i].rotation + degrees, in: d)
            }
        }
    }

    // MARK: Clipboard (§5.2: ⌘C / ⌘V / ⌘D)

    private static let pasteboardType = NSPasteboard.PasteboardType("local.p1label.elements")

    func copySelection() {
        let els = doc.elements.filter { selectedIDs.contains($0.id) }
        guard !els.isEmpty, let data = try? JSONEncoder().encode(els) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(data, forType: Self.pasteboardType)
    }

    func paste() {
        guard let data = NSPasteboard.general.data(forType: Self.pasteboardType),
              var els = try? JSONDecoder().decode([LabelElement].self, from: data),
              !els.isEmpty else { return }
        // 原位 +8,+8 偏移（§5.2），新 id，贴回后钳制进纸内。
        for i in els.indices {
            els[i].id = UUID()
            els[i].x += 8
            els[i].y += 8
        }
        mutate { d in
            d.elements += els
            Self.clampedIntoPaper(&d)
        }
        setSelection(Set(els.map(\.id)), primary: els.last?.id)
    }

    func duplicateSelection() {
        let els = doc.elements.filter { selectedIDs.contains($0.id) }
        guard !els.isEmpty else { return }
        var copies = els
        for i in copies.indices {
            copies[i].id = UUID()
            copies[i].x += 8
            copies[i].y += 8
        }
        mutate { d in
            d.elements += copies
            Self.clampedIntoPaper(&d)
        }
        setSelection(Set(copies.map(\.id)), primary: copies.last?.id)
    }

    // MARK: Selection helpers (§5.1)

    func selectAll() {
        let ids = Set(doc.elements.filter { !$0.hidden }.map(\.id))
        setSelection(ids)
    }

    /// Esc：多选 → 单选（最后一个）→ 清空（§5.1）。
    func escSelection() {
        if selectedIDs.count > 1 {
            setSelection(Set([selectedElementID].compactMap { $0 }))
        } else {
            setSelection([])
        }
    }

    /// Tab / ⇧Tab：按 z 序循环选中可见元素（§5.1）。
    func tabCycle(backwards: Bool) {
        let visible = doc.elements.filter { !$0.hidden }
        guard !visible.isEmpty else { return }
        let idx = visible.firstIndex(where: { $0.id == selectedElementID })
        let next: LabelElement
        switch idx {
        case nil:
            next = backwards ? visible[visible.count - 1] : visible[0]
        case .some(let i):
            let j = (i + (backwards ? -1 : 1) + visible.count) % visible.count
            next = visible[j]
        }
        setSelection([next.id], primary: next.id)
    }

    /// 方向键微调：1 dot / ⇧ 8 dots，钳制在纸内（§5.2）。
    func nudgeSelection(dx: Int, dy: Int) {
        guard !selectedIDs.isEmpty else { return }
        mutate { d in
            Self.clampedIntoPaper(&d)
            for i in d.elements.indices where selectedIDs.contains(d.elements[i].id) {
                d.elements[i].x += dx
                d.elements[i].y += dy
            }
            Self.clampedIntoPaper(&d)
        }
    }

    // MARK: Inline text editing (§5.5)

    func beginInlineEdit() {
        guard let id = selectedElementID,
              let el = doc.elements.first(where: { $0.id == id }),
              el.kind == .text, !el.hidden else { return }
        commitPendingTextEdit()
        inlineDraft = el.text
        inlineEditingID = id
    }

    /// Enter/失焦提交，Esc 取消（§5.5）。
    func endInlineEdit(commit new: String?) {
        guard let id = inlineEditingID else { return }
        inlineEditingID = nil
        guard let new else { return }
        mutate { d in
            if let i = d.elements.firstIndex(where: { $0.id == id }) {
                d.elements[i].text = new
                if d.elements[i].rotation != 0 { Self.keepOnPaper(&d.elements[i], in: d) }
            }
        }
    }

    // MARK: Align & distribute (§5.4)

    enum AlignMode { case left, hCenter, right, top, vCenter, bottom }

    /// 单选：与纸张对齐；多选：选区联合边界内对齐。全部走 mutate 入撤销栈。
    func alignSelection(_ m: AlignMode) {
        let ids = selectedIDs
        guard !ids.isEmpty else { return }
        mutate { d in
            let printable = LabelRenderer.paperWidthDots(d)
            let (_, hDots) = LabelRenderer.contentSize(d)
            let single = ids.count == 1
            var bounds = CGRect.null
            let rects: [UUID: CGRect] = {
                var out: [UUID: CGRect] = [:]
                for el in d.elements where ids.contains(el.id) {
                    let r = CGRect(x: CGFloat(el.x), y: CGFloat(el.y),
                                   width: CGFloat(el.dotsWidth(printableWidth: printable)),
                                   height: CGFloat(el.dotsHeight(printableWidth: printable)))
                    out[el.id] = r
                    bounds = bounds.union(r)
                }
                return out
            }()
            for i in d.elements.indices where ids.contains(d.elements[i].id) {
                let r = rects[d.elements[i].id]!
                let paper = single
                switch m {
                case .left:
                    d.elements[i].x = Int(paper ? 0 : bounds.minX)
                case .hCenter:
                    let target = paper ? CGFloat(printable) / 2 : bounds.midX
                    d.elements[i].x = max(0, Int((target - r.width / 2).rounded()))
                case .right:
                    let target = paper ? CGFloat(printable) : bounds.maxX
                    d.elements[i].x = max(0, Int((target - r.width).rounded()))
                case .top:
                    d.elements[i].y = Int(paper ? 0 : bounds.minY)
                case .vCenter:
                    let target = paper ? CGFloat(hDots) / 2 : bounds.midY
                    d.elements[i].y = max(0, Int((target - r.height / 2).rounded()))
                case .bottom:
                    let target = paper ? CGFloat(hDots) : bounds.maxY
                    d.elements[i].y = max(0, Int((target - r.height).rounded()))
                }
            }
            Self.clampedIntoPaper(&d)
        }
    }

    /// 分布（≥3 个元素）：按选中元素在联合区间内等距（§5.4）。
    func distributeSelection(horizontal: Bool) {
        let ids = selectedIDs
        guard ids.count >= 3 else { return }
        mutate { d in
            let printable = LabelRenderer.paperWidthDots(d)
            let ordered = d.elements.filter { ids.contains($0.id) }
            func pos(_ el: LabelElement) -> CGFloat {
                horizontal ? CGFloat(el.x) : CGFloat(el.y)
            }
            func span(_ el: LabelElement) -> CGFloat {
                horizontal
                    ? CGFloat(el.dotsWidth(printableWidth: printable))
                    : CGFloat(el.dotsHeight(printableWidth: printable))
            }
            let sorted = ordered.sorted { pos($0) < pos($1) }
            guard let first = sorted.first, let last = sorted.last else { return }
            let start = pos(first)
            let end = pos(last) + span(last)
            let totalSpan = max(end - start, 1)
            let gaps = sorted.map { span($0) }.reduce(0, +)
            let free = max(totalSpan - gaps, 0)
            let step = free / CGFloat(max(sorted.count - 1, 1))
            var cursor = start
            for el in sorted {
                if let i = d.elements.firstIndex(where: { $0.id == el.id }) {
                    let v = Int(cursor.rounded())
                    if horizontal { d.elements[i].x = max(0, v) } else { d.elements[i].y = max(0, v) }
                }
                cursor += span(el) + step
            }
            Self.clampedIntoPaper(&d)
        }
    }

    // MARK: Menu commands with field-editor routing

    enum EditCommand { case undo, redo, copy, paste, duplicate, selectAll }

    /// ⌘编辑命令：文本框（含多行 TextEditor）聚焦时让位给系统 responder 链。
    func editCommand(_ cmd: EditCommand) {
        if let tv = NSApp.keyWindow?.firstResponder as? NSTextView {
            switch cmd {
            case .undo: tv.undoManager?.undo()
            case .redo: tv.undoManager?.redo()
            case .copy: tv.copy(nil)
            case .paste: tv.paste(nil)
            case .selectAll: tv.selectAll(nil)
            case .duplicate: break
            }
            return
        }
        switch cmd {
        case .undo: undo()
        case .redo: redo()
        case .copy: copySelection()
        case .paste: paste()
        case .duplicate: duplicateSelection()
        case .selectAll: selectAll()
        }
    }

    // MARK: Global key / scroll monitoring (§5.2, §5.7)

    private var keyMonitor: Any?
    private var scrollMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    /// Canvas viewport frame in screen coords (updated by LabelCanvas 的
    /// FrameProbe)；⌘滚轮/滚轮平移命中判定用。
    var canvasScreenFrame: CGRect?
    /// The cards lie over the canvas; their lists need the scroll wheel.
    var popoverOpen = false
    /// (local x, y in viewport top-left coords, dX, dY, isZoom)
    var canvasScrollHandler: ((CGFloat, CGFloat, CGFloat, CGFloat, Bool) -> Void)?

    func startGlobalMonitors() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self else { return event }
            return MainActor.assumeIsolated { self.handleKeyEvent(event) }
        }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self else { return event }
            return MainActor.assumeIsolated { self.handleScrollEvent(event) }
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                if self?.spacePanning == true { self?.spacePanning = false }
            }
        }
    }

    private func handleKeyEvent(_ event: NSEvent) -> NSEvent? {
        // An alert or file panel is the key window while it runs: its Delete,
        // Enter, Esc and arrow keys must not reach the canvas behind it.
        guard NSApp.modalWindow == nil, !sheetOpen,
              let window = event.window, window == NSApp.keyWindow else { return event }
        // Text fields (inspector TextField/TextEditor, inline canvas editor) keep their own keys.
        if window.firstResponder is NSTextView {
            // 画布内联编辑中 Esc 取消（§5.5）。
            if inlineEditingID != nil, event.type == .keyDown, event.keyCode == 53 {
                endInlineEdit(commit: nil)
                return nil
            }
            return event
        }
        guard event.type == .keyDown else {
            if event.keyCode == 49 {
                if spacePanning { spacePanning = false }
                return nil
            }
            return event
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let hasCommand = flags.contains(.command) || flags.contains(.control)
        if hasCommand { return event }   // menus handle ⌘ combos
        switch event.keyCode {
        case 123: nudgeSelection(dx: flags.contains(.shift) ? -8 : -1, dy: 0); return nil
        case 124: nudgeSelection(dx: flags.contains(.shift) ? 8 : 1, dy: 0); return nil
        case 125: nudgeSelection(dx: 0, dy: flags.contains(.shift) ? 8 : 1); return nil
        case 126: nudgeSelection(dx: 0, dy: flags.contains(.shift) ? -8 : -1); return nil
        case 51, 117: deleteSelection(); return nil            // ⌫
        case 53: escSelection(); return nil                    // Esc
        case 48: tabCycle(backwards: flags.contains(.shift)); return nil  // Tab
        case 36, 76: beginInlineEdit(); return nil             // Enter / keypad Enter
        case 49:                                               // Space → pan
            if !spacePanning { spacePanning = true }
            return nil
        default:
            return event
        }
    }

    private func handleScrollEvent(_ event: NSEvent) -> NSEvent? {
        guard !sheetOpen, !popoverOpen, let frame = canvasScreenFrame,
              frame.contains(NSEvent.mouseLocation) else { return event }
        // Screen → viewport top-left coordinates.
        let x = NSEvent.mouseLocation.x - frame.minX
        let y = frame.maxY - NSEvent.mouseLocation.y
        let zoom = event.modifierFlags.contains(.command)
        canvasScrollHandler?(CGFloat(x), CGFloat(y),
                             event.scrollingDeltaX, event.scrollingDeltaY, zoom)
        return nil
    }

    // MARK: Persistence

    private var persistTask: Task<Void, Never>?
    private var terminateObserver: NSObjectProtocol?

    /// Debounced save — dragging mutates the doc every frame.
    private func schedulePersist() {
        persistTask?.cancel()
        persistTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled, let self else { return }
            self.persistNow()
        }
    }

    private func persistNow() {
        persistTask?.cancel()
        do {
            try BoardSession(set: boardSet, fileURL: fileURL, hasUnsavedChanges: hasUnsavedChanges,
                             fileModified: fileModified)
                .write(to: sessionURL)
            if autosaveFailed { autosaveFailed = false }
        } catch {
            if !autosaveFailed { autosaveFailed = true }
            storageLog.error("autosave failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Device / transport (unchanged from v1)

    func connect() {
        // Guard against concurrent open() calls: a second attempt would race the
        // same transport instance (leaked handle / double claim on USB, torn
        // GATT state on BLE).
        // `printing`: print_ owns the transport until it has finished or closed it.
        guard !connecting, !connected, !printing else { return }
        connecting = true
        status = .connecting(mode)
        Task.detached { [weak self] in
            guard let self else { return }
            do {
                let transport = await MainActor.run { () -> P1Transport in
                    self.mode == .usb ? self.usb : self.ble
                }
                if let ble = transport as? P1BLE {
                    let savedID = UserDefaults.standard.string(forKey: self.bleDeviceKey)
                        .flatMap { UUID(uuidString: $0) }
                    try ble.open(target: savedID)
                } else {
                    try transport.open()
                }
                let info = DeviceInfo(dpi: transport.dpi, widthDots: transport.printerWidth,
                                      firmware: transport.softwareVersion)
                await MainActor.run {
                    self.connected = true
                    self.connecting = false
                    self.status = .connected
                    self.deviceInfo = info
                }
            } catch {
                await MainActor.run {
                    self.handleConnectError(error)
                }
            }
        }
    }

    private func handleConnectError(_ error: Error) {
        connected = false
        connecting = false
        switch error {
        case BLEError.ambiguous(let devs):
            bleDevices = devs
            status = .multipleFound
        case BLEError.notFound:
            status = .noPrinterFound
            if mode == .ble { scanForPrinters() }
        default:
            status = .connectFailed(error)
        }
    }

    /// Blocking scan for the picker; runs off-main so the UI stays responsive.
    func scanForPrinters() {
        guard !connecting, !connected, !printing, mode == .ble else { return }
        connecting = true
        status = .scanning
        Task.detached { [weak self] in
            guard let self else { return }
            let ble = await MainActor.run { self.ble }
            let devices = ble.scanDevices()
            await MainActor.run {
                self.connecting = false
                self.bleDevices = devices
                self.status = devices.isEmpty ? .noDeviceFound : .choosePrinter
            }
        }
    }

    func selectBLEDevice(_ d: P1BLE.DeviceInfo) {
        guard !connecting, !connected else { return }
        UserDefaults.standard.set(d.identifier.uuidString, forKey: bleDeviceKey)
        connect()
    }

    /// 连接已保存的蓝牙设备（popover「连接」按钮）。
    func connectSavedBLE() {
        guard !connecting, !connected else { return }
        connect()
    }

    func switchMode(_ m: TransportMode) {
        guard m != mode, !printing, !connecting else {
            objectWillChange.send()   // snap the picker back to the active mode
            return
        }
        let old = mode
        mode = m
        UserDefaults.standard.set(m.rawValue, forKey: modeKey)
        connecting = true
        connected = false
        deviceInfo = nil
        status = .switching
        bleDevices = []
        Task.detached { [weak self] in
            guard let self else { return }
            let (usb, ble) = await MainActor.run { (self.usb, self.ble) }
            if old == .usb { usb.close() } else { ble.close() }
            await MainActor.run {
                self.connecting = false
                self.status = .notConnected
                self.connect()
            }
        }
    }

    // MARK: Print (byte stream unchanged)

    /// Top-bar / bottom-bar connection state line.
    var stateText: String {
        if connected { return L.connectedVia(mode.label) }
        if connecting { return status.text }
        return status.isConnectError ? L.connectFailed : L.notConnected
    }

    var isStateError: Bool {
        !connected && !connecting && status.isConnectError
    }

    /// 连接失败详情（popover 折叠框；nil = 无）。
    var connectionError: String? {
        guard !connected, !connecting else { return nil }
        if case .notConnected = status { return nil }
        return status.text
    }

    /// 纸张一句话摘要（顶栏按钮 / 底栏）。
    var paperSummary: String {
        let size = "\(Int(doc.widthMM))×\(Int(doc.heightMM))"
        return doc.isDieCut ? L.dieCutSize(size) : L.continuousSize(size)
    }

    func print_() { send([boardSet.boards[boardSet.activeIndex]], copies: max(copies, 1)) }

    /// Nil when there is nothing to print together.
    var printSetCount: Int? {
        let n = boardSet.printSet.count
        return n > 1 ? n * max(copies, 1) : nil
    }

    /// One job runs on one roll, so all labels must be on the same paper.
    var printSetHasOnePaper: Bool {
        let docs = boardSet.printSet.map(\.document)
        return docs.allSatisfy {
            $0.widthMM == docs[0].widthMM && $0.heightMM == docs[0].heightMM
                && $0.isDieCut == docs[0].isDieCut && (!$0.isDieCut || $0.gapLenMM == docs[0].gapLenMM)
        }
    }

    /// The whole picture across several labels, or all boards. With several
    /// copies the set repeats, so that each copy comes out in order.
    func printSet() {
        commitEdits()
        guard printSetCount != nil, printSetHasOnePaper else { return }
        let set = boardSet.printSet
        send((0..<max(copies, 1)).flatMap { _ in set }, copies: 1)
    }

    /// Ends the job after the label being sent: cutting a page short would
    /// wedge the printer.
    func stopPrinting() { stopRequested = true }
    @Published private(set) var stopRequested = false
    /// Copies of a single label are one stream, which has no place to stop.
    @Published private(set) var canStop = false

    /// Blocks until the printer has room for the next label. One that stays busy
    /// (out of paper, for example) ends the job: more data would be lost. One
    /// that did not answer when connecting either cannot tell, and gets a pause.
    nonisolated private func waitForBuffer(_ transport: P1Transport, _ answers: inout Bool) async throws {
        let start = Date()
        while Date().timeIntervalSince(start) < (answers ? 30 : 5) {
            if let d = transport.query(LPAPI.bufferSize, timeoutSeconds: 1), let first = d.first {
                let free = d.count < 2 ? Int(first) : Int(first) << 8 | Int(d[1])
                answers = true
                if free >= 512 { return }   // same limit as tools/print_test.py
            }
            if await MainActor.run(body: { stopRequested }) { return }
            try await Task.sleep(nanoseconds: 200_000_000)
        }
        if answers { throw USBError.noResponse }
    }

    /// `copies` applies to a single label; its copies go out as one stream.
    private func send(_ boards: [LabelBoard], copies: Int) {
        guard connected, !printing else { return }
        let docs = boards.map(\.document)
        printing = true
        stopRequested = false
        canStop = docs.count > 1
        progress = 0
        pageProgress = nil
        printResult = nil
        status = .sending
        let total = docs.count * copies
        let darkness = UInt8(min(max(darkLevel, 1), 16))
        let pageKey = Int.random(in: 0..<60000)

        Task.detached { [weak self] in
            guard let self else { return }
            let transport = await MainActor.run { () -> P1Transport in
                self.mode == .usb ? self.usb : self.ble
            }
            // False while still reconnecting: nothing has reached the printer.
            var sending = false
            var sent = 0
            do {
                // The printer may have re-enumerated since open(); the old handle
                // is dead then, so reopen before writing anything.
                if let usb = transport as? P1USB, !usb.isAttached {
                    usb.close()
                    try usb.open()
                }
                // Render off the main thread — all inputs are value copies and
                // LabelRenderer's caches are lock-guarded, so this is safe to
                // run concurrently and keeps the UI responsive while rendering.
                var answers = !transport.deviceName.isEmpty || !transport.softwareVersion.isEmpty
                for (i, doc) in docs.enumerated() {
                    if i > 0 {
                        try await self.waitForBuffer(transport, &answers)
                        if let usb = transport as? P1USB, !usb.isAttached {
                            throw USBError.libusbError(L.droppedWhilePrinting)
                        }
                    }
                    let payload = LabelRenderer.pagePayload(doc, pageKey: pageKey + i, copies: copies,
                                                            gapType: doc.isDieCut ? 2 : 0,
                                                            gapLenHundredthsMM: Int(doc.gapLenMM * 100))
                    if i > 0, await MainActor.run(body: { self.stopRequested }) { break }
                    if i == 0 {
                        sending = true
                        try transport.write(LPAPI.frame(LPAPI.darknessCmd, [UInt8(darkness - 1)]), timeoutMS: 2000)
                    }
                    try transport.sendPage(payload) { p in
                        Task { @MainActor in
                            let done = (Double(i) + p) / Double(docs.count)
                            self.progress = done
                            self.pageProgress = (min(total, Int(done * Double(total)) + 1), total)
                        }
                    }
                    sent += copies
                }
                // Writes can succeed while the printer drops off the bus as the
                // head starts. Report it; never reprint automatically.
                if let usb = transport as? P1USB {
                    try await Task.sleep(nanoseconds: 1_500_000_000)
                    if !usb.isAttached {
                        throw USBError.libusbError(L.droppedWhilePrinting)
                    }
                }
                let count = sent
                await MainActor.run {
                    self.printing = false
                    self.progress = 1
                    self.status = .sent(count)
                    self.showPrintResult(.sent(count))
                }
            } catch {
                // Unplugged mid-transfer: give the same advice as a drop noticed
                // afterwards, not libusb's error name. Check before close().
                var error = error
                if sending, let usb = transport as? P1USB, !usb.isAttached {
                    error = USBError.libusbError(L.droppedWhilePrinting)
                }
                let failure: DeviceStatus = sending ? .printFailed(error) : .connectFailed(error)
                let detail = String(describing: error)
                printLog.error("print failed: \(detail, privacy: .public)")
                // Drop the possibly dead handle while `printing` still blocks
                // connect(), then surface the existing reconnect button.
                transport.close()
                let result: PrintResult = docs.count > 1 && sending ?
                    .failedAt(boards[min(sent, docs.count - 1)].name, min(sent + 1, total), of: total) : .failed
                await MainActor.run {
                    self.connected = false
                    self.deviceInfo = nil
                    self.printing = false
                    self.status = failure
                    self.showPrintResult(result)
                }
            }
        }
    }

    private var resultClearTask: Task<Void, Never>?

    private func showPrintResult(_ result: PrintResult) {
        printResult = result
        resultClearTask?.cancel()
        // Stays until the next job: it says which labels are missing.
        if case .failedAt = result { return }
        resultClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { self?.printResult = nil }
        }
    }
}
