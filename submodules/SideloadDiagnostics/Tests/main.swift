// Host regression tests for SideloadCapabilities / profile parsing.
// Built by CI with the module sources in one swiftc invocation (see the workflow's typecheck job):
//   xcrun swiftc -o sideload-tests Sources/*.swift Tests/main.swift && ./sideload-tests
import Foundation

var failures = 0
func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if condition {
        print("ok   \(message)")
    } else {
        failures += 1
        print("FAIL \(message) (line \(line))")
    }
}

let group = "group.ph.telegra.Telegraph"

// App Store / TestFlight: no embedded profile -> everything as built.
do {
    let caps = SideloadCapabilities(entitlements: nil, appGroupName: group)
    check(!caps.isResigned, "no profile is not re-signed")
    check(caps.siri && caps.cloudKit && caps.appGroup && caps.push, "no profile keeps every capability")
}

// Free Apple ID re-sign: what a personal team gets (no Siri, iCloud, app groups, push).
let freeAccount: [String: Any] = [
    "application-identifier": "DZK5JGF66P.ph.telegra.Telegraph.DZK5JGF66P",
    "com.apple.developer.team-identifier": "DZK5JGF66P",
    "get-task-allow": true,
    "keychain-access-groups": ["DZK5JGF66P.ph.telegra.Telegraph.DZK5JGF66P"],
]
do {
    let caps = SideloadCapabilities(entitlements: freeAccount, appGroupName: group)
    check(caps.isResigned, "free account is re-signed")
    check(!caps.siri, "free account: siri unavailable (INPreferences would abort)")
    check(!caps.cloudKit, "free account: cloudkit unavailable (CKContainer would trap)")
    check(!caps.appGroup, "free account: app group unavailable")
    check(!caps.push && !caps.voip, "free account: no push / voip")
    check(caps.keychainGroups == ["DZK5JGF66P.ph.telegra.Telegraph.DZK5JGF66P"], "free account: keychain group read")
    check(caps.reportLines.contains { $0.hasPrefix("capability siri: UNAVAILABLE") }, "report names missing siri")
}

// Paid account with the full capability set.
let paidAccount: [String: Any] = [
    "com.apple.developer.siri": true,
    "com.apple.developer.icloud-container-identifiers": ["iCloud.ph.telegra.Telegraph"],
    "com.apple.developer.icloud-services": ["CloudKit"],
    "com.apple.developer.ubiquity-kvstore-identifier": "TEAM.ph.telegra.Telegraph",
    "com.apple.security.application-groups": [group],
    "aps-environment": "production",
    "com.apple.developer.pushkit.unrestricted-voip": true,
    "com.apple.developer.associated-domains": ["applinks:telegram.me"],
    "com.apple.developer.applesignin": ["Default"],
    "com.apple.developer.in-app-payments": ["merchant.ph.telegra.Telegraph"],
    "com.apple.developer.usernotifications.communication": true,
]
do {
    let caps = SideloadCapabilities(entitlements: paidAccount, appGroupName: group)
    check(caps.siri && caps.cloudKit && caps.ubiquityKVStore && caps.appGroup, "paid: siri, cloudkit, kvstore, app group")
    check(caps.push && caps.voip && caps.associatedDomains && caps.appleSignIn && caps.applePay && caps.communicationNotifications, "paid: push, voip, domains, sign-in, pay, communication")
    check(!caps.reportLines.contains { $0.contains("UNAVAILABLE") }, "paid: nothing reported unavailable")
}

// Edge shapes: siri as NSNumber, empty container list, other app group, wildcard group.
do {
    var e = paidAccount
    e["com.apple.developer.siri"] = NSNumber(value: false)
    e["com.apple.developer.icloud-container-identifiers"] = [String]()
    e["com.apple.security.application-groups"] = ["group.other"]
    let caps = SideloadCapabilities(entitlements: e, appGroupName: group)
    check(!caps.siri, "siri false as NSNumber")
    check(!caps.cloudKit, "empty icloud container list -> cloudkit unavailable")
    check(!caps.appGroup, "a different app group does not count")
    e["com.apple.security.application-groups"] = ["group.*"]
    check(SideloadCapabilities(entitlements: e, appGroupName: group).appGroup, "wildcard app group counts")
}

// Profile parsing: plist embedded in CMS bytes.
do {
    let plist: [String: Any] = ["Name": "Test", "TeamIdentifier": ["DZK5JGF66P"], "Entitlements": freeAccount]
    let xml = try! PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    var blob = Data([0x30, 0x80, 0x06, 0x09, 0x2a, 0x86])
    blob.append(xml)
    blob.append(Data([0x00, 0x00, 0xa0, 0x82]))
    let parsed = SideloadDiagnostics.parseProfile(blob)
    check(parsed?["Name"] as? String == "Test", "profile plist extracted from CMS wrapper")
    let caps = SideloadCapabilities(entitlements: parsed?["Entitlements"] as? [String: Any], appGroupName: group)
    check(caps.isResigned && !caps.siri, "parsed profile drives capabilities")
    check(SideloadDiagnostics.parseProfile(Data("garbage".utf8)) == nil, "non-profile data -> nil")
}

print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
