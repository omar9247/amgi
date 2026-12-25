//
//  ReviewToolbarSettingsView.swift
//  SettingsFeature
//
//  Created by Amgi Contributors.
//

import AppCore
import Sharing
import SwiftUI
import Theme

struct ReviewToolbarSettingsView: View {
    @Shared(.appStorage(ReviewToolbarPreferences.Keys.configJSON))
    private var configRaw: String = ""

    @Shared(.appStorage(ReviewToolbarPreferences.Keys.showDeckTitle))
    private var showDeckTitle: Bool = true

    @Environment(\.palette) private var palette

    private var config: ReviewToolbarConfig {
        ReviewToolbarPreferences.decode(configRaw)
    }

    var body: some View {
        let current = config
        SettingsPage {
            previewSection(current)
            displaySection(current)
            pinnedSection(current)
            menuSection(current)
            if !current.hiddenTools.isEmpty {
                hiddenSection(current)
            }
            resetSection
        }
        .navigationTitle("Upper Bar Tools")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Sections

    private func previewSection(_ current: ReviewToolbarConfig) -> some View {
        Group {
            SettingsSectionHeader(title: "Preview")
            HStack(spacing: AmgiSpacing.sm) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .frame(width: 28, height: 28)

                if showDeckTitle {
                    Text("Deck Name")
                        .amgiFont(.captionBold)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                }

                Spacer(minLength: AmgiSpacing.xs)

                HStack(spacing: AmgiSpacing.sm) {
                    ForEach(current.barTools) { tool in
                        previewItem(tool)
                    }
                }

                if !current.menuTools.isEmpty {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(palette.accent)
                        .frame(width: 24, height: 28)
                }
            }
            .padding(.horizontal, AmgiSpacing.md)
            .padding(.vertical, AmgiSpacing.sm + 2)
            .background(
                palette.surface,
                in: RoundedRectangle(cornerRadius: AmgiRadius.inset, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: AmgiRadius.inset, style: .continuous)
                    .strokeBorder(palette.separator, lineWidth: 1)
            }
            .padding(.horizontal, AmgiSpacing.lg)

            if current.barTools.count > 4 {
                SettingsFootnote(
                    "More than 4 pinned tools may feel crowded on smaller phones. Consider hiding the deck title or moving extras to the Overflow Menu."
                )
            } else {
                SettingsFootnote(
                    "Pin tools you use often to the top bar, keep others in the ⋯ Overflow Menu, or hide ones you don't need. Close (×) stays pinned on the left."
                )
            }
        }
    }

    @ViewBuilder
    private func previewItem(_ tool: ReviewToolbarTool) -> some View {
        if tool == .positionCounter {
            Text("1/24")
                .amgiFont(.micro, .monospacedDigits)
                .foregroundStyle(palette.textSecondary)
        } else {
            Image(systemName: tool.symbolName)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(tool.isDestructive ? palette.danger : palette.textPrimary)
                .frame(width: 22, height: 28)
        }
    }

    private func displaySection(_ current: ReviewToolbarConfig) -> some View {
        Group {
            SettingsSectionHeader(title: "Display")
            SettingsGroup {
                SettingsToggleRow(
                    title: "Show deck title",
                    systemImage: "textformat",
                    tone: .accent,
                    isOn: Binding($showDeckTitle)
                )
            }
        }
    }

