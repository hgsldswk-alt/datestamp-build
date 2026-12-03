import CoreLocation
import ImageIO
import Photos
import UIKit
import UniformTypeIdentifiers

enum PhotoIssue: String, Error, Codable {
    case unavailable, unreadable, tooLarge, storage, encoding, permission, write, uncertain, hdr
    var title: String { L.t("issue." + rawValue) }

    static func fileError(_ error: Error, otherwise: Self) -> Self {
        if let issue = error as? Self { return issue }
        let value = error as NSError
        if value.domain == NSCocoaErrorDomain && value.code == CocoaError.Code.fileWriteOutOfSpace.rawValue { return .storage }
        return otherwise
    }
}

struct GPS: Codable {
    let latitude: Double
    let longitude: Double

    init?(_ latitude: Double, _ longitude: Double) {
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        self.latitude = latitude
        self.longitude = longitude
    }

    var location: CLLocation { CLLocation(latitude: latitude, longitude: longitude) }
    var label: String { String(format: "%.3f, %.3f", latitude, longitude) }
}

struct PhotoItem: Identifiable, Codable {
    enum Status: String, Codable {
        case ready, rendering, submitting, saved, failed, uncertain
    }

    let id: UUID
    var originalDate: CaptureDate?
    var manualDate: CaptureDate?
    var location: GPS?
    var place = ""
    var live = false
    var hdr = false
    var status = Status.ready
    var issue: PhotoIssue?
    var filename: String?
    var outputFilename: String?
    var jpegFallback = false

    var date: CaptureDate? { manualDate ?? originalDate }
    var canEdit: Bool { status != .saved && status != .uncertain }
    var needsDate: Bool { filename != nil && date == nil && canEdit }
    var exportDate: Date? { (originalDate ?? manualDate)?.resolvedInstant() }
}

struct ExportOptions: Codable {
    var settings: StampSettings
    var pro: Bool
    var customText: String
    var removeGPS: Bool
    var allowSDR: Bool
    var outputDates: [UUID: Date] = [:]
}

enum PhotoFiles {
    static func read(_ url: URL, id: UUID, asset: PHAsset?, live: Bool) throws -> PhotoItem {
        guard let source = open(url), let properties = properties(source) else { throw PhotoIssue.unreadable }
        let exif = properties[kCGImagePropertyExifDictionary] as? [String: Any]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [String: Any]
        let gps = properties[kCGImagePropertyGPSDictionary] as? [String: Any]
        let original = exif?[kCGImagePropertyExifDateTimeOriginal as String] as? String
        let offset = (exif?["OffsetTimeOriginal"] ?? exif?["OffsetTime"]) as? String
        let subseconds = exif?["SubsecTimeOriginal"] as? String ?? exif?["SubSecTimeOriginal"] as? String
        let isLive = live || asset?.mediaSubtypes.contains(.photoLive) == true
        let cameraEvidence = original != nil || isLive
            || (tiff?[kCGImagePropertyTIFFModel as String] as? String)?.isEmpty == false
        let shotDate = CaptureDate.resolve(asset: cameraEvidence ? asset?.creationDate : nil, exif: original,
                                           offset: offset, subseconds: subseconds,
                                           screenshot: asset?.mediaSubtypes.contains(.photoScreenshot) == true)
        let coordinates = asset?.location?.coordinate
        let location = coordinates.flatMap { GPS($0.latitude, $0.longitude) } ?? gps.flatMap(readGPS)
        let profile = (properties[kCGImagePropertyProfileName] as? String ?? "").lowercased()
        let depth = (properties[kCGImagePropertyDepth] as? NSNumber)?.intValue ?? 8
        let hdr = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
            || depth > 8 || profile.contains("2100") || profile.contains("hlg") || profile.contains("pq")
        return PhotoItem(id: id, originalDate: shotDate, location: location,
                         live: isLive, hdr: hdr, filename: url.lastPathComponent)
    }

