import Foundation

enum L {
    static func t(_ key: String) -> String { NSLocalizedString(key, comment: "") }

    static func f(_ key: String, _ values: CVarArg...) -> String {
        String(format: t(key), locale: Locale.current, arguments: values)
    }

    static var locale: Locale {
        Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
    }
}

enum StampStyle: String, Codable, CaseIterable {
    case film, fine, handwritten, location, typewriter, rounded, serif, condensed, marker, chalk, lcd, bold
    var premium: Bool { self != .film }
    var title: String { L.t("style." + rawValue) }

    var sample: String {
        switch self {
        case .film, .lcd, .condensed: return "coast"
        case .fine, .serif, .typewriter: return "coffee"
        case .handwritten, .marker, .chalk: return "dog"
        case .location, .rounded, .bold: return "location"
        }
    }

    var sampleFormat: StampFormat {
        switch self {
        case .film, .location, .lcd: return .film
        case .fine, .serif: return .month
        case .handwritten, .marker, .chalk, .rounded: return .numeric
        case .typewriter: return .iso
        case .condensed, .bold: return .dayFirst
        }
    }
}

enum StampCorner: String, Codable, CaseIterable {
    case topLeft, topCenter, topRight, bottomLeft, bottomCenter, bottomRight
    var title: String { L.t("corner." + rawValue) }
    var right: Bool { self == .topRight || self == .bottomRight }
    var center: Bool { self == .topCenter || self == .bottomCenter }
    var bottom: Bool { self == .bottomLeft || self == .bottomCenter || self == .bottomRight }
}

enum StampMargin: String, Codable, CaseIterable {
    case tight, normal, wide
    var title: String { L.t("margin." + rawValue) }
    var ratio: CGFloat {
        switch self {
        case .tight: return 0.02
        case .normal: return 0.04
        case .wide: return 0.07
        }
    }
}

enum StampColor: String, Codable, CaseIterable {
    case auto, white, black, amber, yellow, red, sage, rose, slate, sand
    var title: String { L.t("color." + rawValue) }
    var premium: Bool { self != .auto }
    var rgb: (Double, Double, Double)? {
        switch self {
        case .auto: return nil
        case .white: return (1, 1, 1)
        case .black: return (0.08, 0.08, 0.08)
        case .amber: return (1, 0.60, 0.25)
        case .yellow: return (1, 0.84, 0.2)
        case .red: return (0.93, 0.2, 0.16)
        case .sage: return (0.62, 0.70, 0.58)
        case .rose: return (0.85, 0.62, 0.62)
        case .slate: return (0.56, 0.64, 0.74)
        case .sand: return (0.86, 0.78, 0.64)
        }
    }
}

enum StampOpacity: String, Codable, CaseIterable {
    case full, high, mid
    var title: String { L.t("opacity." + rawValue) }
    var value: Double {
        switch self {
        case .full: return 1
        case .high: return 0.8
        case .mid: return 0.6
        }
    }
}

enum StampSize: String, Codable, CaseIterable {
    case small, medium, large
    var title: String { L.t("size." + rawValue) }

    func points(width: CGFloat, height: CGFloat) -> CGFloat {
        let ratio: CGFloat
        switch self {
        case .small: ratio = 0.025
        case .medium: ratio = 0.045
        case .large: ratio = 0.05
        }
        return min(width, height) * ratio
    }
}

enum StampFormat: String, Codable, CaseIterable {
    case film, filmQuote, numeric, iso, us, dayFirst, month, filmTime, numericTime, usTime, time24, time12

    var hasTime: Bool { [.filmTime, .numericTime, .usTime, .time24, .time12].contains(self) }

    func label(_ date: CaptureDate, locale: Locale = L.locale) -> String {
        let formatter = DateFormatter()
        formatter.locale = self == .month ? locale : Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = date.displayZone
        switch self {
        case .film: formatter.dateFormat = "yy MM dd"
        case .filmQuote: formatter.dateFormat = "''yy MM dd"
        case .numeric: formatter.dateFormat = "yyyy.MM.dd"
        case .iso: formatter.dateFormat = "yyyy-MM-dd"
        case .us: formatter.dateFormat = "MM/dd/yyyy"
        case .dayFirst: formatter.dateFormat = "dd.MM.yyyy"
        case .filmTime: formatter.dateFormat = "yy MM dd  HH:mm"
        case .numericTime: formatter.dateFormat = "yyyy.MM.dd HH:mm"
        case .usTime: formatter.dateFormat = "MM/dd/yyyy h:mm a"
        case .time24: formatter.dateFormat = "HH:mm"
        case .time12: formatter.dateFormat = "h:mm a"
        case .month:
            if locale.language.languageCode?.identifier == "en" {
                formatter.dateFormat = "MMM d yyyy"
            } else {
                formatter.setLocalizedDateFormatFromTemplate("yMMMd")
            }
        }
        return formatter.string(from: date.instant)
    }
}

