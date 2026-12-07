//
//  UserDefaults+AppGroup.swift
//  Theme
//
//  Created by Vladimir Gusev on 28.04.2026.
//

public import Foundation

public extension UserDefaults {
    /// Resolves the App Group identifier dynamically so sideloaded builds
    /// (AltStore/SideStore `ALTAppGroups`, Sideloadly/ESign `embedded.mobileprovision`
    /// entitlement rewriting) share the exact same container as the host app.
    static let amgiResolvedAppGroupIdentifier: String = {
        if let altGroups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String],
           let match = altGroups.first(where: { !$0.isEmpty }) {
            return match
        }
        if let provisioned = extractProvisionedAppGroup(from: Bundle.main.bundleURL) {
            return provisioned
        }
        let parentAppURL = Bundle.main.bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        if parentAppURL.pathExtension == "app",
           let parentProvisioned = extractProvisionedAppGroup(from: parentAppURL) {
            return parentProvisioned
        }
        return "group.com.amgiapp"
    }()

    /// App Group store shared across the iOS app, widget extension, and watch app.
    /// Falls back to `.standard` if the App Group entitlement is missing
    /// (e.g. running unit tests outside the app sandbox).
    nonisolated(unsafe) static let amgiAppGroup: UserDefaults = {
        UserDefaults(suiteName: amgiResolvedAppGroupIdentifier) ?? .standard
    }()
}

private func extractProvisionedAppGroup(from bundleURL: URL) -> String? {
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
