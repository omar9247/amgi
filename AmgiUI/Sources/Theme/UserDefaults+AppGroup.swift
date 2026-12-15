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
    ///
    /// Mirrors `AppGroup.resolution()` in AppCore, which Theme cannot import:
    /// the first candidate this process can actually open wins. Keep in step.
    static let amgiResolvedAppGroupIdentifier: String = {
        let candidates = appGroupCandidates()
        let accessible = candidates.first {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
        }
        return accessible ?? candidates.first ?? "group.com.amgiapp"
    }()

    /// App Group store shared across the iOS app, widget extension, and watch app.
    /// Falls back to `.standard` if the App Group entitlement is missing
    /// (e.g. running unit tests outside the app sandbox).
    nonisolated(unsafe) static let amgiAppGroup: UserDefaults = {
        UserDefaults(suiteName: amgiResolvedAppGroupIdentifier) ?? .standard
    }()
}

private func appGroupCandidates() -> [String] {
    var bundleURLs = [Bundle.main.bundleURL]
    let hostURL = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
    if hostURL.pathExtension == "app" { bundleURLs.append(hostURL) }

    let remapped = bundleURLs.flatMap { url in
        preferringAmgi(Bundle(url: url)?.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? [])
    }
    return remapped + bundleURLs.flatMap(provisionedAppGroups(in:)) + ["group.com.amgiapp"]
}

private func preferringAmgi(_ groups: [String]) -> [String] {
    groups.filter { $0.contains("amgi") } + groups.filter { !$0.isEmpty && !$0.contains("amgi") }
}

private func provisionedAppGroups(in bundleURL: URL) -> [String] {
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
