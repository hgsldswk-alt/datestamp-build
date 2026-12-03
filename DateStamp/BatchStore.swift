import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct Batch: Identifiable, Codable {
    var id = UUID()
    var items: [PhotoItem]
    var settings: StampSettings
    var custom = ""
    var removeGPS = false
    var allowSDR = false
    var snapshot: ExportOptions?
    var completedAt: Date?
    var count: Int { items.filter { $0.status == .saved }.count }
    var savedItems: [PhotoItem] { items.filter { $0.status == .saved } }
    var missing: [PhotoItem] { items.filter(\.needsDate) }

    var ready: [PhotoItem] { ready(addingDatesFor: []) }

    func ready(addingDatesFor ids: Set<UUID>) -> [PhotoItem] {
        items.filter {
            $0.canEdit && $0.filename != nil && ($0.date != nil || ids.contains($0.id)) && (!$0.hdr || allowSDR)
                && ($0.issue != .encoding || $0.jpegFallback)
        }
    }
}

private struct Journal: Codable {
    var active: Batch?
    var history: [Batch] = []
    var ledger = ExportLedger()
}

private actor PhotoWorker {
    func inspect(_ url: URL, id: UUID, identifier: String?, live: Bool) throws -> PhotoItem {
        try PhotoFiles.read(url, id: id, asset: Library.asset(identifier), live: live)
    }

    func thumbnail(_ url: URL, maxPixel: Int) -> UIImage? {
        PhotoFiles.thumbnail(url, maxPixel: maxPixel)
    }

    func render(_ url: URL, item: PhotoItem, options: ExportOptions, folder: URL) throws -> URL {
        try PhotoFiles.output(source: url, item: item, options: options, in: folder)
    }

    func saveThumbnail(from output: URL, to destination: URL) {
        guard let image = PhotoFiles.thumbnail(output, maxPixel: 480),
              let data = image.jpegData(compressionQuality: 0.82) else { return }
        try? data.write(to: destination, options: .atomic)
    }
}

@MainActor
final class BatchStore: ObservableObject {
    @Published private var journal = Journal()
    @Published private(set) var busy = false
    @Published private(set) var stopping = false
    @Published private(set) var progress = 0
    @Published private(set) var total = 0
    @Published private(set) var phase = ""
    @Published private(set) var permissionDenied = false
    @Published private(set) var shareURLs: [URL] = []
    @Published var notice: String?
    private let root: URL
    private let worker = PhotoWorker()
    private let thumbs = NSCache<NSString, UIImage>()

    var batch: Batch? { journal.active }
    var ledger: ExportLedger { journal.ledger }
    var history: [Batch] {
        guard let active = batch, active.count > 0 else { return journal.history }
        return [active] + journal.history
    }
    var recentBatches: [Batch] { Array(history.filter { $0.count > 0 }.prefix(3)) }

    init() {
        let base = Launch.seed ? FileManager.default.temporaryDirectory : .applicationSupportDirectory
        root = base.appendingPathComponent(Launch.seed ? UUID().uuidString : "DateStamp", isDirectory: true)
        thumbs.totalCostLimit = 24 * 1024 * 1024
        do {
            try prepareFolder(root)
            let file = root.appendingPathComponent("journal.json")
            if FileManager.default.fileExists(atPath: file.path) {
                journal = try JSONDecoder().decode(Journal.self, from: Data(contentsOf: file))
            }
            if !Launch.seed {
                journal.ledger.mergeTastes(TasteVault.read())
                if !journal.ledger.tasted.isEmpty { TasteVault.save(journal.ledger.tasted) }
            }
            if var restored = batch {
                for index in restored.items.indices {
                    switch restored.items[index].status {
                    case .rendering: restored.items[index].status = .ready
                    case .submitting:
                        restored.items[index].status = .uncertain
                        restored.items[index].issue = .uncertain
                    default: break
                    }
                }
                replace(restored)
            }
        } catch {
            notice = L.t("issue.storage")
        }
    }

    private var sharedFolder: URL { root.appendingPathComponent("Share", isDirectory: true) }
    private var thumbnailRoot: URL { root.appendingPathComponent("Recent", isDirectory: true) }

