import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Presents the system file picker straight from UIKit. SwiftUI's `.fileImporter` returned nothing
/// on the test device (no completion call at all); this version reports every step to the event log.
@MainActor
final class DocumentPickerCoordinator: NSObject, UIDocumentPickerDelegate {
    /// The delegate is weak inside UIKit, so the coordinator is kept alive here while the picker is open.
    static var current: DocumentPickerCoordinator?

    private let onPick: @MainActor ([URL]) -> Void
    private let onCancel: @MainActor () -> Void

    init(onPick: @escaping @MainActor ([URL]) -> Void, onCancel: @escaping @MainActor () -> Void) {
        self.onPick = onPick
        self.onCancel = onCancel
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        DocumentPickerCoordinator.current = nil
        onPick(urls)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        DocumentPickerCoordinator.current = nil
        onCancel()
    }
}

enum DocumentPicker {
    /// `asCopy: true` hands back private copies, so no security-scoped access is needed afterwards.
    @MainActor
    static func present(types: [UTType], asCopy: Bool, multiple: Bool,
                        onPick: @escaping @MainActor ([URL]) -> Void,
                        onCancel: @escaping @MainActor () -> Void = {}) -> Bool {
        guard let presenter = topViewController() else { return false }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: asCopy)
        picker.allowsMultipleSelection = multiple
        let coordinator = DocumentPickerCoordinator(onPick: onPick, onCancel: onCancel)
        DocumentPickerCoordinator.current = coordinator
        picker.delegate = coordinator
        presenter.present(picker, animated: true)
        return true
    }

    @MainActor
    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController ?? scene?.windows.first?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
