//
//  ReviewContent.swift
//  ReviewFeature
//
//  Created by Vladimir Gusev on 27.03.2026.
//

import SwiftUI
import AmgiCardWeb
import Theme
import UI
import AppCore
import AppShared
import AnkiClients
import AnkiKit
import Dependencies
import BrowseFeature
import TemplatesFeature
import Sharing
import ReviewCore
import SwiftUINavigation

// MARK: - Content

/// Pure render surface for a review session: the card/finished views,
/// toolbar, and edit/lookup sheets. Takes the session read-only plus pref
/// values and sheet bindings — no lifecycle, so a `#Preview` renders it
/// with a stub session and no backend.
struct ReviewContent: View {
    let session: ReviewSession
    let showRemainingDays: Bool
    let autoMatchCardBackground: Bool
    let openLinksExternally: Bool
    let cardContentAlignment: String
    let tapLookup: Bool
    let showNextReviewTime: Bool
    var imageZoomEnabled: Bool = true
    @Binding var destination: ReviewDestination?
    let onDismiss: () -> Void

    @Environment(\.palette) private var palette
    /// Supplied by the app root — see `EnvironmentValues.lookupPopup`. Keeping
    /// the popup itself out of this target is what keeps it off the Cxx chain.
    @Environment(\.lookupPopup) private var lookupPopup
    @State private var cardActions = CardContextMenuModel()
    @State private var confirmDeleteNote = false
    @State private var lookupHighlight = LookupHighlight()
    @State private var whiteboard = WhiteboardState()
    @State private var scrollController = CardScrollController()

    @Shared(.appStorage(ShortcutPreferences.Keys.keyboardShortcutsEnabled))
    private var keyboardShortcutsEnabled: Bool = true

    @Shared(.appStorage(GesturePreferences.Keys.enabled))
    private var gesturesEnabled: Bool = false

    @Shared(.appStorage(GesturePreferences.Keys.hapticsEnabled))
    private var gestureHapticsEnabled: Bool = true

    @Shared(.appStorage(GesturePreferences.Keys.preferScrollOverVerticalSwipes))
    private var preferScrollOverVerticalSwipes: Bool = true

    @Shared(.appStorage(GesturePreferences.Keys.bindingsJSON))
    private var gestureBindingsRaw: String = ""

    @Shared(.appStorage(ReviewToolbarPreferences.Keys.configJSON))
    private var toolbarConfigRaw: String = ""

    @Shared(.appStorage(ReviewToolbarPreferences.Keys.showDeckTitle))
    private var showDeckTitle: Bool = true

    private var toolbarConfig: ReviewToolbarConfig {
        ReviewToolbarPreferences.decode(toolbarConfigRaw)
    }

    private var overlaysClear: Bool {
        destination == nil && !confirmDeleteNote && cardActions.activeSheet == nil
    }

    private var keyboardActive: Bool {
        keyboardShortcutsEnabled && overlaysClear && !session.requiresTypedAnswerInput
    }

