import Foundation
import Security

/// Startup trace for builds re-signed outside Telegram's own provisioning (Sideloadly, AltStore,
/// free Apple IDs). Writes to the app's own Documents directory, which needs no entitlement and
/// is visible through the Files app and Finder / iTunes File Sharing (UIFileSharingEnabled).
///
/// Every line is flushed to disk as it is written, so a launch that hangs or is killed by the
/// watchdog still leaves the last step it reached.
public final class SideloadDiagnostics {
    public static let shared = SideloadDiagnostics()

    public static let fileName = "startup-diagnostics.txt"
    public static let previousFileName = "startup-diagnostics.prev.txt"

    private let queue = DispatchQueue(label: "SideloadDiagnostics")
    private var handle: FileHandle?
    private var startTime = CFAbsoluteTimeGetCurrent()
    private var started = false

    private init() {
    }

    private static var documentsDirectory: URL? {
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    }

    /// Rotates the previous launch's trace and starts a new one. Safe to call more than once.
    public func beginLaunch() {
        self.queue.sync {
            if self.started {
                return
            }
            self.started = true
            self.startTime = CFAbsoluteTimeGetCurrent()
            guard let documents = SideloadDiagnostics.documentsDirectory else {
                return
            }
            let fileManager = FileManager.default
            try? fileManager.createDirectory(at: documents, withIntermediateDirectories: true)
            let current = documents.appendingPathComponent(SideloadDiagnostics.fileName)
            let previous = documents.appendingPathComponent(SideloadDiagnostics.previousFileName)
            if fileManager.fileExists(atPath: current.path) {
                try? fileManager.removeItem(at: previous)
                try? fileManager.moveItem(at: current, to: previous)
            }
            fileManager.createFile(atPath: current.path, contents: nil)
            self.handle = try? FileHandle(forWritingTo: current)
        }
        let info = Bundle.main.infoDictionary ?? [:]
        self.log("launch begin")
        self.log("bundle id: \(Bundle.main.bundleIdentifier ?? "nil")")
        self.log("version: \(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))")
        self.log("system: \(ProcessInfo.processInfo.operatingSystemVersionString)")
    }

    public func log(_ message: String) {
        let elapsed = CFAbsoluteTimeGetCurrent() - self.startTime
        let line = String(format: "[+%8.3fs] ", elapsed) + message + "\n"
        NSLog("[SideloadDiagnostics] %@", message)
        self.queue.sync {
            guard let handle = self.handle, let data = line.data(using: .utf8) else {
                return
            }
            handle.seekToEndOfFile()
            handle.write(data)
            handle.synchronizeFile()
        }
    }

    /// Logs what the running binary is actually signed with, from the embedded profile the
    /// re-signing tool installed. This is where a missing app group or keychain group shows up.
    public func logSigningEnvironment(appGroupName: String) {
        self.log("expected app group: \(appGroupName)")
        guard let profile = SideloadDiagnostics.embeddedProfile() else {
            self.log("embedded.mobileprovision: not found or unreadable")
            return
        }
        let entitlements = profile["Entitlements"] as? [String: Any] ?? [:]
        let teams = (profile["TeamIdentifier"] as? [String])?.joined(separator: ",") ?? "?"
        self.log("profile: name=\(profile["Name"] as? String ?? "?") team=\(teams) expires=\(profile["ExpirationDate"].map { "\($0)" } ?? "?")")
        self.log("entitlement application-identifier: \(entitlements["application-identifier"] as? String ?? "missing")")
        let groups = entitlements["com.apple.security.application-groups"] as? [String] ?? []
        self.log("entitlement application-groups: \(groups.isEmpty ? "none" : groups.joined(separator: ", "))")
        self.log("expected group in profile: \(groups.contains(appGroupName) ? "yes" : "NO")")
        let keychainGroups = entitlements["keychain-access-groups"] as? [String] ?? []
        self.log("entitlement keychain-access-groups: \(keychainGroups.isEmpty ? "none" : keychainGroups.joined(separator: ", "))")
        self.log("entitlement aps-environment: \(entitlements["aps-environment"] as? String ?? "none")")
        let containers = entitlements["com.apple.developer.icloud-container-identifiers"] as? [String] ?? []
        self.log("entitlement icloud-container-identifiers: \(containers.isEmpty ? "none" : containers.joined(separator: ", "))")
        self.log("entitlement icloud-services: \(entitlements["com.apple.developer.icloud-services"].map { "\($0)" } ?? "none")")
    }

    /// Whether CloudKit may be touched at all. `CKContainer.default()` traps (EXC_BREAKPOINT inside
    /// CloudKit) when the signed app has no iCloud container entitlement, which is the case after
    /// re-signing with a free Apple ID: personal teams cannot provision iCloud.
    ///
    /// The signed entitlements are only readable through the embedded profile. No profile means an
    /// App Store / TestFlight install, whose entitlements Apple issued: keep the build's setting.
    public static func isCloudKitEntitled() -> Bool {
        return SideloadCapabilities.current(appGroupName: "").cloudKit
    }

    public func logCapabilities(_ capabilities: SideloadCapabilities) {
        for line in capabilities.reportLines {
            self.log(line)
        }
    }

    public func logKeychainProbe() {
        let service = "SideloadDiagnostics.probe"
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "probe",
            kSecReturnAttributes as String: true,
        ]
        var result: CFTypeRef?
        var status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = Data([1])
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            status = SecItemAdd(add as CFDictionary, &result)
        }
        let group = (result as? [String: Any])?[kSecAttrAccessGroup as String] as? String
        self.log("keychain probe: status=\(status) default access group=\(group ?? "nil")")
    }

    /// Private replacement for the shared app-group container, inside the app's own sandbox.
    /// Only used when the group container is unavailable, which happens when the re-signing
    /// account could not provision `group.<bundle id>`. Extensions cannot see it, which is fine
    /// for builds that ship without them.
    public static func fallbackContainer() -> URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let url = support.appendingPathComponent("SideloadGroupContainer", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutableUrl = url
            try? mutableUrl.setResourceValues(values)
            return url
        } catch {
            SideloadDiagnostics.shared.log("fallback container creation failed: \(error)")
            return nil
        }
    }

    static func embeddedProfile() -> [String: Any]? {
        guard let path = Bundle.main.path(forResource: "embedded", ofType: "mobileprovision"),
              let data = FileManager.default.contents(atPath: path) else {
            return nil
        }
        return SideloadDiagnostics.parseProfile(data)
    }

    /// Extracts the plist from a CMS-signed .mobileprovision without verifying the signature
    /// (the OS already did, at install).
    static func parseProfile(_ data: Data) -> [String: Any]? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound ..< data.endIndex) else {
            return nil
        }
        let plistData = data.subdata(in: start.lowerBound ..< end.upperBound)
        return (try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil)) as? [String: Any]
    }
}
