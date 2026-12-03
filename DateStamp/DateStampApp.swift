import Photos
import PhotosUI
import StoreKit
import SwiftUI

@main
@MainActor
struct DateStampApp: App {
    var body: some Scene {
        WindowGroup { AppView().preferredColorScheme(.light) }
    }
}

@MainActor
struct AppView: View {
    private struct Sheet: Identifiable {
        enum Content {
            case picker(StampSettings)
            case replacement(UUID)
            case settings, code
            case dates(ids: Set<UUID>, saveAfterApply: Bool)
            case styles, extras
            case details(history: Batch?)
            case milestone(Int)
            case sharing([Any])
        }

        let id = UUID()
        let content: Content
    }

    private enum SheetAction {
        case present(Sheet.Content)
        case paywall
        case save(onlyFailed: Bool)
    }

    @StateObject private var store = BatchStore()
    @StateObject private var purchases = Purchases()
    @AppStorage("firstPaywallSeen") private var firstPaywallSeen = false
    @AppStorage("defaultStyleCode") private var defaultStyleCode = ""
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    @State private var paywall = false
    @State private var examinedFirstOpen = false
    @State private var preview = false
    @State private var showingResult = false
    @State private var selected: UUID?
    @State private var sheet: Sheet?
    @State private var sheetIsActive = false
    @State private var afterSheetDismissal: SheetAction?
    @State private var seedStyleCode = ""
    @State private var rateAfterSave = false
    @State private var readStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)

    var body: some View {
        presentedScreen
            .onChange(of: purchases.hasPro) { (_: Bool, pro: Bool) -> Void in
                if pro { paywall = false }
            }
            .onChange(of: scenePhase) { (_: ScenePhase, phase: ScenePhase) -> Void in
                if phase == .active { readStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite) }
            }
            .task(id: canConsiderRating) { () async -> Void in
                guard canConsiderRating else { return }
                try? await Task.sleep(for: .milliseconds(800))
                guard !Task.isCancelled, canConsiderRating else { return }
                rateAfterSave = false
                let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
                if store.takeRating(version: version) { requestReview() }
            }
    }

    private var presentedScreen: some View {
        ZStack { activeScreen }
            .task { () async -> Void in
                await purchases.start()
                guard !examinedFirstOpen else { return }
                examinedFirstOpen = true
                let show = Launch.seed || !firstPaywallSeen
                if !Launch.seed && !firstPaywallSeen { firstPaywallSeen = true }
                if Launch.screenshots && Launch.args.contains("-skip-first-paywall") {
                    await store.seedRecentHistory()
                }
                if !Launch.args.contains("-skip-first-paywall"), !Launch.freePeriod, show {
                    showPaywall()
                }
            }
            .fullScreenCover(isPresented: $paywall) { () -> Paywall in
                Paywall(purchases: purchases, close: { () -> Void in paywall = false })
            }
            .sheet(item: $sheet, onDismiss: didDismissSheet) { (sheet: Sheet) in
                sheetContent(sheet.content)
            }
    }

    private var activeScreen: some View {
        Group {
            if showingResult, let batch = store.batch {
                resultScreen(for: batch)
            } else if preview, let batch = store.batch {
                previewScreen(for: batch)
            } else {
                homeScreen
            }
        }
    }

    private var homeScreen: HomeView {
        let openPremium: () -> Void = showPaywall
        let premium: (() -> Void)? = purchases.ready && !purchases.hasPro ? openPremium : nil
        return HomeView(
            store: store,
            settings: { () -> Void in present(.settings) },
            choose: choose,
            resume: { () -> Void in
                preview = true
                store.notice = nil
            },
            history: { (batch: Batch) -> Void in present(.details(history: batch)) },
            milestone: { (count: Int) -> Void in present(.milestone(count)) },
            premium: premium,
            batchLimit: purchases.entitlement.batchLimit
        )
    }

    private func previewScreen(for batch: Batch) -> PreviewView {
        PreviewView(
            store: store,
            batch: batch,
            selected: selected,
            hasPro: purchases.hasPro,
            back: { () -> Void in
                preview = false
                store.notice = nil
            },
            select: { (id: UUID) -> Void in selected = id },
            style: changeStyle,
            editDates: { () -> Void in dates(Set(batch.missing.map(\.id))) },
            fillAndSave: { () -> Void in dates(Set(batch.missing.map(\.id)), saveAfterApply: true) },
            editCurrentDate: { (item: PhotoItem) -> Void in dates([item.id]) },
            compareStyles: { () -> Void in present(.styles) },
            details: showCurrentDetails,
            extras: { () -> Void in present(.extras) },
            premium: showPaywall,
            save: { () -> Void in save() },
            share: shareCopies
        )
    }

    private func resultScreen(for batch: Batch) -> ResultView {
        ResultView(
            store: store,
            batch: batch,
            close: { () -> Void in showingResult = false },
            share: { () -> Void in shareResult(batch) },
            next: { () -> Void in choose(nil) },
            details: showCurrentDetails,
            milestone: { (count: Int) -> Void in present(.milestone(count)) }
        )
    }

    private var canConsiderRating: Bool {
        rateAfterSave && !preview && !showingResult && !store.busy && !paywall && !sheetIsActive
            && scenePhase == .active
    }

    private func choose(_ style: StampStyle?) {
        guard !store.busy, purchases.ready else { return }
        var settings = StampSettings.fromCode(styleCode) ?? StampSettings()
        if let style { settings.style = style }
        if !store.ledger.allows(settings.style, pro: purchases.hasPro) {
            if style != nil {
                showPaywall()
                return
            }
            settings.style = .film
        }
        selected = nil
        if Launch.seed {
            showingResult = false
            preview = true
            Task { await store.importSeed(settings: settings) }
        } else {
            present(.picker(settings))
        }
    }

    private func receive(_ results: [PHPickerResult], settings: StampSettings) {
        close()
        guard !results.isEmpty else { return }
        let entitlement = purchases.entitlement
        guard entitlement.allows(count: results.count) else {
            store.notice = L.f("batch.limit", entitlement.batchLimit)
            return
        }
        showingResult = false
        preview = true
        Task { await store.importPhotos(results, settings: settings, entitlement: entitlement) }
    }

    private func receiveReplacement(_ results: [PHPickerResult], id: UUID) {
        close()
        guard let first = results.first else { return }
        preview = true
        Task { await store.replaceUnavailable(id, with: first) }
    }

    private var styleCode: String { Launch.seed ? seedStyleCode : defaultStyleCode }

    private func dates(_ ids: Set<UUID>, saveAfterApply: Bool = false) {
        present(.dates(ids: ids, saveAfterApply: saveAfterApply))
    }

    private func showCurrentDetails() {
        present(.details(history: nil))
    }

    private func save(onlyFailed: Bool = false) {
        guard let batch = store.batch else { return }
        let style = batch.snapshot?.settings.style ?? batch.settings.style
        if batch.snapshot == nil && !store.ledger.allows(style, pro: purchases.hasPro) {
            showPaywall()
            return
        }
        Task {
            let complete = await store.export(pro: purchases.hasPro, onlyFailed: onlyFailed)
            if complete {
                preview = false
                showingResult = true
                rateAfterSave = store.batch?.items.allSatisfy { $0.status == .saved } == true
            }
        }
    }

    private func shareCopies() {
        guard !store.shareURLs.isEmpty else { return }
        pauseRating()
        present(.sharing(store.shareURLs.map { $0 as Any }))
    }

    private func shareResult(_ batch: Batch) {
        let files = store.savedFiles(in: batch)
        guard !files.isEmpty else { return }
        pauseRating()
        var values: [Any] = files.map { $0 as Any }
        let link = StoreLink.app?.absoluteString ?? StoreLink.support
        values.append([L.t("result.shareText"), link, L.t("milestone.tags")].joined(separator: "\n"))
        present(.sharing(values))
    }

    private func changeStyle(_ style: StampStyle) {
        guard store.ledger.allows(style, pro: purchases.hasPro) else { showPaywall(); return }
        store.edit { batch in
            guard batch.snapshot == nil else { return }
            batch.settings.style = style
        }
    }

    private func showPaywall() {
        guard !purchases.hasPro, afterSheetDismissal == nil else { return }
        if sheetIsActive {
            dismissSheet(then: .paywall)
            return
        }
        purchases.message = nil
        pauseRating()
        paywall = true
    }

    private func pauseRating() { rateAfterSave = false }

    @ViewBuilder private func sheetContent(_ content: Sheet.Content) -> some View {
        switch content {
        case .picker(let settings):
            LibraryPicker(limit: purchases.entitlement.batchLimit, picked: { receive($0, settings: settings) })
                .ignoresSafeArea()
        case .replacement(let id):
            LibraryPicker(limit: 1, picked: { receiveReplacement($0, id: id) })
                .ignoresSafeArea()
        case .settings:
            settingsPanel
        case .code:
            codePanel
        case .dates(let ids, let saveAfterApply):
            if let batch = store.batch {
                DatePanel(
                    store: store,
                    batch: batch,
                    ids: ids,
                    saveAfterApply: saveAfterApply,
                    close: close,
                    apply: { (date: CaptureDate?, selection: Set<UUID>) -> Void in
                        let updated = store.manualDate(date, ids: selection)
                        if updated && saveAfterApply && date != nil {
                            dismissSheet(then: .save(onlyFailed: false))
                        } else {
                            close()
                        }
                    }
                )
            }
        case .styles:
            if let batch = store.batch {
                StyleComparisonPanel(
                    current: (batch.snapshot?.settings ?? batch.settings).style,
                    locked: batch.snapshot != nil,
                    close: close,
                    select: { (style: StampStyle) -> Void in
                        if store.ledger.allows(style, pro: purchases.hasPro) {
                            store.edit { value in
                                value.settings.style = style
                                value.settings.format = style.sampleFormat
                            }
                            close()
                        } else {
                            showPaywall()
                        }
                    }
                )
            }
        case .extras:
            if let batch = store.batch {
                ExtrasPanel(
                    batch: batch,
                    hasPro: purchases.hasPro,
                    close: close,
                    premium: showPaywall,
                    change: { (updated: Batch) -> Void in
                        store.edit { (value: inout Batch) -> Void in value = updated }
                    }
                )
            }
        case .details(let history):
            if let detail = history ?? store.batch {
                detailsPanel(for: detail)
            }
        case .milestone(let count):
            MilestonePanel(count: count, progress: store.ledger.total, close: close, dismiss: { () -> Void in
                store.dismissMilestone(count)
                close()
            })
        case .sharing(let values):
            Activity(items: values)
        }
    }

    private var settingsPanel: SettingsPanel {
        let openPremium: () -> Void = showPaywall
        let premium: (() -> Void)? = purchases.hasPro ? nil : openPremium
        return SettingsPanel(
            close: close,
            code: { () -> Void in dismissSheet(then: .present(.code)) },
            premium: premium,
            restore: { () -> Void in Task { await purchases.restore() } },
            purchaseMessage: purchases.message,
            readStatus: readStatus,
            readAccess: authorizeRead,
            history: store.history,
            showHistory: { (batch: Batch) -> Void in
                dismissSheet(then: .present(.details(history: batch)))
            }
        )
    }

    private var codePanel: CodePanel {
        let settings = store.batch?.settings ?? StampSettings.fromCode(styleCode) ?? StampSettings()
        return CodePanel(settings: settings, close: close, apply: { (value: StampSettings) -> Void in
            guard store.ledger.allows(value.style, pro: purchases.hasPro) else {
                showPaywall()
                return
            }
            if Launch.seed { seedStyleCode = value.code }
            else { defaultStyleCode = value.code }
            if preview {
                store.edit { (batch: inout Batch) -> Void in
                    if batch.snapshot == nil { batch.settings = value }
                }
            }
            close()
        })
    }

    private func detailsPanel(for detail: Batch) -> DetailsPanel {
        let active = store.batch?.id == detail.id
        let latest = active ? store.batch ?? detail : detail
        let resume = { () -> Void in
            close()
            showingResult = false
            preview = true
        }
        let retry = { () -> Void in
            showingResult = false
            preview = true
            dismissSheet(then: .save(onlyFailed: true))
        }
        let jpeg: (UUID) -> Void = enableJPEG
        let replace: (UUID) -> Void = chooseReplacement
        return DetailsPanel(
            batch: latest,
            close: close,
            resume: active && latest.items.contains(where: { $0.canEdit }) ? resume : nil,
            jpeg: active ? jpeg : nil,
            replace: active ? replace : nil,
            retry: active && latest.ready.contains(where: { $0.status == .failed }) ? retry : nil
        )
    }

    private func authorizeRead() {
        Task { readStatus = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }
    }

    private func chooseReplacement(_ id: UUID) {
        guard !store.busy else { return }
        dismissSheet(then: .present(.replacement(id)))
    }

    private func enableJPEG(_ id: UUID) {
        store.edit { batch in
            if let index = batch.items.firstIndex(where: { $0.id == id }) { batch.items[index].jpegFallback = true }
        }
    }

    private func present(_ content: Sheet.Content) {
        guard sheet == nil, afterSheetDismissal == nil, !paywall else { return }
        if sheetIsActive {
            dismissSheet(then: .present(content))
            return
        }
        sheetIsActive = true
        sheet = Sheet(content: content)
    }

    private func close() { sheet = nil }

    private func dismissSheet(then action: SheetAction) {
        guard sheetIsActive, afterSheetDismissal == nil else { return }
        afterSheetDismissal = action
        close()
    }

    private func didDismissSheet() {
        sheetIsActive = false
        guard let action = afterSheetDismissal else { return }
        afterSheetDismissal = nil
        switch action {
        case .present(let content): present(content)
        case .paywall: showPaywall()
        case .save(let onlyFailed): save(onlyFailed: onlyFailed)
        }
    }
}

struct Activity: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
