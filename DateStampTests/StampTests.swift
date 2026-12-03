import XCTest
@testable import DateStamp

final class StampTests: XCTestCase {
    func testFormatsInFourLanguages() {
        for language in ["en", "zh-Hans", "zh-Hant", "ja"] {
            let locale = Locale(identifier: language)
            XCTAssertEqual(StampFormat.film.label(.example, locale: locale), "26 11 29")
            XCTAssertEqual(StampFormat.numeric.label(.example, locale: locale), "2026.11.29")
            let month = StampFormat.month.label(.example, locale: locale)
            if language == "en" {
                XCTAssertEqual(month, "Nov 29 2026")
            } else {
                XCTAssertTrue(month.contains("2026"))
                XCTAssertTrue(month.contains("11"))
                XCTAssertTrue(month.contains("29"))
            }
        }
    }

    func testCaptureOffsetAndPhotoAssetPriorityAcrossMidnight() throws {
        let east = try XCTUnwrap(CaptureDate.fromEXIF("2026:11:29 00:15:00", offset: "+09:00"))
        let west = try XCTUnwrap(CaptureDate.fromEXIF("2026:11:28 07:15:00", offset: "-08:00"))
        XCTAssertEqual(east.instant, west.instant)
        XCTAssertEqual(StampFormat.numeric.label(east), "2026.11.29")
        XCTAssertEqual(StampFormat.numeric.label(west), "2026.11.28")

        let later = east.instant.addingTimeInterval(86400)
        let photos = try XCTUnwrap(CaptureDate.resolve(asset: later, exif: "2026:11:29 00:15:00", offset: "+09:00"))
        XCTAssertEqual(photos.instant, later)
        XCTAssertEqual(photos.source, .photos)
        XCTAssertEqual(photos.offset, 32400)
        XCTAssertEqual(StampFormat.numeric.label(photos), "2026.11.30")
    }

    func testWallClockAndRepeatedDSTHour() throws {
        let wall = try XCTUnwrap(CaptureDate.fromEXIF("2026:11:01 01:30:00", offset: nil))
        XCTAssertEqual(wall.source, .wallClock)
        XCTAssertEqual(StampFormat.numeric.label(wall), "2026.11.01")
        let first = try XCTUnwrap(CaptureDate.fromEXIF("2026:11:01 01:30:00", offset: "-04:00", subseconds: "125"))
        let second = try XCTUnwrap(CaptureDate.fromEXIF("2026:11:01 01:30:00", offset: "-05:00", subseconds: "125"))
        XCTAssertEqual(second.instant.timeIntervalSince(first.instant), 3600)
        XCTAssertEqual(StampFormat.numeric.label(first), StampFormat.numeric.label(second))
        XCTAssertNil(CaptureDate.resolve(asset: first.instant, exif: nil, offset: nil, screenshot: true))
        XCTAssertNil(CaptureDate.fromEXIF("2026:02:30 01:30:00", offset: nil))
    }

    func testShortEdgeFontSizing() {
        XCTAssertEqual(StampSize.small.points(width: 4000, height: 3000), 75)
        XCTAssertEqual(StampSettings().size.points(width: 4000, height: 3000), 135, accuracy: 0.0001)
        XCTAssertEqual(StampSize.medium.points(width: 3000, height: 4000), 135, accuracy: 0.0001)
        XCTAssertEqual(StampSize.large.points(width: 1800, height: 1800), 90)
    }

    func testStyleCodeValidInvalidAndBounds() {
        let settings = StampSettings(style: .handwritten, corner: .topLeft, size: .large, format: .month)
        XCTAssertEqual(StampSettings.fromCode(settings.code), settings)
        XCTAssertNil(StampSettings.fromCode("DS2:" + String(settings.code.dropFirst(4))))
        XCTAssertNil(StampSettings.fromCode("DS1:bad!"))
        XCTAssertNil(StampSettings.fromCode("DS1:" + String(repeating: "A", count: 500)))

        let fields = ["style": "film", "corner": "bottomRight", "size": "medium", "format": "film", "font": "segments"]
        for (key, value) in [("corner", "middle"), ("size", "huge"), ("font", "script"), ("place", "Tokyo")] {
            var candidate = fields
            candidate[key] = value
            let encoded = try! JSONSerialization.data(withJSONObject: candidate).base64EncodedString()
            XCTAssertNil(StampSettings.fromCode("DS1:" + encoded), key)
        }
    }

