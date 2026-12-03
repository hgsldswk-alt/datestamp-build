import SwiftUI
import UIKit

enum Theme {
    static let cream = Color(red: 1, green: 246/255, blue: 234/255)
    static let ink = Color(red: 59/255, green: 42/255, blue: 32/255)
    static let muted = Color(red: 112/255, green: 83/255, blue: 66/255)
    static let orange = Color(red: 242/255, green: 153/255, blue: 74/255)
    static let action = Color(red: 169/255, green: 71/255, blue: 27/255)
    static let mint = Color(red: 108/255, green: 197/255, blue: 176/255)
    static let mintInk = Color(red: 17/255, green: 86/255, blue: 73/255)
    static let peach = Color(red: 255/255, green: 232/255, blue: 207/255)
    static let border = Color(red: 235/255, green: 217/255, blue: 200/255)
}

extension View {
    func paper(radius: CGFloat = 18) -> some View {
        background(.white, in: RoundedRectangle(cornerRadius: radius))
            .shadow(color: Theme.ink.opacity(0.07), radius: 12, y: 4)
    }

    func screen() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.cream.ignoresSafeArea())
            .foregroundStyle(Theme.ink)
            .tint(Theme.action)
    }
}

struct PrimaryAction: View {
    let title: String
    let symbol: String
    let id: String
    var active = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.headline)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 52)
                .padding(.horizontal, 8)
                .foregroundStyle(.white)
                .background(active ? Theme.action : Theme.muted, in: RoundedRectangle(cornerRadius: 14))
                .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .disabled(!active)
        .accessibilityIdentifier(id)
    }
}

struct TextAction: View {
    let title: String
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.action)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

struct IconAction: View {
    let symbol: String
    let title: String
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(.white, in: RoundedRectangle(cornerRadius: 13))
                .contentShape(RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}

struct IconRow: View {
    let symbol: String
    let title: String
    var subtitle: String? = nil
    var mint = false

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(mint ? Theme.mintInk : Theme.action)
                .frame(width: 38, height: 38)
                .background(mint ? Theme.mint.opacity(0.27) : Theme.peach, in: RoundedRectangle(cornerRadius: 11))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(Theme.muted) }
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

struct ActionTile: View {
    let symbol: String
    let title: String
    let id: String
    var mint = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            IconRow(symbol: symbol, title: title, mint: mint).paper()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

struct EmptyIllustration: View {
    var body: some View {
        ZStack {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 33, weight: .medium))
                .foregroundStyle(Theme.action)
            Image(systemName: "calendar.circle.fill")
                .font(.system(size: 19))
                .foregroundStyle(Theme.mintInk)
                .offset(x: 19, y: 12)
            Image(systemName: "sparkle")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.orange)
                .offset(x: 20, y: -16)
        }
        .frame(width: 60, height: 52)
        .accessibilityHidden(true)
    }
}

struct ScreenHeader: View {
    let title: String
    let close: () -> Void
    var id = "sheet.close"

    var body: some View {
        HStack {
            IconAction(symbol: "xmark", title: L.t("action.close"), id: id, action: close)
            Text(title).font(.headline).frame(maxWidth: .infinity)
            Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

struct StampArt: View {
    let image: UIImage
    let settings: StampSettings
    let date: CaptureDate?
    var place = ""
    var custom = ""
    var byline = false
    var sample = false
    var typeScale: CGFloat = 1

    var body: some View {
        Group {
            if sample {
                GeometryReader { proxy in
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .overlay { ink }
                }
                .aspectRatio(16.0 / 9, contentMode: .fit)
            } else {
                Image(uiImage: image).resizable().scaledToFit().overlay { ink }
            }
        }
        .accessibilityHidden(true)
    }

    private var ink: some View {
        Canvas { context, size in
            context.withCGContext { cg in
                cg.saveGState()
                UIGraphicsPushContext(cg)
                StampInk.draw(in: size, settings: settings, date: date, place: place, custom: custom,
                              byline: byline, typeScale: sample ? 1.8 : typeScale)
                UIGraphicsPopContext()
                cg.restoreGState()
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct StyleSample: View {
    let style: StampStyle
    var imported: StampSettings?

    var body: some View {
        if let photo = UIImage(named: style.sample) {
            let day: Int = [StampStyle.film: 29, .fine: 28, .handwritten: 21, .location: 18][style] ?? 29
            let date = CaptureDate.fromEXIF("2026:11:\(day) 12:00:00", offset: "+09:00")
            StampArt(image: photo, settings: imported ?? StampSettings(style: style, size: .large, format: style.sampleFormat),
                     date: date, place: L.t("sample.place"), sample: imported == nil)
        }
    }
}

struct HeroCard<Photo: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let photo: () -> Photo

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) { copy; illustration }
            } else {
                HStack(spacing: 4) { copy; Spacer(minLength: 0); illustration.frame(maxWidth: 138) }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [Theme.peach, Color(red: 255/255, green: 195/255, blue: 139/255)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 18))
    }

    private var copy: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L.t("home.hero")).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
            Text(L.t("home.heroCaption")).font(.subheadline).foregroundStyle(Theme.muted)
        }
    }

    private var illustration: some View {
        photo()
            .frame(width: 138, height: 130)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.7), lineWidth: 2))
            .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            .accessibilityHidden(true)
    }
}
