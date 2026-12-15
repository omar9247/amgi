//
//  WidgetDiagnosticsView.swift
//  SettingsFeature
//
//  Created by Amgi Contributors.
//

import AppCore
import AppShared
import Foundation
import SwiftUI
import Theme

struct WidgetDiagnosticsView: View {
    @Environment(\.palette) private var palette

    @State private var diagnostics = AppGroup.diagnostics()
    @State private var snapshots: [WidgetSnapshot] = WidgetSnapshotStore.allSnapshots()
    @State private var isSyncing = false

    private var allCardsSnapshot: WidgetSnapshot? {
        snapshots.first(where: { $0.deckId == 0 })
    }

    private var moduleCount: Int {
        snapshots.filter { $0.deckId != 0 }.count
    }

    var body: some View {
        SettingsPage {
            extensionHealthSection
            snapshotSummarySection
            actionsSection
        }
        .navigationTitle("Widgets & Sideload")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { reload() }
    }

    private var extensionHealthSection: some View {
        Group {
            SettingsSectionHeader(title: "Sideload & App Group Status")
            SettingsGroup {
                SettingsValueRow(
                    title: "Widget Extension",
                    value: diagnostics.widgetExtensionPresent ? "Installed" : "Not Found",
                    systemImage: "square.grid.2x2",
                    tone: diagnostics.widgetExtensionPresent ? .mature : .danger,
                    isMuted: !diagnostics.widgetExtensionPresent
                )
                SettingsSeparator()
                SettingsValueRow(
                    title: "Shared Container",
                    value: diagnostics.containerAccessible ? "Connected" : "Unavailable",
                    systemImage: "externaldrive.connected.to.line.below",
                    tone: diagnostics.containerAccessible ? .info : .danger,
                    isMuted: !diagnostics.containerAccessible
                )
                SettingsSeparator()
                SettingsValueRow(
                    title: "Resolved App Group",
                    value: diagnostics.identifier,
                    systemImage: "key",
                    tone: .accent,
                    truncation: .middle
                )
                SettingsSeparator()
                SettingsValueRow(
                    title: "Resolution Source",
                    value: diagnostics.source,
                    systemImage: "doc.text.magnifyingglass",
                    tone: .neutral
                )
            }
            SettingsFootnote(
                diagnostics.widgetExtensionPresent && diagnostics.containerAccessible
                    ? "Your widget extension and shared App Group container are active. Long-press the Home Screen or Lock Screen to add Amgi widgets."
                    : "Widgets can't see your decks in this install. Sign the IPA again, keep its app extension (.appex), and make sure your signing tool or certificate allows App Groups."
            )
        }
    }

    private var snapshotSummarySection: some View {
        Group {
            SettingsSectionHeader(title: "Synced Widget Data")
            SettingsGroup {
                SettingsValueRow(
                    title: "Available Modules",
                    value: "\(moduleCount)",
                    systemImage: "rectangle.stack",
                    tone: .learning
                )
                if let all = allCardsSnapshot {
                    SettingsSeparator()
                    SettingsValueRow(
                        title: "All Cards Due Today",
                        value: "\(all.totalDue)",
                        systemImage: "tray.full",
                        tone: .review
                    )
                    SettingsSeparator()
                    SettingsValueRow(
                        title: "Reviewed Today",
                        value: "\(all.reviewedToday)",
                        systemImage: "checkmark.circle",
                        tone: .mature
                    )
                    if all.hasMasteryData {
                        SettingsSeparator()
                        SettingsValueRow(
                            title: "Collection Mastery",
                            value: "\(Int((all.masteryFraction * 100).rounded()))%",
                            systemImage: "chart.pie",
                            tone: .accent
                        )
                    }
                    SettingsSeparator()
                    SettingsValueRow(
                        title: "Last Synced",
                        value: all.snapshotDate.formatted(date: .omitted, time: .shortened),
                        systemImage: "clock",
                        tone: .neutral
                    )
                }
            }
        }
    }

    private var actionsSection: some View {
        Group {
            SettingsSectionHeader(title: "Actions")
            SettingsGroup {
                SettingsButtonRow(
                    title: "Sync Widget Data Now",
                    systemImage: "arrow.triangle.2.circlepath",
                    tone: .accent,
                    isBusy: isSyncing
                ) {
                    Task {
                        isSyncing = true
                        await writeWidgetSnapshot()
                        reload()
                        isSyncing = false
                    }
                }
                .disabled(isSyncing)
            }
        }
    }

    private func reload() {
        diagnostics = AppGroup.diagnostics()
        snapshots = WidgetSnapshotStore.allSnapshots()
    }
}