    private var gesturesActive: Bool {
        gesturesEnabled && overlaysClear && !session.isFinished && session.startError == nil
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                #if !canImport(UIKit)
                macChrome
                #endif

                if showRemainingDays && session.startError == nil {
                    ReviewProgressBar(session: session)
                }

                if let startError = session.startError {
                    ReviewStartFailureView(message: startError) { session.start() }
                } else if session.isFinished {
                    ReviewFinishedView(session: session, onDone: onDismiss)
                } else {
                    ReviewCardArea(
                        session: session,
                        openLinksExternally: openLinksExternally,
                        cardContentAlignment: cardContentAlignment,
                        tapLookup: tapLookup,
                        showNextReviewTime: showNextReviewTime,
                        imageZoomEnabled: imageZoomEnabled,
                        lookupHighlight: lookupHighlight,
                        shortcutsEnabled: keyboardActive,
                        whiteboard: whiteboard,
                        scrollController: scrollController,
                        gesturesActive: gesturesActive,
                        gestureBindingsRaw: gestureBindingsRaw,
                        preferScrollOverVerticalSwipes: preferScrollOverVerticalSwipes,
                        gestureHapticsEnabled: gestureHapticsEnabled,
                        onGestureAction: { action in performAction(action) },
                        lookupQuery: $destination.lookupText
                    )
                }
            }
            .background(palette.background)
            .reviewHaptics(session: session)
            .reviewStudyNotice(session.studyNotice)
            .navigationBarTitleDisplayMode(.inline)
            #if canImport(UIKit)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        onDismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Close")
                }
                if showDeckTitle {
                    ToolbarItem(placement: .principal) {
                        ReviewDeckTitle(session: session)
                    }
                }
                if !toolbarConfig.barTools.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        ReviewPinnedToolbarCluster(
                            tools: toolbarConfig.barTools,
                            session: session,
                            cardActions: cardActions,
                            whiteboard: whiteboard,
                            onPerform: { performAction($0) }
                        )
                    }
                }
                if !toolbarConfig.menuTools.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        CardActionsMenu(
                            tools: toolbarConfig.menuTools,
                            session: session,
                            cardActions: cardActions,
                            whiteboard: whiteboard,
                            onPerform: { performAction($0, fromMenu: true) }
                        )
                    }
                }
            }
            #endif
            .cardActionPresentations(
                model: cardActions,
                cardId: session.currentCardId,
                noteId: session.currentNote?.id,
                confirmDeleteNote: $confirmDeleteNote,
                onAction: { session.respondToCardAction($0) }
            )
            #if canImport(UIKit)
            .cardChromeToolbar(session: session, enabled: autoMatchCardBackground)
            #endif
            .sheet(item: $destination.editNote) { note in
                NavigationStack {
                    NoteEditorView(note: note) {
                        Task { await session.refreshAfterEdit() }
                    }
                }
            }
            .sheet(item: $destination.editTemplate) { target in
                NavigationStack {
                    TemplateEditorView(
                        notetypeId: target.notetypeId,
                        initialTemplateIndex: target.ordinal,
                        mode: .currentCard,
                        onSaved: { await session.refreshAfterEdit() }
                    )
                }
            }
            .sheet(isPresented: Binding($destination.lookup), onDismiss: { lookupHighlight.clear() }) {
                if let lookupPopup {
                    lookupPopup.popup(
                        query: destination.lookupText ?? "",
                        onMatched: { lookupHighlight.show(matched: $0) },
                        onDismiss: { destination = nil }
                    )
                }
            }
            .modifier(
                ReviewKeyboardAndGamepadShortcuts(
                    session: session,
                    cardActions: cardActions,
                    whiteboard: whiteboard,
                    scrollController: scrollController,
                    keyboardShortcutsActive: keyboardActive,
                    gamepadShortcutsActive: overlaysClear,
                    destination: $destination,
                    confirmDeleteNote: $confirmDeleteNote,
                    onDismiss: onDismiss
                )
            )
        }
    }

    private func performAction(_ action: ReviewShortcutAction, fromMenu: Bool = false) {
        ReviewActionPerformer.perform(
            action,
            session: session,
            cardActions: cardActions,
            whiteboard: whiteboard,
            scrollController: scrollController,
            destination: $destination,
            confirmDeleteNote: $confirmDeleteNote,
            onDismiss: onDismiss,
            fromMenu: fromMenu
        )
    }

    #if !canImport(UIKit)
    @ViewBuilder
    private var macChrome: some View {
        HStack(spacing: 12) {
            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
            }
            .accessibilityLabel("Close")

            Spacer()
            if showDeckTitle {
                ReviewDeckTitle(session: session)
            }
            Spacer()

            if !toolbarConfig.barTools.isEmpty {
                ReviewPinnedToolbarCluster(
                    tools: toolbarConfig.barTools,
                    session: session,
                    cardActions: cardActions,
                    whiteboard: whiteboard,
                    onPerform: { performAction($0) }
                )
            }
            if !toolbarConfig.menuTools.isEmpty {
                CardActionsMenu(
                    tools: toolbarConfig.menuTools,
                    session: session,
                    cardActions: cardActions,
                    whiteboard: whiteboard,
                    onPerform: { performAction($0, fromMenu: true) }
                )
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(palette.surface)

        Divider()
    }
    #endif
}

// MARK: - Toolbar chrome

private struct CardChromeToolbar: ViewModifier {
    let session: ReviewSession
    let enabled: Bool

    func body(content: Content) -> some View {
        content
            .toolbarBackground(
                enabled ? session.cardChromeColor : Color.clear,
                for: .navigationBar
            )
            .toolbarBackground(
                enabled ? .visible : .automatic,
                for: .navigationBar
            )
            .toolbarColorScheme(
                enabled && session.cardChromeIsDark ? .dark : .light,
                for: .navigationBar
            )
    }
}

