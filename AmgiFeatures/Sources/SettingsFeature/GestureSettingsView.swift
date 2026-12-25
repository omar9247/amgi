//
//  GestureSettingsView.swift
//  SettingsFeature
//
//  Created by Amgi Contributors.
//

import AppCore
import Sharing
import SwiftUI
import Theme

struct GestureSettingsView: View {
    @Shared(.appStorage(GesturePreferences.Keys.enabled))
    private var gesturesEnabled: Bool = false

    @Shared(.appStorage(GesturePreferences.Keys.hapticsEnabled))
    private var hapticsEnabled: Bool = true

    @Shared(.appStorage(GesturePreferences.Keys.preferScrollOverVerticalSwipes))
    private var preferScrollOverVerticalSwipes: Bool = true

    @Shared(.appStorage(GesturePreferences.Keys.bindingsJSON))
    private var bindingsRaw: String = ""

    @Environment(\.palette) private var palette

    private var decodedBindings: [ReviewGestureTrigger: ReviewShortcutAction] {
        GesturePreferences.decodeBindings(bindingsRaw)
    }

    var body: some View {
        SettingsPage {
            optionsSection
            tapZonesSection
            swipesSection
            specialGesturesSection
            resetSection
        }
        .navigationTitle("Gestures")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Sections

    private var optionsSection: some View {
        Group {
            SettingsSectionHeader(title: "Gesture Controls")
            SettingsGroup {
                SettingsToggleRow(
                    title: "Enable gesture shortcuts",
                    systemImage: "hand.draw",
                    tone: .accent,
                    isOn: Binding($gesturesEnabled)
                )
                SettingsSeparator()
                SettingsToggleRow(
                    title: "Haptic feedback",
                    systemImage: "iphone.radiowaves.left.and.right",
                    tone: .review,
                    isOn: Binding($hapticsEnabled)
                )
                SettingsSeparator()
                SettingsToggleRow(
                    title: "Prefer scrolling over vertical swipes",
                    systemImage: "arrow.up.and.down",
                    tone: .info,
                    isOn: Binding($preferScrollOverVerticalSwipes)
                )
            }
            SettingsFootnote(
                "When enabled, Swipe Up and Swipe Down fire once a card reaches its bottom or top edge so long cards still scroll normally."
            )
        }
    }

    private var tapZonesSection: some View {
        let bindings = decodedBindings
        let columns = Array(repeating: GridItem(.flexible(), spacing: AmgiSpacing.xs), count: 3)

        return Group {
            SettingsSectionHeader(title: "Tap Zones (3×3 Grid)")
            VStack(spacing: AmgiSpacing.xs) {
                LazyVGrid(columns: columns, spacing: AmgiSpacing.xs) {
                    ForEach(ReviewGestureTrigger.tapZones) { zone in
                        tapZoneTile(zone: zone, action: bindings[zone] ?? .none)
                    }
                }
            }
            .padding(AmgiSpacing.sm)
            .background(
                palette.surface,
                in: RoundedRectangle(cornerRadius: AmgiRadius.card, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: AmgiRadius.card, style: .continuous)
                    .strokeBorder(palette.separator, lineWidth: 1)
            }
            .padding(.horizontal, AmgiSpacing.lg)
            .opacity(gesturesEnabled ? 1 : 0.6)

            SettingsFootnote(
                "Tap any zone to assign an action. Bound single-tap zones take priority over tap-to-lookup inside that area of the card."
            )
        }
    }

    private func tapZoneTile(zone: ReviewGestureTrigger, action: ReviewShortcutAction) -> some View {
        let isAssigned = action != .none
        return Menu {
            ForEach(ReviewShortcutAction.allCases) { candidate in
                Button {
                    setAction(candidate, for: zone)
                } label: {
                    if candidate == action {
                        Label(candidate.displayName, systemImage: "checkmark")
                    } else {
                        Label(candidate.displayName, systemImage: candidate.symbolName)
                    }
                }
            }
        } label: {
            VStack(spacing: AmgiSpacing.xs) {
                Text(zone.shortName)
                    .amgiFont(.micro)
                    .foregroundStyle(isAssigned ? palette.accent : palette.textTertiary)
                    .lineLimit(1)
                Image(systemName: isAssigned ? action.symbolName : "plus")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isAssigned ? palette.accent : palette.textTertiary)
                    .frame(height: 20)
                Text(action.shortName)
                    .amgiFont(.captionBold)
                    .foregroundStyle(isAssigned ? palette.textPrimary : palette.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, minHeight: 74)
            .padding(.horizontal, AmgiSpacing.xs)
            .padding(.vertical, AmgiSpacing.sm)
            .background(
                isAssigned ? palette.accentSoft : palette.background,
                in: RoundedRectangle(cornerRadius: AmgiRadius.control, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: AmgiRadius.control, style: .continuous)
                    .strokeBorder(isAssigned ? palette.accent : palette.separator, lineWidth: isAssigned ? 1.5 : 1)
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel("\(zone.displayName) tap zone, \(action.displayName)")
    }

    private var swipesSection: some View {
        Group {
            SettingsSectionHeader(title: "Swipes")
            SettingsGroup {
                triggerRows(ReviewGestureTrigger.swipes, tone: .mature)
            }
            .opacity(gesturesEnabled ? 1 : 0.6)
        }
    }

    private var specialGesturesSection: some View {
        Group {
            SettingsSectionHeader(title: "Multi-Touch & Special")
            SettingsGroup {
                triggerRows(ReviewGestureTrigger.special, tone: .link)
            }
            .opacity(gesturesEnabled ? 1 : 0.6)
            SettingsFootnote(
                "Leaving Long Press disabled keeps native text selection working. While drawing on the whiteboard, reviewer gestures pause automatically."
            )
        }
    }

    private func triggerRows(_ triggers: [ReviewGestureTrigger], tone: SettingsTone) -> some View {
        ForEach(Array(triggers.enumerated()), id: \.element.id) { index, trigger in
            if index > 0 {
                SettingsSeparator()
            }
            SettingsPickerRow(
                title: trigger.displayName,
                systemImage: trigger.symbolName,
                tone: tone,
                selection: actionBinding(for: trigger)
            ) {
                ForEach(ReviewShortcutAction.allCases) { action in
                    Text(action.displayName).tag(action)
                }
            }
        }
    }

    private var resetSection: some View {
        Group {
            SettingsSectionHeader(title: "Defaults")
            SettingsGroup {
                SettingsButtonRow(
                    title: "Reset Gesture Defaults",
                    systemImage: "arrow.counterclockwise",
                    tone: .danger,
                    isDestructive: true
                ) {
                    withAnimation(AmgiMotion.quick) {
                        $bindingsRaw.withLock { $0 = "" }
                        $hapticsEnabled.withLock { $0 = true }
                        $preferScrollOverVerticalSwipes.withLock { $0 = true }
                    }
                }
            }
        }
    }

    // MARK: - Bindings

    private func actionBinding(for trigger: ReviewGestureTrigger) -> Binding<ReviewShortcutAction> {
        Binding(
            get: { GesturePreferences.action(for: trigger, in: bindingsRaw) },
            set: { newValue in setAction(newValue, for: trigger) }
        )
    }

    private func setAction(_ action: ReviewShortcutAction, for trigger: ReviewGestureTrigger) {
        $bindingsRaw.withLock {
            $0 = GesturePreferences.setting(action, for: trigger, in: $0)
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        GestureSettingsView()
    }
}
#endif