enum StampFont: String, Codable {
    case segments, thin, script, typewriter, rounded, serif, condensed, marker, chalk, heavy
}

struct StampSettings: Equatable, Codable {
    var style = StampStyle.film
    var corner = StampCorner.bottomRight
    var size = StampSize.medium
    var format = StampFormat.film
    var margin = StampMargin.normal
    var color = StampColor.auto
    var customHex = ""
    var stroke = true
    var shadow = false
    var background = false
    var opacity = StampOpacity.full

    init(style: StampStyle = .film, corner: StampCorner = .bottomRight, size: StampSize = .medium,
         format: StampFormat = .film, margin: StampMargin = .normal, color: StampColor = .auto,
         customHex: String = "", stroke: Bool = true, shadow: Bool = false, background: Bool = false,
         opacity: StampOpacity = .full) {
        self.style = style
        self.corner = corner
        self.size = size
        self.format = format
        self.margin = margin
        self.color = color
        self.customHex = customHex
        self.stroke = stroke
        self.shadow = shadow
        self.background = background
        self.opacity = opacity
    }

    private enum CodingKeys: String, CodingKey {
        case style, corner, size, format, margin, color, customHex, stroke, shadow, background, opacity
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        style = try c.decode(StampStyle.self, forKey: .style)
        corner = try c.decode(StampCorner.self, forKey: .corner)
        size = try c.decode(StampSize.self, forKey: .size)
        format = try c.decode(StampFormat.self, forKey: .format)
        margin = try c.decodeIfPresent(StampMargin.self, forKey: .margin) ?? .normal
        color = try c.decodeIfPresent(StampColor.self, forKey: .color) ?? .auto
        customHex = try c.decodeIfPresent(String.self, forKey: .customHex) ?? ""
        stroke = try c.decodeIfPresent(Bool.self, forKey: .stroke) ?? true
        shadow = try c.decodeIfPresent(Bool.self, forKey: .shadow) ?? false
        background = try c.decodeIfPresent(Bool.self, forKey: .background) ?? false
        opacity = try c.decodeIfPresent(StampOpacity.self, forKey: .opacity) ?? .full
    }

    var usesPremiumLook: Bool { color.premium || !customHex.isEmpty || shadow || background || opacity != .full }

    var customRGB: (Double, Double, Double)? {
        guard customHex.count == 6, let v = UInt32(customHex, radix: 16) else { return nil }
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }

    var font: StampFont {
        switch style {
        case .film, .lcd: return .segments
        case .fine, .location: return .thin
        case .handwritten: return .script
        case .typewriter: return .typewriter
        case .rounded: return .rounded
        case .serif: return .serif
        case .condensed: return .condensed
        case .marker: return .marker
        case .chalk: return .chalk
        case .bold: return .heavy
        }
    }

    var code: String {
        let data = try? JSONEncoder().encode(StyleCode(settings: self))
        return "DS1:" + (data?.base64EncodedString() ?? "")
    }

    static func fromCode(_ value: String) -> Self? {
        let code = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard code.count <= 384, code.hasPrefix("DS1:"),
              let data = Data(base64Encoded: String(code.dropFirst(4))),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: String],
              Set(object.keys).isSuperset(of: ["style", "corner", "size", "format", "font"]),
              Set(object.keys).isSubset(of: ["style", "corner", "size", "format", "font",
                                             "margin", "color", "hex", "effects", "opacity"]),
              let decoded = try? JSONDecoder().decode(StyleCode.self, from: data),
              decoded.settings.font == decoded.font else { return nil }
        return decoded.settings
    }
}

private struct StyleCode: Codable {
    var style: StampStyle
    var corner: StampCorner
    var size: StampSize
    var format: StampFormat
    var font: StampFont
    var margin: StampMargin?
    var color: StampColor?
    var hex: String?
    var effects: String?
    var opacity: StampOpacity?

