import CoreImage
import CoreImage.CIFilterBuiltins
import Photos
import SwiftUI
import UIKit

struct PanelPage<Content: View>: View {
    let title: String
    let close: () -> Void
    var closeID = "sheet.close"
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: title, close: close, id: closeID)
            ScrollView {
                VStack(alignment: .leading, spacing: 13, content: content)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 20)
                    .frame(maxWidth: 540)
                    .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .screen()
    }
}

struct SettingsPanel: View {
    let close: () -> Void
    let code: () -> Void
    let premium: (() -> Void)?
    let restore: () -> Void
    let purchaseMessage: String?
    let readStatus: PHAuthorizationStatus
    let readAccess: () -> Void
    let history: [Batch]
    let showHistory: (Batch) -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        PanelPage(title: L.t("settings.title"), close: close) {
            if let premium { tile("lock.open", "pay.title", "settings.premium", premium) }
            tile("square.and.arrow.up", "code.title", "settings.code", code)
            if readStatus == .notDetermined {
                tile("photo.on.rectangle", "settings.read", "settings.read", readAccess)
            } else if readStatus != .authorized {
                tile("gear", "settings.photoSettings", "settings.photoSettings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
            tile("arrow.clockwise", "pay.restore", "settings.restore", restore)
            if let purchaseMessage { Text(purchaseMessage).font(.caption).foregroundStyle(Theme.muted) }
            if let url = StoreLink.review {
                Link(destination: url) {
                    IconRow(symbol: "star", title: L.t("settings.rate")).paper()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings.rate")
            }
            IconRow(symbol: "hand.raised", title: L.t("settings.privacy"), subtitle: L.t("settings.local"), mint: true).paper()
            if !history.isEmpty {
                Text(L.t("home.recent")).font(.headline)
                ForEach(history) { batch in
                    Button { showHistory(batch) } label: {
                        IconRow(symbol: "checkmark", title: L.f("batch.saved", batch.count),
                                subtitle: batch.completedAt?.formatted(), mint: true).paper()
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settings.history." + batch.id.uuidString)
                }
            }
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
            let feedbackAddress: URLComponents? = {
                var components = URLComponents(string: "mailto:2522855586@qq.com")
                components?.queryItems = [URLQueryItem(name: "subject", value: "Photo Date Stamp \(version) Feedback")]
                return components
            }()
            if let feedbackAddress, let feedbackURL = feedbackAddress.url {
                let email = feedbackAddress.path
                Link(destination: feedbackURL) {
                    IconRow(symbol: "envelope", title: L.t("settings.feedback"), subtitle: email).paper()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings.feedback")
            }
        }
    }

    private func tile(_ symbol: String, _ title: String, _ id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            IconRow(symbol: symbol, title: L.t(title)).paper()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

struct DatePanel: View {
    @ObservedObject var store: BatchStore
    let batch: Batch
    let ids: Set<UUID>
    let saveAfterApply: Bool
    let close: () -> Void
    let apply: (CaptureDate?, Set<UUID>) -> Void
    @State private var selection: Set<UUID> = []
    @State private var date = Date()
    @State private var preserve = false

    var body: some View {
        PanelPage(title: L.t("date.add"), close: close) {
            if let first = choices.first {
                photoCard(first.offset, item: first.element)
            }
            if choices.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(Array(choices.dropFirst()), id: \.element.id) { index, item in
                            photoChoice(index, item: item).frame(width: 152).paper()
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            if choices.contains(where: { $0.element.needsDate }) {
                Text(L.t("date.why")).font(.subheadline).foregroundStyle(Theme.muted)
                    .accessibilityIdentifier("date.why")
            }
            DatePicker(L.t("preview.date"), selection: $date, in: dates, displayedComponents: [.date, .hourAndMinute])
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .accessibilityLabel(L.t("preview.date"))
                .accessibilityIdentifier("date.picker")
                .paper()
            if preserve {
                Text(L.t("date.override")).font(.caption).foregroundStyle(Theme.muted)
                TextAction(title: L.t("date.clear"), id: "date.clear") { apply(nil, selection) }
                    .disabled(selection.isEmpty)
            }
            PrimaryAction(title: applyTitle, symbol: "checkmark", id: "date.apply", active: !selection.isEmpty) {
                apply(CaptureDate.manual(date), selection)
            }
        }
        .onAppear {
            selection = ids
            let chosen = batch.items.filter { ids.contains($0.id) }
            if let hint = chosen.first?.date, let mapped = calendarDate(hint) { date = mapped }
            if Launch.seed, chosen.first?.date == nil, let mapped = calendarDate(.example) { date = mapped }
            preserve = chosen.contains { $0.originalDate != nil || $0.manualDate != nil }
        }
    }

    private var choices: [(offset: Int, element: PhotoItem)] {
        batch.items.enumerated().filter { ids.contains($0.element.id) }
    }

    private var applyTitle: String {
        let count = batch.ready(addingDatesFor: selection).count
        return saveAfterApply && count > 0 ? L.f("date.applyAndSave", count) : L.t("date.apply")
    }

    private func photoCard(_ index: Int, item: PhotoItem) -> some View {
        VStack(spacing: 0) {
            AsyncPhoto(store: store, item: item, batch: batch.id, maxPixel: 480, readyID: "date.photo") { image in
                Image(uiImage: image).resizable().scaledToFill()
            }
            .frame(height: 164)
            .frame(maxWidth: .infinity)
            .clipped()
            .background(Theme.peach)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            photoChoice(index, item: item)
        }
        .padding(6)
        .paper()
    }

    private func photoChoice(_ index: Int, item: PhotoItem) -> some View {
        let checked = selection.contains(item.id)
        return Button {
            if checked { selection.remove(item.id) }
            else { selection.insert(item.id) }
        } label: {
            IconRow(symbol: checked ? "checkmark.circle.fill" : "circle", title: L.f("photo.index", index + 1),
                    subtitle: item.date?.source.title ?? L.t("date.missing"), mint: checked)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(checked ? .isSelected : [])
        .accessibilityIdentifier("date.item.\(index)")
    }

    private var dates: ClosedRange<Date> {
        let gregorian = Calendar(identifier: .gregorian)
        let lower = gregorian.date(from: DateComponents(year: 1800, month: 1, day: 1)) ?? .distantPast
        let upper = gregorian.date(from: DateComponents(year: 2200, month: 12, day: 31)) ?? .distantFuture
        return lower...upper
    }

    private func calendarDate(_ date: CaptureDate) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = date.displayZone
        let day = calendar.dateComponents([.year, .month, .day], from: date.instant)
        calendar.timeZone = .current
        guard let mapped = calendar.date(from: day), dates.contains(mapped) else { return nil }
        return mapped
    }
}

struct StyleComparisonPanel: View {
    let current: StampStyle
    let locked: Bool
    let close: () -> Void
    let select: (StampStyle) -> Void

    var body: some View {
        PanelPage(title: L.t("styles.compare"), close: close) {
            if let image = UIImage(named: "coast") {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(StampStyle.allCases, id: \.self) { style in
                        Button { select(style) } label: {
                            styleCard(style, image: image)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("styles.sample." + style.rawValue)
                        .accessibilityAddTraits(style == current ? .isSelected : [])
                        .disabled(locked)
                    }
                }
            }
        }
    }

    private func styleCard(_ style: StampStyle, image: UIImage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            StampArt(image: image, settings: StampSettings(style: style, format: style.sampleFormat),
                     date: .example, place: L.t("sample.place"), typeScale: 2.6)  // 11-30 Claude 审图：1.65 时半宽卡里日期戳看不清
                .clipShape(RoundedRectangle(cornerRadius: 12))
            HStack(spacing: 5) {
                Text(style.title).font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                if style == current {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.mintInk)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 3)
            .frame(minHeight: 34)
        }
        .padding(7)
        .paper()
    }
}

struct ExtrasPanel: View {
    let batch: Batch
    let hasPro: Bool
    let close: () -> Void
    let premium: () -> Void
    let change: (Batch) -> Void
    @State private var draft: Batch?

    var body: some View {
        PanelPage(title: L.t("extras.title"), close: close) {
            Toggle(L.t("extras.gps"), isOn: Binding(get: { draft?.removeGPS ?? batch.removeGPS },
                                                   set: { draft?.removeGPS = $0 }))
                .accessibilityIdentifier("extras.gps")
                .disabled(batch.snapshot != nil)
                .padding(12).paper()
            Text(L.t("extras.gpsCaption")).font(.caption).foregroundStyle(Theme.muted)
            if hasPro || batch.snapshot?.pro == true {
                TextField(L.t("extras.custom"), text: Binding(get: { draft?.custom ?? "" },
                                                             set: { draft?.custom = Self.limit($0) }))
                    .accessibilityIdentifier("extras.custom")
                    .disabled(batch.snapshot != nil)
                    .padding(12).paper()
            } else {
                TextAction(title: L.t("extras.customPro"), id: "extras.unlock", action: premium)
            }
            lookSection
            if (batch.snapshot?.settings.style ?? batch.settings.style) == .location {
                ForEach(Array(batch.items.enumerated()), id: \.element.id) { index, item in
                    if item.canEdit && item.filename != nil {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L.f("photo.index", index + 1)).font(.caption.bold())
                            TextField(item.location?.label ?? L.t("extras.unknown"), text: Binding(
                                get: { draft?.items[index].place ?? item.place },
                                set: { draft?.items[index].place = Self.limit($0) }
                            ))
                            .accessibilityLabel(L.f("photo.index", index + 1) + " " + L.t("control.place"))
                            .accessibilityIdentifier("extras.place.\(index)")
                        }
                        .padding(12).paper()
                    }
                }
            }
            PrimaryAction(title: L.t("action.apply"), symbol: "checkmark", id: "extras.apply") {
                if let draft { change(draft) }
                close()
            }
        }
        .onAppear { draft = batch }
    }

    @ViewBuilder private var lookSection: some View {
        let pro = hasPro || batch.snapshot?.pro == true
        let look = draft?.settings ?? batch.settings
        VStack(alignment: .leading, spacing: 10) {
            Text(L.t("extras.look")).font(.subheadline.weight(.semibold))
            Picker(L.t("extras.margin"), selection: Binding(get: { look.margin },
                                                            set: { draft?.settings.margin = $0 })) {
                ForEach(StampMargin.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("extras.margin")
            Toggle(L.t("extras.stroke"), isOn: Binding(get: { look.stroke }, set: { draft?.settings.stroke = $0 }))
                .accessibilityIdentifier("extras.stroke")
            if pro {
                Toggle(L.t("extras.shadow"), isOn: Binding(get: { look.shadow }, set: { draft?.settings.shadow = $0 }))
                    .accessibilityIdentifier("extras.shadow")
                Toggle(L.t("extras.background"), isOn: Binding(get: { look.background },
                                                               set: { draft?.settings.background = $0 }))
                    .accessibilityIdentifier("extras.background")
                Picker(L.t("extras.opacity"), selection: Binding(get: { look.opacity },
                                                                 set: { draft?.settings.opacity = $0 })) {
                    ForEach(StampOpacity.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("extras.opacity")
                ColorPicker(L.t("color.custom"), selection: Binding(
                    get: { look.customRGB.map { Color(red: $0.0, green: $0.1, blue: $0.2) } ?? .orange },
                    set: { draft?.settings.customHex = Self.hex($0) }
                ), supportsOpacity: false)
                .accessibilityIdentifier("extras.customColor")
            } else {
                TextAction(title: L.t("extras.lookPro"), id: "extras.lookUnlock", action: premium)
            }
        }
        .disabled(batch.snapshot != nil)
        .padding(12).paper()
    }

    private static func hex(_ color: Color) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: nil)
        func c(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", c(r), c(g), c(b))
    }

    private static func limit(_ value: String) -> String {
        String(value.filter { !$0.isNewline && !$0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }.prefix(40))
    }
}

struct DetailsPanel: View {
    let batch: Batch
    let close: () -> Void
    let resume: (() -> Void)?
    let jpeg: ((UUID) -> Void)?
    let replace: ((UUID) -> Void)?
    let retry: (() -> Void)?

    var body: some View {
        PanelPage(title: L.t("batch.details"), close: close) {
            if batch.count > 0 {
                Text(L.f("batch.saved", batch.count)).font(.title3.bold()).accessibilityIdentifier("details.saved")
            }
            ForEach(Array(batch.items.enumerated()), id: \.element.id) { index, item in
                VStack(alignment: .leading, spacing: 0) {
                    IconRow(symbol: item.status == .saved ? "checkmark" : "photo", title: L.f("photo.index", index + 1),
                            subtitle: summary(item), mint: item.status == .saved)
                    if let jpeg, item.issue == .encoding, !item.jpegFallback {
                        TextAction(title: L.t("batch.jpeg"), id: "details.jpeg.\(index)") { jpeg(item.id) }
                            .padding(.horizontal, 12)
                    }
                    if item.issue == .unavailable || item.issue == .unreadable {
                        Text(L.t("batch.reselect")).font(.caption).foregroundStyle(Theme.muted)
                            .padding(.horizontal, 12).padding(.bottom, 8)
                        if let replace, item.filename == nil {
                            TextAction(title: L.t("action.retry"), id: "details.replace.\(index)") { replace(item.id) }
                                .padding(.horizontal, 12)
                        }
                    }
                }
                .paper()
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("details.item.\(index)")
            }
            if let retry {
                PrimaryAction(title: L.t("batch.retryFailed"), symbol: "arrow.clockwise",
                              id: "details.retryFailed", action: retry)
            }
            if let resume {
                PrimaryAction(title: L.t("home.resume"), symbol: "arrow.uturn.forward",
                              id: "details.resume", action: resume)
            }
        }
    }

    private func summary(_ item: PhotoItem) -> String {
        if item.status == .saved { return L.t("photo.saved") }
        if let issue = item.issue { return issue.title }
        if item.needsDate { return L.t("date.missing") }
        if item.hdr && !batch.allowSDR { return L.t("issue.hdr") }
        return L.t("photo.ready")
    }
}

struct ResultView: View {
    @ObservedObject var store: BatchStore
    let batch: Batch
    let close: () -> Void
    let share: () -> Void
    let next: () -> Void
    let details: () -> Void
    let milestone: (Int) -> Void

    var body: some View {
        PanelPage(title: L.t("result.title"), close: close, closeID: "result.close") {
            confirmation
            thumbnails
            PrimaryAction(title: L.t("result.share"), symbol: "square.and.arrow.up", id: "result.share",
                          active: !store.savedFiles(in: batch).isEmpty, action: share)
            if let goal = milestoneGoal { milestoneCard(goal) }
            Button(action: next) {
                Label(L.t("result.next"), systemImage: "photo.on.rectangle.angled")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .padding(.horizontal, 8)
                    .foregroundStyle(Theme.action)
                    .background(Theme.peach, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("result.next")
            ActionTile(symbol: "list.bullet.rectangle", title: L.t("batch.details"), id: "result.details",
                       action: details)
        }
    }

    private var confirmation: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Theme.mintInk)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(L.f("batch.saved", batch.count)).font(.title2.bold())
                    .accessibilityIdentifier("result.saved")
                let pending = batch.items.count - batch.count
                if pending > 0 {
                    Text(L.f("result.pending", pending)).font(.subheadline).foregroundStyle(Theme.muted)
                        .accessibilityIdentifier("result.pending")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.mint.opacity(0.25), in: RoundedRectangle(cornerRadius: 16))
    }

    private var thumbnails: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            ForEach(Array(batch.savedItems.prefix(4).enumerated()), id: \.element.id) { index, item in
                AsyncPhoto(store: store, item: item, batch: batch.id, maxPixel: 480, saved: true,
                           readyID: "result.photo.\(index)") { image in
                    Image(uiImage: image).resizable().scaledToFit()
                }
                .frame(maxWidth: .infinity)
                .aspectRatio(4.0 / 3, contentMode: .fit)
                .background(Theme.peach, in: RoundedRectangle(cornerRadius: 12))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .topTrailing) {
                    if index == 3 && batch.count > 4 {
                        Text("+\(batch.count - 4)").font(.caption.bold())
                            .padding(6).background(.white, in: Capsule()).padding(5)
                    }
                }
            }
        }
        .padding(7)
        .paper()
    }

    private var milestoneGoal: Int? {
        if let reached = store.ledger.pendingMilestone { return reached }
        return [100, 1000].first { $0 > store.ledger.total }
    }

    private func milestoneCard(_ goal: Int) -> some View {
        Button {
            milestone(goal)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    IconRow(symbol: "flag.checkered",
                            title: store.ledger.total >= goal ? L.f("milestone.title", goal) : L.f("milestone.goal", goal))
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                        .padding(.trailing, 14).accessibilityHidden(true)
                }
                if store.ledger.total < goal {
                    ProgressView(value: Double(store.ledger.total), total: Double(goal)) {
                        Text(L.f("milestone.progress", store.ledger.total, goal)).font(.caption).foregroundStyle(Theme.muted)
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                }
            }
            .paper()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("result.milestone")
    }
}

struct CodePanel: View {
    let settings: StampSettings
    let close: () -> Void
    let apply: (StampSettings) -> Void
    @State private var input = ""
    @State private var imported: StampSettings?
    @State private var message: String?

    var body: some View {
        PanelPage(title: L.t("code.title"), close: close) {
            ShareLink(item: settings.code) {
                IconRow(symbol: "square.and.arrow.up", title: L.t("code.share")).paper()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("code.share")
            Button {
                UIPasteboard.general.string = settings.code
                message = L.t("code.copied")
            } label: {
                IconRow(symbol: "document.on.document", title: L.t("code.copy")).paper()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("code.copy")
            PasteButton(payloadType: String.self) { values in
                if let value = values.first { input = value }
            }
            .accessibilityIdentifier("code.paste")
            TextField("DS1:…", text: $input, axis: .vertical)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel(L.t("code.title"))
                .accessibilityIdentifier("code.input")
                .padding(12).paper()
                .onChange(of: input) { _, _ in imported = nil; message = nil }
            PrimaryAction(title: L.t("code.preview"), symbol: "eye", id: "code.preview") {
                imported = StampSettings.fromCode(input)
                message = imported == nil ? L.t("code.invalid") : nil
            }
            if let message {
                Text(message).font(.caption).foregroundStyle(Theme.action).accessibilityIdentifier("code.message")
            }
            if let imported {
                VStack(alignment: .leading, spacing: 7) {
                    StyleSample(style: imported.style, imported: imported)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    Text(imported.style.title).font(.headline).accessibilityIdentifier("code.previewed")
                    Text([imported.corner.title, imported.size.title, imported.format.label(.example)]
                        .joined(separator: " · ")).font(.caption).foregroundStyle(Theme.muted)
                }
                .padding(8).paper()
                PrimaryAction(title: L.t("action.apply"), symbol: "checkmark", id: "code.apply") { apply(imported) }
            }
        }
        .onAppear {
            if Launch.seed { input = ProcessInfo.processInfo.environment["DATESTAMP_TEST_CODE"] ?? "" }
        }
    }
}

enum StoreLink {
    static let support = "https://hgsldswk-alt.github.io/datestamp-support/"

    static var app: URL? {
        guard Int(Launch.appStoreID) != nil else { return nil }
        return URL(string: "https://apps.apple.com/app/id" + Launch.appStoreID)
    }

    static var review: URL? {
        app.flatMap { URL(string: $0.absoluteString + "?action=write-review") }
    }
}

struct MilestonePanel: View {
    let count: Int
    let progress: Int
    let close: () -> Void
    let dismiss: () -> Void
    @State private var cardFile: URL?

    var body: some View {
        PanelPage(title: L.t("milestone.heading"), close: close) {
            if progress < count {
                VStack(spacing: 12) {
                    Image("hero").resizable().scaledToFit().frame(height: 126).accessibilityHidden(true)
                    Text(L.f("milestone.goal", count)).font(.title2.bold())
                    ProgressView(value: Double(progress), total: Double(count)) {
                        Text(L.f("milestone.progress", progress, count)).font(.subheadline)
                    }
                }
                .padding(16)
                .paper()
            } else {
                Card(count: count, qr: qr)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(3.0/4, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                if let cardFile {
                    ShareLink(item: cardFile, message: Text(L.t("milestone.tags"))) {
                        IconRow(symbol: "square.and.arrow.up", title: L.t("milestone.share")).paper()
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("milestone.share")
                } else {
                    PrimaryAction(title: L.t("milestone.make"), symbol: "photo", id: "milestone.make") { make() }
                }
                TextAction(title: L.t("milestone.hide"), id: "milestone.hide", action: dismiss)
            }
        }
    }

    private var qr: UIImage? {
        guard let app = StoreLink.app else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(app.absoluteString.utf8)
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 5, y: 5)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    @MainActor private func make() {
        let renderer = ImageRenderer(content: Card(count: count, qr: qr).frame(width: 360, height: 480))
        renderer.scale = 3
        guard let data = renderer.uiImage?.pngData() else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("DateStamp-\(count).png")
        do { try data.write(to: url, options: .atomic); cardFile = url }
        catch { cardFile = nil }
    }

    private struct Card: View {
        let count: Int
        let qr: UIImage?

        var body: some View {
            GeometryReader { proxy in
                let scale = proxy.size.width / 360
                VStack(spacing: 8 * scale) {
                    Image("hero").resizable().scaledToFit().frame(height: 180 * scale).accessibilityHidden(true)
                    Text(count.formatted()).font(.system(size: 60 * scale, weight: .bold, design: .rounded))
                    Text(L.f("milestone.title", count)).font(.system(size: 20 * scale, weight: .semibold))
                        .multilineTextAlignment(.center)
                    if let qr {
                        Image(uiImage: qr).interpolation(.none).resizable().frame(width: 62 * scale, height: 62 * scale)
                            .padding(5 * scale).background(.white)
                    }
                    Text(L.t("milestone.tags"))
                        .font(.system(size: 13 * scale, weight: .semibold))
                        .multilineTextAlignment(.center)
                }
                .padding(18 * scale)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.cream)
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.orange, lineWidth: 3) }
                .padding(8 * scale)
                .background(LinearGradient(colors: [Theme.orange, Theme.peach], startPoint: .topLeading, endPoint: .bottomTrailing))
                .foregroundStyle(Theme.ink)
            }
        }
    }
}
