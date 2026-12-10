import SwiftUI

/// Shown instead of the app when the on-disk store can't be opened (SWF-64). The store file is left
/// as it is: the only action is to try opening it again.
struct StorageRecoveryView: View {
    let failure: StorageOpenError
    let retryCount: Int
    let onRetry: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .font(.title)
                    .foregroundStyle(Theme.Colors.warning)
                    .frame(width: 64, height: 64)
                    .background(Theme.Colors.warningBg, in: .circle)
                    .accessibilityHidden(true)
                Text("Couldn’t open local storage")
                    .font(Theme.Fonts.screenTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("storageRecoveryTitle")
                Text("BabyTabs couldn’t open the data stored on this iPhone. Nothing was deleted.")
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .accessibilityIdentifier("storageRecoveryBody")
                Text(hint)
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .accessibilityIdentifier("storageRecoveryHint")
                VStack(alignment: .leading, spacing: 6) {
                    Text("Error details")
                        .font(Theme.Fonts.secondary)
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Text(verbatim: failure.diagnosticCode)
                        .font(Theme.Fonts.caption.monospaced())
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("storageRecoveryErrorCode")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.field))
                if retryCount > 0 {
                    Text("Still couldn’t open local storage.")
                        .font(Theme.Fonts.secondary)
                        .foregroundStyle(Theme.Colors.danger)
                        .accessibilityIdentifier("storageRecoveryRetryFailed")
                }
            }
            .padding(.horizontal, Theme.Spacing.screenHorizontal)
            .padding(.top, 48)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Colors.bg)
        .safeAreaInset(edge: .bottom) {
            BottomAction {
                Button("Try again", action: onRetry)
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("storageRecoveryRetryButton")
            }
        }
    }

    private var hint: LocalizedStringKey {
        switch failure.category {
        case .diskFull:
            "Your iPhone appears to be out of storage space. Free up space in Settings, then try again."
        case .fileProtection:
            "Local storage is currently locked or unavailable. Unlock your iPhone and try again."
        case .migration:
            "This version of BabyTabs couldn’t read the existing local database. Update the app and try again."
        case .corrupted, .unknown:
            "Check that your iPhone has free storage space, then try again. If this keeps happening, share the error code below."
        }
    }
}
