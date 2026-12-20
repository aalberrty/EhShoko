import EhModels
import Foundation
import Testing
@testable import EhParser

struct DocumentTests {
    @Test func parsesUTF8() throws {
        let doc = try Parser.htmlDocument(data: Data("<p id='x'>héllo</p>".utf8))
        #expect(doc.firstElementText(named: "p", id: "x") == "héllo")
    }

    @Test func invalidUTF8NeedsRecovery() throws {
        var data = Data("<p id='x'>ok ".utf8)
        data.append(contentsOf: [0xFF, 0xFE])
        data.append(contentsOf: Data(" end</p>".utf8))

        #expect(throws: AppError.parseFailed) { try Parser.htmlDocument(data: data) }
        let doc = try Parser.htmlDocument(data: data, recoversInvalidUTF8: true)
        #expect(doc.firstElementText(named: "p", id: "x") == "ok \u{FFFD}\u{FFFD} end")
    }

    @Test func rippingStopsAtNUL() {
        var data = Data("abc".utf8)
        data.append(0)
        data.append(contentsOf: Data("def".utf8))
        #expect(data.utf8InvalidCharactersRipped == Data("abc".utf8))
    }

    @Test func validURLDetection() {
        #expect("https://e-hentai.org/g/1/a/".isValidURL)
        #expect("https://[::1]:8443/path".isValidURL)
        #expect(!"https://[not-ipv6]/path".isValidURL)
        #expect(!"https://e-hentai.org:0/".isValidURL)
        #expect(!"https://e-hentai.org:65536/".isValidURL)
        #expect(!"https://-bad.example/".isValidURL)
        #expect(!"https://bad-.example/".isValidURL)
        #expect(!"https://__.example/".isValidURL)
        #expect(!"None".isValidURL)
        #expect(!"see https://e-hentai.org/".isValidURL)
    }

    @Test func unquotedAttributesKeepTrailingSlashAndApostrophes() throws {
        let doc = try html(
            #"<a href=https://e-hentai.org/g/123/abc/>Title</a><div title=don't><p id=x>ok</p></div>"#
        )
        doc.withHTML { root in
            let link = root.firstElement(named: "a")
            #expect(link?.tag.isSelfClosing == false)
            #expect(link?.attrDecoded("href") == "https://e-hentai.org/g/123/abc/")
            #expect(link?.inner.textContent() == "Title")
            let div = root.firstElement(named: "div")
            #expect(div?.attrDecoded("title") == "don't")
            #expect(div?.inner.elem("p", id: "x")?.inner.textContent() == "ok")
        }
    }

    @Test func html5CommentsCDATAAndEntities() throws {
        let doc = try html(
            #"<!--><!---><p id="a"><![CDATA[<b>ignored</b>]]>&#128;&#x99;&AMP;&#000065;&eacute;</p>"#
        )
        #expect(doc.firstElementText(named: "p", id: "a") == "€™&Aé")
    }
}

struct TagTranslationDecodingTests {
    @Test func newerRelease() throws {
        let data = Data(#"{"tag_name":"v6","published_at":"2024-01-02T03:04:05Z"}"#.utf8)
        let date = try Parser.parseTagTranslatorReleaseDate(data: data, updatedDate: .distantPast)
        #expect(date == utcDate(2024, 1, 2, 3, 4, 5))
    }

    @Test func noNewerRelease() throws {
        let data = Data(#"{"published_at":"2024-01-02T03:04:05Z"}"#.utf8)
        #expect(throws: AppError.noUpdates) {
            try Parser.parseTagTranslatorReleaseDate(data: data, updatedDate: utcDate(2024, 1, 2, 3, 4, 5))
        }
    }

    @Test(arguments: [#"{"published_at":"yesterday"}"#, #"{}"#, "[]", "nope"])
    func unreadableRelease(json: String) {
        #expect(throws: AppError.parseFailed) {
            try Parser.parseTagTranslatorReleaseDate(data: Data(json.utf8), updatedDate: .distantPast)
        }
    }

    @Test func translations() throws {
        let data = Data("""
        {"data":[
          {"namespace":"female","data":{"big breasts":{"name":"巨乳","intro":"Large.","links":""}}},
          {"namespace":"notanamespace","data":{"x":{"name":"y"}}}
        ]}
        """.utf8)
        let translations = try Parser.parseTagTranslations(data: data)
        #expect(translations.count == 1)
        let translation = try #require(translations["femalebig breasts"])
        #expect(translation.namespace == .female)
        #expect(translation.key == "big breasts")
        #expect(translation.value == "巨乳")
    }

    @Test(arguments: [#"{"data":[]}"#, #"{"data":[{"namespace":"unknown","data":{}}]}"#, "{}", "nope"])
    func emptyOrBrokenTranslations(json: String) {
        #expect(throws: AppError.parseFailed) { try Parser.parseTagTranslations(data: Data(json.utf8)) }
    }
}
