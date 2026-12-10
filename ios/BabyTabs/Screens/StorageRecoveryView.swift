import SwiftUI

/// Shown when the on-disk store can't be opened (SWF-64).
struct StorageRecoveryView: View {
    let failure: StorageOpenError
    let retryCount: Int
    let onRetry: () -> Void

    var body: some View {
        Text(verbatim: failure.diagnosticCode)
    }
}
