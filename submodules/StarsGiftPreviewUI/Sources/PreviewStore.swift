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

    /// Saves a picked picture into the sandbox image folder.
    func saveImage(_ data: Data) -> String? {
        return SandboxImages.shared.save(data)
    }

    // MARK: - Import / export

    private func embeddedImages(_ names: Set<String>) -> [String: String] {
        var images: [String: String] = [:]
        for name in names {
            if let data = SandboxImages.shared.data(named: name) {
                images[name] = data.base64EncodedString()
            }
        }
        return images
    }

    private func restoreImages(_ images: [String: String]) {
        for (name, base64) in images {
            if let data = Data(base64Encoded: base64) {
                SandboxImages.shared.store(data, named: name)
            }
        }
    }

    private func writeTemporary(_ data: Data, prefix: String) throws -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(prefix)-\(formatter.string(from: Date())).json")
        try data.write(to: url, options: .atomic)
        return url
    }

    func exportData() throws -> Data {
        let export = SandboxExport(state: self.state, images: self.embeddedImages(self.state.referencedImageFiles))
        return try SandboxCodec.encoder.encode(export)
    }

    /// Full sandbox (balances, gifts, users, market, chats, history) with its images.
    func exportFileURL() throws -> URL {
        return try self.writeTemporary(self.exportData(), prefix: "stars-gifts-sandbox")
    }

    /// Catalog + attribute options with their images, for sharing a gift collection.
    func exportCollectionURL(name: String) throws -> URL {
        var collection = self.state.collection(named: name)
        var names = Set<String>()
        for gift in collection.gifts {
            if let file = gift.imageFile { names.insert(file) }
        }
        for attribute in collection.attributes ?? [] {
            if let file = attribute.imageFile { names.insert(file) }
        }
        collection.images = self.embeddedImages(names)
        return try self.writeTemporary(try SandboxCodec.encoder.encode(collection), prefix: "gift-collection")
    }

    /// Full sandbox file: replaces everything. A gift collection file is added to the catalog instead.
    func importData(_ data: Data) -> String? {
        do {
            switch try SandboxCodec.decodeAny(data) {
            case let .sandbox(state, images):
                self.restoreImages(images)
                self.state = state
                return nil
            case let .collection(collection):
                return self.applyCollection(collection)
            }
        } catch let error as PreviewError {
            return error.localizedDescription
        } catch {
            return error.localizedDescription
        }
    }

    /// Adds gifts from a collection file — or from a full sandbox export's catalog — keeping everything else.
    func importCatalog(_ data: Data) -> String? {
        do {
            switch try SandboxCodec.decodeAny(data) {
            case let .collection(collection):
                return self.applyCollection(collection)
            case let .sandbox(other, images):
                self.restoreImages(images)
                return self.applyCollection(other.collection(named: "Imported"))
            }
        } catch {
            return error.localizedDescription
        }
    }

    private func applyCollection(_ collection: GiftCollection) -> String? {
        self.restoreImages(collection.images ?? [:])
        let (gifts, attributes) = (try? self.perform { $0.importCollection(collection) }.get()) ?? (0, 0)
        if gifts == 0 && attributes == 0 {
            return "Nothing new in “\(collection.name)”"
        }
        return "Imported “\(collection.name)”: \(gifts) gift(s), \(attributes) attribute option(s)"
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
