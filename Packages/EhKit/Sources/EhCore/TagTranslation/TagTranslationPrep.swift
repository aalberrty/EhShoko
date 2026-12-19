import EhDatabase
import EhModels
import Foundation

/// CPU-bound tag translation conversion, Markdown extraction and detail building (run off main actor).
public enum TagTranslationPreparation {
    /// Converts Simplified to Traditional Chinese when `preferredLanguages` is set and builds rows in parallel.
    @concurrent
    public static func prepare(
        _ translations: [String: TagTranslation], traditionalChineseFor preferredLanguages: [String]?
    ) async -> [StoredTagTranslation] {
        let entries = Array(translations)
        guard !entries.isEmpty else { return [] }
        let converter = preferredLanguages.flatMap(traditionalChineseConverter(preferredLanguages:))
        let chunkCount = min(max(ProcessInfo.processInfo.activeProcessorCount, 1), 8, max(entries.count / 2_000, 1))
        let chunkSize = max((entries.count + chunkCount - 1) / chunkCount, 1)
        return await withTaskGroup(of: [StoredTagTranslation].self) { group in
            for start in stride(from: 0, to: entries.count, by: chunkSize) {
                let chunk = entries[start..<min(start + chunkSize, entries.count)]
                group.addTask { prepareChunk(chunk, converter: converter) }
            }
            var rows = [StoredTagTranslation]()
            rows.reserveCapacity(entries.count)
            for await chunkRows in group { rows += chunkRows }
            return rows
        }
    }

    private static func prepareChunk(
        _ entries: ArraySlice<(key: String, value: TagTranslation)>, converter: TraditionalChineseConverter?
    ) -> [StoredTagTranslation] {
        guard let converter else {
            return entries.map { key, translation in
                let (displayValue, imageURL) = TagMarkdown.display(of: translation.value)
                return StoredTagTranslation(
                    key: key, translation: translation, displayValue: displayValue, valueImageURL: imageURL
                )
            }
        }
        let convertedValues = batchConvert(entries, with: converter)
        var rows = [StoredTagTranslation]()
        rows.reserveCapacity(entries.count)
        for (offset, entry) in entries.enumerated() {
            var value = convertedValues[offset]
            if value == "full color" { value = "全彩" }
            let updated = TagTranslation(
                namespace: entry.value.namespace, key: entry.value.key, value: value,
                description: entry.value.description, linksString: entry.value.linksString
            )
            let (displayValue, imageURL) = TagMarkdown.display(of: value)
            rows.append(StoredTagTranslation(
                key: entry.key, translation: updated, displayValue: displayValue, valueImageURL: imageURL
            ))
        }
        return rows
    }

    /// Batches single-line non-ASCII values joined by `"\n"` so ICU transforms thousands of entries per call.
    private static func batchConvert(
        _ entries: ArraySlice<(key: String, value: TagTranslation)>, with converter: TraditionalChineseConverter
    ) -> [String] {
        var values = entries.map(\.value.value)
        var batchIndices = [Int]()
        var batchStrings = [String]()
        batchIndices.reserveCapacity(values.count)
        batchStrings.reserveCapacity(values.count)
        for idx in values.indices {
            let text = values[idx]
            if text.utf8.allSatisfy({ $0 < 0x80 }) { continue }
            if text.utf8.contains(0x0A) {
                values[idx] = converter.convert(text)
            } else {
                batchIndices.append(idx)
                batchStrings.append(text)
            }
        }
        guard !batchStrings.isEmpty else { return values }
        let transformed = converter.convert(batchStrings.joined(separator: "\n"))
        let parts = transformed.split(separator: "\n", omittingEmptySubsequences: false)
        if parts.count == batchIndices.count {
            for (slot, targetIdx) in batchIndices.enumerated() { values[targetIdx] = String(parts[slot]) }
        } else {
            for targetIdx in batchIndices { values[targetIdx] = converter.convert(values[targetIdx]) }
        }
        return values
    }

    /// Builds tag detail sheet content in one Markdown pass over `description`, or `nil` when empty.
    public static func detail(of stored: StoredTagTranslation) -> TagDetail? {
        guard let raw = stored.translation.description else { return nil }
        let parsed = TagMarkdown(raw, includeCode: true)
        let description = parsed.texts.joined()
        guard !description.isEmpty else { return nil }
        return TagDetail(
            title: stored.displayValue, description: description,
            imageURLs: parsed.images,
            links: stored.translation.linksString.map { TagMarkdown($0).links } ?? []
        )
    }

    static func traditionalChineseConverter(preferredLanguages: [String]) -> TraditionalChineseConverter? {
        preferredLanguages.first.map(TraditionalChineseConverter.init(preferredLanguage:))
    }

