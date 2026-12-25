//
//  WhiteboardToolbar.swift
//  ReviewFeature
//
//  Created by Amgi Contributors.
//

import AppCore
import Foundation
import Sharing
import SwiftUI
import Theme
import UI

/// Puts the whiteboard over `content`: the ink canvas and the draggable bubble.
///
/// This body must not read `state`. `content` is the card's web view, and
/// re-evaluating it for every drag or tool change is what made the whiteboard
/// stutter; everything that does read it lives in `WhiteboardLayer`.
struct WhiteboardOverlayView<Content: View>: View {
    let state: WhiteboardState
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .overlay { WhiteboardLayer(state: state) }
    }
}

private struct WhiteboardLayer: View {
    let state: WhiteboardState

    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                #if canImport(UIKit)
                if state.isOpen {
                    WhiteboardCanvasView(state: state)
                        .allowsHitTesting(state.isCanvasReceivingTouches)
                        .transition(.opacity)
                }
                #endif

                if state.isOpen && state.isZoomed {
                    zoomResetChip
                        .position(x: geometry.size.width * 0.5, y: max(30, geometry.size.height - 28))
                        .transition(AmgiMotion.reveal)
                }

                if state.isBubbleVisible {
                    WhiteboardBubble(state: state, containerSize: geometry.size)
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { state.saveNow() }
        }
        .onDisappear { state.saveNow() }
    }

    private var zoomResetChip: some View {
        Button {
            state.resetZoom()
        } label: {
            Label("Reset zoom", systemImage: "arrow.down.right.and.arrow.up.left")
                .amgiFont(.micro)
                .foregroundStyle(palette.textPrimary)
                .padding(.horizontal, AmgiSpacing.md)
                .padding(.vertical, AmgiSpacing.sm)
                .amgiMaterial(.regular, in: Capsule(), interactive: true)
                .amgiMaterialElevation(Capsule(), radius: AmgiRadius.small, y: 2, opacity: 0.14)
        }
        .buttonStyle(.pressScale)
    }
}

// MARK: - Bubble

/// The whiteboard's only on-screen control. Drag it anywhere and it settles on
/// the nearest side edge. Tap it to start writing; tap it again while writing
/// to fan the tools out around it.
private struct WhiteboardBubble: View {
    @Bindable var state: WhiteboardState
    let containerSize: CGSize

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var colorScheme
    @State private var dragTranslation: CGSize?
    @State private var showSettings = false

    private static let bubbleSize: CGFloat = 52
    private static let petalSize: CGFloat = 42
    private static let edgeInset: CGFloat = 8
    private static let fanRadius: CGFloat = 116

    private var isOnLeft: Bool { state.bubbleNormalizedX < 0.5 }
    private var isExpanded: Bool { state.isOpen && state.isMenuOpen && dragTranslation == nil }

    var body: some View {
        ZStack {
            // With the pen active, drawing closes the fan. Otherwise the canvas
            // isn't listening, so an outside tap has to.
            if isExpanded && !state.isCanvasReceivingTouches {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { setMenu(open: false) }
                    .accessibilityHidden(true)
            }

            if isExpanded {
                ForEach(Array(Petal.allCases.enumerated()), id: \.element) { index, petal in
                    petalButton(petal)
                        .position(petalCenter(index))
                        .transition(AmgiMotion.reveal)
                }
            }

            bubble
                .position(bubbleCenter)
        }
    }

    // MARK: Bubble

    private var bubble: some View {
        Image(systemName: bubbleSymbol)
            .amgiFont(.bodyEmphasis)
            .foregroundStyle(bubbleTint)
            .frame(width: Self.bubbleSize, height: Self.bubbleSize)
            .overlay {
                Circle().strokeBorder(
                    state.isOpen ? bubbleTint : palette.border,
                    lineWidth: state.isOpen ? 2.5 : 1
                )
            }
            .amgiMaterial(.regular, in: Circle(), interactive: true)
            .amgiMaterialElevation(Circle(), radius: AmgiRadius.small, y: 3, opacity: 0.18)
            .scaleEffect(dragTranslation == nil ? 1 : 1.1)
            .contentShape(Circle())
            .onTapGesture(perform: bubbleTapped)
            .gesture(dragGesture)
            .popover(isPresented: $showSettings) {
                WhiteboardPenSettingsPopover(state: state)
            }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(bubbleLabel)
            .accessibilityAction(.default, bubbleTapped)
    }

