import BabyTabsCore
import SwiftUI
import UniformTypeIdentifiers

/// Setup after the name (SWF-198): join a household or start one. A household without babies skips the
/// choice, so there Add your baby links to joining.
struct SetupView: View {
    private enum Step { case addBaby, join }

    let session: AppSession
    @State private var path: [Step]
    @Environment(\.palette) private var palette

    init(session: AppSession) {
        self.session = session
        // Joining had the whole screen; what went wrong shows where another try starts.
        _path = State(initialValue: Self.hasFailed(session) ? [.join] : [])
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if session.screen == .addBaby {
                    AddBabyView(
                        session: session, joinInstead: session.isSharedHousehold ? nil : { path = [.join] })
                } else {
                    choice
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .addBaby: AddBabyView(session: session).navigationBarTitleDisplayMode(.inline)
                case .join: JoinHouseholdView(session: session)
                }
            }
        }
        .tint(palette.sage)
        .onChange(of: Self.hasFailed(session)) { _, failed in
            if failed { path = [.join] }
        }
        .onChange(of: path) { old, new in
            if old.contains(.join), !new.contains(.join) { session.sync?.dismissJoinFailure() }
        }
    }

    private static func hasFailed(_ session: AppSession) -> Bool {
        if case .failed = session.sync?.join { true } else { false }
    }

    private var choice: some View {
        GroupedList {
            ScreenHeader(title: "Is someone already using BabyTabs for your baby?")
                .padding(.top, 12)
                .clearRow()
            Section {
                option("Join a household", detail: "Someone has invited you, or will", id: "chooseJoinButton") {
                    path = [.join]
                }
            }
            Section {
                option(
                    "Start a new household",
                    detail: session.isCheckingICloud
                        ? "Checking iCloud…" : "You're the first one here. You can invite others later",
                    isPending: session.isCheckingICloud, id: "chooseStartButton"
                ) {
                    path = [.addBaby]
                }
                .disabled(session.isCheckingICloud)
            }
        }
    }

    private func option(
        _ title: LocalizedStringKey, detail: LocalizedStringKey, isPending: Bool = false, id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(Theme.Fonts.cardTitle)
                        .foregroundStyle(isPending ? palette.textSecondary : palette.textPrimary)
                    Text(detail).font(Theme.Fonts.secondary).foregroundStyle(palette.textSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if isPending {
                    ProgressView().tint(palette.sage)
                } else {
                    Image(systemName: "chevron.right")
                        .font(Theme.Fonts.note.weight(.semibold))
                        .foregroundStyle(palette.textTertiary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .accessibilityIdentifier(id)
    }
}

/// An accepted invite until its household is on this iPhone.
struct JoiningView: View {
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 16) {
            ProgressView().controlSize(.large).tint(palette.sage)
            Text("Joining household…").font(Theme.Fonts.cardTitle).foregroundStyle(palette.textPrimary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("joiningHousehold")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.bg)
    }
}

/// How to join: open the link again or paste it, and where an invite comes from. From setup and from
/// Settings › Caregivers, where `RootView`'s strip says how it goes.
struct JoinHouseholdView: View {
    let session: AppSession
    @Environment(\.palette) private var palette

    private var failure: JoinFailure? {
        guard session.screen != .home, case .failed(let failure) = session.sync?.join else { return nil }
        return failure
    }

    var body: some View {
        GroupedList {
            if let failure, let sync = session.sync {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Couldn't join the household")
                            .font(Theme.Fonts.cardTitle)
                            .foregroundStyle(palette.danger)
                        Text(failure.message)
                            .font(Theme.Fonts.row)
                            .foregroundStyle(palette.textPrimary)
                            .accessibilityIdentifier("joinFailureReason")
                        if failure.canRetry { RetryJoinButton(sync: sync) }
                    }
                    .padding(.vertical, 4)
                }
            }
            Section {
                step(
                    "Open the invite link again",
                    "Tap the link you were sent, for example in Messages. If you tapped it before installing BabyTabs, tap it once more."
                )
                if let unavailable = Self.unavailable(session.sync?.status) {
                    // The failure above may have said it already.
                    if failure != .noAccount, failure != .restricted {
                        Text(unavailable)
                            .font(Theme.Fonts.row)
                            .foregroundStyle(palette.warning)
                            .accessibilityIdentifier("joinUnavailable")
                    }
                } else {
                    paste
                }
            }
            Section {
                step(
                    "No invite yet?",
                    "On the other iPhone, open Settings › Caregivers in BabyTabs and choose Invite a caregiver.")
            }
        }
        .paletteNavigationTitle(Text("Join a household"))
    }

    private var paste: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Or copy the link and paste it here.")
                .font(Theme.Fonts.row)
                .foregroundStyle(palette.textSecondary)
            // The system's own button: iOS asks no permission for it.
            PasteButton(supportedContentTypes: [.url, .plainText]) { providers in
                Task { await session.sync?.join(pasted: Self.text(from: providers)) }
            }
            .buttonBorderShape(.capsule)
            // Its label is always white, which sage and amber are too light for.
            .tint(palette.surfaceNested)
            .disabled(session.sync?.join == .joining)
            .accessibilityIdentifier("pasteInviteButton")
        }
        .padding(.vertical, 6)
    }

    private func step(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.Fonts.cardTitle).foregroundStyle(palette.textPrimary)
            Text(text).font(Theme.Fonts.row).foregroundStyle(palette.textSecondary)
        }
        .padding(.vertical, 4)
    }

    /// Why joining can't work right now, instead of the paste button; nil when it can.
    static func unavailable(_ status: CloudSyncManager.Status?) -> LocalizedStringKey? {
        switch status {
        case .available, .quotaExceeded: nil
        case .starting: "Checking iCloud…"
        case .noAccount: JoinFailure.noAccount.message
        case .restricted: JoinFailure.restricted.message
        case .temporarilyUnavailable, nil: "iCloud is unavailable right now. Everything is saved on this iPhone."
        }
    }

    /// A copied link may come as a URL, as text, or as both.
    static func text(from providers: [NSItemProvider]) async -> String {
        var parts: [String] = []
        for provider in providers {
            if provider.canLoadObject(ofClass: String.self) {
                let text = await withCheckedContinuation { done in
                    _ = provider.loadObject(ofClass: String.self) { text, _ in done.resume(returning: text) }
                }
                if let text { parts.append(text) }
            }
            if provider.canLoadObject(ofClass: URL.self) {
                let url = await withCheckedContinuation { done in
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in done.resume(returning: url) }
                }
                if let url { parts.append(url.absoluteString) }
            }
        }
        return parts.joined(separator: "\n")
    }
}

struct RetryJoinButton: View {
    let sync: CloudSyncManager

    var body: some View {
        Button("Try again") { Task { await sync.retryJoin() } }
            .buttonStyle(TextActionStyle())
            .accessibilityIdentifier("retryJoinButton")
    }
}

extension JoinFailure {
    var message: LocalizedStringKey {
        switch self {
        case .connection: "Check your internet connection."
        case .noAccount: "Sign in to iCloud in the iPhone's Settings to join."
        case .restricted: "iCloud is restricted on this iPhone, so it can't join a household."
        case .inviteUnusable:
            "This invite can't be used here. It may have been withdrawn or sent to another Apple Account. Ask for a new one."
        case .ownInvite: "This invite is to your own household. Open it on the other person's iPhone."
        case .notAnInvite: "That isn't a BabyTabs invite link."
        case .other: "Something went wrong"
        }
    }
}
