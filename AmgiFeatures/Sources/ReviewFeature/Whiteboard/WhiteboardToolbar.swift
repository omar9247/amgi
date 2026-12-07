//
//  WhiteboardToolbar.swift
//  ReviewFeature
//
//  Created by Amgi Contributors.
//

import AppCore
import Foundation
import SwiftUI
import Theme
import UI

/// Floating GoodNotes-style ink & whiteboard overlay with a freely movable
/// collapsible bubble and expandable GoodNotes tool bar.
struct WhiteboardOverlayView<Content: View>: View {
    @Bindable var state: WhiteboardState
    @ViewBuilder let content: () -> Content

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var colorScheme

    @State private var bubbleDragOffset: CGSize = .zero
    @State private var isDraggingBubble = false
    @State private var barSize: CGSize = CGSize(width: 340, height: 52)

    var body: some View {
        content()
            .overlay {
                GeometryReader { geo in
                    ZStack {
                        if state.isOpen {
                            #if canImport(UIKit)
                            WhiteboardCanvasView(state: state)
                                .frame(width: geo.size.width, height: geo.size.height)
                                .allowsHitTesting(state.isCanvasReceivingTouches)
                                .transition(.opacity)
                            #endif
                        }

                        if state.isOpen && state.canvasZoomScale > 1.02 {
                            zoomResetChip
                                .position(x: 68, y: max(30, geo.size.height - 28))
                        }

                        if state.isOpen && state.hasSelection {
                            lassoActionBar(canvasSize: geo.size)
                                .position(x: geo.size.width * 0.5, y: max(40, geo.size.height - 34))
                                .transition(AmgiMotion.reveal)
                        }

                        if state.isOverlayVisible {
                            floatingControl(in: geo.size)
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .coordinateSpace(name: "WhiteboardOverlaySpace")
                }
            }
            .animation(AmgiMotion.quick, value: state.isOpen)
            .animation(AmgiMotion.quick, value: state.isToolbarExpanded)
            .animation(AmgiMotion.quick, value: state.hasSelection)
    }

    @ViewBuilder
    private func floatingControl(in containerSize: CGSize) -> some View {
        let isExpanded = state.isOpen && state.isToolbarExpanded
        let rawCenter = CGPoint(
            x: containerSize.width * CGFloat(state.bubbleNormalizedX) + bubbleDragOffset.width,
            y: containerSize.height * CGFloat(state.bubbleNormalizedY) + bubbleDragOffset.height
        )

        if isExpanded {
            let maxBarWidth = max(220, containerSize.width - 20)
            let effectiveWidth = min(maxBarWidth, max(220, barSize.width))
            let effectiveHeight = max(46, barSize.height)
            let minX = min(containerSize.width * 0.5, effectiveWidth * 0.5 + 10)
            let maxX = max(containerSize.width * 0.5, containerSize.width - effectiveWidth * 0.5 - 10)
            let minY = effectiveHeight * 0.5 + 8
            let maxY = max(minY, containerSize.height - effectiveHeight * 0.5 - 8)
            let clamped = CGPoint(
                x: min(max(rawCenter.x, minX), maxX),
                y: min(max(rawCenter.y, minY), maxY)
            )

            WhiteboardToolbar(
                state: state,
                maxWidth: maxBarWidth,
                isDragging: isDraggingBubble,
                onDragChanged: { translation in
                    isDraggingBubble = true
                    bubbleDragOffset = translation
                },
                onDragEnded: { translation in
                    commitBubbleDrag(translation: translation, in: containerSize)
                }
            )
            .background {
                GeometryReader { barGeo in
                    Color.clear
                        .onAppear { barSize = barGeo.size }
                        .onChange(of: barGeo.size) { _, next in barSize = next }
                }
            }
            .position(clamped)
            .transition(AmgiMotion.reveal)
        } else {
            let bubbleRadius: CGFloat = 25
            let minX = bubbleRadius + 8
            let maxX = max(minX, containerSize.width - bubbleRadius - 8)
            let minY = bubbleRadius + 8
            let maxY = max(minY, containerSize.height - bubbleRadius - 8)
            let clamped = CGPoint(
                x: min(max(rawCenter.x, minX), maxX),
                y: min(max(rawCenter.y, minY), maxY)
            )

            MovableWhiteboardBubble(state: state, isDragging: isDraggingBubble)
                .frame(width: 48, height: 48)
                .highPriorityGesture(makeBubbleDragGesture(in: containerSize))
                .position(clamped)
                .transition(AmgiMotion.reveal)
        }
    }

    private func makeBubbleDragGesture(in containerSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                isDraggingBubble = true
                bubbleDragOffset = value.translation
            }
            .onEnded { value in
                commitBubbleDrag(translation: value.translation, in: containerSize)
            }
    }

    private func commitBubbleDrag(translation: CGSize, in containerSize: CGSize) {
        let width = max(1, containerSize.width)
        let height = max(1, containerSize.height)
        let rawX = width * CGFloat(state.bubbleNormalizedX) + translation.width
        let rawY = height * CGFloat(state.bubbleNormalizedY) + translation.height
        let nextNormX = Double(min(max(rawX / width, 0.06), 0.94))
        let nextNormY = Double(min(max(rawY / height, 0.07), 0.93))
        withAnimation(AmgiMotion.momentum) {
            state.bubbleNormalizedX = nextNormX
            state.bubbleNormalizedY = nextNormY
            bubbleDragOffset = .zero
            isDraggingBubble = false
        }
    }

    private var zoomResetChip: some View {
        Button {
            state.resetZoom()
        } label: {
            HStack(spacing: AmgiSpacing.xs) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .amgiFont(.micro)
                Text("\(Int((state.canvasZoomScale * 100).rounded()))%")
                    .amgiFont(.micro, .monospacedDigits)
            }
            .foregroundStyle(palette.textPrimary)
            .padding(.horizontal, AmgiSpacing.sm)
            .padding(.vertical, AmgiSpacing.xs + 2)
            .amgiMaterial(.regular, in: Capsule(), interactive: true)
            .amgiMaterialElevation(Capsule(), radius: AmgiRadius.small, y: 2, opacity: 0.14)
        }
        .buttonStyle(.pressScale)
        .accessibilityLabel("Reset canvas zoom")
    }

