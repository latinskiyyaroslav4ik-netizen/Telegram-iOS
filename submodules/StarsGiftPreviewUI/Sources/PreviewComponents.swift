import UIKit
import SwiftUI
import PhotosUI

// MARK: - Sandbox identification

struct PreviewBanner: View {
    var body: some View {
        Text("SYNTHETIC PREVIEW · LOCAL DATA ONLY")
            .font(.caption2.weight(.heavy))
            .tracking(1)
            .foregroundColor(.black)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.orange))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct SandboxBadge: View {
    var text = "SANDBOX"

    var body: some View {
        Text(self.text)
            .font(.caption2.weight(.heavy))
            .tracking(0.8)
            .foregroundColor(.black)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.orange))
    }
}

// MARK: - Stars

struct StarsLabel: View {
    let value: Int64
    var font: Font = .body

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "star.fill")
                .foregroundColor(.yellow)
            Text(self.value.formatted())
                .monospacedDigit()
        }
        .font(self.font)
    }
}

struct StarsField: View {
    let title: String
    @Binding var value: Int64

    var body: some View {
        HStack {
            Text(self.title)
            Spacer()
            Image(systemName: "star.fill")
                .foregroundColor(.yellow)
                .font(.caption)
            TextField("0", value: self.$value, format: IntegerFormatStyle<Int64>())
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 140)
        }
    }
}

// MARK: - Images

/// User-supplied pictures (gift images, model layers, avatars), stored next to the sandbox file.
final class SandboxImages {
    static let shared = SandboxImages()

    let directory: URL
    private let cache = NSCache<NSString, UIImage>()

    init() {
        self.directory = PreviewStore.defaultURL().deletingLastPathComponent().appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
    }

    /// Downscales to at most 512 px, keeps transparency (PNG) and returns the stored file name.
    func save(_ data: Data) -> String? {
        guard let image = UIImage(data: data) else { return nil }
        let maxSide: CGFloat = 512
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let png = resized.pngData() else { return nil }
        let name = UUID().uuidString + ".png"
        do {
            try png.write(to: self.directory.appendingPathComponent(name), options: .atomic)
        } catch {
            return nil
        }
        self.cache.setObject(resized, forKey: name as NSString)
        return name
    }

    /// Writes an already-encoded image under a given name (collection imports).
    @discardableResult
    func store(_ data: Data, named name: String) -> Bool {
        let safe = (name as NSString).lastPathComponent
        guard !safe.isEmpty, UIImage(data: data) != nil else { return false }
        return (try? data.write(to: self.directory.appendingPathComponent(safe), options: .atomic)) != nil
    }

    func data(named name: String) -> Data? {
        return try? Data(contentsOf: self.directory.appendingPathComponent((name as NSString).lastPathComponent))
    }

    func image(named name: String?) -> UIImage? {
        guard let name = name, !name.isEmpty else { return nil }
        if let cached = self.cache.object(forKey: name as NSString) {
            return cached
        }
        guard let data = self.data(named: name), let image = UIImage(data: data) else { return nil }
        self.cache.setObject(image, forKey: name as NSString)
        return image
    }
}

/// Photo library picker (PHPicker: no photo permission prompt). Returns raw image data.
struct ImagePicker: UIViewControllerRepresentable {
    let onPicked: (Data?) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        let controller = PHPickerViewController(configuration: configuration)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: PHPickerViewController, context: Context) {
    }

    func makeCoordinator() -> Coordinator {
        return Coordinator(onPicked: self.onPicked)
    }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onPicked: (Data?) -> Void

        init(onPicked: @escaping (Data?) -> Void) {
            self.onPicked = onPicked
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else {
                self.onPicked(nil)
                return
            }
            provider.loadObject(ofClass: UIImage.self) { object, _ in
                let data = (object as? UIImage)?.pngData()
                DispatchQueue.main.async {
                    self.onPicked(data)
                }
            }
        }
    }
}

