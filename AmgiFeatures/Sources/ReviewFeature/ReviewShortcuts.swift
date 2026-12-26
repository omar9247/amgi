//
//  ReviewShortcuts.swift
//  ReviewFeature
//
//  Created by Amgi Contributors.
//

import AnkiKit
import AppCore
import AppShared
import ReviewCore
import SwiftUI

/// Desktop Anki keyboard shortcuts and hardware game controller bindings for
/// `ReviewContent`. Rating keys (`1`–`4`) live on `RatingBar`; `⌘Z` lives on
/// `ReviewUndoButton`; this modifier wires the remaining desktop Anki keys
/// (`Space`/`Return`, `Z`, `R`, `E`, `*`, `-`, `=`, `@`, `!`, `⌘1`–`⌘7`, `⌘0`,
/// `⌘⇧D`, `⌘D`, `⌘⌫`, `W`, `⇧W`, `↑`/`↓`/`J`/`K`, `D`/`Esc`) plus all
/// customizable `GameControllerManager` actions and analog-stick scrolling.
struct ReviewKeyboardAndGamepadShortcuts: ViewModifier {
    let session: ReviewSession
    let cardActions: CardContextMenuModel
    let whiteboard: WhiteboardState
    let scrollController: CardScrollController
    let keyboardShortcutsActive: Bool
    let gamepadShortcutsActive: Bool
    @Binding var destination: ReviewDestination?
    @Binding var confirmDeleteNote: Bool
    let onDismiss: () -> Void

    @State private var gamepadToken: GameControllerManager.HandlerToken?

    private var canDispatchReviewInput: Bool {
        !session.isFinished && session.startError == nil
    }

    private var keyboardEnabled: Bool {
        keyboardShortcutsActive && canDispatchReviewInput
    }

    func body(content: Content) -> some View {
        content
            .background {
                shortcutButtons
                    .opacity(0)
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .onAppear {
                gamepadToken = GameControllerManager.shared.registerHandler(
                    onAction: { action in
                        guard gamepadShortcutsActive, canDispatchReviewInput else { return }
                        perform(action)
                    },
                    onScrollDelta: { delta in
                        guard gamepadShortcutsActive, canDispatchReviewInput else { return }
                        scrollController.scroll(by: delta)
                    }
                )
            }
            .onDisappear {
                if let token = gamepadToken {
                    GameControllerManager.shared.unregisterHandler(token)
                    gamepadToken = nil
                }
            }
    }

    @ViewBuilder
    private var shortcutButtons: some View {
        Group {
            shortcutButton("Show Answer / Good", key: .space) { perform(.showAnswerOrGood) }
            shortcutButton("Show Answer / Good (Return)", key: .return) { perform(.showAnswerOrGood) }
            shortcutButton("Undo", key: "z") { perform(.undo) }
            shortcutButton("Undo (⌘Z)", key: "z", modifiers: .command) { perform(.undo) }
            shortcutButton("Redo (⇧⌘Z)", key: "z", modifiers: [.command, .shift]) { perform(.redo) }
            shortcutButton("Replay Audio", key: "r") { perform(.replayAudio) }
            shortcutButton("Edit Note", key: "e") { perform(.editNote) }
            shortcutButton("Mark Note", key: "*") { perform(.toggleMark) }
            shortcutButton("Bury Card", key: "-") { perform(.buryCard) }
            shortcutButton("Bury Note", key: "=") { perform(.buryNote) }
        }
        Group {
            shortcutButton("Suspend Card", key: "@") { perform(.suspendCard) }
            shortcutButton("Suspend Note", key: "!") { perform(.suspendNote) }
            shortcutButton("Scroll Card Down", key: .downArrow) { perform(.scrollDown) }
            shortcutButton("Scroll Card Down (J)", key: "j") { perform(.scrollDown) }
            shortcutButton("Scroll Card Up", key: .upArrow) { perform(.scrollUp) }
            shortcutButton("Scroll Card Up (K)", key: "k") { perform(.scrollUp) }
            shortcutButton("Toggle Whiteboard", key: "w") { perform(.toggleWhiteboard) }
            shortcutButton("Clear Whiteboard", key: "w", modifiers: .shift) { perform(.clearWhiteboard) }
        }
        Group {
            shortcutButton("Close Review", key: "d") { perform(.closeReview) }
            shortcutButton("Close Review (Escape)", key: .escape) { perform(.closeReview) }
            shortcutButton("Flag Red", key: "1", modifiers: .command) { perform(.flagRed) }
            shortcutButton("Flag Orange", key: "2", modifiers: .command) { perform(.flagOrange) }
            shortcutButton("Flag Green", key: "3", modifiers: .command) { perform(.flagGreen) }
            shortcutButton("Flag Blue", key: "4", modifiers: .command) { perform(.flagBlue) }
            shortcutButton("Flag Pink", key: "5", modifiers: .command) { perform(.flagPink) }
            shortcutButton("Flag Cyan", key: "6", modifiers: .command) { perform(.flagCyan) }
        }
        Group {
            shortcutButton("Flag Purple", key: "7", modifiers: .command) { perform(.flagPurple) }
            shortcutButton("Clear Flag", key: "0", modifiers: .command) { perform(.clearFlag) }
            shortcutButton("Reschedule Card", key: "d", modifiers: [.command, .shift]) { perform(.reschedule) }
            shortcutButton("Change Deck", key: "d", modifiers: .command) { perform(.changeDeck) }
            shortcutButton("Delete Note", key: .delete, modifiers: .command) { perform(.deleteNote) }
        }
    }

    private func shortcutButton(
        _ title: String,
        key: KeyEquivalent,
        modifiers: EventModifiers = [],
        action: @escaping () -> Void
    ) -> some View {
        Button(title, action: action)
            .keyboardShortcut(keyboardEnabled ? KeyboardShortcut(key, modifiers: modifiers) : nil)
    }

    private func perform(_ action: ReviewShortcutAction) {
        ReviewActionPerformer.perform(
            action,
            session: session,
            cardActions: cardActions,
            whiteboard: whiteboard,
            scrollController: scrollController,
            destination: $destination,
            confirmDeleteNote: $confirmDeleteNote,
            onDismiss: onDismiss
        )
    }
}
