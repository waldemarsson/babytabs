import BabyTabsCore
import SwiftUI
import UniformTypeIdentifiers

/// How the last import ended, shown under its button.
enum ImportBackupResult: Equatable {
    case imported(records: Int)
    case rejected(BackupImportError)
    case failed

    init(_ error: any Error) {
        self = (error as? BackupImportError).map(Self.rejected) ?? .failed
    }
}

/// "Import backup": pick the JSON `scripts/export-nas-sqlite.py` wrote, check the counts, then
/// import. Used on Settings home and on onboarding's Add your baby.
struct ImportBackupButton: View {
    let session: AppSession
    let title: LocalizedStringKey
    /// Kept by the screen: a list drops the state of a row that leaves the screen.
    @Binding var result: ImportBackupResult?
    /// Drawn like the rows that open a page, instead of as a link.
    var isRow = false
    @Environment(\.palette) private var palette

    private struct Pending: Identifiable {
        let id = UUID()
        let document: BackupDocument
        let preview: BackupPreview
    }

    @State private var picking = false
    @State private var reading = false
    @State private var pending: Pending?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: pick) {
                if isRow {
                    HStack {
                        PendingLabel(title: title, pending: reading, tint: palette.sage)
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(Theme.Fonts.note.weight(.semibold))
                            .foregroundStyle(palette.textTertiary)
                            .accessibilityHidden(true)
                    }
                } else {
                    PendingLabel(title: title, pending: reading, tint: palette.sage)
                }
            }
            // Onboarding shows it outside a `GroupedList`, which would tint it.
            .tint(palette.sage)
            .disabled(reading)
            .accessibilityIdentifier("importBackupButton")
            switch result {
            case .imported(let records):
                message("Records imported: \(records)", color: palette.textSecondary, id: "importBackupDone")
            case .rejected(let error):
                message(Self.message(for: error), color: palette.danger, id: "importBackupError")
            case .failed:
                message("Something went wrong", color: palette.danger, id: "importBackupError")
            case nil:
                EmptyView()
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { picked in
            switch picked {
            case .success(let url): read(url)
            case .failure: result = .failed
            }
        }
        .sheet(item: $pending) { pending in
            ImportPreviewSheet(preview: pending.preview) {
                confirm(pending.document)
            }
            .environment(\.palette, palette)
        }
    }

    private func message(_ text: LocalizedStringKey, color: Color, id: String) -> some View {
        Text(text)
            .font(Theme.Fonts.secondary)
            .foregroundStyle(color)
            .accessibilityIdentifier(id)
    }

    private func pick() {
        result = nil
        #if DEBUG
        // UI tests can't drive the system file picker: `-babytabs-import-file <path>` stands in for it.
        if let path = UserDefaults.standard.string(forKey: "babytabs-import-file") {
            read(URL(fileURLWithPath: path))
            return
        }
        #endif
        picking = true
    }

    /// Reads and validates off the main actor; only the preview counts touch the store.
    private func read(_ url: URL) {
        reading = true
        Task {
            let decoded = await Task.detached { () -> Result<BackupDocument, BackupImportError> in
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else { return .failure(.unreadable) }
                do {
                    return .success(try BackupImporter.decode(data))
                } catch let error as BackupImportError {
                    return .failure(error)
                } catch {
                    return .failure(.unreadable)
                }
            }.value
            switch decoded {
            case .success(let document):
                do {
                    pending = Pending(document: document, preview: try session.previewBackup(document))
                } catch {
                    result = ImportBackupResult(error)
                }
            case .failure(let error):
                result = .rejected(error)
            }
            reading = false
        }
    }

    private func confirm(_ document: BackupDocument) {
        pending = nil
        do {
            result = .imported(records: try session.importBackup(document).newRecords)
        } catch {
            result = ImportBackupResult(error)
        }
    }

    static func message(for error: BackupImportError) -> LocalizedStringKey {
        switch error {
        case .unreadable: "This file isn’t a BabyTabs backup."
        case .unsupportedVersion(let version):
            "This backup uses format \(version), which this version of BabyTabs can’t read. Update the app and try again."
        case .invalid(let field): "The backup has an invalid value at \(field). Nothing was imported."
        }
    }
}

/// What the backup holds and how much of it is new, before anything is written.
private struct ImportPreviewSheet: View {
    let preview: BackupPreview
    let onImport: () -> Void
    @Environment(\.dismiss) private var dismiss
    /// The in-app language, so the list reads "and" or "och" like the rest of the screen.
    @Environment(\.locale) private var locale
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            GroupedList {
                Section {
                    row(
                        "Babies", preview.babyNames.formatted(.list(type: .and).locale(locale)),
                        id: "importPreviewBabies")
                    if let first = preview.firstEvent, let last = preview.lastEvent {
                        row(
                            "Dates", "\(AppTimeZone.appDateString(at: first)) – \(AppTimeZone.appDateString(at: last))",
                            id: "importPreviewDates")
                    }
                } footer: {
                    if !preview.existingBabyNames.isEmpty {
                        Text(
                            "This household already has \(preview.existingBabyNames.formatted(.list(type: .and).locale(locale))). Only records that aren’t here yet are added."
                        )
                        .accessibilityIdentifier("importPreviewExisting")
                    }
                }
                Section {
                    row("Sleeps", preview.sleeps, id: "importPreviewSleeps")
                    row("Breastfeeds", preview.breastfeeds, id: "importPreviewBreastfeeds")
                    row("Bottles", preview.bottles, id: "importPreviewBottles")
                    row("Diapers", preview.diapers, id: "importPreviewDiapers")
                    row("Vitamin D doses", preview.vitaminD, id: "importPreviewVitaminD")
                    row("Weights", preview.weights, id: "importPreviewWeights")
                    row("Leap marks", preview.leapMarks, id: "importPreviewLeapMarks")
                }
                Section {
                    row("New", preview.newRecords, id: "importPreviewNew")
                    row("Already on this iPhone", preview.existingRecords, id: "importPreviewAlreadyHere")
                } footer: {
                    Text("Imported records sync to iCloud and to everyone you share the household with.")
                }
            }
            .paletteNavigationTitle(Text("Import backup"), inline: true)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("cancelImportButton")
                }
            }
            .safeAreaInset(edge: .bottom) {
                BottomAction {
                    Button(action: onImport) { PendingLabel(title: "Import", pending: false) }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("confirmImportButton")
                }
            }
        }
        .tint(palette.sage)
        .presentationBackground(palette.bg)
    }

    private func row(_ title: LocalizedStringKey, _ count: Int, id: String) -> some View {
        row(title, count.formatted(), id: id)
    }

    private func row(_ title: LocalizedStringKey, _ value: String, id: String) -> some View {
        LabeledContent {
            Text(verbatim: value)
        } label: {
            Text(title)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }
}