    private func prepareFolder(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var url = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    @discardableResult
    private func commit(_ next: Journal) -> Bool {
        do {
            try JSONEncoder().encode(next).write(to: root.appendingPathComponent("journal.json"), options: .atomic)
            journal = next
            return true
        } catch {
            notice = L.t("issue.storage")
            return false
        }
    }

    @discardableResult
    private func replace(_ batch: Batch?) -> Bool {
        var next = journal
        next.active = batch
        return commit(next)
    }

    func importPhotos(_ results: [PHPickerResult], settings: StampSettings, entitlement: Entitlement) async {
        guard !busy, entitlement.allows(count: results.count), await startImport(count: results.count, settings: settings),
              let id = batch?.id else { return }
        defer { busy = false }
        for result in results {
            guard !stopping else { break }
            let itemID = UUID()
            let url = source(itemID, batch: id)
            let live = result.itemProvider.hasItemConformingToTypeIdentifier("com.apple.live-photo")
            do {
                try await Library.source(result, at: url)
                let item = try await worker.inspect(url, id: itemID, identifier: result.assetIdentifier, live: live)
                guard append(item) else { break }
            } catch {
                try? FileManager.default.removeItem(at: url)
                let issue = PhotoIssue.fileError(error, otherwise: .unreadable)
                guard append(PhotoItem(id: itemID, status: .failed, issue: issue)) else { break }
            }
            progress += 1
        }
    }

    func replaceUnavailable(_ itemID: UUID, with result: PHPickerResult) async {
        guard !busy, let active = batch, let index = active.items.firstIndex(where: { $0.id == itemID }),
              active.items[index].filename == nil, active.items[index].status == .failed else { return }
        busy = true
        stopping = false
        progress = 0
        total = 1
        phase = L.t("batch.loading")
        notice = nil
        defer { busy = false }
        let file = source(itemID, batch: active.id)
        do {
            try await Library.source(result, at: file)
            let live = result.itemProvider.hasItemConformingToTypeIdentifier("com.apple.live-photo")
            let item = try await worker.inspect(file, id: itemID, identifier: result.assetIdentifier, live: live)
            var updated = active
            updated.items[index] = item
            if !replace(updated) { try? FileManager.default.removeItem(at: file) }
            progress = 1
        } catch {
            try? FileManager.default.removeItem(at: file)
            mark(itemID, .failed, PhotoIssue.fileError(error, otherwise: .unavailable))
        }
    }

    func importSeed(settings: StampSettings) async {
        #if DEBUG
        guard Launch.seed, !busy, await startImport(count: 4, settings: settings), let id = batch?.id else { return }
        defer { busy = false }
        let samples = ["coast", "coffee", "dog", "location"]
        for (index, name) in samples.enumerated() {
            let itemID = UUID()
            let url = source(itemID, batch: id)
            let exif = index == 3 ? nil : "2026:11:\(29-index) 16:45:00"
            do {
                try PhotoFiles.writeSeed(named: name, date: exif, destination: url)
                var item = try await worker.inspect(url, id: itemID, identifier: nil, live: false)
                if index == 2 { item.location = GPS(35.319, 139.55) }
                guard append(item) else { break }
            } catch {
                guard append(PhotoItem(id: itemID, status: .failed, issue: .unreadable)) else { break }
            }
            progress += 1
        }
        #endif
    }

    func seedRecentHistory() async {
        #if DEBUG
        guard Launch.screenshots, batch == nil else { return }
        await importSeed(settings: StampSettings())
        if let batch {
            manualDate(.example, ids: Set(batch.missing.map(\.id)))
            _ = await export(pro: false)
        }
        notice = nil
        #endif
    }

    private func startImport(count: Int, settings: StampSettings) async -> Bool {
        busy = true
        stopping = false
        progress = 0
        total = count
        phase = L.t("batch.loading")
        permissionDenied = false
        notice = nil
        let old = batch
        let nextBatch = Batch(items: [], settings: settings)
        do {
            try prepareFolder(folder(nextBatch.id))
        } catch {
            notice = L.t("issue.storage")
            busy = false
            return false
        }
        var next = journal
        if var old, old.count > 0 || old.items.contains(where: { $0.status == .uncertain }) {
            old.snapshot = nil
            old.custom = ""
            for index in old.items.indices {
                old.items[index].filename = nil
                old.items[index].outputFilename = nil
                old.items[index].location = nil
                old.items[index].place = ""
                old.items[index].originalDate = nil
                old.items[index].manualDate = nil
            }
            next.history = Array(([old] + next.history).prefix(12))
        }
        next.active = nextBatch
        guard commit(next) else {
            busy = false
            return false
        }
        if let old { try? FileManager.default.removeItem(at: folder(old.id)) }
        pruneRecentThumbnails()
        clearShare()
        return true
    }

    private func append(_ item: PhotoItem) -> Bool {
        guard var batch else { return false }
        batch.items.append(item)
        return replace(batch)
    }

    @discardableResult
    func edit(_ action: (inout Batch) -> Void) -> Bool {
        guard !busy, var batch else { return false }
        action(&batch)
        guard replace(batch) else { return false }
        clearShare()
        return true
    }

    @discardableResult
    func manualDate(_ date: CaptureDate?, ids: Set<UUID>) -> Bool {
        edit { batch in
            for index in batch.items.indices where ids.contains(batch.items[index].id) && batch.items[index].canEdit {
                let id = batch.items[index].id
                batch.items[index].manualDate = date
                batch.snapshot?.outputDates.removeValue(forKey: id)
            }
        }
    }

    func thumbnail(_ item: PhotoItem, batch id: UUID, maxPixel: Int) async -> UIImage? {
        guard let name = item.filename else { return nil }
        let key = "\(item.id)-\(maxPixel)" as NSString
        return await cachedThumbnail(folder(id).appendingPathComponent(name), key: key, maxPixel: maxPixel)
    }

    func savedThumbnail(_ item: PhotoItem, batch id: UUID) async -> UIImage? {
        let file = thumbnailFile(item.id, batch: id)
        let key = "saved-\(item.id)" as NSString
        if FileManager.default.fileExists(atPath: file.path) {
            return await cachedThumbnail(file, key: key, maxPixel: 480)
        }
        guard let output = savedFile(item, batch: id) else { return nil }
        return await cachedThumbnail(output, key: key, maxPixel: 480)
    }

    func recentThumbnailItem(in batch: Batch) -> PhotoItem? {
        batch.savedItems.first { FileManager.default.fileExists(atPath: thumbnailFile($0.id, batch: batch.id).path) }
            ?? batch.savedItems.first
    }

    func savedFiles(in batch: Batch) -> [URL] {
        batch.savedItems.compactMap { savedFile($0, batch: batch.id) }
    }

    private func savedFile(_ item: PhotoItem, batch id: UUID) -> URL? {
        guard let name = item.outputFilename else { return nil }
        let file = folder(id).appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    private func cachedThumbnail(_ file: URL, key: NSString, maxPixel: Int) async -> UIImage? {
        if let image = thumbs.object(forKey: key) { return image }
        if let image = await worker.thumbnail(file, maxPixel: maxPixel), let cg = image.cgImage {
            thumbs.setObject(image, forKey: key, cost: cg.bytesPerRow * cg.height)
            return image
        }
        return nil
    }

    func stop() { if busy { stopping = true } }

    func export(pro: Bool, onlyFailed: Bool = false) async -> Bool {
        guard !busy, let batch else { return false }
        let candidates = batch.ready.filter { !onlyFailed || $0.status == .failed }
        guard !candidates.isEmpty else { return false }
        let settings = batch.snapshot?.settings ?? batch.settings
        guard batch.snapshot != nil || ledger.allows(settings.style, pro: pro),
              batch.items.count <= (pro || batch.snapshot?.pro == true ? 200 : 10) else { return false }
        let frozenPro = batch.snapshot?.pro ?? pro

        busy = true
        stopping = false
        defer { busy = false }
        permissionDenied = false
        notice = nil
        progress = 0
        total = candidates.count
        phase = L.t("batch.rendering")
        let authorized = Launch.seed ? true : await Library.authorizeSave()
        permissionDenied = !authorized

        var options = batch.snapshot ?? ExportOptions(settings: settings, pro: frozenPro, customText: batch.custom,
                                                      removeGPS: batch.removeGPS, allowSDR: batch.allowSDR)
        options.allowSDR = batch.allowSDR
        for item in candidates where options.outputDates[item.id] == nil {
            options.outputDates[item.id] = item.exportDate
        }
        let retain = !authorized
        let outputFolder = retain ? sharedFolder : folder(batch.id)
        let classicShare = retain && !frozenPro && settings.style.premium
        if classicShare { options.settings.style = .film }
        do {
            if retain { clearShare() }
            try prepareFolder(outputFolder)
        } catch {
            notice = L.t("issue.storage")
            return false
        }
        if !retain { try? prepareFolder(thumbnailFolder(batch.id)) }

        for item in candidates {
            guard !stopping else { break }
            guard let name = item.filename, mark(item.id, .rendering) else { break }
            var output: URL?
            var keepOutput = false
            defer {
                if !retain, !keepOutput, let output { try? FileManager.default.removeItem(at: output) }
            }
            do {
                phase = L.t("batch.rendering")
                let file = try await worker.render(folder(batch.id).appendingPathComponent(name),
                                                   item: item, options: options, folder: outputFolder)
                output = file
                if retain {
                    shareURLs.append(file)
                    guard mark(item.id, .failed, .permission) else { break }
                } else if stopping {
                    guard mark(item.id, .ready) else { break }
                } else {
                    phase = L.t("batch.writing")
                    guard mark(item.id, .submitting, snapshot: options) else { break }
                    if !Launch.seed {
                        try await Library.save(file, date: options.outputDates[item.id],
                                               location: options.removeGPS ? nil : item.location)
                    } else {
                        await Task.yield()
                    }
                    guard confirm(item.id, output: file, options: options) else {
                        showMemoryUncertainty(item.id)
                        break
                    }
                    keepOutput = true
                    if (self.batch?.count ?? 0) <= 4 {
                        await worker.saveThumbnail(from: file, to: thumbnailFile(item.id, batch: batch.id))
                    }
                    try? FileManager.default.removeItem(at: folder(batch.id).appendingPathComponent(name))
                }
            } catch {
                guard mark(item.id, .failed, PhotoIssue.fileError(error, otherwise: .write)) else { break }
            }
            progress += 1
        }

        let count = (self.batch?.count ?? 0) - batch.count
        if !authorized {
            notice = L.t(classicShare ? "batch.premiumShare" : "issue.permission")
        } else if count > 0 {
            pruneRecentThumbnails()
            let pending = batch.items.count - (self.batch?.count ?? 0)
            notice = pending == 0 ? L.f("batch.saved", count) : L.f("batch.partial", count, pending)
        }
        return count > 0 && !stopping
    }

    @discardableResult
    private func mark(_ id: UUID, _ status: PhotoItem.Status, _ issue: PhotoIssue? = nil,
                      snapshot: ExportOptions? = nil) -> Bool {
        guard var batch, let index = batch.items.firstIndex(where: { $0.id == id }) else { return false }
        batch.items[index].status = status
        batch.items[index].issue = issue
        if let snapshot { batch.snapshot = snapshot }
        if status == .failed, batch.count == 0,
           !batch.items.contains(where: { $0.status == .uncertain || $0.status == .submitting }) {
            batch.snapshot = nil
        }
        return replace(batch)
    }

    private func confirm(_ id: UUID, output: URL, options: ExportOptions) -> Bool {
        var next = journal
        guard var batch = next.active, let index = batch.items.firstIndex(where: { $0.id == id }),
              batch.items[index].status == .submitting else { return false }
        let previousTastes = next.ledger.tasted
        next.ledger.success(style: options.settings.style, pro: options.pro, newBatch: batch.count == 0)
        batch.items[index].status = .saved
        batch.items[index].issue = nil
        batch.items[index].filename = nil
        batch.items[index].outputFilename = output.lastPathComponent
        batch.completedAt = .now
        next.active = batch
        guard commit(next) else { return false }
        if !Launch.seed && previousTastes != next.ledger.tasted { TasteVault.save(next.ledger.tasted) }
        return true
    }

    private func showMemoryUncertainty(_ id: UUID) {
        guard var batch, let index = batch.items.firstIndex(where: { $0.id == id }) else { return }
        batch.items[index].status = .uncertain
        batch.items[index].issue = .uncertain
        journal.active = batch
    }

    func clearShare() {
        shareURLs = []
        try? FileManager.default.removeItem(at: sharedFolder)
    }

    func dismissMilestone(_ count: Int) {
        var next = journal
        next.ledger.dismissMilestone(count)
        commit(next)
    }

    func takeRating(version: String) -> Bool {
        guard !Launch.seed, !busy, ledger.shouldRate(version: version) else { return false }
        var next = journal
        next.ledger.rated(version: version)
        return commit(next)
    }

    private func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    private func source(_ item: UUID, batch: UUID) -> URL { folder(batch).appendingPathComponent(item.uuidString) }

    private func thumbnailFolder(_ id: UUID) -> URL { thumbnailRoot.appendingPathComponent(id.uuidString, isDirectory: true) }
    private func thumbnailFile(_ item: UUID, batch: UUID) -> URL {
        thumbnailFolder(batch).appendingPathComponent(item.uuidString).appendingPathExtension("jpg")
    }

    private func pruneRecentThumbnails() {
        let keep = Set(recentBatches.map { $0.id.uuidString })
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: thumbnailRoot, includingPropertiesForKeys: nil
        )) ?? []
        for folder in folders where !keep.contains(folder.lastPathComponent) {
            try? FileManager.default.removeItem(at: folder)
        }
    }
}
