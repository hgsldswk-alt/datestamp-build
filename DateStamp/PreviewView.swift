import SwiftUI

struct PreviewView: View {
    @ObservedObject var store: BatchStore
    let batch: Batch
    let selected: UUID?
    let hasPro: Bool
    let back: () -> Void
    let select: (UUID) -> Void
    let style: (StampStyle) -> Void
    let editDates: () -> Void
    let fillAndSave: () -> Void
    let editCurrentDate: (PhotoItem) -> Void
    let compareStyles: () -> Void
    let details: () -> Void
    let extras: () -> Void
    let premium: () -> Void
    let save: () -> Void
    let share: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let photo {
                        mainPhoto(photo)
                        strip
                        dateRow(photo)
                    }
                    if !batch.missing.isEmpty { missing }
                    if batch.items.contains(where: \.live) {
                        Label(L.t("batch.live"), systemImage: "livephoto.slash").font(.caption)
                    }
                    if batch.items.contains(where: { $0.hdr && $0.canEdit }) { hdr }
                    tools
                    controls
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .frame(maxWidth: 540)
                .frame(maxWidth: .infinity)
            }
            footer
        }
        .screen()
    }

    private var settings: StampSettings { batch.snapshot?.settings ?? batch.settings }
    private var photo: PhotoItem? {
        batch.items.first(where: { $0.id == selected }) ?? batch.items.first
    }

    private var header: some View {
        HStack(spacing: 8) {
            IconAction(symbol: "chevron.left", title: L.t("action.back"), id: "preview.back", action: back)
                .disabled(store.busy)
            Text(L.t("preview.title")).font(.headline).frame(maxWidth: .infinity)
                .accessibilityIdentifier("preview.title")
            Text(L.f("batch.count", batch.items.count)).font(.caption.weight(.semibold))
                .foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }

    private func mainPhoto(_ photo: PhotoItem) -> some View {
        let pro = batch.snapshot?.pro ?? hasPro
        return AsyncPhoto(store: store, item: photo, batch: batch.id, maxPixel: 1200,
                          saved: photo.status == .saved, readyID: "preview.image") { image in
            if photo.status == .saved {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                StampArt(image: image, settings: settings, date: photo.date, place: PhotoFiles.place(photo),
                         custom: pro ? batch.snapshot?.customText ?? batch.custom : "", byline: !pro)
            }
        }
        .padding(4)
        .frame(maxWidth: .infinity)
        .frame(height: 280)
        .background(Theme.border, in: RoundedRectangle(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .accessibilityLabel(L.t("preview.photo"))
    }

    private var strip: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 7) {
                    ForEach(Array(batch.items.enumerated()), id: \.element.id) { index, item in
                        Button { select(item.id) } label: {
                            AsyncPhoto(store: store, item: item, batch: batch.id, maxPixel: 128,
                                       saved: item.status == .saved) { image in
                                Image(uiImage: image).resizable().scaledToFill()
                            }
                            .frame(width: 55, height: 46)
                            .background(Theme.peach)
                            .overlay(alignment: .bottomTrailing) {
                                if item.status == .saved || item.issue != nil || item.needsDate {
                                    Image(systemName: item.status == .saved ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(item.status == .saved ? Theme.mintInk : Theme.action)
                                        .padding(3)
                                        .background(.white, in: Circle())
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay {
                                if photo?.id == item.id {
                                    RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.action, lineWidth: 2)
                                }
                            }
                            .contentShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L.f("photo.index", index + 1))
                        .accessibilityAddTraits(photo?.id == item.id ? .isSelected : [])
                        .accessibilityIdentifier("preview.photo.\(index)")
                    }
                }
            }
            .scrollIndicators(.hidden)
            .frame(height: 46)
            if let index = batch.items.firstIndex(where: { $0.id == photo?.id }) {
                Text("\(index + 1) / \(batch.items.count)").font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
            }
        }
    }

    private func dateRow(_ photo: PhotoItem) -> some View {
        HStack(spacing: 8) {
            Text(L.t("preview.date")).font(.caption).foregroundStyle(Theme.muted)
            Text(photo.date.map { StampFormat.numeric.label($0) } ?? L.t("date.missing"))
                .font(.subheadline.weight(.semibold))
                .accessibilityIdentifier("preview.captureDate")
            Spacer(minLength: 0)
            if let date = photo.date {
                Text(date.source.title).font(.caption).foregroundStyle(Theme.mintInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if photo.canEdit && photo.filename != nil {
                IconAction(symbol: "pencil", title: L.t("date.add"), id: "preview.editDate") {
                    editCurrentDate(photo)
                }
                .disabled(store.busy)
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 44)
    }

    private var missing: some View {
        Button(action: editDates) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
                Text(L.f("batch.missing", batch.missing.count)).font(.caption.weight(.semibold))
                Spacer(minLength: 0)
                Text(L.t("date.add")).font(.subheadline.bold())
                Image(systemName: "chevron.right").font(.caption).accessibilityHidden(true)
            }
            .foregroundStyle(Theme.action)
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .background(Theme.peach, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(store.busy)
        .accessibilityIdentifier("preview.missing")
    }

    private var hdr: some View {
        Toggle(isOn: Binding(get: { batch.allowSDR }, set: { value in store.edit { $0.allowSDR = value } })) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L.t("hdr.allow")).font(.subheadline.weight(.semibold))
                Text(L.t("hdr.caption")).font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .padding(10)
        .paper(radius: 12)
        .disabled(store.busy)
        .accessibilityIdentifier("preview.sdr")
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 1) {
            choices("control.style", options: StampStyle.allCases.map { ($0.rawValue, $0.title) },
                    selected: settings.style.rawValue, prefix: "preview.style", select: { raw in
                if let value = StampStyle(rawValue: raw) { style(value) }
            })
            Divider()
            choices("control.corner", options: StampCorner.allCases.map { ($0.rawValue, $0.title) },
                    selected: settings.corner.rawValue, prefix: "preview.corner", select: { raw in
                if let value = StampCorner(rawValue: raw) { store.edit { $0.settings.corner = value } }
            })
            Divider()
            choices("control.size", options: StampSize.allCases.map { ($0.rawValue, $0.title) },
                    selected: settings.size.rawValue, prefix: "preview.size", select: { raw in
                if let value = StampSize(rawValue: raw) { store.edit { $0.settings.size = value } }
            })
            Divider()
            choices("control.format", options: StampFormat.allCases.map { ($0.rawValue, $0.label(.example)) },
                    selected: settings.format.rawValue, prefix: "preview.format", select: { raw in
                if let value = StampFormat(rawValue: raw) { store.edit { $0.settings.format = value } }
            })
            Divider()
            choices("control.color", options: StampColor.allCases.map { ($0.rawValue, $0.title) },
                    selected: settings.customHex.isEmpty ? settings.color.rawValue : "", prefix: "preview.color",
                    select: { raw in
                guard let value = StampColor(rawValue: raw) else { return }
                if value.premium && !(batch.snapshot?.pro ?? hasPro) { premium() }
                else { store.edit { $0.settings.color = value; $0.settings.customHex = "" } }
            })
            if batch.snapshot != nil {
                Text(L.t("batch.locked")).font(.caption).foregroundStyle(Theme.muted).padding(.top, 4)
            }
        }
        .padding(9)
        .paper()
        .disabled(store.busy || batch.snapshot != nil)
    }

    private var tools: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                ActionTile(symbol: "square.grid.2x2", title: L.t("styles.compare"), id: "preview.compare",
                           action: compareStyles)
                ActionTile(symbol: "slider.horizontal.3", title: L.t("extras.title"), id: "preview.extras",
                           action: extras)
            }
            GridRow {
                if !hasPro {
                    ActionTile(symbol: "lock.open", title: L.t("pay.title"), id: "preview.premium", action: premium)
                }
                if batch.items.contains(where: { $0.issue != nil || $0.status == .saved }) {
                    ActionTile(symbol: "list.bullet.rectangle", title: L.t("batch.details"), id: "preview.details",
                               action: details)
                }
            }
        }
        .disabled(store.busy)
    }

    private func choices(_ title: String, options: [(String, String)], selected: String, prefix: String,
                         select: @escaping (String) -> Void) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) {
                Text(L.t(title)).font(.caption.weight(.semibold)).frame(minWidth: 35, alignment: .leading)
                choicesRow(options, selected, prefix, select).fixedSize()
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(L.t(title)).font(.caption.weight(.semibold))
                ScrollView(.horizontal) { choicesRow(options, selected, prefix, select) }
                    .scrollIndicators(.hidden)
            }
        }
    }

    private func choicesRow(_ options: [(String, String)], _ selected: String, _ prefix: String,
                            _ select: @escaping (String) -> Void) -> some View {
        HStack(spacing: 4) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let active = option.0 == selected
                Button { select(option.0) } label: {
                    Text(option.1)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(active ? Theme.action : Theme.ink)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 6)
                        .background(active ? Theme.peach : Theme.cream, in: RoundedRectangle(cornerRadius: 7))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier(prefix + "." + option.0)
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 3) {
            if store.busy {
                ProgressView(value: Double(store.progress), total: Double(max(1, store.total))) {
                    Text(store.phase + " · \(store.progress) / \(store.total)").font(.caption)
                }
                .accessibilityIdentifier("preview.progress")
                PrimaryAction(title: L.t(store.stopping ? "batch.stopping" : "batch.stop"), symbol: "stop.circle",
                              id: "preview.stop", active: !store.stopping) { store.stop() }
            } else {
                if let notice = store.notice {
                    Text(notice).font(.caption).foregroundStyle(Theme.action).accessibilityIdentifier("preview.notice")
                }
                if store.permissionDenied {
                    PrimaryAction(title: L.t("batch.share"), symbol: "square.and.arrow.up", id: "preview.share",
                                  active: !store.shareURLs.isEmpty) { share() }
                    TextAction(title: L.t("action.retry"), id: "preview.retry", action: save)
                } else if !batch.missing.isEmpty {
                    PrimaryAction(title: L.f("batch.fillDates", batch.missing.count), symbol: "calendar.badge.plus",
                                  id: "preview.fillAndSave", action: fillAndSave)
                    if !batch.ready.isEmpty {
                        TextAction(title: L.f("batch.saveReady", batch.ready.count), id: "preview.save", action: save)
                    }
                } else {
                    PrimaryAction(title: L.f("batch.save", batch.ready.count), symbol: "square.and.arrow.down",
                                  id: "preview.save", active: !batch.ready.isEmpty, action: save)
                }
                Text(L.t("batch.copy")).font(.caption2).foregroundStyle(Theme.muted)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 7)
        .padding(.bottom, 3)
        .background(Theme.cream.ignoresSafeArea(edges: .bottom))
    }
}

struct AsyncPhoto<Content: View>: View {
    @ObservedObject var store: BatchStore
    let item: PhotoItem
    let batch: UUID
    let maxPixel: Int
    var saved = false
    var readyID: String? = nil
    @ViewBuilder let content: (UIImage) -> Content
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                if let readyID {
                    ZStack { content(image) }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(L.t("preview.photo"))
                        .accessibilityAddTraits(.isImage)
                        .accessibilityIdentifier(readyID)
                } else {
                    content(image).accessibilityHidden(true)
                }
            } else {
                Image(systemName: item.status == .saved ? "checkmark.circle" : "photo")
                    .foregroundStyle(item.status == .saved ? Theme.mintInk : Theme.muted)
                    .accessibilityHidden(true)
            }
        }
        .task(id: LoadKey(item: item.id, filename: item.filename, saved: saved)) {
            image = nil
            let loaded: UIImage?
            if saved { loaded = await store.savedThumbnail(item, batch: batch) }
            else { loaded = await store.thumbnail(item, batch: batch, maxPixel: maxPixel) }
            if !Task.isCancelled { image = loaded }
        }
    }

    private struct LoadKey: Equatable {
        let item: UUID
        let filename: String?
        let saved: Bool
    }
}
