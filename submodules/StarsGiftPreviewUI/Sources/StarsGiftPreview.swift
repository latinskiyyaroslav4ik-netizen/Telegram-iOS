import UIKit
import SwiftUI

/// Entry point. Returns a self-contained modal; no AccountContext goes in, nothing comes out.
public enum StarsGiftPreview {
    public static func makeController() -> UIViewController {
        let closer = Closer()
        let root = StarsGiftPreviewRootView(store: PreviewStore.shared, onClose: { closer.close() })
        let host = UIHostingController(rootView: root)
        host.modalPresentationStyle = .fullScreen
        closer.controller = host
        return host
    }
}

private final class Closer {
    weak var controller: UIViewController?

    func close() {
        self.controller?.dismiss(animated: true)
    }
}