/// "Choose image" button that stores the picked picture and returns its file name.
struct ImagePickerButton: View {
    let title: String
    @Binding var fileName: String?
    @State var showPicker = false

    var body: some View {
        HStack {
            if let image = SandboxImages.shared.image(named: self.fileName) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            Button(self.fileName == nil ? self.title : "Replace image") { self.showPicker = true }
            Spacer()
            if self.fileName != nil {
                Button("Remove", role: .destructive) { self.fileName = nil }
                    .buttonStyle(.borderless)
            }
        }
        .sheet(isPresented: self.$showPicker) {
            ImagePicker { data in
                if let data = data, let name = SandboxImages.shared.save(data) {
                    self.fileName = name
                }
            }
        }
    }
}

// MARK: - Gift card (layered)

private func wrapHue(_ h: Double) -> Double {
    let r = h.truncatingRemainder(dividingBy: 1)
    return r < 0 ? r + 1 : r
}

/// Collectible card in layers: backdrop gradient → symbol pattern → model (custom image or
/// SF Symbol) → title / serial → SANDBOX ribbon. `interactive` adds drag-to-tilt with a sheen.
struct GiftCardView: View {
    let gift: SyntheticGift
    var size: CGFloat = 160
    var interactive = false

    @State private var tilt: CGSize = .zero

    private var modelImage: UIImage? {
        return SandboxImages.shared.image(named: self.gift.attribute(.model)?.imageFile)
            ?? SandboxImages.shared.image(named: self.gift.imageFile)
    }

    var body: some View {
        let hue = wrapHue(self.gift.displayHue)
        let showsText = self.size >= 100
        let collectible = self.gift.isUpgraded
        let modelTint = self.gift.attribute(.model).map { wrapHue(Double(stableHash($0.name) % 100) / 100) }
        ZStack {
            RoundedRectangle(cornerRadius: self.size * 0.16, style: .continuous)
                .fill(
                    RadialGradient(
                        colors: [
                            Color(hue: hue, saturation: collectible ? 0.45 : 0.35, brightness: 0.98),
                            Color(hue: hue, saturation: collectible ? 0.9 : 0.7, brightness: collectible ? 0.38 : 0.55),
                        ],
                        center: UnitPoint(x: 0.5, y: 0.42),
                        startRadius: 0,
                        endRadius: self.size * 0.78
                    )
                )
            if collectible, let pattern = self.gift.attribute(.pattern) {
                SymbolPattern(seed: pattern.name, symbol: pattern.symbolName)
                    .opacity(0.28)
            }
            VStack(spacing: self.size * 0.03) {
                Group {
                    if let image = self.modelImage {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(width: self.size * (showsText ? 0.5 : 0.66), height: self.size * (showsText ? 0.5 : 0.66))
                    } else {
                        Image(systemName: self.gift.symbol)
                            .font(.system(size: self.size * (showsText ? 0.32 : 0.44), weight: .semibold))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [.white, modelTint.map { Color(hue: $0, saturation: 0.35, brightness: 1) } ?? .white],
                                    startPoint: .top, endPoint: .bottom
                                )
                            )
                    }
                }
                .shadow(color: .black.opacity(0.3), radius: self.size * 0.05, y: self.size * 0.02)
                if showsText {
                    Text(self.gift.title)
                        .font(.system(size: self.size * 0.09, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if let serial = self.gift.serialNumber, collectible {
                        Text(self.gift.totalIssued > 0 ? "#\(serial) of \(self.gift.totalIssued.formatted())" : "#\(serial)")
                            .font(.system(size: self.size * 0.065, weight: .semibold).monospacedDigit())
                            .foregroundColor(.white.opacity(0.85))
                    }
                }
            }
            .padding(self.size * 0.08)
            if self.interactive {
                LinearGradient(
                    colors: [.white.opacity(0), .white.opacity(0.28), .white.opacity(0)],
                    startPoint: UnitPoint(x: 0.2 + self.tilt.width / 400, y: 0),
                    endPoint: UnitPoint(x: 0.8 + self.tilt.width / 400, y: 1)
                )
                .blendMode(.plusLighter)
                .allowsHitTesting(false)
            }
            if self.size >= 90 {
                VStack {
                    HStack {
                        Spacer()
                        Text("SANDBOX")
                            .font(.system(size: max(7, self.size * 0.05), weight: .heavy))
                            .foregroundColor(.black)
                            .padding(.horizontal, self.size * 0.03)
                            .padding(.vertical, self.size * 0.012)
                            .background(Capsule().fill(Color.orange))
                            .padding(self.size * 0.05)
                    }
                    Spacer()
                }
                .allowsHitTesting(false)
            }
        }
        .frame(width: self.size, height: self.size)
        .clipShape(RoundedRectangle(cornerRadius: self.size * 0.16, style: .continuous))
        .rotation3DEffect(.degrees(Double(-self.tilt.height) / 8), axis: (x: 1, y: 0, z: 0))
        .rotation3DEffect(.degrees(Double(self.tilt.width) / 8), axis: (x: 0, y: 1, z: 0))
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    self.tilt = CGSize(width: max(-120, min(120, value.translation.width)), height: max(-120, min(120, value.translation.height)))
                }
                .onEnded { _ in
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) { self.tilt = .zero }
                },
            including: self.interactive ? .all : .subviews
        )
    }
}