    private func lassoActionBar(canvasSize: CGSize) -> some View {
        let isDark = colorScheme == .dark
        return HStack(spacing: AmgiSpacing.sm) {
            ForEach(WhiteboardInkColor.penSwatches.prefix(4)) { swatch in
                Button {
                    state.recolorSelection(to: swatch.id)
                } label: {
                    Circle()
                        .fill(swatch.swiftUIColor(isDark: isDark))
                        .frame(width: 18, height: 18)
                        .overlay {
                            Circle().strokeBorder(palette.border, lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Recolor selection \(swatch.label)")
            }

            Rectangle()
                .fill(palette.separator)
                .frame(width: 1, height: 16)

            Button {
                state.duplicateSelection(in: canvasSize)
            } label: {
                Image(systemName: "plus.square.on.square")
                    .amgiFont(.body)
                    .foregroundStyle(palette.textPrimary)
            }
            .buttonStyle(.pressScale)
            .accessibilityLabel("Duplicate selected strokes")

            Button(role: .destructive) {
                state.deleteSelection()
            } label: {
                Image(systemName: "trash")
                    .amgiFont(.body)
                    .foregroundStyle(palette.danger)
            }
            .buttonStyle(.pressScale)
            .accessibilityLabel("Delete selected strokes")

            Button {
                state.clearSelection()
            } label: {
                Image(systemName: "checkmark.circle.fill")
                    .amgiFont(.body)
                    .foregroundStyle(palette.accent)
            }
            .buttonStyle(.pressScale)
            .accessibilityLabel("Done selecting")
        }
        .padding(.horizontal, AmgiSpacing.md)
        .padding(.vertical, AmgiSpacing.xs + 2)
        .amgiMaterial(.regular, in: Capsule(), interactive: true)
        .amgiMaterialElevation(Capsule(), radius: AmgiRadius.small, y: 2, opacity: 0.16)
    }
}

// MARK: - Movable Collapsed Bubble

private struct MovableWhiteboardBubble: View {
    @Bindable var state: WhiteboardState
    let isDragging: Bool

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }

    private var bubbleAccent: Color {
        if !state.isOpen {
            return palette.accent
        }
        switch state.selectedTool {
        case .pen, .highlighter:
            return state.activeSwatch.swiftUIColor(isDark: isDark)
        case .eraser, .lasso, .pan:
            return palette.accent
        }
    }

    private var activeSymbol: String {
        if !state.isOpen {
            return "pencil.tip"
        }
        if state.selectedTool == .pen {
            return state.penStyle.symbolName
        }
        return state.selectedTool.symbolName
    }

    var body: some View {
        Button {
            if state.isOpen {
                state.isToolbarExpanded = true
            } else {
                state.openFromBubble()
            }
        } label: {
            ZStack(alignment: .bottomTrailing) {
                Circle()
                    .fill(Color.clear)
                    .frame(width: 48, height: 48)
                    .overlay {
                        Image(systemName: activeSymbol)
                            .amgiFont(.bodyEmphasis)
                            .foregroundStyle(state.isOpen ? bubbleAccent : palette.textPrimary)
                    }
                    .overlay {
                        Circle()
                            .strokeBorder(
                                state.isOpen ? bubbleAccent.opacity(0.65) : palette.border,
                                lineWidth: state.isOpen ? 2 : 1
                            )
                    }

                if state.isOpen {
                    Circle()
                        .fill(bubbleAccent)
                        .frame(width: 11, height: 11)
                        .overlay {
                            Circle().strokeBorder(palette.surface, lineWidth: 1.5)
                        }
                        .offset(x: -2, y: -2)
                }
            }
            .amgiMaterial(.regular, in: Circle(), interactive: true)
            .amgiMaterialElevation(Circle(), radius: AmgiRadius.small, y: 3, opacity: 0.18)
            .scaleEffect(isDragging ? 1.10 : 1.0)
        }
        .buttonStyle(.pressScale)
        .accessibilityLabel(state.isOpen ? "Expand GoodNotes whiteboard toolbar" : "Open GoodNotes whiteboard")
    }
}

// MARK: - Expanded GoodNotes Floating Bar

struct WhiteboardToolbar: View {
    @Bindable var state: WhiteboardState
    var maxWidth: CGFloat = 520
    var isDragging: Bool = false
    let onDragChanged: (CGSize) -> Void
    let onDragEnded: (CGSize) -> Void

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var colorScheme
    @State private var showSettingsPopover = false

    private var isDark: Bool { colorScheme == .dark }

    private static let penWidthPresets: [Double] = [1.5, 3.0, 5.5]
    private static let highlighterWidthPresets: [Double] = [12.0, 18.0, 26.0]

    private var quickWidthPresets: [Double] {
        state.selectedTool == .highlighter ? Self.highlighterWidthPresets : Self.penWidthPresets
    }

    var body: some View {
        HStack(spacing: AmgiSpacing.xs) {
            dragHandle
            collapseButton
            divider

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: AmgiSpacing.xs + 2) {
                    toolSlots
                    divider
                    quickThicknessDots
                    divider
                    colorSwatches
                    divider
                    paperMenuButton
                    undoRedoGroup
                    divider
                    visibilityButton
                    settingsButton
                }
                .padding(.vertical, AmgiSpacing.xs)
            }
            .frame(maxWidth: max(120, maxWidth - 108))

            divider
            closeButton
        }
        .padding(.horizontal, AmgiSpacing.sm + 2)
        .padding(.vertical, AmgiSpacing.xs)
        .amgiMaterial(.regular, in: Capsule(), interactive: true)
        .amgiMaterialElevation(Capsule(), radius: AmgiRadius.small, y: 3, opacity: 0.16)
        .scaleEffect(isDragging ? 1.02 : 1.0)
        .popover(isPresented: $showSettingsPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
            WhiteboardPenSettingsPopover(state: state)
        }
    }