    private var bubbleSymbol: String {
        guard state.isOpen else { return "pencil.tip" }
        if isExpanded { return "chevron.\(isOnLeft ? "left" : "right")" }
        return state.selectedTool == .pen ? state.penStyle.symbolName : state.selectedTool.symbolName
    }

    private var bubbleTint: Color {
        guard state.isOpen else { return palette.textPrimary }
        switch state.selectedTool {
        case .pen, .highlighter:
            return state.activeSwatch.swiftUIColor(isDark: colorScheme == .dark)
        case .eraser, .lasso, .pan:
            return palette.accent
        }
    }

    private var bubbleLabel: String {
        guard state.isOpen else { return "Write on this card" }
        return isExpanded ? "Hide whiteboard tools" : "Show whiteboard tools"
    }

    private func bubbleTapped() {
        if state.isOpen {
            setMenu(open: !state.isMenuOpen)
        } else {
            withAnimation(AmgiMotion.quick) { state.open() }
        }
    }

    private func setMenu(open: Bool) {
        withAnimation(AmgiMotion.quick) { state.isMenuOpen = open }
    }

    // MARK: Dragging

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { dragTranslation = $0.translation }
            .onEnded { value in
                let resting = restingCenter
                let dropX = resting.x + value.translation.width
                let dropY = resting.y + value.translation.height
                // The edge it is thrown towards, not just where it was let go.
                let thrownX = resting.x + value.predictedEndTranslation.width
                let landingX = (dropX + thrownX) * 0.5
                withAnimation(AmgiMotion.momentum) {
                    state.bubbleNormalizedX = landingX < containerSize.width * 0.5 ? 0 : 1
                    state.bubbleNormalizedY = Double(min(max(dropY / max(1, containerSize.height), 0), 1))
                    state.isMenuOpen = false
                    dragTranslation = nil
                }
            }
    }

    /// Where the bubble sits when nobody is dragging it.
    private var restingCenter: CGPoint {
        let inset = Self.bubbleSize * 0.5 + Self.edgeInset
        return CGPoint(
            x: isOnLeft ? inset : max(inset, containerSize.width - inset),
            y: clamped(containerSize.height * CGFloat(state.bubbleNormalizedY), inset: inset)
        )
    }

    private var bubbleCenter: CGPoint {
        let resting = restingCenter
        if let dragTranslation {
            return CGPoint(x: resting.x + dragTranslation.width, y: resting.y + dragTranslation.height)
        }
        guard isExpanded else { return resting }
        // Near the top or bottom, slide in far enough for the whole fan to fit.
        return CGPoint(x: resting.x, y: clamped(resting.y, inset: radius + Self.petalSize * 0.5 + 4))
    }

    private func clamped(_ y: CGFloat, inset: CGFloat) -> CGFloat {
        guard containerSize.height >= inset * 2 else { return containerSize.height * 0.5 }
        return min(max(y, inset), containerSize.height - inset)
    }

    // MARK: Fan

    private enum Petal: CaseIterable {
        case pen, highlighter, eraser, lasso, scrollCard, undo, redo, settings, close
    }

    /// Shrinks on very short card areas instead of running off screen.
    private var radius: CGFloat {
        min(Self.fanRadius, max(72, (containerSize.height - Self.petalSize) * 0.5 - 4))
    }

    /// Petals run top to bottom along the half circle facing the card.
    private func petalCenter(_ index: Int) -> CGPoint {
        let step = CGFloat.pi / CGFloat(Petal.allCases.count - 1)
        let angle = -CGFloat.pi / 2 + step * CGFloat(index)
        let center = bubbleCenter
        return CGPoint(
            x: center.x + cos(angle) * radius * (isOnLeft ? 1 : -1),
            y: center.y + sin(angle) * radius
        )
    }

    private func petalButton(_ petal: Petal) -> some View {
        let selected = isSelected(petal)
        return Button {
            perform(petal)
        } label: {
            Image(systemName: symbol(for: petal))
                .amgiFont(.body)
                .foregroundStyle(tint(for: petal))
                .frame(width: Self.petalSize, height: Self.petalSize)
                .overlay {
                    Circle().strokeBorder(
                        selected ? tint(for: petal) : palette.border,
                        lineWidth: selected ? 2 : 1
                    )
                }
                .amgiMaterial(.regular, in: Circle(), interactive: true)
                .amgiMaterialElevation(Circle(), radius: AmgiRadius.small, y: 2, opacity: 0.16)
                .contentShape(Circle())
        }
        .buttonStyle(.pressScale)
        .disabled(isDisabled(petal))
        .accessibilityLabel(label(for: petal))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func perform(_ petal: Petal) {
        switch petal {
        case .undo:
            state.undo()
        case .redo:
            state.redo()
        case .settings:
            setMenu(open: false)
            showSettings = true
        case .close:
            withAnimation(AmgiMotion.quick) { state.isOpen = false }
        case .pen, .highlighter, .eraser, .lasso, .scrollCard:
            guard let tool = whiteboardTool(for: petal) else { return }
            // Picking the tool already in hand means "adjust it".
            let opensSettings = state.selectedTool == tool && tool != .lasso && tool != .pan
            state.selectTool(tool)
            setMenu(open: false)
            if opensSettings { showSettings = true }
        }
    }

    private func whiteboardTool(for petal: Petal) -> WhiteboardTool? {
        switch petal {
        case .pen: .pen
        case .highlighter: .highlighter
        case .eraser: .eraser
        case .lasso: .lasso
        case .scrollCard: .pan
        case .undo, .redo, .settings, .close: nil
        }
    }

    private func isSelected(_ petal: Petal) -> Bool {
        guard let tool = whiteboardTool(for: petal) else { return false }
        return state.selectedTool == tool
    }

    private func isDisabled(_ petal: Petal) -> Bool {
        switch petal {
        case .undo: !state.canUndo
        case .redo: !state.canRedo
        default: false
        }
    }

    private func symbol(for petal: Petal) -> String {
        switch petal {
        case .pen: state.penStyle.symbolName
        case .highlighter, .eraser, .lasso, .scrollCard: whiteboardTool(for: petal)?.symbolName ?? ""
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .settings: "slider.horizontal.3"
        case .close: "xmark"
        }
    }

    private func tint(for petal: Petal) -> Color {
        let isDark = colorScheme == .dark
        switch petal {
        case .pen:
            return WhiteboardInkColor.resolved(state.penColorId).swiftUIColor(isDark: isDark)
        case .highlighter:
            return WhiteboardInkColor.resolved(state.highlighterColorId, forHighlighter: true)
                .swiftUIColor(isDark: isDark)
        case .undo, .redo:
            return isDisabled(petal) ? palette.textTertiary : palette.textPrimary
        case .eraser, .lasso, .scrollCard, .settings, .close:
            return isSelected(petal) ? palette.accent : palette.textPrimary
        }
    }

    private func label(for petal: Petal) -> String {
        switch petal {
        case .pen, .highlighter, .eraser, .lasso, .scrollCard: whiteboardTool(for: petal)?.displayName ?? ""
        case .undo: "Undo"
        case .redo: "Redo"
        case .settings: "Color, size and paper"
        case .close: "Close whiteboard"
        }
    }
}

