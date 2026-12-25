//
//  WhiteboardSettingsView.swift
//  SettingsFeature
//
//  Created by Amgi Contributors.
//

import AppCore
import Sharing
import SwiftUI
import Theme

struct WhiteboardSettingsView: View {
    @Shared(.appStorage(WhiteboardPreferences.Keys.enabledByDefault))
    private var enabledByDefault: Bool = false

    @Shared(.appStorage(WhiteboardPreferences.Keys.alwaysShowBubble))
    private var alwaysShowBubble: Bool = true

    @Shared(.appStorage(WhiteboardPreferences.Keys.inkStyle))
    private var inkStyleRaw: String = WhiteboardInkStyle.fountain.rawValue

    @Shared(.appStorage(WhiteboardPreferences.Keys.holdToSnapShapes))
    private var holdToSnapShapes: Bool = true

    @Shared(.appStorage(WhiteboardPreferences.Keys.stylusOnly))
    private var stylusOnly: Bool = false

    @Shared(.appStorage(WhiteboardPreferences.Keys.backgroundMode))
    private var backgroundRaw: String = WhiteboardBackgroundMode.transparent.rawValue

    @Shared(.appStorage(WhiteboardPreferences.Keys.persistPerCard))
    private var persistPerCard: Bool = false

    @Shared(.appStorage(ReviewToolbarPreferences.Keys.configJSON))
    private var toolbarConfigRaw: String = ""

    private var alwaysShowBubbleBinding: Binding<Bool> {
        Binding(
            get: { alwaysShowBubble },
            set: { enabled in
                $alwaysShowBubble.withLock { $0 = enabled }
                // Keep a visible entry point when the floating bubble is hidden.
                if !enabled {
                    $toolbarConfigRaw.withLock {
                        $0 = ReviewToolbarPreferences.promotingToBar(.whiteboard, in: $0)
                    }
                }
            }
        )
    }

    var body: some View {
        SettingsPage {
            visibilitySection
            drawingSection
            inputAndStorageSection
        }
        .navigationTitle("Whiteboard & Stylus")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var visibilitySection: some View {
        Group {
            SettingsSectionHeader(title: "Visibility")
            SettingsGroup {
                SettingsToggleRow(
                    title: "Show whiteboard automatically",
                    systemImage: "pencil.tip.crop.circle",
                    tone: .accent,
                    isOn: Binding($enabledByDefault)
                )
                SettingsSeparator()
                SettingsToggleRow(
                    title: "Show floating bubble",
                    systemImage: "bubble.circle",
                    tone: .accent,
                    isOn: alwaysShowBubbleBinding
                )
            }
            SettingsFootnote(
                "Turning off the floating bubble pins the Whiteboard button to the upper bar. You can move or hide it anytime in Upper Bar Tools."
            )
        }
    }

    private var drawingSection: some View {
        Group {
            SettingsSectionHeader(title: "Drawing & Paper")
            SettingsGroup {
                SettingsPickerRow(
                    title: "Default ink style",
                    systemImage: "paintbrush.pointed",
                    tone: .mature,
                    selection: Binding($inkStyleRaw)
                ) {
                    ForEach(WhiteboardInkStyle.penStyles) { style in
                        Text(style.displayName).tag(style.rawValue)
                    }
                }
                SettingsSeparator()
                SettingsPickerRow(
                    title: "Canvas background",
                    systemImage: "square.grid.3x3",
                    tone: .info,
                    selection: Binding($backgroundRaw)
                ) {
                    ForEach(WhiteboardBackgroundMode.allCases) { mode in
                        Text(mode.displayName).tag(mode.rawValue)
                    }
                }
                SettingsSeparator()
                SettingsToggleRow(
                    title: "Hold-to-snap geometric shapes",
                    systemImage: "square.on.circle",
                    tone: .mature,
                    isOn: Binding($holdToSnapShapes)
                )
            }
        }
    }

    private var inputAndStorageSection: some View {
        Group {
            SettingsSectionHeader(title: "Input & Storage")
            SettingsGroup {
                SettingsToggleRow(
                    title: "Apple Pencil only (palm rejection)",
                    systemImage: "applepencil",
                    tone: .link,
                    isOn: Binding($stylusOnly)
                )
                SettingsSeparator()
                SettingsToggleRow(
                    title: "Save annotations per card",
                    systemImage: "tray.and.arrow.down",
                    tone: .review,
                    isOn: Binding($persistPerCard)
                )
            }
            SettingsFootnote(
                "While drawing, two-finger tap undoes and three-finger tap redoes. Reviewer gestures pause automatically until you close or pan the whiteboard."
            )
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        WhiteboardSettingsView()
    }
}
#endif