    #if DEBUG
    static func writeSeed(named name: String, date: String?, destination url: URL) throws {
        guard let image = UIImage(named: name)?.cgImage,
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw PhotoIssue.unreadable
        }
        var metadata: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.93]
        if let date {
            metadata[kCGImagePropertyExifDictionary] = ["DateTimeOriginal": date, "OffsetTimeOriginal": "+09:00"]
        }
        CGImageDestinationAddImage(destination, image, metadata as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw PhotoIssue.encoding }
    }
    #endif

    static func thumbnail(_ url: URL, maxPixel: Int) -> UIImage? {
        guard let source = open(url), let image = oriented(source, maxPixel: maxPixel) else { return nil }
        return UIImage(cgImage: image)
    }

    static func output(source url: URL, item: PhotoItem, options: ExportOptions, in folder: URL) throws -> URL {
        try autoreleasepool {
            guard let source = open(url), var metadata = properties(source),
                  let width = (metadata[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
                  let height = (metadata[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
                  let stampDate = item.date else { throw PhotoIssue.unreadable }
            guard width > 0, height > 0, width <= 16000, height <= 16000,
                  width * height <= 50_000_000 else { throw PhotoIssue.tooLarge }
            guard !item.hdr || options.allowSDR else { throw PhotoIssue.hdr }
            guard let original = oriented(source, maxPixel: max(width, height)),
                  original.width * original.height == width * height else { throw PhotoIssue.unreadable }

            let inputType = CGImageSourceGetType(source).map { $0 as String }
            let allowed = [UTType.jpeg.identifier, UTType.heic.identifier, UTType.png.identifier]
            let outputType = item.jpegFallback ? UTType.jpeg.identifier : inputType
            guard let type = outputType, allowed.contains(type), let extensionName = UTType(type)?.preferredFilenameExtension else {
                throw PhotoIssue.encoding
            }
            let png = type == UTType.png.identifier
            let size = CGSize(width: CGFloat(original.width), height: CGFloat(original.height))
            let colorSpace = outputColorSpace(original, hdr: item.hdr)
            let alpha = png ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast
            guard let bitmap = CGContext(data: nil, width: original.width, height: original.height,
                                         bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                         bitmapInfo: alpha.rawValue) else { throw PhotoIssue.tooLarge }
            if !png {
                bitmap.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
                bitmap.fill(CGRect(origin: .zero, size: size))
            }
            bitmap.draw(original, in: CGRect(origin: .zero, size: size))
            bitmap.translateBy(x: 0, y: size.height)
            bitmap.scaleBy(x: 1, y: -1)
            UIGraphicsPushContext(bitmap)
            StampInk.draw(in: size, settings: options.settings, date: stampDate, place: place(item),
                          custom: options.pro ? options.customText : "", byline: !options.pro)
            UIGraphicsPopContext()
            guard let stamped = bitmap.makeImage() else { throw PhotoIssue.encoding }

            let target = folder.appendingPathComponent(item.id.uuidString).appendingPathExtension(extensionName)
            let available = (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity
            if let available, available < max(16 * 1024 * 1024, width * height * 4) { throw PhotoIssue.storage }
            var complete = false
            defer {
                if !complete { try? FileManager.default.removeItem(at: target) }
            }
            guard let destination = CGImageDestinationCreateWithURL(target as CFURL, type as CFString, 1, nil) else {
                throw PhotoIssue.encoding
            }
            metadata = cleaned(metadata, width: original.width, height: original.height, item: item, options: options)
            if !png { metadata[kCGImageDestinationLossyCompressionQuality] = 0.94 }
            CGImageDestinationAddImage(destination, stamped, metadata as CFDictionary)
            guard CGImageDestinationFinalize(destination), let check = open(target),
                  CGImageSourceGetStatus(check) == .statusComplete,
                  let result = properties(check),
                  (result[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue == original.width,
                  (result[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue == original.height else {
                throw PhotoIssue.encoding
            }
            complete = true
            return target
        }
    }

    static func place(_ item: PhotoItem) -> String {
        let manual = item.place.trimmingCharacters(in: .whitespacesAndNewlines)
        return manual.isEmpty ? item.location?.label ?? "" : manual
    }

    private static func readGPS(_ raw: [String: Any]) -> GPS? {
        guard let latitude = (raw["Latitude"] as? NSNumber)?.doubleValue,
              let longitude = (raw["Longitude"] as? NSNumber)?.doubleValue else { return nil }
        let lat = raw["LatitudeRef"] as? String == "S" ? -abs(latitude) : latitude
        let lon = raw["LongitudeRef"] as? String == "W" ? -abs(longitude) : longitude
        return GPS(lat, lon)
    }

    private static func open(_ url: URL) -> CGImageSource? {
        CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
    }

    private static func properties(_ source: CGImageSource) -> [CFString: Any]? {
        CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    }

    private static func oriented(_ source: CGImageSource, maxPixel: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary)
    }

    private static func outputColorSpace(_ image: CGImage, hdr: Bool) -> CGColorSpace {
        if let space = image.colorSpace, space.model == .rgb, !hdr { return space }
        let name = hdr ? CGColorSpace.displayP3 : CGColorSpace.sRGB
        return CGColorSpace(name: name)!
    }

    private static func cleaned(_ input: [CFString: Any], width: Int, height: Int,
                                item: PhotoItem, options: ExportOptions) -> [CFString: Any] {
        let blocks = [kCGImagePropertyTIFFDictionary, kCGImagePropertyExifDictionary,
                      kCGImagePropertyExifAuxDictionary, kCGImagePropertyIPTCDictionary]
        var clean = input.filter { blocks.contains($0.key) }
        if !options.removeGPS { clean[kCGImagePropertyGPSDictionary] = input[kCGImagePropertyGPSDictionary] }
        clean[kCGImagePropertyPixelWidth] = width
        clean[kCGImagePropertyPixelHeight] = height
        clean[kCGImagePropertyOrientation] = 1

        var tiff = clean[kCGImagePropertyTIFFDictionary] as? [String: Any] ?? [:]
        for key in ["ImageWidth", "ImageLength", "StripOffsets", "StripByteCounts", "TileOffsets", "TileByteCounts",
                    "JPEGInterchangeFormat", "JPEGInterchangeFormatLength", "Thumbnail", "XResolution", "YResolution"] {
            tiff.removeValue(forKey: key)
        }
        tiff["Orientation"] = 1
        clean[kCGImagePropertyTIFFDictionary] = tiff

        var exif = clean[kCGImagePropertyExifDictionary] as? [String: Any] ?? [:]
        for key in ["MakerNote", "SubjectArea", "SubjectLocation", "ColorSpace", "Thumbnail"] { exif.removeValue(forKey: key) }
        exif["PixelXDimension"] = width
        exif["PixelYDimension"] = height
        if let date = item.originalDate ?? item.manualDate, (item.originalDate == nil || exif["DateTimeOriginal"] == nil) {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.timeZone = date.displayZone
            formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
            exif["DateTimeOriginal"] = formatter.string(from: date.instant)
            if date.hasAbsoluteTime {
                formatter.dateFormat = "xxx"
                exif["OffsetTimeOriginal"] = formatter.string(from: date.instant)
            }
        }
        if options.removeGPS {
            if var iptc = clean[kCGImagePropertyIPTCDictionary] as? [String: Any] {
                let keys = iptc.keys.filter { key in
                    ["city", "state", "province", "country", "location", "sublocation"].contains {
                        key.lowercased().contains($0)
                    }
                }
                for key in keys { iptc.removeValue(forKey: key) }
                clean[kCGImagePropertyIPTCDictionary] = iptc
            }
            clean.removeValue(forKey: kCGImagePropertyExifAuxDictionary)
        }
        clean[kCGImagePropertyExifDictionary] = exif
        return clean
    }
}

enum StampInk {
    static func draw(in canvas: CGSize, settings: StampSettings, date: CaptureDate?, place: String = "",
                     custom: String = "", byline: Bool, typeScale: CGFloat = 1) {
        let short = min(canvas.width, canvas.height)
        let inset = short * settings.margin.ratio
        let maxWidth = max(1, canvas.width - inset * 2)
        var bylineHeight: CGFloat = 0
        if byline {
            let name = line(L.t("app.name"), font: .systemFont(ofSize: short * 0.012, weight: .semibold),
                            color: UIColor.white.withAlphaComponent(0.88), width: maxWidth, stroke: 1.5)
            bylineHeight = name.size.height + short * 0.008
            name.text.draw(in: CGRect(x: canvas.width - inset - name.size.width,
                                      y: canvas.height - inset - name.size.height,
                                      width: name.size.width, height: name.size.height))
        }
        guard let date else { return }
        let points = settings.size.points(width: canvas.width, height: canvas.height) * typeScale
        let classic = settings.color == .auto && settings.customHex.isEmpty
        let film = settings.style == .film && classic
        let base: UIColor
        if let rgb = settings.customRGB ?? settings.color.rgb {
            base = UIColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
        } else if settings.style == .film {
            base = UIColor(red: 1, green: 0.60, blue: 0.25, alpha: 1)
        } else if settings.style == .lcd {
            base = UIColor(red: 0.45, green: 1, blue: 0.55, alpha: 1)
        } else {
            base = .white
        }
        let alpha = settings.opacity.value
        let color = base.withAlphaComponent(alpha)
        var white: CGFloat = 0
        base.getWhite(&white, alpha: nil)
        let dark = white < 0.35
        let edge = (film ? UIColor(red: 0.38, green: 0.13, blue: 0.03, alpha: 0.95)
                    : dark ? UIColor.white.withAlphaComponent(0.75) : UIColor.black.withAlphaComponent(0.7))
            .withAlphaComponent((film ? 0.95 : 0.7) * alpha)
        let shadow: NSShadow? = settings.shadow ? {
            let value = NSShadow()
            value.shadowOffset = CGSize(width: 0, height: points * 0.05)
            value.shadowBlurRadius = points * 0.18
            value.shadowColor = (dark ? UIColor.white : UIColor.black).withAlphaComponent(0.55 * alpha)
            return value
        }() : nil
        let mainStroke: CGFloat = settings.stroke ? (film ? 7 : 2) : 0
        let subStroke: CGFloat = settings.stroke ? 2 : 0
        let value = settings.format.label(date)
        let font = stampFont(settings: settings, points: points)
        var lines = [line(value, font: font, color: color, width: maxWidth, stroke: mainStroke, edge: edge, shadow: shadow)]
        if settings.style == .location, !place.isEmpty {
            lines.append(line(place, font: .systemFont(ofSize: points * 0.68, weight: .medium),
                              color: color, width: maxWidth, stroke: subStroke, edge: edge, shadow: shadow))
        }
        if !custom.isEmpty {
            lines.append(line(custom, font: .systemFont(ofSize: points * 0.68, weight: .medium),
                              color: color, width: maxWidth, stroke: subStroke, edge: edge, shadow: shadow))
        }
        let total = lines.reduce(CGFloat.zero) { $0 + $1.size.height }
        var y = settings.corner.bottom ? canvas.height - inset - total : inset
        if settings.corner == .bottomRight || settings.corner == .bottomCenter { y -= bylineHeight }
        let xs = lines.map { line -> CGFloat in
            settings.corner.center ? (canvas.width - line.size.width) / 2
                : settings.corner.right ? canvas.width - inset - line.size.width : inset
        }
        if settings.background, let widest = lines.map(\.size.width).max() {
            let left = settings.corner.center ? (canvas.width - widest) / 2
                : settings.corner.right ? canvas.width - inset - widest : inset
            let pad = points * 0.22
            let box = CGRect(x: left - pad, y: y - pad * 0.6, width: widest + pad * 2, height: total + pad * 1.2)
            (dark ? UIColor.white : UIColor.black).withAlphaComponent(0.38 * alpha).setFill()
            UIBezierPath(roundedRect: box, cornerRadius: pad * 0.8).fill()
        }
        for (index, line) in lines.enumerated() {
            let rect = CGRect(x: xs[index], y: y, width: line.size.width, height: line.size.height)
            line.text.draw(in: rect)
            if film && settings.stroke && index == 0 {
                let highlight = NSMutableAttributedString(attributedString: line.text)
                highlight.addAttributes([
                    .strokeWidth: -2.2,
                    .strokeColor: UIColor(red: 1, green: 0.75, blue: 0.46, alpha: 1)
                ], range: NSRange(location: 0, length: highlight.length))
                highlight.draw(in: rect)
            }
            y += line.size.height
        }
    }

    private static func stampFont(settings: StampSettings, points: CGFloat) -> UIFont {
        switch settings.font {
        case .segments:
            if let font = UIFont(name: "DSEG7Classic-Regular", size: points) { return font }
            return .monospacedDigitSystemFont(ofSize: points, weight: .semibold)
        case .thin:
            return .systemFont(ofSize: points, weight: .light)
        case .script:
            return UIFont(name: "SnellRoundhand-Bold", size: points) ?? .italicSystemFont(ofSize: points)
        case .typewriter:
            return UIFont(name: "AmericanTypewriter-Semibold", size: points) ?? .monospacedSystemFont(ofSize: points, weight: .medium)
        case .rounded:
            let base = UIFont.systemFont(ofSize: points, weight: .semibold)
            return base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: points) } ?? base
        case .serif:
            return UIFont(name: "Georgia-Bold", size: points) ?? .systemFont(ofSize: points, weight: .semibold)
        case .condensed:
            return UIFont(name: "AvenirNextCondensed-DemiBold", size: points) ?? .systemFont(ofSize: points, weight: .semibold)
        case .marker:
            return UIFont(name: "Noteworthy-Bold", size: points) ?? .systemFont(ofSize: points, weight: .bold)
        case .chalk:
            return UIFont(name: "ChalkboardSE-Bold", size: points) ?? .systemFont(ofSize: points, weight: .bold)
        case .heavy:
            return .systemFont(ofSize: points, weight: .heavy)
        }
    }

    private static func line(_ text: String, font: UIFont, color: UIColor, width: CGFloat,
                             stroke: CGFloat, edge: UIColor = UIColor.black.withAlphaComponent(0.7),
                             shadow: NSShadow? = nil)
        -> (text: NSAttributedString, size: CGSize) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: color, .strokeWidth: -stroke,
            .strokeColor: edge, .paragraphStyle: paragraph
        ]
        if let shadow { attributes[.shadow] = shadow }
        let value = NSAttributedString(string: text, attributes: attributes)
        let size = value.size()
        let padding = font.pointSize * 0.13
        return (value, CGSize(width: min(width, size.width + padding), height: size.height + padding))
    }
}
