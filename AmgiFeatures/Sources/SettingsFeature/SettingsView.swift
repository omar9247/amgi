//
//  SettingsView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 28.04.2026.
//

package import SwiftUI
import AmgiCardWeb
package import AppCore
import AppShared
import BrowseFeature
import Foundation
import ReviewCore
import ReviewFeature
import Sharing
import TemplatesFeature
import Theme

/// Organized Settings hub grouped by workflow:
/// General, Study & Controls, Cards & Templates, Reader & Widgets,
/// Data & Maintenance, and About.
package struct SettingsView: View {
    private let onSwitchProfile: (AmgiAccount) async -> Void

    /// - Parameter onSwitchProfile: profile switching closes/reopens the
    ///   collection, cancels sync and flips the keychain anchor — composition-
    ///   root work that lives in `RootFeature/ProfileSwitching.swift`. Same
    ///   shape as `DeckListView.onSwitchProfile`.
    package init(onSwitchProfile: @escaping (AmgiAccount) async -> Void) {
        self.onSwitchProfile = onSwitchProfile
    }

    @Environment(\.palette) private var palette
    @Environment(\.dictionarySettings) private var dictionarySettings

    @Shared(.appStorage(GesturePreferences.Keys.enabled))
    private var gesturesEnabled: Bool = false

    @Shared(.appStorage(ReviewToolbarPreferences.Keys.configJSON))
    private var toolbarConfigRaw: String = ""

    @Shared(.appStorage(WhiteboardPreferences.Keys.enabledByDefault))
    private var whiteboardAutoOpen: Bool = false

    @Shared(.appStorage(WhiteboardPreferences.Keys.alwaysShowBubble))
    private var whiteboardBubble: Bool = true

    @Shared(.syncMode)
    private var syncMode

    @Shared(.appStorage(ReviewPreferences.Keys.cardRenderEngine))
    private var cardRenderEngineRaw: String = CardRenderEngine.auto.rawValue

    package var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                generalSection
                studyAndControlsSection
                cardsAndTemplatesSection
                readerAndWidgetsSection
                maintenanceSection
                aboutSection
                footer
            }
            .padding(.bottom, AmgiSpacing.xl)
        }
        .background(palette.background)
        .navigationTitle("Settings")
    }

    // MARK: - Sections

    private var generalSection: some View {
        Group {
            SettingsSectionHeader(title: "General")
            SettingsGroup {
                SettingsRowLink(
                    title: "Theme & Appearance",
                    systemImage: "paintpalette",
                    tone: .mature,
                    detail: themeName
                ) {
                    AppearanceSettingsView(manager: .shared)
                }
                SettingsSeparator()
                SettingsRowLink(
                    title: "Profiles",
                    systemImage: "person.crop.circle",
                    tone: .accent,
                    detail: AccountStore.shared.current.displayName
                ) {
                    AccountsSettingsView(onSwitchProfile: onSwitchProfile)
                }
                SettingsSeparator()
                SettingsRowLink(
                    title: "Sync Server",
                    systemImage: "arrow.triangle.2.circlepath",
                    tone: .info,
                    detail: syncModeLabel
                ) {
                    SyncSettingsView()
                }
            }
        }
    }

    private var studyAndControlsSection: some View {
        Group {
            SettingsSectionHeader(title: "Study & Controls")
            SettingsGroup {
                SettingsRowLink(
                    title: "Review",
                    systemImage: "timer",
                    tone: .review
                ) {
                    ReviewSettingsView()
                }
                SettingsSeparator()
                SettingsRowLink(
                    title: "Whiteboard & Stylus",
                    systemImage: "pencil.tip.crop.circle",
                    tone: .accent,
                    detail: whiteboardSummary
                ) {
                    WhiteboardSettingsView()
                }
                SettingsSeparator()
                SettingsRowLink(
                    title: "Gestures",
                    systemImage: "hand.draw",
                    tone: .mature,
                    detail: gesturesEnabled ? "On" : "Off"
                ) {
                    GestureSettingsView()
                }
                SettingsSeparator()
                SettingsRowLink(
                    title: "Upper Bar Tools",
                    systemImage: "menubar.rectangle",
                    tone: .learning,
                    detail: "\(ReviewToolbarPreferences.pinnedCount(in: toolbarConfigRaw)) pinned"
                ) {
                    ReviewToolbarSettingsView()
                }
                SettingsSeparator()
                SettingsRowLink(
                    title: "Keyboard & Controller",
                    systemImage: "gamecontroller",
                    tone: .info,
                    detail: GameControllerManager.shared.isConnected ? "Connected" : nil
                ) {
                    ShortcutsSettingsView()
                }
            }
        }
    }

    private var cardsAndTemplatesSection: some View {
        Group {
            SettingsSectionHeader(title: "Cards & Templates")
            SettingsGroup {
                SettingsRowLink(
                    title: "Card Rendering",
                    systemImage: "textformat",
                    tone: .accent,
                    detail: cardRenderEngineName
                ) {
                    CardRenderingSettingsView()
                }
                SettingsSeparator()
                SettingsRowLink(
                    title: "Manage Templates",
                    systemImage: "doc.text",
                    tone: .learning
                ) {
                    DeckTemplateListView()
                }
                SettingsSeparator()
                SettingsRowLink(
                    title: "Manage Tags",
                    systemImage: "tag",
                    tone: .neutral
                ) {
                    TagsView()
                }
                SettingsSeparator()
                SettingsRowLink(
                    title: "Code Editor",
                    systemImage: "chevron.left.forwardslash.chevron.right",
                    tone: .link
                ) {
                    CodeEditorSettingsView()
                }
            }
        }
    }

    private var readerAndWidgetsSection: some View {
        Group {
            SettingsSectionHeader(title: "Reader & Widgets")
            SettingsGroup {
                #if canImport(UIKit)
                SettingsRowLink(
                    title: "Reader Display",
                    systemImage: "book",
                    tone: .learning
                ) {
                    ReaderSettingsView()
                }
                SettingsSeparator()
                #endif
                if let dictionarySettings {
                    SettingsRowLink(
                        title: "Dictionaries",
                        systemImage: "character.book.closed",
                        tone: .danger
                    ) {
                        dictionarySettings.settings()
                    }
                    SettingsSeparator()
                }
                SettingsRowLink(
                    title: "Word Spotlight",
                    systemImage: "sparkles",
                    tone: .accent
                ) {
                    WordSpotlightSettingsView()
                }
                .accessibilityIdentifier("settings.wordSpotlight")
                SettingsSeparator()
                SettingsRowLink(
                    title: "Widgets & Sideload",
                    systemImage: "square.grid.2x2",
                    tone: .info
                ) {
                    WidgetDiagnosticsView()
                }
            }
        }
    }

    private var maintenanceSection: some View {
        Group {
            SettingsSectionHeader(title: "Data & Maintenance")
            SettingsGroup {
                SettingsRowLink(
                    title: "Backups",
                    systemImage: "clock.arrow.circlepath",
                    tone: .mature
                ) {
                    BackupView(username: AccountStore.shared.current.displayName)
                }
                SettingsSeparator()
                SettingsRowLink(
                    title: "Database",
                    systemImage: "internaldrive",
                    tone: .info
                ) {
                    MaintenanceView()
                }
                SettingsSeparator()
                SettingsRowLink(
                    title: "Media Check",
                    systemImage: "photo",
                    tone: .learning
                ) {
                    MediaCheckResultView()
                }
                SettingsSeparator()
                SettingsRowLink(
                    title: "Empty Cards",
                    systemImage: "square.dashed",
                    tone: .danger
                ) {
                    EmptyCardsView()
                }
            }
        }
    }

    private var aboutSection: some View {
        Group {
            SettingsSectionHeader(title: "About")
            SettingsGroup {
                SettingsRowLink(
                    title: "About Amgi",
                    systemImage: "info.circle",
                    tone: .accent,
                    detail: appVersion
                ) {
                    AboutView()
                }
            }
        }
    }

    private var footer: some View {
        Text("Amgi · v\(appVersion) · Built with care")
            .amgiFont(.micro)
            .foregroundStyle(palette.textTertiary)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 20)
            .padding(.bottom, AmgiSpacing.sm)
    }

    // MARK: - Trailing values

    private var themeName: String {
        let id = ThemeManager.shared.themeID.rawValue
        return ThemeRegistry.shared.allThemes()
            .first { $0.id == id }?
            .displayName ?? "—"
    }

    private var syncModeLabel: String {
        switch syncMode {
        case .local: return "Local"
        case .custom: return "Enabled"
        }
    }

    private var whiteboardSummary: String {
        if whiteboardAutoOpen { return "Auto" }
        return whiteboardBubble ? "Bubble" : "Manual"
    }

    private var cardRenderEngineName: String {
        (CardRenderEngine(rawValue: cardRenderEngineRaw) ?? .auto).displayName
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }
}

#if DEBUG

#Preview {
    NavigationStack {
        SettingsView(onSwitchProfile: { _ in })
    }
}
#endif
