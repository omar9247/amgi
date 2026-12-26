//
//  ReviewActionPerformer.swift
//  ReviewFeature
//
//  Created by Amgi Contributors.
//

import AnkiKit
import AppCore
import AppShared
import ReviewCore
import SwiftUI

/// Single dispatcher shared by keyboard shortcuts, game controllers, touch
/// gestures, and customizable upper-bar tools so every action behaves
/// identically regardless of trigger source.
@MainActor
enum ReviewActionPerformer {
    static func perform(
        _ action: ReviewShortcutAction,
        session: ReviewSession,
        cardActions: CardContextMenuModel,
        whiteboard: WhiteboardState,
        scrollController: CardScrollController,
        destination: Binding<ReviewDestination?>,
        confirmDeleteNote: Binding<Bool>,
        onDismiss: () -> Void,
        fromMenu: Bool = false
    ) {
        let present: (@escaping @MainActor () -> Void) -> Void = { work in
            if fromMenu {
                cardActions.presentAfterMenuDismiss(work)
            } else {
                work()
            }
        }

        switch action {
        case .none:
            break
        case .showAnswerOrGood:
            if !session.showAnswer {
                session.revealAnswer()
            } else if !session.isAdvancing {
                session.answer(rating: .good)
            }
        case .showAnswer:
            if !session.showAnswer {
                session.revealAnswer()
            }
        case .answerAgain:
            guard session.showAnswer, !session.isAdvancing else { return }
            session.answer(rating: .again)
        case .answerHard:
            guard session.showAnswer, !session.isAdvancing else { return }
            session.answer(rating: .hard)
        case .answerGood:
            guard session.showAnswer, !session.isAdvancing else { return }
            session.answer(rating: .good)
        case .answerEasy:
            guard session.showAnswer, !session.isAdvancing else { return }
            session.answer(rating: .easy)
        case .undo:
            if session.canUndoAny {
                session.undoAny()
            }
        case .redo:
            if session.canRedo {
                session.redo()
            }
        case .replayAudio:
            if session.isAudioPlaying {
                session.bumpStopAudioRequest()
            } else {
                session.bumpReplayRequest()
            }
        case .editNote:
            guard let note = session.currentNote else { return }
            present { destination.wrappedValue = .editNote(note) }
        case .editTemplate:
            guard let target = session.currentTemplateTarget else { return }
            present { destination.wrappedValue = .editTemplate(target) }
        case .lookupWord:
            present { destination.wrappedValue = .lookup("") }
        case .toggleMark:
            if let noteId = session.currentNote?.id {
                Task {
                    if await cardActions.toggleMarked(noteId) != nil {
                        session.syncUndoStatus()
                    }
                }
            }
        case .buryCard:
            if let cardId = session.currentCardId {
                Task {
                    if let shouldAdvance = await cardActions.toggleBury(cardId), shouldAdvance {
                        session.requeueAfterCardRemoval()
                    }
                }
            }
        case .buryNote:
            if let noteId = session.currentNote?.id {
                Task {
                    if let shouldAdvance = await cardActions.buryNote(noteId), shouldAdvance {
                        session.requeueAfterCardRemoval()
                    }
                }
            }
        case .suspendCard:
            if let cardId = session.currentCardId {
                Task {
                    if let shouldAdvance = await cardActions.toggleSuspend(cardId), shouldAdvance {
                        session.requeueAfterCardRemoval()
                    }
                }
            }
        case .suspendNote:
            if let noteId = session.currentNote?.id {
                Task {
                    if let shouldAdvance = await cardActions.suspendNote(noteId), shouldAdvance {
                        session.requeueAfterCardRemoval()
                    }
                }
            }
        case .reschedule:
            guard let cardId = session.currentCardId else { return }
            present { cardActions.activeSheet = .reschedule([cardId]) }
        case .changeDeck:
            guard let cardId = session.currentCardId else { return }
            let deckId = cardActions.currentDeckId
            present { cardActions.activeSheet = .changeDeck(cardIds: [cardId], currentDeckId: deckId) }
        case .forgetCard:
            if let cardId = session.currentCardId {
                Task {
                    if let shouldAdvance = await cardActions.resetToNew(cardId), shouldAdvance {
                        session.requeueAfterCardRemoval()
                    }
                }
            }
        case .deleteNote:
            guard session.currentNote != nil else { return }
            present { confirmDeleteNote.wrappedValue = true }
        case .flagRed, .flagOrange, .flagGreen, .flagBlue, .flagPink, .flagCyan, .flagPurple:
            guard let cardId = session.currentCardId, let flagVal = action.flagValue else { return }
            let next: UInt32 = cardActions.currentFlag == flagVal ? 0 : flagVal
            Task {
                if await cardActions.flag(cardId, next) != nil {
                    session.syncUndoStatus()
                }
            }
        case .clearFlag:
            guard let cardId = session.currentCardId else { return }
            Task {
                if await cardActions.flag(cardId, 0) != nil {
                    session.syncUndoStatus()
                }
            }
        case .toggleWhiteboard:
            whiteboard.toggleOpen()
        case .clearWhiteboard:
            if whiteboard.isOpen {
                whiteboard.clear()
            }
        case .scrollDown:
            scrollController.scroll(by: 180)
        case .scrollUp:
            scrollController.scroll(by: -180)
        case .closeReview:
            onDismiss()
        }
    }
}
