import SwiftUI
import UIKit

/// Share extension entry point: saves the shared HTML file or text into the App Group
/// inbox; the app imports it on its next launch or activation (docs/13 §6).
final class ShareViewController: UIViewController {
  private let model = ShareModel()

  override func viewDidLoad() {
    super.viewDidLoad()

    let root = ShareView(
      model: model,
      onDone: { [weak self] in
        self?.extensionContext?.completeRequest(returningItems: nil)
      }
    )
    let host = UIHostingController(rootView: root)
    addChild(host)
    host.view.frame = view.bounds
    host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.addSubview(host.view)
    host.didMove(toParent: self)

    let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
    Task { await model.start(with: items) }
  }
}