    static func traditionalChineseConverted(
        _ translation: TagTranslation, with converter: TraditionalChineseConverter
    ) -> TagTranslation {
        var value = converter.convert(translation.value)
        if value == "full color" { value = "全彩" }
        return TagTranslation(
            namespace: translation.namespace, key: translation.key, value: value,
            description: translation.description, linksString: translation.linksString
        )
    }
}

// MARK: ICU Hans->Hant + Regional Overrides

/// Foundation ICU `Hans-Hant` converter with compact plain / HK / TW character and idiom overrides.
struct TraditionalChineseConverter: Sendable {
    enum Variant: Sendable { case plain, hongKong, taiwan }

    private static let hansToHant = StringTransform("Hans-Hant")
    private static let plainChars: [Unicode.Scalar: Unicode.Scalar] = [
        "\u{88E1}": "\u{88CF}", "\u{70BA}": "\u{7232}" // 裡->裏, 為->爲
    ]
    private static let hongKongChars: [Unicode.Scalar: Unicode.Scalar] = [
        "\u{88E1}": "\u{88CF}", "\u{885B}": "\u{885E}", "\u{555F}": "\u{5553}",
        "\u{6EAB}": "\u{6E29}", "\u{773E}": "\u{8846}", "\u{7FA4}": "\u{7FA3}", "\u{81FA}": "\u{53F0}"
    ]
    private static let taiwanIdioms: [Unicode.Scalar: [(tail: [Unicode.Scalar], replacement: String)]] = {
        let pairs: [(String, String)] = [
            ("內存", "記憶體"), ("軟件", "軟體"), ("硬件", "硬體"), ("網絡", "網路"),
            ("視頻", "影片"), ("音頻", "音訊"), ("服務器", "伺服器"), ("數據庫", "資料庫"),
            ("屏幕", "螢幕"), ("鼠標", "滑鼠"), ("硬盤", "硬碟"), ("光盤", "光碟"),
            ("磁盤", "磁碟"), ("文件夾", "資料夾"), ("打印機", "印表機"), ("默認", "預設"),
            ("鏈接", "連結"), ("博客", "部落格"), ("像素", "畫素"), ("分辨率", "解析度"),
            ("攝像頭", "攝影機"), ("激光", "雷射"), ("納米", "奈米"), ("黑客", "駭客"),
            ("出租車", "計程車"), ("公交車", "公車"), ("自行車", "腳踏車"), ("摩托車", "機車"),
            ("西紅柿", "番茄"), ("土豆", "馬鈴薯"), ("菠蘿", "鳳梨"), ("獼猴桃", "奇異果"),
            ("酸奶", "優格"), ("方便麵", "泡麵"), ("創可貼", "OK繃"), ("衛生巾", "衛生棉"),
            ("連衣裙", "洋裝"), ("圖標", "圖示"), ("界面", "介面"), ("菜單", "選單"),
            ("賬號", "帳號"), ("賬戶", "帳戶"), ("宇航員", "太空人"), ("宇宙飛船", "太空船"),
            ("人工智能", "人工智慧")
        ]
        var table = [Unicode.Scalar: [(tail: [Unicode.Scalar], replacement: String)]]()
        for (source, target) in pairs {
            let scalars = Array(source.unicodeScalars)
            guard let head = scalars.first else { continue }
            table[head, default: []].append((Array(scalars.dropFirst()), target))
        }
        for head in table.keys { table[head]?.sort { $0.tail.count > $1.tail.count } }
        return table
    }()

    let variant: Variant

    init(preferredLanguage: String) {
        if preferredLanguage.contains("HK") {
            variant = .hongKong
        } else if preferredLanguage.contains("TW") {
            variant = .taiwan
        } else {
            variant = .plain
        }
    }

    func convert(_ text: String) -> String {
        guard !text.isEmpty, !text.utf8.allSatisfy({ $0 < 0x80 }) else { return text }
        let traditional = text.applyingTransform(Self.hansToHant, reverse: false) ?? text
        switch variant {
        case .plain: return Self.mapScalars(traditional, using: Self.plainChars)
        case .hongKong: return Self.mapScalars(traditional, using: Self.hongKongChars)
        case .taiwan: return Self.applyTaiwanIdioms(traditional)
        }
    }

    private static func mapScalars(_ text: String, using map: [Unicode.Scalar: Unicode.Scalar]) -> String {
        guard text.unicodeScalars.contains(where: { map[$0] != nil }) else { return text }
        var out = String.UnicodeScalarView()
        out.reserveCapacity(text.unicodeScalars.count)
        for scalar in text.unicodeScalars { out.append(map[scalar] ?? scalar) }
        return String(out)
    }