private struct ReviewHaptics: ViewModifier {
    let session: ReviewSession

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(trigger: session.answerTapCount) { _, _ in
                session.tappedRating == .again
                    ? .impact(weight: .medium)
                    : .impact(weight: .light)
            }
            .sensoryFeedback(.impact(flexibility: .soft), trigger: session.undoneCount)
            .sensoryFeedback(.impact(flexibility: .soft), trigger: session.redoneCount)
            .sensoryFeedback(trigger: session.isFinished) { _, finished in
                finished ? .success : nil
            }
            // A take-out gets its own quiet channel — `.selection`, distinct
            // from the answer's impact and undo's soft impact. Arrival only:
            // the caption leaving on its own must not buzz again.
            .sensoryFeedback(trigger: session.studyNotice) { _, notice in
                notice != nil ? .selection : nil
            }
    }
}

/// Acknowledgment for a re-queue: a brief caption pinned to the bottom edge on
/// the house's bottom-overlay shape, with nothing to tap — there is nothing to
/// undo here, since a suspended card comes back through the collection's undo
/// history rather than from this screen.
private struct ReviewStudyNoticeOverlay: ViewModifier {
    let notice: ReviewSession.StudyNotice?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let notice {
                    ReviewStudyNotice(message: notice.caption)
                        .transition(AmgiMotion.slide(from: .bottom))
                }
            }
            // Momentum, as with the sync toast: it arrives from off-screen, so a
            // little overshoot reads as thrown up from the edge.
            .animation(AmgiMotion.momentum, value: notice)
    }
}

private struct ReviewStudyNotice: View {
    let message: String

    @Environment(\.palette) private var palette

    var body: some View {
        Text(message)
            .amgiFont(.body)
            .foregroundStyle(palette.textSecondary)
            .padding(.horizontal, AmgiSpacing.lg)
            .padding(.vertical, AmgiSpacing.sm)
            .amgiMaterial(.light, in: Capsule())
            .amgiMaterialElevation(Capsule(), radius: AmgiRadius.small, y: 2, opacity: 0.12)
            .padding(.bottom, AmgiSpacing.md)
    }
}

private extension View {
    func cardChromeToolbar(session: ReviewSession, enabled: Bool) -> some View {
        modifier(CardChromeToolbar(session: session, enabled: enabled))
    }

    func reviewHaptics(session: ReviewSession) -> some View {
        modifier(ReviewHaptics(session: session))
    }

    func reviewStudyNotice(_ notice: ReviewSession.StudyNotice?) -> some View {
        modifier(ReviewStudyNoticeOverlay(notice: notice))
    }
}

private extension ReviewSession {
    /// One rule for every card-menu action: whatever reports `shouldAdvance`
    /// took a card out of study, so the session re-queues. Flag and mark report
    /// `false` and leave the card in front of the user.
    func respondToCardAction(_ shouldAdvance: Bool) {
        if shouldAdvance {
            requeueAfterCardRemoval()
        } else {
            session.syncUndoStatus()
        }
    }
}

private extension ReviewSession.StudyNotice {
    /// The claim in words. Singular or plural, because the number is the one the
    /// deck no longer yields — a `StudyNotice` only ever exists when it is at
    /// least one.
    var caption: String {
        cardsTakenOutOfStudyCount == 1
            ? "Card taken out of study"
            : "\(cardsTakenOutOfStudyCount) cards taken out of study"
    }
}

// MARK: - Toolbar items

private struct ReviewDeckTitle: View {
    let session: ReviewSession

    @Environment(\.palette) private var palette

    var body: some View {
        Text(session.deckName)
            .amgiFont(.bodyEmphasis)
            .foregroundStyle(palette.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}

private struct ReviewPositionCounter: View {
    let session: ReviewSession

    @Environment(\.palette) private var palette

    var body: some View {
        let position = session.cardPosition
        let total = max(session.sessionTotal, 1)
        Text("\(position)/\(total)")
            .amgiFont(.caption)
            .monospacedDigit()
            .foregroundStyle(palette.textSecondary)
            .contentTransition(.numericText())
            .animation(AmgiMotion.quick, value: position)
            .accessibilityLabel("Card \(position) of \(total)")
    }
}

private struct ReviewPinnedToolbarCluster: View {
    let tools: [ReviewToolbarTool]
    let session: ReviewSession
    let cardActions: CardContextMenuModel
    let whiteboard: WhiteboardState
    let onPerform: (ReviewShortcutAction) -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: AmgiSpacing.sm) {
            ForEach(tools) { tool in
                toolItem(tool)
            }
        }
    }

