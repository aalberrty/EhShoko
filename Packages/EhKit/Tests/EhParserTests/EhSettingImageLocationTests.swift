import EhModels
@testable import EhParser
import EhTestSupport
import Foundation
import Testing

/// The settings page's image location. Since mid-2026 the site offers H@H regions instead of
/// countries, under a reworded paragraph; the page failed to parse as a whole before.
struct EhSettingImageLocationTests {
    private static let fixture = "Parser/Other/EhSetting.html"
    private static let oldBlockStart = "<p>You appear to be browsing the site from"
    private static let blockEnd = "</select>"

    /// The fixture with its image location block replaced by `block` (invented, in the
    /// structure the site uses since mid-2026).
    private func page(withLocationBlock block: String) throws -> String {
        let page = try Fixture.string(Self.fixture)
        let start = try #require(page.range(of: Self.oldBlockStart))
        let end = try #require(page.range(of: Self.blockEnd, range: start.upperBound..<page.endIndex))
        return page.replacingCharacters(in: start.lowerBound..<end.upperBound, with: block)
    }

    @Test func regionsArePickedFromThePage() throws {
        let source = try page(withLocationBlock: """
        <p>You appear to be located in <strong>Japan</strong>, or use a VPN located there, and \
        will default to load images from the <strong>Asia</strong> H@H Region.<br />If this is \
        incorrect, select the desired region below.</p>
        <div>
        H@H Region: <select name="co"><option value="">Auto-Detect</option>\
        <option value="NL">Europe</option><option value="US">North America</option>\
        <option value="JP" selected="selected">Asia</option></select>
        """)

        let setting = try Parser.parseEhSetting(doc: html(source))

        #expect(setting.hahRegion == "JP")
        #expect(setting.hahRegions.map(\.text) == ["Auto-Detect", "Europe", "North America", "Asia"])
        #expect(setting.hahRegions.map(\.value) == ["", "NL", "US", "JP"])
        #expect(setting.detectedCountry == "Japan")
        #expect(setting.detectedRegion == "Asia")
        #expect(setting.detectedRegionValue == .asia)
        #expect(setting.hahRegions.map(\.hahRegion) == [.autoDetect, .europe, .northAmerica, .asia])
        // The rest of the page reads as before.
        #expect(setting.galleryName == .japanese)
        #expect(setting.ehProfiles.count == 3)
    }

    @Test func aPageWithoutTheParagraphStillParses() throws {
        let source = try page(withLocationBlock: """
        <div>H@H Region: <select name="co"><option value="" selected="selected">Auto-Detect</option>\
        <option value="NL">Europe</option></select>
        """)

        let setting = try Parser.parseEhSetting(doc: html(source))

        #expect(setting.hahRegion == "")
        #expect(setting.detectedCountry.isEmpty)
        #expect(setting.detectedRegion.isEmpty)
        #expect(setting.detectedCountryValue == nil)
        #expect(setting.detectedRegionValue == nil)
    }

    @Test func regionsTheAppDoesNotKnowKeepTheSiteName() throws {
        let source = try page(withLocationBlock: """
        <p>You appear to be located in <strong>Japan</strong>, or use a VPN located there, and \
        will default to load images from the <strong>Moon</strong> H@H Region.</p>
        <div>H@H Region: <select name="co"><option value="">Auto-Detect</option>\
        <option value="MO" selected="selected">Moon</option><option value="NL">Elsewhere</option></select>
        """)

        let setting = try Parser.parseEhSetting(doc: html(source))

        #expect(setting.hahRegion == "MO")
        #expect(setting.detectedRegion == "Moon")
        #expect(setting.detectedRegionValue == nil)
        // A known value under another name is not taken for that region.
        #expect(setting.hahRegions.map(\.hahRegion) == [.autoDetect, nil, nil])
    }

    @Test func aPageWithoutTheLocationListDoesNotParse() throws {
        let source = try page(withLocationBlock: "<p>Nothing to choose.</p>")

        #expect(throws: AppError.parseFailed) { try Parser.parseEhSetting(doc: html(source)) }
    }
}
