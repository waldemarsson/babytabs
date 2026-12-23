import CloudKit
import OSLog
import SwiftUI
import UIKit

/// Apple's share sheet for a household's `CKShare`: invite caregivers, change or remove them, and
/// stop sharing. Private invites with read-write access only.
struct CloudSharingView: UIViewControllerRepresentable {
    let share: CKShare
    let container: CKContainer
    let title: String

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: share, container: container)
        controller.availablePermissions = [.allowPrivate, .allowReadWrite]
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UICloudSharingController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(title: title) }

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        let title: String
        private static let log = Logger(subsystem: "com.narvallabs.babytabs", category: "CloudSharing")

        init(title: String) { self.title = title }

        func itemTitle(for csc: UICloudSharingController) -> String? { title }

        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: any Error) {
            Self.log.error("Saving share failed: \(CloudSyncManager.diagnostics(for: error), privacy: .public)")
        }
    }
}
