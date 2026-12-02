import Foundation

/// Optional OS capabilities the main app is built to use, resolved against what the running
/// binary was actually signed with.
///
/// A build re-signed with a free Apple ID (Sideloadly, AltStore) loses every entitlement a
/// personal team cannot provision. Most APIs then fail softly (an error or a callback), but some
/// throw or trap inside the system framework instead, which kills the process:
///
/// - `INPreferences.siriAuthorizationStatus()` / `requestSiriAuthorization` raise an
///   Objective-C exception without `com.apple.developer.siri`.
/// - `CKContainer.default()` traps without an iCloud container identifier.
///
/// The signed entitlements are only readable through the embedded provisioning profile. No
/// profile means an App Store / TestFlight install, whose entitlements Apple issued from the
/// build's own list: every capability is then reported as available and behaviour is unchanged.
public struct SideloadCapabilities: Equatable {
    public enum Key {
        public static let siri = "com.apple.developer.siri"
        public static let iCloudContainers = "com.apple.developer.icloud-container-identifiers"
        public static let iCloudServices = "com.apple.developer.icloud-services"
        public static let ubiquityKVStore = "com.apple.developer.ubiquity-kvstore-identifier"
        public static let appGroups = "com.apple.security.application-groups"
        public static let apsEnvironment = "aps-environment"
        public static let voip = "com.apple.developer.pushkit.unrestricted-voip"
        public static let associatedDomains = "com.apple.developer.associated-domains"
        public static let appleSignIn = "com.apple.developer.applesignin"
        public static let inAppPayments = "com.apple.developer.in-app-payments"
        public static let communicationNotifications = "com.apple.developer.usernotifications.communication"
        public static let keychainGroups = "keychain-access-groups"
    }

    /// False when there is no embedded profile (App Store / TestFlight install).
    public let isResigned: Bool
    public let siri: Bool
    public let cloudKit: Bool
    public let ubiquityKVStore: Bool
    public let appGroup: Bool
    public let push: Bool
    public let voip: Bool
    public let associatedDomains: Bool
    public let appleSignIn: Bool
    public let applePay: Bool
    public let communicationNotifications: Bool
    public let keychainGroups: [String]

    /// - Parameters:
    ///   - entitlements: the `Entitlements` dictionary of the embedded profile, or nil when the
    ///     app carries no embedded profile.
    ///   - appGroupName: the group the app expects (`group.<base bundle id>`).
    public init(entitlements: [String: Any]?, appGroupName: String) {
        guard let entitlements = entitlements else {
            self.isResigned = false
            self.siri = true
            self.cloudKit = true
            self.ubiquityKVStore = true
            self.appGroup = true
            self.push = true
            self.voip = true
            self.associatedDomains = true
            self.appleSignIn = true
            self.applePay = true
            self.communicationNotifications = true
            self.keychainGroups = []
            return
        }
        func flag(_ key: String) -> Bool {
            switch entitlements[key] {
            case let value as Bool:
                return value
            case let value as NSNumber:
                return value.boolValue
            default:
                return false
            }
        }
        func list(_ key: String) -> [String] {
            switch entitlements[key] {
            case let value as [String]:
                return value
            case let value as String:
                return value.isEmpty ? [] : [value]
            default:
                return []
            }
        }
        self.isResigned = true
        self.siri = flag(Key.siri)
        self.cloudKit = !list(Key.iCloudContainers).isEmpty
        self.ubiquityKVStore = !list(Key.ubiquityKVStore).isEmpty
        let groups = list(Key.appGroups)
        self.appGroup = groups.contains(appGroupName) || groups.contains("group.*")
        self.push = !list(Key.apsEnvironment).isEmpty
        self.voip = flag(Key.voip)
        self.associatedDomains = !list(Key.associatedDomains).isEmpty
        self.appleSignIn = !list(Key.appleSignIn).isEmpty
        self.applePay = !list(Key.inAppPayments).isEmpty
        self.communicationNotifications = flag(Key.communicationNotifications)
        self.keychainGroups = list(Key.keychainGroups)
    }

    /// Resolved from this process's embedded profile.
    public static func current(appGroupName: String) -> SideloadCapabilities {
        let profile = SideloadDiagnostics.embeddedProfile()
        let entitlements = profile.map { $0["Entitlements"] as? [String: Any] ?? [:] }
        return SideloadCapabilities(entitlements: entitlements, appGroupName: appGroupName)
    }

    /// One line per capability, with what the app does without it.
    public var reportLines: [String] {
        if !self.isResigned {
            return ["capabilities: no embedded profile (App Store/TestFlight install), all as built"]
        }
        func row(_ name: String, _ available: Bool, _ without: String) -> String {
            return available ? "capability \(name): available" : "capability \(name): UNAVAILABLE -> \(without)"
        }
        return [
            row("siri", self.siri, "Siri authorization APIs not called, reported as denied"),
            row("cloudkit", self.cloudKit, "CloudKit emergency datacenter lookup skipped"),
            row("icloud-kvstore", self.ubiquityKVStore, "sign-in tokens not synced via iCloud (store reads empty, no crash)"),
            row("app-group", self.appGroup, "private fallback container if the group container is nil"),
            row("push", self.push, "remote notification registration fails with an error, no pushes"),
            row("voip-push", self.voip, "no VoIP pushes"),
            row("associated-domains", self.associatedDomains, "t.me universal links open in the browser"),
            row("sign-in-with-apple", self.appleSignIn, "Apple sign-in request fails with an error"),
            row("apple-pay", self.applePay, "Apple Pay unavailable in payments"),
            row("communication-notifications", self.communicationNotifications, "plain notification style"),
            "capability keychain-access-groups: \(self.keychainGroups.isEmpty ? "default only" : self.keychainGroups.joined(separator: ", "))",
        ]
    }
}