    @ViewBuilder
    private func toolItem(_ tool: ReviewToolbarTool) -> some View {
        switch tool {
        case .positionCounter:
            ReviewPositionCounter(session: session)
        case .undo:
            ReviewUndoButton(session: session)
        case .redo:
            let canRedo = session.canRedo
            barButton(
                symbol: "arrow.uturn.forward",
                label: session.redoLabel.isEmpty ? "Redo" : "Redo \(session.redoLabel)",
                tint: palette.textPrimary,
                disabled: !canRedo
            ) {
                onPerform(.redo)
            }
        case .whiteboard:
            barButton(
                symbol: whiteboard.isOpen ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle",
                label: whiteboard.isOpen ? "Hide whiteboard" : "Show whiteboard",
                tint: whiteboard.isOpen ? palette.accent : palette.textPrimary
            ) {
                onPerform(.toggleWhiteboard)
            }
        case .flag:
            flagMenuButton
        case .mark:
            let isMarked = cardActions.isMarkedNote
            barButton(
                symbol: isMarked ? "star.fill" : "star",
                label: isMarked ? "Unmark note" : "Mark note",
                tint: isMarked ? palette.warning : palette.textPrimary,
                disabled: session.currentNote == nil
            ) {
                onPerform(.toggleMark)
            }
        case .replayAudio:
            let isPlaying = session.isAudioPlaying
            barButton(
                symbol: isPlaying ? "pause.circle" : "play.circle",
                label: isPlaying ? "Stop audio" : "Replay audio",
                tint: isPlaying ? palette.accent : palette.textPrimary,
                disabled: session.currentNote == nil
            ) {
                onPerform(.replayAudio)
            }
        case .editNote:
            barButton(
                symbol: "pencil",
                label: "Edit note",
                tint: palette.textPrimary,
                disabled: session.currentNote == nil
            ) {
                onPerform(.editNote)
            }
        case .editTemplate:
            barButton(
                symbol: "square.and.pencil",
                label: "Edit template",
                tint: palette.textPrimary,
                disabled: session.currentTemplateTarget == nil
            ) {
                onPerform(.editTemplate)
            }
        case .lookup:
            barButton(
                symbol: "character.book.closed",
                label: "Look up",
                tint: palette.textPrimary
            ) {
                onPerform(.lookupWord)
            }
        case .suspendCard:
            let isSuspended = cardActions.isSuspended
            barButton(
                symbol: isSuspended ? "play.circle" : "pause.circle",
                label: isSuspended ? "Unsuspend card" : "Suspend card",
                tint: isSuspended ? palette.warning : palette.textPrimary,
                disabled: session.currentCardId == nil
            ) {
                onPerform(.suspendCard)
            }
        case .buryCard:
            let isBuried = cardActions.isBuried
            barButton(
                symbol: isBuried ? "sun.max" : "moon.zzz",
                label: isBuried ? "Unbury card" : "Bury card",
                tint: isBuried ? palette.warning : palette.textPrimary,
                disabled: session.currentCardId == nil
            ) {
                onPerform(.buryCard)
            }
        case .reschedule:
            barButton(
                symbol: "calendar.badge.clock",
                label: "Reschedule card",
                tint: palette.textPrimary,
                disabled: session.currentCardId == nil
            ) {
                onPerform(.reschedule)
            }
        case .changeDeck:
            barButton(
                symbol: "folder",
                label: "Change deck",
                tint: palette.textPrimary,
                disabled: session.currentCardId == nil
            ) {
                onPerform(.changeDeck)
            }
        case .forgetCard:
            barButton(
                symbol: "arrow.counterclockwise",
                label: "Forget card",
                tint: palette.textPrimary,
                disabled: session.currentCardId == nil
            ) {
                onPerform(.forgetCard)
            }
        case .suspendNote:
            barButton(
                symbol: "pause.circle.fill",
                label: "Suspend note",
                tint: palette.textPrimary,
                disabled: session.currentNote == nil
            ) {
                onPerform(.suspendNote)
            }
        case .buryNote:
            barButton(
                symbol: "moon.zzz.fill",
                label: "Bury note",
                tint: palette.textPrimary,
                disabled: session.currentNote == nil
            ) {
                onPerform(.buryNote)
            }
        case .clearWhiteboard:
            barButton(
                symbol: "eraser",
                label: "Clear whiteboard",
                tint: palette.textPrimary,
                disabled: !whiteboard.hasStrokes
            ) {
                onPerform(.clearWhiteboard)
            }
        case .deleteNote:
            barButton(
                symbol: "trash",
                label: "Delete note",
                tint: palette.danger,
                disabled: session.currentNote == nil
            ) {
                onPerform(.deleteNote)
            }
        }
    }