/// Symbol layer: rings of the pattern's SF Symbol (or dots) at stable, seed-derived angles.
struct SymbolPattern: View {
    let seed: String
    let symbol: String?

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let h = stableHash(self.seed)
            let perRing = 6 + Int(h % 4)
            let phase = Double(h % 100) / 100.0
            let base = Double(min(size.width, size.height))
            ZStack {
                ForEach(1 ..< 3, id: \.self) { ring in
                    let radius = base * (0.2 + 0.15 * Double(ring))
                    let count = perRing * ring
                    ForEach(0 ..< count, id: \.self) { i in
                        let a = Double(i) / Double(count) * 2 * .pi + phase
                        let item = base * (0.05 + 0.012 * Double(ring))
                        Group {
                            if let symbol = self.symbol, !symbol.isEmpty {
                                Image(systemName: symbol)
                                    .font(.system(size: item, weight: .bold))
                            } else {
                                Circle().frame(width: item * 0.6, height: item * 0.6)
                            }
                        }
                        .foregroundColor(.white)
                        .position(x: Double(size.width) / 2 + radius * cos(a), y: Double(size.height) / 2 + radius * sin(a))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Rows and chips

struct AttributeChip: View {
    let attribute: GiftAttribute

    var body: some View {
        HStack(spacing: 4) {
            Text(self.attribute.kind.title)
                .foregroundColor(.secondary)
            Text(self.attribute.name)
                .fontWeight(.semibold)
            Text(self.attribute.rarityLabel)
                .foregroundColor(.secondary)
                .monospacedDigit()
        }
        .font(.caption)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.secondary.opacity(0.15)))
    }
}

struct GiftRow: View {
    let gift: SyntheticGift

    private var subtitle: String {
        if self.gift.isUpgraded {
            let names = self.gift.attributes.map(\.name).joined(separator: " · ")
            return "#\(self.gift.serialNumber ?? 0) · \(names)"
        }
        if self.gift.ownerId == nil {
            let supply = self.gift.isLimited
                ? (self.gift.remainingSupply == 0 ? "sold out" : "\(self.gift.remainingSupply.formatted()) of \(self.gift.totalIssued.formatted()) left")
                : "unlimited"
            return "\(supply) · upgrade \(self.gift.upgradeCostStars.formatted())"
        }
        return "regular · upgrade \(self.gift.upgradeCostStars.formatted())"
    }

    var body: some View {
        HStack(spacing: 12) {
            GiftCardView(gift: self.gift, size: 52)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(self.gift.title)
                        .font(.body.weight(.semibold))
                    if self.gift.isPinned {
                        Image(systemName: "pin.fill").font(.caption).foregroundColor(.orange)
                    }
                    if self.gift.isHidden {
                        Image(systemName: "eye.slash").font(.caption).foregroundColor(.secondary)
                    }
                }
                Text(self.subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            StarsLabel(value: self.gift.priceStars, font: .callout)
        }
        .padding(.vertical, 2)
    }
}

/// Grid tile: card plus a caption line (price for catalog, serial for collectibles).
struct GiftTile: View {
    let gift: SyntheticGift
    var size: CGFloat = 104
    var caption: String?

    var body: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .topLeading) {
                GiftCardView(gift: self.gift, size: self.size)
                    .opacity(self.gift.isHidden ? 0.45 : 1)
                if self.gift.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white)
                        .padding(5)
                        .background(Circle().fill(Color.black.opacity(0.35)))
                        .padding(6)
                }
            }
            if let caption = self.caption {
                Text(caption).font(.caption2).foregroundColor(.secondary).lineLimit(1)
            } else if self.gift.isUpgraded {
                Text("#\(self.gift.serialNumber ?? 0)").font(.caption2.monospacedDigit()).foregroundColor(.secondary)
            } else {
                HStack(spacing: 2) {
                    Image(systemName: "star.fill").foregroundColor(.yellow)
                    Text(self.gift.priceStars.formatted()).monospacedDigit()
                }
                .font(.caption2.weight(.semibold))
            }
        }
    }
}