    private static func applyTaiwanIdioms(_ text: String) -> String {
        let scalars = text.unicodeScalars
        var cursor = scalars.startIndex
        var copyStart = cursor
        var out = ""
        var didChange = false
        while cursor < scalars.endIndex {
            if let candidates = taiwanIdioms[scalars[cursor]],
               let matched = matchIdiom(candidates, in: scalars, after: scalars.index(after: cursor)) {
                if !didChange { out.reserveCapacity(text.utf8.count); didChange = true }
                out += text[copyStart..<cursor]
                out += matched.replacement
                cursor = matched.end
                copyStart = cursor
            } else {
                cursor = scalars.index(after: cursor)
            }
        }
        guard didChange else { return text }
        out += text[copyStart...]
        return out
    }

    private static func matchIdiom(
        _ candidates: [(tail: [Unicode.Scalar], replacement: String)],
        in scalars: String.UnicodeScalarView, after start: String.Index
    ) -> (replacement: String, end: String.Index)? {
        for candidate in candidates {
            var pos = start
            var matched = true
            for expected in candidate.tail {
                guard pos < scalars.endIndex, scalars[pos] == expected else { matched = false; break }
                pos = scalars.index(after: pos)
            }
            if matched { return (candidate.replacement, pos) }
        }
        return nil
    }
}

// MARK: TagMarkdown

/// Top-level paragraph text, images and links extracted from tag Markdown.
struct TagMarkdown {
    private(set) var texts = [String]()
    private(set) var images = [URL]()
    private(set) var links = [URL]()

    init(_ markdown: String, includeCode: Bool = false) {
        let escaped = markdown.replacingOccurrences(of: "~", with: "\\~")
            .replacingOccurrences(of: "://", with: ":\\//")
        guard let parsed = try? AttributedString(markdown: escaped) else { return }
        var idx = parsed.runs.startIndex
        while idx < parsed.runs.endIndex {
            let nextIdx = parsed.runs.index(after: idx)
            consume(runAt: idx, next: nextIdx, in: parsed, includeCode: includeCode)
            idx = nextIdx
        }
    }

    private mutating func consume(
        runAt idx: AttributedString.Runs.Index, next nextIdx: AttributedString.Runs.Index,
        in parsed: AttributedString, includeCode: Bool
    ) {
        let run = parsed.runs[idx]
        guard let intent = run.presentationIntent,
              intent.components.count == 1, intent.components[0].kind == .paragraph
        else { return }
        if let link = run.link, link.scheme != "mailto" {
            links.append(link)
        } else if let image = run.imageURL {
            appendImage(image, alternateDescription: run.alternateDescription)
        } else if run.inlinePresentationIntent == nil {
            texts.append(String(parsed[run.range].characters))
        } else if includeCode, run.inlinePresentationIntent == .code {
            let paraID = intent.components[0].identity
            let prevID = idx == parsed.runs.startIndex
                ? nil : parsed.runs[parsed.runs.index(before: idx)].presentationIntent?.components.first?.identity
            let nextID = nextIdx == parsed.runs.endIndex
                ? nil : parsed.runs[nextIdx].presentationIntent?.components.first?.identity
            let code = String(parsed[run.range].characters)
            texts.append((prevID == paraID ? " " : "") + code + (nextID == paraID ? " " : ""))
        }
    }

    private mutating func appendImage(_ image: URL, alternateDescription: String?) {
        if image.absoluteString.isValidURL {
            images.append(image)
        } else if let title = alternateDescription, title.isValidURL, let url = URL(string: title) {
            images.append(url)
        }
    }

    static func display(of value: String) -> (text: String, imageURL: URL?) {
        if let text = plainParagraphText(value) { return (text, nil) }
        let markdown = TagMarkdown(value)
        return (markdown.texts.first ?? value, markdown.images.first)
    }

    static func plainParagraphText(_ value: String) -> String? {
        var start: String.UTF8View.Index?
        var end = value.utf8.startIndex
        for index in value.utf8.indices {
            let byte = value.utf8[index]
            switch byte {
            case 0x0A, 0x0D, 0x5C, 0x60, 0x26, 0x5F, 0x2A, 0x5B, 0x5D, 0x3C, 0x21, 0x09, 0x00:
                return nil
            case 0x20, 0x0B, 0x0C:
                continue
            default:
                if start == nil {
                    guard value.utf8.distance(from: value.utf8.startIndex, to: index) < 4,
                          !"#>-+=~0123456789".utf8.contains(byte)
                    else { return nil }
                    start = index
                }
                end = value.utf8.index(after: index)
            }
        }
        guard let start else { return value.isEmpty ? "" : nil }
        guard value.utf8[value.utf8.startIndex..<start].allSatisfy({ $0 == 0x20 }) else { return nil }
        return String(value[start..<end])
    }
}