    @ViewBuilder
    private var flagMenuButton: some View {
        let cardId = session.currentCardId
        let currentFlag = cardActions.currentFlag
        let flagIdentity = "\(cardId?.rawValue ?? -1)-\(currentFlag)"

        Menu {
            if let cardId {
                CardFlagPicker(
                    model: cardActions,
                    cardId: cardId,
                    onAction: { session.respondToCardAction($0) }
                )
            }
        } label: {
            Image(systemName: currentFlag == 0 ? "flag" : "flag.fill")
                .foregroundStyle(
                    cardId == nil
                        ? palette.textTertiary
                        : (currentFlag == 0 ? palette.textPrimary : CardFlag.color(currentFlag))
                )
                .frame(minWidth: 28, minHeight: 32)
                .contentShape(Rectangle())
        }
        .id(flagIdentity)
        .disabled(cardId == nil)
        .accessibilityLabel(currentFlag == 0 ? "Flag card" : "Flag: \(CardFlag.name(currentFlag))")
    }

    private func barButton(
        symbol: String,
        label: String,
        tint: Color,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .foregroundStyle(disabled ? palette.textTertiary : tint)
                .frame(minWidth: 28, minHeight: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(label)
    }
}

private struct ReviewUndoButton: View {
    let session: ReviewSession

    @Environment(\.palette) private var palette

    var body: some View {
        let canUndo = session.canUndoAny
        Button {
            session.undoAny()
        } label: {
            Image(systemName: "arrow.uturn.backward")
                .foregroundStyle(canUndo ? palette.textPrimary : palette.textTertiary)
                .frame(minWidth: 28, minHeight: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canUndo)
        .accessibilityLabel(session.undoLabel.isEmpty ? "Undo" : "Undo \(session.undoLabel)")
    }
}

// MARK: - Card actions

private struct CardActionsMenu: View {
    let tools: [ReviewToolbarTool]
    let session: ReviewSession
    let cardActions: CardContextMenuModel
    let whiteboard: WhiteboardState
    let onPerform: (ReviewShortcutAction) -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        // Read all @Observable properties synchronously before entering Menu's
        // escaping closure so SwiftUI/UIKit always rebuilds the UIMenu when
        // cards load, advance, or change flag/suspend/bury/mark state.
        let cardId = session.currentCardId
        let note = session.currentNote
        let templateTarget = session.currentTemplateTarget
        let isAudioPlaying = session.isAudioPlaying
        let canUndo = session.canUndoAny
        let canRedo = session.canRedo
        let undoLabel = session.undoLabel
        let redoLabel = session.redoLabel
        let hasStrokes = whiteboard.hasStrokes
        let isWhiteboardOpen = whiteboard.isOpen
        let currentFlag = cardActions.currentFlag
        let isMarked = cardActions.isMarkedNote
        let isSuspended = cardActions.isSuspended
        let isBuried = cardActions.isBuried
        let position = session.cardPosition
        let total = max(session.sessionTotal, 1)
        let menuIdentity = "\(cardId?.rawValue ?? -1)-\(note?.id.rawValue ?? -1)-\(isAudioPlaying)-\(canUndo)-\(canRedo)-\(undoLabel)-\(redoLabel)-\(hasStrokes)-\(isWhiteboardOpen)-\(currentFlag)-\(isMarked)-\(isSuspended)-\(isBuried)-\(tools.map(\.rawValue).joined(separator: ","))"

        let includesFlag = tools.contains(.flag)
        let bodyTools = tools.filter { $0 != .flag && $0 != .deleteNote }
        let includesDelete = tools.contains(.deleteNote)

