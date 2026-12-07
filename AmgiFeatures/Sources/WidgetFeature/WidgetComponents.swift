//
//  WidgetComponents.swift
//  WidgetFeature
//
//  Created by Vladimir Gusev on 06.09.2026.
//

import SwiftUI
import Theme
import AppCore

struct StreakLabel: View {
    @Environment(\.palette) private var palette
    let days: Int
    var compact: Bool = false

    var body: some View {
        if days > 0 {
            HStack(spacing: AmgiSpacing.xs) {
                Image(systemName: "flame.fill")
                    .amgiFont(size: 12, weight: .bold, relativeTo: .footnote)
                    .accessibilityHidden(true)
                Text(compact ? "\(days)" : "\(days) day streak")
                    .amgiFont(.captionBold, .monospacedDigits)
            }
            .foregroundStyle(palette.warning)
            .lineLimit(1)
            .accessibilityElement(children: .combine)
        }
    }
}

struct DueHero: View {
    @Environment(\.palette) private var palette
    let totalDue: Int
    var axis: Axis = .vertical
    var size: CGFloat = 52

    var body: some View {
        let layout = axis == .vertical
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: AmgiSpacing.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: AmgiSpacing.sm))

        layout {
            Text("\(totalDue)")
                .amgiFont(size: size, weight: .semibold, tracking: -1.2, relativeTo: .largeTitle)
                .monospacedDigit()
                .foregroundStyle(palette.textPrimary)
                .minimumScaleFactor(0.55)
                .lineLimit(1)
            Text("cards due")
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

struct TodayProgressRing: View {
    @Environment(\.palette) private var palette
    let fraction: Double
    var diameter: CGFloat = 48
    var lineWidth: CGFloat = 5.5

    private var clamped: CGFloat { CGFloat(min(max(fraction, 0), 1)) }

    var body: some View {
        ZStack {
            Circle()
                .stroke(palette.separator, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: clamped > 0 ? max(0.04, clamped) : 0)
                .stroke(palette.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(Int((Double(clamped) * 100).rounded()))%")
                .amgiFont(size: diameter * 0.25, weight: .semibold, tracking: -0.2, relativeTo: .caption2)
                .monospacedDigit()
                .foregroundStyle(palette.textPrimary)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Today's progress \(Int((Double(clamped) * 100).rounded())) percent")
    }
}

struct MasteryPill: View {
    @Environment(\.palette) private var palette
    let snapshot: WidgetSnapshot

    var body: some View {
        if snapshot.hasMasteryData {
            HStack(spacing: AmgiSpacing.xs) {
                Circle()
                    .fill(palette.cardStateMature)
                    .frame(width: 6, height: 6)
                Text("Mastery \(Int((snapshot.masteryFraction * 100).rounded()))%")
                    .amgiFont(.micro, .monospacedDigits)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
        }
    }
}

struct LinearProgressBar: View {
    @Environment(\.palette) private var palette
    let fraction: Double
    var tint: Color? = nil
    var height: CGFloat = 6

    private var clamped: CGFloat { CGFloat(min(max(fraction, 0), 1)) }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.separator)
                Capsule()
                    .fill(tint ?? palette.accent)
                    .frame(width: clamped > 0 ? max(height, geo.size.width * clamped) : 0)
            }
        }
        .frame(height: height)
    }
}

struct CountLegendRow: View {
    @Environment(\.palette) private var palette
    let color: Color
    let label: String
    let count: Int

    var body: some View {
        HStack(spacing: AmgiSpacing.sm) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("\(count)")
                .amgiFont(.captionBold, .monospacedDigits)
                .foregroundStyle(palette.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
struct WidgetPreviewFrame<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    let width: CGFloat
    let height: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        let palette = ThemeRegistry.shared.palette(id: .minimal, scheme: colorScheme)
        content()
            .frame(width: width, height: height)
            .background(
                palette.surface,
                in: .rect(cornerRadius: AmgiRadius.card, style: .continuous)
            )
            .padding(AmgiSpacing.xl)
            .background(palette.background)
            .environment(\.palette, palette)
    }
}
#endif