// MARK: - Pen & Paper Settings Popover

struct WhiteboardPenSettingsPopover: View {
    @Bindable var state: WhiteboardState

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @Shared(.appStorage(ReviewToolbarPreferences.Keys.configJSON))
    private var toolbarConfigRaw: String = ""

    private static let penWidthPresets: [Double] = [1.5, 3.0, 5.5, 9.0]
    private static let highlighterWidthPresets: [Double] = [12.0, 18.0, 24.0, 32.0]

    private var widthPresets: [Double] {
        state.selectedTool == .highlighter ? Self.highlighterWidthPresets : Self.penWidthPresets
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                    inkStyleAndSizeCard
                    colorCard
                    eraserAndCanvasCard
                    inkActionsCard
                    stylusAndStorageCard
                }
                .padding(AmgiSpacing.md)
            }
        }
        .background(palette.background)
        .frame(width: 340, height: 490)
        .presentationCompactAdaptation(.popover)
    }

    private var headerBar: some View {
        HStack {
            Text("Ink & Whiteboard")
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
            Spacer()
            Button("Done") {
                dismiss()
            }
            .amgiFont(.bodyEmphasis)
            .foregroundStyle(palette.accent)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, AmgiSpacing.md)
        .padding(.vertical, AmgiSpacing.sm + 2)
        .background(palette.surface)
    }

    private var colorCard: some View {
        let isHighlighter = state.selectedTool == .highlighter
        let swatches = isHighlighter
            ? WhiteboardInkColor.highlighterSwatches
            : WhiteboardInkColor.penSwatches

        return popoverCard(title: "Color") {
            HStack(spacing: 0) {
                ForEach(swatches) { swatch in
                    let selected = state.activeColorId == swatch.id
                    Button {
                        state.activeColorId = swatch.id
                    } label: {
                        Circle()
                            .fill(swatch.swiftUIColor(isDark: colorScheme == .dark))
                            .frame(width: 26, height: 26)
                            .overlay {
                                Circle().strokeBorder(palette.border, lineWidth: 1)
                            }
                            .padding(AmgiSpacing.xs)
                            .overlay {
                                Circle().strokeBorder(selected ? palette.accent : Color.clear, lineWidth: 2.5)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(swatch.label)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    private var inkStyleAndSizeCard: some View {
        popoverCard(title: "Ink Style & Size") {
            HStack(spacing: AmgiSpacing.xs) {
                ForEach(WhiteboardInkStyle.allCases) { style in
                    let selected = state.inkStyle == style
                    Button {
                        state.selectStyle(style)
                    } label: {
                        VStack(spacing: AmgiSpacing.xs) {
                            Image(systemName: style.symbolName)
                                .amgiFont(.bodyEmphasis)
                            Text(style.displayName)
                                .amgiFont(.micro)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, AmgiSpacing.sm)
                        .background(
                            selected ? palette.accentSoft : palette.background,
                            in: RoundedRectangle(cornerRadius: AmgiRadius.small, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: AmgiRadius.small, style: .continuous)
                                .strokeBorder(selected ? palette.accent : palette.separator, lineWidth: 1)
                        }
                        .foregroundStyle(selected ? palette.accent : palette.textPrimary)
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                HStack {
                    Text("Size")
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Text("\(String(format: "%.1f", state.activeWidth))pt")
                        .amgiFont(.captionBold, .monospaced)
                        .foregroundStyle(palette.accent)
                }

                Slider(
                    value: $state.activeWidth,
                    in: state.selectedTool == .highlighter ? 8...36 : 1...16,
                    step: 0.5
                )
                .tint(palette.accent)

                HStack(spacing: AmgiSpacing.sm) {
                    ForEach(Array(widthPresets.enumerated()), id: \.offset) { index, width in
                        let selected = abs(state.activeWidth - width) < 0.75
                        let dotDiameter = CGFloat(6 + index * 4)
                        Button {
                            state.activeWidth = width
                        } label: {
                            HStack(spacing: AmgiSpacing.xs) {
                                Circle()
                                    .fill(selected ? palette.accent : palette.textPrimary)
                                    .frame(width: dotDiameter, height: dotDiameter)
                                Text("\(Int(width.rounded()))")
                                    .amgiFont(.micro, .monospaced)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, AmgiSpacing.xs + 2)
                            .background(
                                selected ? palette.accentSoft : palette.background,
                                in: RoundedRectangle(cornerRadius: AmgiRadius.small, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: AmgiRadius.small, style: .continuous)
                                    .strokeBorder(selected ? palette.accent : palette.separator, lineWidth: 1)
                            }
                            .foregroundStyle(selected ? palette.accent : palette.textPrimary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Stroke size \(String(format: "%.1f", width)) points")
                    }
                }
            }
        }
    }

    private var eraserAndCanvasCard: some View {
        popoverCard(title: "Eraser & Canvas") {
            VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                Text("Eraser Mode")
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                HStack(spacing: AmgiSpacing.xs) {
                    ForEach(WhiteboardEraserMode.allCases) { mode in
                        let selected = state.eraserMode == mode
                        Button {
                            state.eraserMode = mode
                        } label: {
                            Text(mode.displayName)
                                .amgiFont(.micro)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, AmgiSpacing.xs + 2)
                                .background(
                                    selected ? palette.accentSoft : palette.background,
                                    in: RoundedRectangle(cornerRadius: AmgiRadius.small, style: .continuous)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: AmgiRadius.small, style: .continuous)
                                        .strokeBorder(selected ? palette.accent : palette.separator, lineWidth: 1)
                                }
                                .foregroundStyle(selected ? palette.accent : palette.textPrimary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                Text("Canvas Background")
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: AmgiSpacing.xs), GridItem(.flexible(), spacing: AmgiSpacing.xs)],
                    spacing: AmgiSpacing.xs
                ) {
                    ForEach(WhiteboardBackgroundMode.allCases) { bg in
                        let selected = state.backgroundMode == bg
                        Button {
                            state.backgroundMode = bg
                        } label: {
                            Label(bg.displayName, systemImage: bg.symbolName)
                                .amgiFont(.micro)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, AmgiSpacing.sm)
                                .padding(.vertical, AmgiSpacing.xs + 2)
                                .background(
                                    selected ? palette.accentSoft : palette.background,
                                    in: RoundedRectangle(cornerRadius: AmgiRadius.small, style: .continuous)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: AmgiRadius.small, style: .continuous)
                                        .strokeBorder(selected ? palette.accent : palette.separator, lineWidth: 1)
                                }
                                .foregroundStyle(selected ? palette.accent : palette.textPrimary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var inkActionsCard: some View {
        popoverCard(title: "Ink on This Card") {
            Toggle("Hide Ink", isOn: $state.isInkHidden)
                .amgiFont(.body)
                .tint(palette.accent)
            Divider()
            Button(role: .destructive) {
                state.clear()
            } label: {
                Label("Clear All Ink", systemImage: "trash")
                    .amgiFont(.body)
                    .foregroundStyle(state.hasStrokes ? palette.danger : palette.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .disabled(!state.hasStrokes)
        }
    }

    private var stylusAndStorageCard: some View {
        popoverCard(
            title: "Gestures & Storage",
            footer: "Hold still before lifting the pen to snap a line or shape. Two-finger tap undoes, three-finger tap redoes."
        ) {
            Toggle("Hold-to-Snap Shapes", isOn: $state.holdToSnapShapes)
                .amgiFont(.body)
                .tint(palette.accent)
            Divider()
            Toggle(
                "Always Show Bubble",
                isOn: Binding(
                    get: { state.alwaysShowBubble },
                    set: { enabled in
                        state.alwaysShowBubble = enabled
                        if !enabled {
                            $toolbarConfigRaw.withLock {
                                $0 = ReviewToolbarPreferences.promotingToBar(.whiteboard, in: $0)
                            }
                        }
                    }
                )
            )
                .amgiFont(.body)
                .tint(palette.accent)
            Divider()
            Toggle("Apple Pencil Only (Palm Rejection)", isOn: $state.stylusOnly)
                .amgiFont(.body)
                .tint(palette.accent)
            Divider()
            Toggle("Save Annotations per Card", isOn: $state.persistPerCard)
                .amgiFont(.body)
                .tint(palette.accent)
        }
    }

    private func popoverCard<Content: View>(
        title: String,
        footer: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs + 2) {
            Text(title)
                .amgiFont(.micro)
                .fontWeight(.semibold)
                .textCase(.uppercase)
                .foregroundStyle(palette.textTertiary)
                .padding(.horizontal, AmgiSpacing.xs)

            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                content()
            }
            .padding(AmgiSpacing.md)
            .background(
                palette.surface,
                in: RoundedRectangle(cornerRadius: AmgiRadius.control, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: AmgiRadius.control, style: .continuous)
                    .strokeBorder(palette.separator, lineWidth: 1)
            }

            if let footer {
                Text(footer)
                    .amgiFont(.micro)
                    .foregroundStyle(palette.textSecondary)
                    .padding(.horizontal, AmgiSpacing.xs)
            }
        }
    }
}