        Menu {
            if includesFlag, let cardId {
                CardFlagPicker(
                    model: cardActions,
                    cardId: cardId,
                    onAction: { session.respondToCardAction($0) }
                )
            }

            if !bodyTools.isEmpty {
                Section {
                    ForEach(bodyTools) { tool in
                        menuRow(
                            tool,
                            cardId: cardId,
                            note: note,
                            templateTarget: templateTarget,
                            isAudioPlaying: isAudioPlaying,
                            canUndo: canUndo,
                            canRedo: canRedo,
                            undoLabel: undoLabel,
                            redoLabel: redoLabel,
                            hasStrokes: hasStrokes,
                            isWhiteboardOpen: isWhiteboardOpen,
                            isMarked: isMarked,
                            isSuspended: isSuspended,
                            isBuried: isBuried,
                            position: position,
                            total: total
                        )
                    }
                }
            }

            if includesDelete, note != nil {
                Section {
                    Button(role: .destructive) {
                        onPerform(.deleteNote)
                    } label: {
                        Label("Delete Note", systemImage: "trash")
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .foregroundStyle(
                    currentFlag == 0
                        ? palette.accent
                        : CardFlag.color(currentFlag)
                )
        }
        .id(menuIdentity)
        .disabled(cardId == nil && !tools.contains(.whiteboard) && !tools.contains(.lookup))
        .accessibilityLabel("Card actions")
    }

    @ViewBuilder
    private func menuRow(
        _ tool: ReviewToolbarTool,
        cardId: CardID?,
        note: NoteRecord?,
        templateTarget: ReviewSession.TemplateTarget?,
        isAudioPlaying: Bool,
        canUndo: Bool,
        canRedo: Bool,
        undoLabel: String,
        redoLabel: String,
        hasStrokes: Bool,
        isWhiteboardOpen: Bool,
        isMarked: Bool,
        isSuspended: Bool,
        isBuried: Bool,
        position: Int,
        total: Int
    ) -> some View {
        switch tool {
        case .positionCounter:
            Label("Card \(position) of \(total)", systemImage: "number")
        case .undo:
            Button { onPerform(.undo) } label: {
                Label(
                    undoLabel.isEmpty ? "Undo" : "Undo \(undoLabel)",
                    systemImage: "arrow.uturn.backward"
                )
            }
            .disabled(!canUndo)
        case .redo:
            Button { onPerform(.redo) } label: {
                Label(
                    redoLabel.isEmpty ? "Redo" : "Redo \(redoLabel)",
                    systemImage: "arrow.uturn.forward"
                )
            }
            .disabled(!canRedo)
        case .whiteboard:
            Button { onPerform(.toggleWhiteboard) } label: {
                Label(
                    isWhiteboardOpen ? "Hide Whiteboard" : "Show Whiteboard",
                    systemImage: isWhiteboardOpen ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle"
                )
            }
        case .flag:
            EmptyView()
        case .mark:
            Button { onPerform(.toggleMark) } label: {
                Label(
                    isMarked ? "Unmark Note" : "Mark Note",
                    systemImage: isMarked ? "star.slash" : "star"
                )
            }
            .disabled(note == nil)
        case .replayAudio:
            Button { onPerform(.replayAudio) } label: {
                Label(
                    isAudioPlaying ? "Stop Audio" : "Replay Audio",
                    systemImage: isAudioPlaying ? "pause.circle" : "play.circle"
                )
            }
            .disabled(note == nil)
        case .editNote:
            Button { onPerform(.editNote) } label: {
                Label("Edit Note", systemImage: "pencil")
            }
            .disabled(note == nil)
        case .editTemplate:
            Button { onPerform(.editTemplate) } label: {
                Label("Edit Template", systemImage: "square.and.pencil")
            }
            .disabled(templateTarget == nil)
        case .lookup:
            Button { onPerform(.lookupWord) } label: {
                Label("Look Up", systemImage: "character.book.closed")
            }
        case .suspendCard:
            Button { onPerform(.suspendCard) } label: {
                Label(
                    isSuspended ? "Unsuspend Card" : "Suspend Card",
                    systemImage: isSuspended ? "play.circle" : "pause.circle"
                )
            }
            .disabled(cardId == nil)
        case .buryCard:
            Button { onPerform(.buryCard) } label: {
                Label(
                    isBuried ? "Unbury Card" : "Bury Card Until Tomorrow",
                    systemImage: isBuried ? "sun.max" : "moon.zzz"
                )
            }
            .disabled(cardId == nil)
        case .reschedule:
            Button { onPerform(.reschedule) } label: {
                Label("Reschedule…", systemImage: "calendar.badge.clock")
            }
            .disabled(cardId == nil)
        case .changeDeck:
            Button { onPerform(.changeDeck) } label: {
                Label("Change Deck…", systemImage: "folder")
            }
            .disabled(cardId == nil)
        case .forgetCard:
            Button { onPerform(.forgetCard) } label: {
                Label("Forget Card", systemImage: "arrow.counterclockwise")
            }
            .disabled(cardId == nil)
        case .suspendNote:
            Button { onPerform(.suspendNote) } label: {
                Label("Suspend Note", systemImage: "pause.circle.fill")
            }
            .disabled(note == nil)
        case .buryNote:
            Button { onPerform(.buryNote) } label: {
                Label("Bury Note", systemImage: "moon.zzz.fill")
            }
            .disabled(note == nil)
        case .clearWhiteboard:
            Button { onPerform(.clearWhiteboard) } label: {
                Label("Clear Whiteboard", systemImage: "eraser")
            }
            .disabled(!hasStrokes)
        case .deleteNote:
            EmptyView()
        }
    }
}

// MARK: - Progress

private struct ReviewProgressBar: View {
    let session: ReviewSession

    @Environment(\.palette) private var palette

    var body: some View {
        let fraction = min(max(session.progressFraction, 0), 1)
        ZStack(alignment: .leading) {
            Capsule().fill(palette.separator)
            Capsule()
                .fill(palette.accent)
                .scaleEffect(x: fraction, y: 1, anchor: .leading)
        }
        .frame(height: 3)
        .padding(.horizontal)
        .padding(.top, 6)
        .padding(.bottom, 2)
        .animation(AmgiMotion.standard, value: fraction)
    }
}

// MARK: - Terminal states

private struct ReviewStartFailureView: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Couldn't Start Reviewing", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again", action: onRetry)
                .buttonStyle(AmgiPrimaryButtonStyle())
        }
    }
}

private struct ReviewFinishedView: View {
    let session: ReviewSession
    let onDone: () -> Void

