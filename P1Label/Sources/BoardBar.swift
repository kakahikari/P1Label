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
// Board tabs above the canvas: click = switch, double-click = rename,
// right-click = all actions, ＋ = new board. Presentation only; every action
// lives in PrintModel.

import SwiftUI

struct BoardBar: View {
    @ObservedObject var model: PrintModel

    var body: some View {
        HStack(spacing: 4) {
            ScrollViewReader { proxy in
                // Scroll only when the tabs do not fit, so ＋ stays next to them.
                ViewThatFits(in: .horizontal) {
                    tabs
                    ScrollView(.horizontal, showsIndicators: false) { tabs }
                }
                // ＋ and the keyboard can activate a tab that is scrolled away.
                .onChange(of: model.boardSet.activeID) { id in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id) }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Button { model.addBoard() } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Design.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: Design.radiusControl).fill(Design.bgSidebar))
                    .overlay(RoundedRectangle(cornerRadius: Design.radiusControl).stroke(Design.hairline, lineWidth: 1))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L.newBoard + " ⌘T")
            if !model.boardSet.spanBoards.isEmpty {
                PillButton(L.spanMap) { model.showsSpanMap = true }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(Design.bgWindow)
        .overlay(alignment: .bottom) { Divider().overlay(Design.hairline) }
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            ForEach(model.boardSet.boards) { tab($0) }
        }
        .padding(.vertical, 1)   // the tab outline is drawn centred on its edge
    }

    private func tab(_ board: LabelBoard) -> some View {
        let active = board.id == model.boardSet.activeID
        return Text(board.name)
            .font(active ? .designValue : .designBody)
            .foregroundStyle(active ? Design.accent : Design.textSecondary)
            .lineLimit(1)
            .frame(maxWidth: 160)
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: Design.radiusControl)
                .fill(active ? Design.accentSubtle : Design.bgSidebar))
            .overlay(RoundedRectangle(cornerRadius: Design.radiusControl)
                .stroke(active ? Design.accent.opacity(0.4) : Design.hairline, lineWidth: 1))
            .contentShape(Rectangle())
            // simultaneous: a plain double-tap gesture would delay every click.
            .onTapGesture { model.selectBoard(board.id) }
            .simultaneousGesture(TapGesture(count: 2).onEnded { model.renameBoard(board.id) })
            .contextMenu {
                Button(L.renameBoard) { model.renameBoard(board.id) }
                Button(L.duplicateBoard) { model.duplicateBoard(board.id) }
                Button(L.deleteBoard) { model.deleteBoard(board.id) }
                    .disabled(model.boardSet.boards.count == 1)
            }
            .help(board.name)
            .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
            .id(board.id)
    }
}
