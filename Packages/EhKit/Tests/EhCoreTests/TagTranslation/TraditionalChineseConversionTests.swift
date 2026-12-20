import EhModels
import Foundation
import Testing
@testable import EhCore

@Suite struct TraditionalChineseConversionTests {
    static let source = Samples.keyed([
        Samples.translation(.female, "a", "头发里面为线", description: "头发"),
        Samples.translation(.other, "full color", "full color"),
        Samples.translation(.other, "memory", "内存")
    ])

    private func converted(_ language: String) throws -> [String: TagTranslation] {
        let converter = try #require(
            TagTranslationPreparation.traditionalChineseConverter(preferredLanguages: [language])
        )
        return Self.source.mapValues { TagTranslationPreparation.traditionalChineseConverted($0, with: converter) }
    }

    @Test func hongKongStandard() throws {
        let values = try converted("zh-Hant-HK")
        // 為 differs from plain traditionalisation (爲), 裏 from Taiwan (裡).
        #expect(values["femalea"]?.value == "頭髮裏面為線")
        #expect(values["othermemory"]?.value == "內存")
    }

    @Test func taiwanStandardWithIdioms() throws {
        let values = try converted("zh-Hant-TW")
        #expect(values["femalea"]?.value == "頭髮裡面為線")
        #expect(values["othermemory"]?.value == "記憶體")
    }

    @Test func otherLocalesUsePlainTraditionalisation() throws {
        let values = try converted("zh-Hant")
        #expect(values["femalea"]?.value == "頭髮裏面爲線")
        #expect(values["othermemory"]?.value == "內存")
    }

    @Test func fullColorFixUpAndUntouchedFields() throws {
        let converted = try converted("zh-Hant")
        #expect(converted["otherfull color"]?.value == "全彩")
        #expect(converted["femalea"]?.description == "头发")
    }

    @Test func noPreferredLanguageConvertsNothing() {
        #expect(TagTranslationPreparation.traditionalChineseConverter(preferredLanguages: []) == nil)
    }

    @Test func regionMatchingIsCaseInsensitiveAndMapsMacauToHongKong() throws {
        #expect(try converted("zh-hant-hk")["femalea"]?.value == "頭髮裏面為線")
        #expect(try converted("zh-Hant-MO")["femalea"]?.value == "頭髮裏面為線")
        #expect(try converted("zh-hant-tw")["othermemory"]?.value == "記憶體")
    }

    @Test func batchConvertPreservesAlignmentWithTrailingCarriageReturn() async {
        let entries = Samples.keyed([
            Samples.translation(.female, "a", "巨乳\r"),
            Samples.translation(.female, "b", "头发")
        ])
        let rows = await TagTranslationPreparation.prepare(entries, traditionalChineseFor: ["zh-Hant-TW"])
        let byKey = Dictionary(uniqueKeysWithValues: rows.map { ($0.key, $0.translation.value) })
        #expect(byKey["femalea"] == "巨乳\r")
        #expect(byKey["femaleb"] == "頭髮")
    }
}
