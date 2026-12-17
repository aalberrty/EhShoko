import EhDatabase
import EhModels
import Foundation
import OpenCC

/// Pure transformations between downloaded translations, stored rows and what the UI shows.
///
/// Everything here is synchronous and CPU-bound; call it from a `@concurrent` context, never
/// from the main actor.
public enum TagTranslationPreparation {
    /// Converts to Traditional Chinese when `preferredLanguages` is given, then prepares rows,
    /// in parallel chunks with one OpenCC converter and URL detector each.
    @concurrent
    public static func prepare(
        _ translations: [String: TagTranslation], traditionalChineseFor preferredLanguages: [String]?
    ) async -> [StoredTagTranslation] {
        let entries = Array(translations)
        let chunkCount = min(max(ProcessInfo.processInfo.activeProcessorCount, 1), 8, max(entries.count / 2_000, 1))
        let chunkSize = max((entries.count + chunkCount - 1) / chunkCount, 1)
        return await withTaskGroup(of: [StoredTagTranslation].self) { group in
            for start in stride(from: 0, to: entries.count, by: chunkSize) {
                let chunk = entries[start..<min(start + chunkSize, entries.count)]
                // Created here, one at a time: SwiftyOpenCC's dictionary cache is not safe to
                // fill concurrently. Each converter is then used by its task alone.
                let converter = preferredLanguages.flatMap(traditionalChineseConverter(preferredLanguages:))
                group.addTask { prepareChunk(chunk, converter: converter) }
            }
            var rows = [StoredTagTranslation]()
            rows.reserveCapacity(entries.count)
            for await chunkRows in group { rows += chunkRows }
            return rows
        }
    }

    private static func prepareChunk(
        _ entries: ArraySlice<(key: String, value: TagTranslation)>, converter: ChineseConverter?
    ) -> [StoredTagTranslation] {
        entries.map { key, translation in
            let translation = converter.map { traditionalChineseConverted(translation, with: $0) } ?? translation
            let (displayValue, imageURL) = TagMarkdown.display(of: translation.value)
            return StoredTagTranslation(
                key: key, translation: translation, displayValue: displayValue, valueImageURL: imageURL
            )
        }
    }

    /// What the tag detail sheet shows, or `nil` when the translation has no description text.
    public static func detail(of stored: StoredTagTranslation) -> TagDetail? {
        guard let markdown = stored.translation.description else { return nil }
        // Tag names are written as code, which is not text: without the back-ticks they are.
        let description = TagMarkdown(markdown.replacingOccurrences(of: "`", with: " ")).texts.joined()
        guard !description.isEmpty else { return nil }
        return TagDetail(
            title: stored.displayValue,
            description: description,
            imageURLs: TagMarkdown(markdown).images,
            links: stored.translation.linksString.map { TagMarkdown($0).links } ?? []
        )
    }
}

// MARK: Traditional Chinese

extension TagTranslationPreparation {
    /// The OpenCC options legacy used for the user's most preferred language: Hong Kong or
    /// Taiwan standard when the language mentions the region, plain traditionalisation otherwise.
    static func traditionalChineseOptions(preferredLanguage: String) -> ChineseConverter.Options {
        if preferredLanguage.contains("HK") {
            [.traditionalize, .hkStandard]
        } else if preferredLanguage.contains("TW") {
            [.traditionalize, .twStandard, .twIdiom]
        } else {
            [.traditionalize]
        }
    }

    static func traditionalChineseConverter(preferredLanguages: [String]) -> ChineseConverter? {
        guard let preferredLanguage = preferredLanguages.first else { return nil }
        return try? ChineseConverter(options: traditionalChineseOptions(preferredLanguage: preferredLanguage))
    }

    static func traditionalChineseConverted(
        _ translation: TagTranslation, with converter: ChineseConverter
    ) -> TagTranslation {
        // OpenCC's dictionaries hold only CJK text, so ASCII values convert to themselves.
        let isASCII = translation.value.utf8.allSatisfy { $0 < 0x80 }
        var value = isASCII ? translation.value : converter.convert(translation.value)
        // A fix-up legacy applied after conversion.
        if value == "full color" { value = "全彩" }
        return TagTranslation(
            namespace: translation.namespace, key: translation.key, value: value,
            description: translation.description, linksString: translation.linksString
        )
    }
}