    func testTasteOnlyChangesOnConfirmedSave() {
        var ledger = ExportLedger()
        XCTAssertTrue(ledger.allows(.fine, pro: false))
        XCTAssertTrue(ledger.allows(.fine, pro: false))
        XCTAssertTrue(ledger.tasted.isEmpty)
        ledger.success(style: .handwritten, pro: true, newBatch: true)
        XCTAssertTrue(ledger.allows(.handwritten, pro: false))
        ledger.success(style: .fine, pro: false, newBatch: true)
        XCTAssertFalse(ledger.allows(.fine, pro: false))
        XCTAssertTrue(ledger.allows(.fine, pro: true))
        XCTAssertTrue(ledger.allows(.location, pro: false))
    }

    func testBatchLimitAndMilestonesOnce() throws {
        XCTAssertTrue(Entitlement().allows(count: 10))
        XCTAssertFalse(Entitlement().allows(count: 11))
        XCTAssertFalse(Entitlement().allows(count: 0))
        XCTAssertTrue(Entitlement(purchasedPro: true).allows(count: 200))
        XCTAssertFalse(Entitlement(purchasedPro: true).allows(count: 201))

        var ledger = ExportLedger()
        for _ in 0..<1000 { ledger.success(style: .film, pro: false, newBatch: false) }
        XCTAssertEqual(ledger.pendingMilestone, 100)
        ledger.dismissMilestone(100)
        XCTAssertEqual(ledger.pendingMilestone, 1000)
        ledger.dismissMilestone(1000)
        let restored = try JSONDecoder().decode(ExportLedger.self, from: JSONEncoder().encode(ledger))
        XCTAssertNil(restored.pendingMilestone)
    }

    func testRateRequiresTwoBatchesOnTwoDaysOncePerVersion() {
        var ledger = ExportLedger()
        let today = Date(timeIntervalSince1970: 1_850_000_000)
        ledger.success(style: .film, pro: false, newBatch: true, now: today)
        XCTAssertFalse(ledger.shouldRate(version: "1.0", now: today))
        ledger.success(style: .film, pro: false, newBatch: true, now: today)
        XCTAssertFalse(ledger.shouldRate(version: "1.0", now: today))
        let next = today.addingTimeInterval(86400)
        ledger.success(style: .film, pro: false, newBatch: true, now: next)
        XCTAssertTrue(ledger.shouldRate(version: "1.0", now: next))
        ledger.rated(version: "1.0", now: next)
        XCTAssertFalse(ledger.shouldRate(version: "1.0", now: next))
        XCTAssertTrue(ledger.shouldRate(version: "1.1", now: next))
    }

    func testExtendedFormatsAndPositions() {
        XCTAssertEqual(StampFormat.allCases.count, 12)
        XCTAssertEqual(StampCorner.allCases.count, 6)
        XCTAssertEqual(StampStyle.allCases.count, 12)
        XCTAssertEqual(StampColor.allCases.count, 10)
        XCTAssertEqual(StampFormat.iso.label(.example), "2026-11-29")
        XCTAssertEqual(StampFormat.us.label(.example), "11/29/2026")
        XCTAssertEqual(StampFormat.dayFirst.label(.example), "29.11.2026")
        XCTAssertEqual(StampFormat.filmQuote.label(.example), "'26 11 29")
        XCTAssertEqual(StampFormat.time24.label(.example), "12:00")
        XCTAssertEqual(StampFormat.time12.label(.example), "12:00 PM")
        XCTAssertEqual(StampFormat.numericTime.label(.example), "2026.11.29 12:00")
        XCTAssertTrue(StampCorner.bottomCenter.center && StampCorner.bottomCenter.bottom)
    }

    func testLookCodeRoundTripAndLegacy() throws {
        let look = StampSettings(style: .typewriter, corner: .topCenter, size: .small, format: .usTime, margin: .wide,
                                 color: .sage, customHex: "1A2B3C", stroke: false, shadow: true, background: true,
                                 opacity: .mid)
        XCTAssertEqual(StampSettings.fromCode(look.code), look)
        XCTAssertTrue(look.usesPremiumLook)
        XCTAssertFalse(StampSettings().usesPremiumLook)
        XCTAssertEqual(look.customRGB?.0 ?? 0, 26.0 / 255, accuracy: 0.0001)
        let old = ["style": "fine", "corner": "topLeft", "size": "large", "format": "month", "font": "thin"]
        let code = "DS1:" + (try JSONSerialization.data(withJSONObject: old)).base64EncodedString()
        let decoded = try XCTUnwrap(StampSettings.fromCode(code))
        XCTAssertEqual(decoded.margin, .normal)
        XCTAssertTrue(decoded.stroke)
        let stored = #"{"style":"film","corner":"bottomRight","size":"medium","format":"film"}"#
        let settings = try JSONDecoder().decode(StampSettings.self, from: Data(stored.utf8))
        XCTAssertEqual(settings, StampSettings())
    }
}