    private var dragHandle: some View {
        Image(systemName: "line.3.horizontal")
            .amgiFont(.micro)
            .foregroundStyle(palette.textTertiary)
            .padding(.horizontal, AmgiSpacing.xs + 2)
            .padding(.vertical, AmgiSpacing.sm)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .global)
                    .onChanged { value in onDragChanged(value.translation) }
                    .onEnded { value in onDragEnded(value.translation) }
            )
            .accessibilityLabel("Drag toolbar anywhere")
    }

    private var collapseButton: some View {
        Button {
            state.isToolbarExpanded = false
        } label: {
            Image(systemName: "minus.circle")
                .amgiFont(.body)
                .foregroundStyle(palette.textSecondary)
                .padding(AmgiSpacing.xs)
        }
        .buttonStyle(.pressScale)
        .accessibilityLabel("Collapse toolbar to bubble")
    }

    private var toolSlots: some View {
        HStack(spacing: AmgiSpacing.xxs + 1) {
            toolButton(
                tool: .pen,
                symbol: state.penStyle.symbolName,
                tint: state.penSwatch.swiftUIColor(isDark: isDark),
                label: "Pen"
            )
            toolButton(
                tool: .highlighter,
                symbol: WhiteboardTool.highlighter.symbolName,
                tint: state.highlighterSwatch.swiftUIColor(isDark: isDark),
                label: "Highlighter"
            )
            toolButton(
                tool: .eraser,
                symbol: WhiteboardTool.eraser.symbolName,
                tint: palette.accent,
                label: "Eraser"
            )
            toolButton(
                tool: .lasso,
                symbol: WhiteboardTool.lasso.symbolName,
                tint: palette.accent,
                label: "Lasso selection"
            )
            toolButton(
                tool: .pan,
                symbol: WhiteboardTool.pan.symbolName,
                tint: palette.accent,
                label: "Scroll and tap card"
            )
        }
    }

    private func toolButton(tool: WhiteboardTool, symbol: String, tint: Color, label: String) -> some View {
        let selected = state.selectedTool == tool
        return Button {
            if selected && (tool == .pen || tool == .highlighter || tool == .eraser) {
                showSettingsPopover = true
            } else {
                state.selectTool(tool)
            }
        } label: {
            Image(systemName: symbol)
                .amgiFont(.bodyEmphasis)
                .frame(width: 30, height: 30)
                .background(selected ? palette.accentSoft : Color.clear, in: Circle())
                .foregroundStyle(selected ? tint : palette.textPrimary)
                .overlay(alignment: .bottom) {
                    if selected && (tool == .pen || tool == .highlighter) {
                        Capsule()
                            .fill(tint)
                            .frame(width: 12, height: 2.5)
                            .offset(y: -2)
                    }
                }
        }
        .buttonStyle(.pressScale)
        .accessibilityLabel(label)
    }

    private var quickThicknessDots: some View {
        HStack(spacing: AmgiSpacing.xs) {
            ForEach(Array(quickWidthPresets.enumerated()), id: \.offset) { index, width in
                let isHighlightTool = state.selectedTool == .highlighter
                let currentW = isHighlightTool ? state.highlighterWidth : state.strokeWidth
                let selected = (state.selectedTool == .pen || state.selectedTool == .highlighter)
                    && abs(currentW - width) < (isHighlightTool ? 2.5 : 0.75)
                let dotSize = CGFloat(5 + index * 3)

                Button {
                    if isHighlightTool {
                        state.highlighterWidth = width
                    } else {
                        state.strokeWidth = width
                        if state.selectedTool != .pen {
                            state.selectTool(.pen)
                        }
                    }
                } label: {
                    Circle()
                        .fill(selected ? palette.accent : palette.textPrimary.opacity(0.72))
                        .frame(width: dotSize, height: dotSize)
                        .frame(width: 24, height: 26)
                        .background(selected ? palette.accentSoft : Color.clear, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stroke thickness \(String(format: "%.1f", width))")
            }
        }
    }

    private var colorSwatches: some View {
        let isHighlighter = state.selectedTool == .highlighter
        let swatches = isHighlighter
            ? WhiteboardInkColor.highlighterSwatches
            : WhiteboardInkColor.penSwatches
        let currentId = isHighlighter ? state.highlighterColorId : state.penColorId

        return HStack(spacing: AmgiSpacing.xs + 1) {
            ForEach(swatches) { swatch in
                let selected = (state.selectedTool == .pen || state.selectedTool == .highlighter)
                    && currentId == swatch.id
                Button {
                    if isHighlighter {
                        state.highlighterColorId = swatch.id
                    } else {
                        state.penColorId = swatch.id
                        state.selectTool(.pen)
                    }
                } label: {
                    Circle()
                        .fill(swatch.swiftUIColor(isDark: isDark))
                        .frame(width: 19, height: 19)
                        .overlay {
                            Circle()
                                .strokeBorder(
                                    selected ? palette.accent : palette.border,
                                    lineWidth: selected ? 2.5 : 1
                                )
                        }
                        .scaleEffect(selected ? 1.14 : 1.0)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(swatch.label)
            }
        }
    }

    private var paperMenuButton: some View {
        Menu {
            ForEach(WhiteboardBackgroundMode.allCases) { mode in
                Button {
                    state.backgroundMode = mode
                } label: {
                    Label(mode.displayName, systemImage: mode.symbolName)
                }
            }
        } label: {
            Image(systemName: state.backgroundMode.symbolName)
                .amgiFont(.body)
                .foregroundStyle(state.backgroundMode == .transparent ? palette.textSecondary : palette.accent)
                .padding(AmgiSpacing.xs + 1)
        }
        .accessibilityLabel("Paper background")
    }

    private var undoRedoGroup: some View {
        HStack(spacing: AmgiSpacing.xxs) {
            Button { state.undo() } label: {
                Image(systemName: "arrow.uturn.backward")
                    .amgiFont(.body)
                    .padding(AmgiSpacing.xs)
            }
            .disabled(!state.canUndo)
            .accessibilityLabel("Undo stroke")

            Button { state.redo() } label: {
                Image(systemName: "arrow.uturn.forward")
                    .amgiFont(.body)
                    .padding(AmgiSpacing.xs)
            }
            .disabled(!state.canRedo)
            .accessibilityLabel("Redo stroke")

            Button(role: .destructive) { state.clear() } label: {
                Image(systemName: "trash")
                    .amgiFont(.body)
                    .padding(AmgiSpacing.xs)
            }
            .disabled(!state.hasStrokes)
            .accessibilityLabel("Clear whiteboard")
        }
        .foregroundStyle(palette.textPrimary)
    }

    private var visibilityButton: some View {
        Button {
            state.isInkHidden.toggle()
        } label: {
            Image(systemName: state.isInkHidden ? "eye.slash" : "eye")
                .amgiFont(.body)
                .foregroundStyle(state.isInkHidden ? palette.warning : palette.textSecondary)
                .padding(AmgiSpacing.xs)
        }
        .buttonStyle(.pressScale)
        .accessibilityLabel(state.isInkHidden ? "Show ink" : "Hide ink")
    }

    private var settingsButton: some View {
        Button {
            showSettingsPopover = true
        } label: {
            Image(systemName: "slider.horizontal.3")
                .amgiFont(.body)
                .padding(AmgiSpacing.xs)
                .background(showSettingsPopover ? palette.accentSoft : Color.clear, in: Circle())
                .foregroundStyle(showSettingsPopover ? palette.accent : palette.textPrimary)
        }
        .buttonStyle(.pressScale)
        .accessibilityLabel("Ink and whiteboard settings")
    }

    private var closeButton: some View {
        Button {
            state.isOpen = false
        } label: {
            Image(systemName: "xmark")
                .amgiFont(.captionBold)
                .foregroundStyle(palette.textSecondary)
                .padding(AmgiSpacing.xs + 1)
        }
        .buttonStyle(.pressScale)
        .accessibilityLabel("Close whiteboard")
    }

    private var divider: some View {
        Rectangle()
            .fill(palette.separator)
            .frame(width: 1, height: 18)
    }
}

// MARK: - Pen & Stability Settings Popover

struct WhiteboardPenSettingsPopover: View {
    @Bindable var state: WhiteboardState

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    private static let stabilityPresets: [(label: String, value: Double)] = [
        ("Off", 0.0),
        ("Low", 0.25),
        ("Natural", 0.45),
        ("High", 0.80),
        ("Calligraphy", 0.95),
    ]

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
                    stabilizationCard
                    eraserAndCanvasCard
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

    private var stabilizationCard: some View {
        popoverCard(
            title: "GoodNotes-Style Stabilization",
            footer: "Higher stability filters hand tremor and smooths stroke width transitions while preserving sharp corners."
        ) {
            HStack {
                Text("Ink Stability")
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                Text("\(Int((state.stability * 100).rounded()))%")
                    .amgiFont(.captionBold, .monospaced)
                    .foregroundStyle(palette.accent)
            }

            Slider(value: $state.stability, in: 0...1, step: 0.05)
                .tint(palette.accent)

            HStack(spacing: AmgiSpacing.xs) {
                ForEach(Self.stabilityPresets, id: \.label) { preset in
                    let selected = abs(state.stability - preset.value) < 0.06
                    Button {
                        state.stability = preset.value
                    } label: {
                        Text(preset.label)
                            .amgiFont(.micro)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, AmgiSpacing.xs + 1)
                            .background(
                                selected ? palette.accent : palette.background,
                                in: Capsule()
                            )
                            .foregroundStyle(selected ? palette.background : palette.textPrimary)
                    }
                    .buttonStyle(.plain)
                }
            }

            StabilityPreviewStrip(
                stability: state.stability,
                style: state.inkStyle,
                color: state.activeSwatch.swiftUIColor(isDark: colorScheme == .dark),
                baseWidth: state.activeWidth
            )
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

    private var stylusAndStorageCard: some View {
        popoverCard(
            title: "GoodNotes Gestures & Storage",
            footer: "Pause at stroke end to snap lines/shapes. Two-finger tap undoes; three-finger tap redoes."
        ) {
            Toggle("Hold-to-Snap Shapes", isOn: $state.holdToSnapShapes)
                .amgiFont(.body)
                .tint(palette.accent)
            Divider()
            Toggle("Always Show Floating Bubble", isOn: $state.alwaysShowBubble)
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

/// Live preview comparing a raw shaky input wave against the stabilized output
/// so the user immediately sees how the Stability slider shapes the ink.
private struct StabilityPreviewStrip: View {
    let stability: Double
    let style: WhiteboardInkStyle
    let color: Color
    let baseWidth: Double

    @Environment(\.palette) private var palette

    var body: some View {
        Canvas { context, size in
            let midY = size.height * 0.5
            let count = 48
            var stabilizer = WhiteboardStrokeStabilizer(stability: stability)
            var samples: [InkSample] = []
            samples.reserveCapacity(count)

            for i in 0..<count {
                let t = Double(i) / Double(count - 1)
                let x = 10 + t * (Double(size.width) - 20)
                let baseWave = sin(t * Double.pi * 2.2) * (Double(size.height) * 0.24)
                let jitter = sin(Double(i) * 2.7) * 4.2
                let raw = InkSample(
                    x: x,
                    y: Double(midY) + baseWave + jitter,
                    timestamp: Double(i) * (1.0 / 120.0),
                    force: 0.45 + 0.45 * sin(t * Double.pi),
                    altitude: 1.0,
                    azimuth: 0,
                    velocity: 420
                )
                samples.append(stabilizer.process(raw))
            }

            let previewStroke = InkStroke(
                style: style,
                colorId: "adaptive",
                baseWidth: min(baseWidth, 12),
                stability: stability,
                samples: samples,
                canvasSize: size
            )
            let previewAlpha = style.isHighlighter ? 0.35 : 1.0
            let resolvedColor = color.opacity(previewAlpha)
            if style.isHighlighter {
                let cgPath = WhiteboardInkGeometry.buildSmoothCenterlinePath(for: previewStroke, in: size)
                context.stroke(
                    Path(cgPath),
                    with: .color(resolvedColor),
                    style: StrokeStyle(lineWidth: min(baseWidth, 12), lineCap: .round, lineJoin: .round)
                )
            } else {
                let cgPath = WhiteboardInkGeometry.buildRibbonPath(for: previewStroke, in: size)
                context.fill(Path(cgPath), with: .color(resolvedColor))
            }
        }
        .frame(height: 52)
        .background(palette.background, in: RoundedRectangle(cornerRadius: AmgiRadius.small, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AmgiRadius.small, style: .continuous)
                .strokeBorder(palette.separator, lineWidth: 1)
        }
    }
}