    private func pinnedSection(_ current: ReviewToolbarConfig) -> some View {
        Group {
            SettingsSectionHeader(title: "Top Bar (\(current.barTools.count))")
            SettingsGroup {
                if current.barTools.isEmpty {
                    Text("No tools pinned. Move any tool below to Top Bar.")
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, AmgiSpacing.lg)
                        .padding(.vertical, AmgiSpacing.md)
                } else {
                    ForEach(Array(current.barTools.enumerated()), id: \.element.id) { index, tool in
                        if index > 0 {
                            SettingsSeparator()
                        }
                        toolRow(
                            tool,
                            placement: .bar,
                            canMoveUp: index > 0,
                            canMoveDown: index < current.barTools.count - 1,
                            onMoveUp: { moveBarTool(from: index, direction: -1) },
                            onMoveDown: { moveBarTool(from: index, direction: 1) }
                        )
                    }
                }
            }
        }
    }

    private func menuSection(_ current: ReviewToolbarConfig) -> some View {
        Group {
            SettingsSectionHeader(title: "Overflow Menu (\(current.menuTools.count))")
            SettingsGroup {
                if current.menuTools.isEmpty {
                    Text("Overflow menu is empty, so the ⋯ button stays hidden during review.")
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, AmgiSpacing.lg)
                        .padding(.vertical, AmgiSpacing.md)
                } else {
                    ForEach(Array(current.menuTools.enumerated()), id: \.element.id) { index, tool in
                        if index > 0 {
                            SettingsSeparator()
                        }
                        toolRow(tool, placement: .menu)
                    }
                }
            }
        }
    }

    private func hiddenSection(_ current: ReviewToolbarConfig) -> some View {
        Group {
            SettingsSectionHeader(title: "Hidden (\(current.hiddenTools.count))")
            SettingsGroup {
                ForEach(Array(current.hiddenTools.enumerated()), id: \.element.id) { index, tool in
                    if index > 0 {
                        SettingsSeparator()
                    }
                    toolRow(tool, placement: .hidden)
                }
            }
        }
    }

    private var resetSection: some View {
        Group {
            SettingsSectionHeader(title: "Defaults")
            SettingsGroup {
                SettingsButtonRow(
                    title: "Reset Upper Bar Defaults",
                    systemImage: "arrow.counterclockwise",
                    tone: .danger,
                    isDestructive: true
                ) {
                    withAnimation(AmgiMotion.quick) {
                        $configRaw.withLock { $0 = "" }
                        $showDeckTitle.withLock { $0 = true }
                    }
                }
            }
        }
    }

    // MARK: - Row

    private func toolRow(
        _ tool: ReviewToolbarTool,
        placement: ReviewToolbarPlacement,
        canMoveUp: Bool = false,
        canMoveDown: Bool = false,
        onMoveUp: (() -> Void)? = nil,
        onMoveDown: (() -> Void)? = nil
    ) -> some View {
        HStack(spacing: AmgiSpacing.sm) {
            SettingsIconTile(
                systemImage: tool.symbolName,
                tone: tool.isDestructive ? .danger : tone(for: placement)
            )
            Text(tool.displayName)
                .amgiFont(.body)
                .foregroundStyle(tool.isDestructive ? palette.danger : palette.textPrimary)
                .lineLimit(1)
            Spacer(minLength: AmgiSpacing.xs)

            if let onMoveUp, let onMoveDown {
                HStack(spacing: AmgiSpacing.xs) {
                    Button(action: onMoveUp) {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(canMoveUp ? palette.textSecondary : palette.textTertiary)
                            .frame(width: 28, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canMoveUp)
                    .accessibilityLabel("Move \(tool.displayName) left")

                    Button(action: onMoveDown) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(canMoveDown ? palette.textSecondary : palette.textTertiary)
                            .frame(width: 28, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canMoveDown)
                    .accessibilityLabel("Move \(tool.displayName) right")
                }
            }

            Menu {
                ForEach(ReviewToolbarPlacement.allCases) { target in
                    Button {
                        setPlacement(target, for: tool)
                    } label: {
                        if target == placement {
                            Label(target.displayName, systemImage: "checkmark")
                        } else {
                            Label(target.displayName, systemImage: target.symbolName)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(shortPlacementName(placement))
                        .amgiFont(.captionBold)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(placement == .bar ? palette.accent : palette.textSecondary)
                .padding(.horizontal, AmgiSpacing.sm)
                .padding(.vertical, AmgiSpacing.xs + 2)
                .background(
                    placement == .bar ? palette.accentSoft : palette.background,
                    in: RoundedRectangle(cornerRadius: AmgiRadius.small, style: .continuous)
                )
            }
            .accessibilityLabel("Placement for \(tool.displayName)")
        }
        .padding(.horizontal, AmgiSpacing.lg)
        .padding(.vertical, AmgiSpacing.sm + 2)
        .frame(minHeight: 44)
    }

    private func tone(for placement: ReviewToolbarPlacement) -> SettingsTone {
        switch placement {
        case .bar: .accent
        case .menu: .info
        case .hidden: .neutral
        }
    }

    private func shortPlacementName(_ placement: ReviewToolbarPlacement) -> String {
        switch placement {
        case .bar: "Bar"
        case .menu: "Menu"
        case .hidden: "Hidden"
        }
    }

    // MARK: - Mutations

    private func setPlacement(_ placement: ReviewToolbarPlacement, for tool: ReviewToolbarTool) {
        withAnimation(AmgiMotion.quick) {
            $configRaw.withLock { raw in
                var next = ReviewToolbarPreferences.decode(raw)
                next.setPlacement(placement, for: tool)
                raw = ReviewToolbarPreferences.encode(next)
            }
        }
    }

    private func moveBarTool(from index: Int, direction: Int) {
        withAnimation(AmgiMotion.quick) {
            $configRaw.withLock { raw in
                var next = ReviewToolbarPreferences.decode(raw)
                next.moveBarTool(from: index, direction: direction)
                raw = ReviewToolbarPreferences.encode(next)
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        ReviewToolbarSettingsView()
    }
}
#endif