    init(settings: StampSettings) {
        style = settings.style
        corner = settings.corner
        size = settings.size
        format = settings.format
        font = settings.font
        margin = settings.margin
        color = settings.color
        hex = settings.customHex.isEmpty ? nil : settings.customHex
        effects = (settings.stroke ? "o" : "") + (settings.shadow ? "s" : "") + (settings.background ? "b" : "")
        opacity = settings.opacity
    }

    var settings: StampSettings {
        let fx = effects ?? "o"
        let hexValue = (hex ?? "").filter(\.isHexDigit)
        return StampSettings(style: style, corner: corner, size: size, format: format,
                             margin: margin ?? .normal, color: color ?? .auto,
                             customHex: hexValue.count == 6 ? hexValue.uppercased() : "",
                             stroke: fx.contains("o"), shadow: fx.contains("s"), background: fx.contains("b"),
                             opacity: opacity ?? .full)
    }
}

struct CaptureDate: Codable, Equatable {
    enum Source: String, Codable {
        case photos, photosLocal, exif, wallClock, manual
        var title: String { L.t("source." + rawValue) }
    }

    let instant: Date
    let offset: Int
    let source: Source

    var displayZone: TimeZone { TimeZone(secondsFromGMT: offset) ?? .gmt }
    var hasAbsoluteTime: Bool { source != .wallClock }

    static let example = fromEXIF("2026:11:29 12:00:00", offset: "+09:00")!

    static func resolve(asset: Date?, exif: String?, offset: String?, subseconds: String? = nil,
                        screenshot: Bool = false, local: TimeZone = .current) -> Self? {
        guard !screenshot else { return nil }
        let original = exif.flatMap { fromEXIF($0, offset: offset, subseconds: subseconds) }
        if let asset {
            if let original, original.source == .exif {
                return Self(instant: asset, offset: original.offset, source: .photos)
            }
            if let original {
                let inferred = original.instant.timeIntervalSince(asset)
                let rounded = (inferred / 60).rounded() * 60
                if abs(inferred - rounded) < 2, (-43200...50400).contains(rounded) {
                    return Self(instant: asset, offset: Int(rounded), source: .photos)
                }
                return original
            }
            return Self(instant: asset, offset: local.secondsFromGMT(for: asset), source: .photosLocal)
        }
        return original
    }

    static func fromEXIF(_ value: String, offset: String?, subseconds: String? = nil) -> Self? {
        guard value.wholeMatch(of: #/[0-9]{4}:[0-9]{2}:[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}/#) != nil,
              !value.hasPrefix("0000") else { return nil }
        let seconds = offset.flatMap(parseOffset)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: seconds ?? 0)
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        guard let time = formatter.date(from: value), formatter.string(from: time) == value else { return nil }
        let fraction = subseconds.flatMap { digits -> Double? in
            guard digits.wholeMatch(of: #/[0-9]{1,9}/#) != nil else { return nil }
            return Double("0." + digits)
        } ?? 0
        return Self(instant: time.addingTimeInterval(fraction), offset: seconds ?? 0,
                    source: seconds == nil ? .wallClock : .exif)
    }

    static func manual(_ date: Date, zone: TimeZone = .current) -> Self {
        Self(instant: date, offset: zone.secondsFromGMT(for: date), source: .manual)
    }

    private static func parseOffset(_ value: String) -> Int? {
        guard let parts = value.wholeMatch(of: #/([+-])([0-9]{2}):([0-9]{2})/#),
              let hours = Int(parts.2), let minutes = Int(parts.3), minutes < 60 else { return nil }
        let seconds = (hours * 60 + minutes) * 60
        let signed = parts.1 == "-" ? -seconds : seconds
        return (-43200...50400).contains(signed) ? signed : nil
    }

    func resolvedInstant(local: TimeZone = .current) -> Date {
        guard !hasAbsoluteTime else { return instant }
        var calendar = Calendar(identifier: .gregorian)
        let wallClock = calendar.dateComponents(in: .gmt, from: instant)
        calendar.timeZone = local
        let components = DateComponents(year: wallClock.year, month: wallClock.month, day: wallClock.day,
                                        hour: wallClock.hour, minute: wallClock.minute, second: wallClock.second,
                                        nanosecond: wallClock.nanosecond)
        return calendar.date(from: components) ?? instant
    }
}