struct AttributeEditorRow: View {
    @Binding var attribute: GiftAttribute

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(self.attribute.kind.title)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Text(self.attribute.rarityLabel)
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.secondary)
            }
            TextField("Name", text: self.$attribute.name)
            Stepper("Rarity: \(self.attribute.rarityPermille)‰", value: self.$attribute.rarityPermille, in: 0 ... 1000, step: 5)
            switch self.attribute.kind {
            case .backdrop:
                HStack {
                    Circle()
                        .fill(Color(hue: self.attribute.hue, saturation: 0.7, brightness: 0.85))
                        .frame(width: 18, height: 18)
                    Slider(value: self.$attribute.hue, in: 0 ... 1)
                }
            case .pattern:
                TextField("SF Symbol for the pattern (e.g. star.fill)", text: Binding(
                    get: { self.attribute.symbolName ?? "" },
                    set: { self.attribute.symbolName = $0.isEmpty ? nil : $0 }
                ))
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
            case .model:
                ImagePickerButton(title: "Model image…", fileName: self.$attribute.imageFile)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Avatars

struct SandboxAvatar: View {
    let user: SandboxUser
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            if let image = SandboxImages.shared.image(named: self.user.avatarFile) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                LinearGradient(
                    colors: [Color(hue: self.user.hue, saturation: 0.55, brightness: 0.95), Color(hue: self.user.hue, saturation: 0.8, brightness: 0.6)],
                    startPoint: .top, endPoint: .bottom
                )
                Text(self.user.initials)
                    .font(.system(size: self.size * 0.38, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
            }
        }
        .frame(width: self.size, height: self.size)
        .clipShape(Circle())
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "hammer.circle.fill")
                .font(.system(size: self.size * 0.32))
                .foregroundColor(.orange)
                .background(Circle().fill(Color(.systemBackground)))
        }
    }
}

/// Horizontal, tappable strip of sandbox contacts.
struct ContactStrip: View {
    let users: [SandboxUser]
    @Binding var selection: UUID?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(self.users) { user in
                    Button {
                        self.selection = user.id
                    } label: {
                        VStack(spacing: 4) {
                            SandboxAvatar(user: user, size: 52)
                                .overlay(
                                    Circle().strokeBorder(self.selection == user.id ? Color.accentColor : Color.clear, lineWidth: 3)
                                )
                            Text(user.name).font(.caption2).lineLimit(1).frame(width: 64)
                                .foregroundColor(self.selection == user.id ? .accentColor : .primary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 2)
        }
    }
}
