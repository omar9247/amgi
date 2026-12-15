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

    private static let defaultIdentifier = "group.com.amgiapp"

    /// The first candidate this process can actually open. What a signing tool
    /// writes into the bundle and what it finally signs with don't always
    /// agree, so the container is the only trustworthy answer, and the app and
    /// the widget must both land on the same one.
    private static func resolution() -> (id: String, source: String) {
        let all = candidates()
        let accessible = all.first { candidate in
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: candidate.id) != nil
        }
        return accessible ?? all.first ?? (id: defaultIdentifier, source: "Default")
    }

    private static func candidates() -> [(id: String, source: String)] {
        var bundles = [(url: Bundle.main.bundleURL, name: "Signing Profile Entitlement")]
        // Inside the widget extension: Amgi.app/PlugIns/AmgiWidget.appex
        let hostURL = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        if hostURL.pathExtension == "app" {
            bundles.append((url: hostURL, name: "Host App Signing Profile"))
        }

        var result: [(id: String, source: String)] = []
        for bundle in bundles {
            let groups = Bundle(url: bundle.url)?.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
            result += preferringAmgi(groups).map { (id: $0, source: "ALTAppGroups (AltStore/SideStore)") }
        }
        for bundle in bundles {
            result += provisionedAppGroups(in: bundle.url).map { (id: $0, source: bundle.name) }
        }
        result.append((id: defaultIdentifier, source: "Default"))
        return result
    }

    private static func preferringAmgi(_ groups: [String]) -> [String] {
        groups.filter { $0.contains("amgi") } + groups.filter { !$0.isEmpty && !$0.contains("amgi") }
    }

    private static func provisionedAppGroups(in bundleURL: URL) -> [String] {
        let profileURL = bundleURL.appendingPathComponent("embedded.mobileprovision")
        guard let data = try? Data(contentsOf: profileURL),
              let start = data.range(of: Data("<plist".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else {
            return []
        }
        let plistData = data[start.lowerBound..<end.upperBound]
        guard let plist = try? PropertyListSerialization.propertyList(from: Data(plistData), format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String] else {
            return []
        }
        return preferringAmgi(groups)
    }
}
