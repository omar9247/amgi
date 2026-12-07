//
//  AppGroup.swift
//  AppCore
//
//  Created by Vladimir Gusev on 20.08.2026.
//

public import Foundation

/// The App Group container shared by the app, the widget extension, and the watch.
/// Dynamically resolves remapped App Groups from sideloading tools (AltStore/SideStore
/// `ALTAppGroups`, Sideloadly/ESign `embedded.mobileprovision` entitlement rewriting)
/// before falling back to `"group.com.amgiapp"`.
public enum AppGroup: Sendable {
    public struct Diagnostics: Sendable, Equatable {
        public let identifier: String
        public let source: String
        public let containerAccessible: Bool
        public let widgetExtensionPresent: Bool
    }

    public static let identifier: String = resolution().id

    /// Shared defaults, falling back to `.standard` when the entitlement is
    /// missing, which is the case in previews and unit tests.
    public static var defaults: UserDefaults {
        UserDefaults(suiteName: identifier) ?? .standard
    }

    public static func diagnostics() -> Diagnostics {
        let resolved = resolution()
        let accessible = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: resolved.id) != nil
        let plugInsURL = Bundle.main.builtInPlugInsURL
        let hasWidgetExt: Bool
        if let plugInsURL,
           let items = try? FileManager.default.contentsOfDirectory(atPath: plugInsURL.path) {
            hasWidgetExt = items.contains { $0.hasSuffix(".appex") }
        } else {
            hasWidgetExt = false
        }
        return Diagnostics(
            identifier: resolved.id,
            source: resolved.source,
            containerAccessible: accessible,
            widgetExtensionPresent: hasWidgetExt
        )
    }

    private static func resolution() -> (id: String, source: String) {
        if let altGroups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String],
           let match = altGroups.first(where: { !$0.isEmpty }) {
            return (match, "ALTAppGroups (AltStore/SideStore)")
        }
        if let provisioned = extractProvisionedAppGroup(from: Bundle.main.bundleURL) {
            return (provisioned, "Signing Profile Entitlement")
        }
        let parentAppURL = Bundle.main.bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        if parentAppURL.pathExtension == "app",
           let parentProvisioned = extractProvisionedAppGroup(from: parentAppURL) {
            return (parentProvisioned, "Host App Signing Profile")
        }
        return ("group.com.amgiapp", "Default")
    }

    private static func extractProvisionedAppGroup(from bundleURL: URL) -> String? {
        let profileURL = bundleURL.appendingPathComponent("embedded.mobileprovision")
        guard let data = try? Data(contentsOf: profileURL),
              let start = data.range(of: Data("<plist".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else {
            return nil
        }
        let plistData = data[start.lowerBound..<end.upperBound]
        guard let plist = try? PropertyListSerialization.propertyList(from: Data(plistData), format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String],
              !groups.isEmpty else {
            return nil
        }
        return groups.first(where: { $0.contains("amgi") }) ?? groups.first
    }
}
