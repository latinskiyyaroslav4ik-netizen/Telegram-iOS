import Foundation
import Combine
import SwiftUI

/// Single source of truth for the sandbox. Main-thread only.
/// Persists to <container>/Library/Application Support/DevPreview/ — outside the
/// app-group container where Postbox and account data live, excluded from backup.
/// All rules live in SandboxEngine (value-type, host-tested); this class only applies them,
/// saves, and publishes.
public final class PreviewStore: ObservableObject {
    public static let shared = PreviewStore()

    @Published public private(set) var state: PreviewState {
        didSet { self.persist() }
    }
    @Published public private(set) var lastPersistError: String?

    let fileURL: URL

    init(fileURL: URL = PreviewStore.defaultURL()) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL), let decoded = try? SandboxCodec.decode(data) {
            self.state = decoded
        } else {
            self.state = .seed()
        }
    }

    static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base
            .appendingPathComponent("DevPreview", isDirectory: true)
            .appendingPathComponent("stars-gift-preview.json")
    }

    // MARK: - Operations

    /// Runs one engine operation atomically: on error nothing is saved and the error is returned.
    @discardableResult
    func perform<T>(_ body: (inout PreviewState) throws -> T) -> Result<T, PreviewError> {
        dispatchPrecondition(condition: .onQueue(.main))
        var s = self.state
        do {
            let value = try body(&s)
            self.state = s
            return .success(value)
        } catch let error as PreviewError {
            return .failure(error)
        } catch {
            return .failure(.importFailed(error.localizedDescription))
        }
    }

    /// Error text for a failed operation, nil on success.
    func run<T>(_ body: (inout PreviewState) throws -> T) -> String? {
        switch self.perform(body) {
        case .success:
            return nil
        case let .failure(error):
            return error.localizedDescription
        }
    }

    func resetAll() {
        self.state = .seed(config: self.state.config)
    }

    // MARK: - Import / export

    func exportData() throws -> Data {
        return try SandboxCodec.encode(self.state)
    }

    func exportFileURL() throws -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("stars-gifts-sandbox-\(formatter.string(from: Date())).json")
        try self.exportData().write(to: url, options: .atomic)
        return url
    }

    /// Replaces the whole sandbox with an exported file. Invalid data changes nothing.
    func importData(_ data: Data) -> String? {
        do {
            self.state = try SandboxCodec.decode(data)
            return nil
        } catch let error as PreviewError {
            return error.localizedDescription
        } catch {
            return error.localizedDescription
        }
    }

    /// Adds catalog items from an exported file (or any JSON with a `catalog` array),
    /// keeping everything else.
    func importCatalog(_ data: Data) -> String? {
        do {
            let other = try SandboxCodec.decode(data)
            let existing = Set(self.state.catalog.map(\.id))
            let added = other.catalog.filter { !existing.contains($0.id) }.map { item -> SyntheticGift in
                var item = item
                item.soldCount = 0
                item.ownerId = nil
                return item
            }
            guard !added.isEmpty else { return "No new catalog items in that file" }
            var s = self.state
            s.catalog.append(contentsOf: added)
            self.state = s
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - Bindings

    enum GiftList {
        case catalog
        case inventory

        var keyPath: WritableKeyPath<PreviewState, [SyntheticGift]> {
            switch self {
            case .catalog: return \.catalog
            case .inventory: return \.inventory
            }
        }
    }

    func giftBinding(_ id: UUID, in list: GiftList) -> Binding<SyntheticGift> {
        let kp = list.keyPath
        let fallback = self.state[keyPath: kp].first { $0.id == id } ?? .placeholder
        return Binding(
            get: { [weak self] in self?.state[keyPath: kp].first { $0.id == id } ?? fallback },
            set: { [weak self] value in
                self?.perform { s in
                    guard let i = s[keyPath: kp].firstIndex(where: { $0.id == id }) else { return }
                    s[keyPath: kp][i] = value
                }
            }
        )
    }

    func poolBinding(_ id: UUID) -> Binding<GiftAttribute> {
        let fallback = self.state.pools.first { $0.id == id } ?? GiftAttribute(kind: .model, name: "Removed", rarityPermille: 0)
        return Binding(
            get: { [weak self] in self?.state.pools.first { $0.id == id } ?? fallback },
            set: { [weak self] value in
                self?.perform { s in
                    guard let i = s.pools.firstIndex(where: { $0.id == id }) else { return }
                    s.pools[i] = value
                }
            }
        )
    }

    var configBinding: Binding<SandboxConfig> {
        return Binding(
            get: { [weak self] in self?.state.config ?? SandboxConfig() },
            set: { [weak self] value in
                self?.perform { s in
                    var value = value
                    value.conversionPercent = min(max(0, value.conversionPercent), 100)
                    value.marketFeePercent = min(max(0, value.marketFeePercent), 100)
                    value.startingBalance = min(max(0, value.startingBalance), value.maxBalance)
                    s.config = value
                }
            }
        )
    }

    // MARK: - Persistence

    private func persist() {
        do {
            let dir = self.fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try SandboxCodec.encode(self.state).write(to: self.fileURL, options: .atomic)
            var url = self.fileURL
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
            if self.lastPersistError != nil { self.lastPersistError = nil }
        } catch {
            self.lastPersistError = error.localizedDescription
        }
    }
}
