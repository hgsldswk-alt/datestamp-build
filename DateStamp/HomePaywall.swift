import SwiftUI

struct HomeView: View {
    @ObservedObject var store: BatchStore
    let settings: () -> Void
    let choose: (StampStyle?) -> Void
    let resume: () -> Void
    let history: (Batch) -> Void
    let milestone: (Int) -> Void
    let premium: (() -> Void)?
    let batchLimit: Int

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text(L.t("app.name")).font(.title.bold()).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 4)
                    IconAction(symbol: "gearshape", title: L.t("settings.title"), id: "home.settings", action: settings)
                }
                HeroCard { heroPhoto }
                if let notice = store.notice {
                    Text(notice).font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.mintInk)
                        .accessibilityIdentifier("home.notice")
                }
                PrimaryAction(title: L.t("home.choose"), symbol: "photo.on.rectangle.angled", id: "home.choose",
                              active: !store.busy) { choose(nil) }

                if let batch = store.batch, batch.items.contains(where: { $0.canEdit && $0.status != .saved }) {
                    row("arrow.uturn.forward", L.t("home.resume"), id: "home.resume", action: resume)
                }
                recentBatches
                VStack(alignment: .leading, spacing: 8) {
                    Text(L.t("home.styles")).font(.headline).accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(StampStyle.allCases, id: \.self) { style in
                            Button { choose(style) } label: {
                                VStack(alignment: .leading, spacing: 0) {
                                    StyleSample(style: style)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                        .padding([.horizontal, .top], 6)
                                    HStack(spacing: 4) {
                                        Text(style.title).font(.subheadline.weight(.semibold))
                                        Spacer(minLength: 0)
                                        if style.premium && premium != nil {
                                            Image(systemName: "lock").foregroundStyle(Theme.action).accessibilityHidden(true)
                                        } else if !style.premium {
                                            Image(systemName: "checkmark").foregroundStyle(Theme.mintInk).accessibilityHidden(true)
                                        }
                                    }
                                    .frame(minHeight: 44)
                                    .padding(.horizontal, 10)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                .paper(radius: 14)
                                .contentShape(RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("home.style." + style.rawValue)
                        }
                    }
                }
                if let count = store.ledger.pendingMilestone {
                    row("sparkles", L.f("milestone.title", count), id: "home.milestone") { milestone(count) }
                }
                if let premium {
                    row("lock.open", L.t("pay.title"), subtitle: L.f("batch.limit", batchLimit),
                        id: "home.premium", action: premium)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: 540)
            .frame(maxWidth: .infinity)
        }
        .screen()
    }

    @ViewBuilder private var heroPhoto: some View {
        if let batch = store.recentBatches.first, let item = store.recentThumbnailItem(in: batch) {
            AsyncPhoto(store: store, item: item, batch: batch.id, maxPixel: 480, saved: true) { image in
                Image(uiImage: image).resizable().scaledToFill()
            }
            .accessibilityIdentifier("home.heroRecent")
        } else {
            StyleSample(style: .film).scaledToFill().accessibilityIdentifier("home.heroSample")
        }
    }

    private var recentBatches: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L.t("home.recent")).font(.headline).accessibilityAddTraits(.isHeader)
            let batches = store.recentBatches
            if batches.isEmpty {
                HStack(spacing: 12) {
                    EmptyIllustration()
                    Text(L.t("home.recentEmpty")).font(.subheadline).foregroundStyle(Theme.muted)
                    Spacer(minLength: 0)
                }
                .padding(10)
                .paper()
            } else {
                ForEach(Array(batches.enumerated()), id: \.element.id) { index, batch in
                    recentCard(batch, index: index)
                }
            }
        }
    }

    private func recentCard(_ batch: Batch, index: Int) -> some View {
        Button { history(batch) } label: {
            HStack(spacing: 11) {
                if let item = store.recentThumbnailItem(in: batch) {
                    AsyncPhoto(store: store, item: item, batch: batch.id, maxPixel: 480, saved: true) { image in
                        Image(uiImage: image).resizable().scaledToFill()
                    }
                    .frame(width: 70, height: 52)
                    .background(Theme.peach)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(L.f("batch.saved", batch.count)).font(.subheadline.weight(.semibold))
                    if let date = batch.completedAt {
                        Text(date.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption).foregroundStyle(Theme.muted)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
            .padding(9)
            .padding(.trailing, 5)
            .paper()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.recent.\(index)")
    }

    private func row(_ symbol: String, _ title: String, subtitle: String? = nil, id: String,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 0) {
                IconRow(symbol: symbol, title: title, subtitle: subtitle, mint: symbol == "checkmark")
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).padding(.trailing, 14)
            }
            .paper()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

}

struct Paywall: View {
    @ObservedObject var purchases: Purchases
    let close: () -> Void
    let rows = [("textformat", "styles"), ("square.stack", "batch"), ("mappin", "place"), ("viewfinder", "mark")]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                IconAction(symbol: "xmark", title: L.t("action.close"), id: "pay.close", action: close)
            }
            .padding(.horizontal, 16)
            ScrollView {
                VStack(spacing: 12) {
                    Image("hero").resizable().scaledToFit().frame(height: 129)
                        .frame(maxWidth: 225).padding(.vertical, 8)
                        .background(Theme.peach, in: RoundedRectangle(cornerRadius: 18))
                        .accessibilityHidden(true)
                    Text(L.t("pay.title")).font(.title.bold()).multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    Text(L.t("pay.caption")).font(.subheadline).foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center)
                    comparison
                    Text(L.t("pay.taste")).font(.caption).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    price
                    if let message = purchases.message {
                        Text(message).font(.caption).foregroundStyle(Theme.action)
                            .accessibilityIdentifier("pay.message")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 8)
                .frame(maxWidth: 540)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    PrimaryAction(title: L.t("pay.title"), symbol: "lock.open", id: "pay.buy",
                                  active: purchases.displayPrice != nil && !purchases.busy) {
                        Task { await purchases.buy() }
                    }
                    HStack(spacing: 14) {
                        TextAction(title: L.t("pay.continue"), id: "pay.continue", action: close)
                        Spacer(minLength: 0)
                        TextAction(title: L.t("pay.restore"), id: "pay.restore") { Task { await purchases.restore() } }
                            .disabled(purchases.busy)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .background(Theme.cream.ignoresSafeArea(edges: .bottom))
            }
        }
        .screen()
        .task { await purchases.loadProduct() }
    }

    private var comparison: some View {
        Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 5) {
            GridRow {
                Text(L.t("pay.feature")).frame(maxWidth: .infinity, alignment: .leading)
                Text(L.t("pay.free")).frame(maxWidth: .infinity, alignment: .leading)
                Text(L.t("pay.pro")).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.caption.weight(.bold))
            .foregroundStyle(Theme.action)
            ForEach(rows.indices, id: \.self) { index in
                let row = rows[index]
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    HStack(spacing: 5) {
                        Image(systemName: row.0)
                            .frame(width: 28, height: 29)
                            .background(index.isMultiple(of: 2) ? Theme.peach : Theme.mint.opacity(0.27),
                                        in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(index.isMultiple(of: 2) ? Theme.action : Theme.mintInk)
                            .accessibilityHidden(true)
                        Text(L.t("pay." + row.1)).fontWeight(.semibold)
                    }
                    Text(L.t("pay." + row.1 + ".free")).foregroundStyle(Theme.muted)
                    Text(L.t("pay." + row.1 + ".pro")).fontWeight(.semibold).foregroundStyle(Theme.mintInk)
                }
                .font(.caption)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
        .paper()
    }

    private var price: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let price = purchases.displayPrice {
                Text(price).font(.title3.bold()).accessibilityIdentifier("pay.price")
            } else if purchases.loading {
                ProgressView().accessibilityLabel(L.t("purchase.loading"))
            } else {
                TextAction(title: L.t("action.retry"), id: "pay.retry") { Task { await purchases.loadProduct() } }
            }
            Text(L.t("pay.once")).font(.caption).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