    @Environment(\.palette) private var palette
    @ScaledMetric(relativeTo: .largeTitle) private var glyphSize: CGFloat = 64

    var body: some View {
        VStack(spacing: AmgiSpacing.lg) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: glyphSize))
                .foregroundStyle(palette.positive)
                .accessibilityHidden(true)   // "Congratulations!" below says it
            Text("Congratulations!")
                .amgiFont(.sectionHeading)
                .foregroundStyle(palette.textPrimary)
            Text("You've reviewed \(session.sessionStats.reviewed) cards")
                .amgiFont(.body)
                .foregroundStyle(palette.textSecondary)
            if session.sessionStats.reviewed > 0 {
                Text("Accuracy: \(Int(session.sessionStats.accuracy * 100))%")
                    .amgiFont(.body)
                    .foregroundStyle(palette.textSecondary)
            }
            Spacer()
            Button("Done", action: onDone)
                .buttonStyle(AmgiPrimaryButtonStyle())
                .padding()
        }
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Question") {
    ReviewContent(
        session: .preview(showAnswer: false),
        showRemainingDays: true,
        autoMatchCardBackground: false,
        openLinksExternally: true,
        cardContentAlignment: CardWebViewContentAlignment.center.rawValue,
        tapLookup: true,
        showNextReviewTime: true,
        destination: .constant(nil),
        onDismiss: {}
    )
}

#Preview("Answer") {
    ReviewContent(
        session: .preview(showAnswer: true),
        showRemainingDays: true,
        autoMatchCardBackground: false,
        openLinksExternally: true,
        cardContentAlignment: CardWebViewContentAlignment.center.rawValue,
        tapLookup: true,
        showNextReviewTime: true,
        destination: .constant(nil),
        onDismiss: {}
    )
}

#Preview("Finished") {
    ReviewContent(
        session: .preview(isFinished: true),
        showRemainingDays: true,
        autoMatchCardBackground: false,
        openLinksExternally: true,
        cardContentAlignment: CardWebViewContentAlignment.center.rawValue,
        tapLookup: true,
        showNextReviewTime: true,
        destination: .constant(nil),
        onDismiss: {}
    )
}
#endif
