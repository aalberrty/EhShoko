import Foundation

/// A gallery language. Raw values match the site's labels and are persisted.
public enum Language: String, Codable, Sendable, Hashable, CaseIterable {
    case invalid = "N/A", other = "Other"
    case afrikaans = "Afrikaans", albanian = "Albanian", arabic = "Arabic", bengali = "Bengali"
    case bosnian = "Bosnian", bulgarian = "Bulgarian", burmese = "Burmese", catalan = "Catalan"
    case cebuano = "Cebuano", chinese = "Chinese", croatian = "Croatian", czech = "Czech"
    case danish = "Danish", dutch = "Dutch", english = "English", esperanto = "Esperanto"
    case estonian = "Estonian", finnish = "Finnish", french = "French", georgian = "Georgian"
    case german = "German", greek = "Greek", hebrew = "Hebrew", hindi = "Hindi"
    case hmong = "Hmong", hungarian = "Hungarian", indonesian = "Indonesian", italian = "Italian"
    case japanese = "Japanese", kazakh = "Kazakh", khmer = "Khmer", korean = "Korean"
    case kurdish = "Kurdish", lao = "Lao", latin = "Latin", mongolian = "Mongolian"
    case ndebele = "Ndebele", nepali = "Nepali", norwegian = "Norwegian", oromo = "Oromo"
    case pashto = "Pashto", persian = "Persian", polish = "Polish", portuguese = "Portuguese"
    case punjabi = "Punjabi", romanian = "Romanian", russian = "Russian", sango = "Sango"
    case serbian = "Serbian", shona = "Shona", slovak = "Slovak", slovenian = "Slovenian"
    case somali = "Somali", spanish = "Spanish", swahili = "Swahili", swedish = "Swedish"
    case tagalog = "Tagalog", thai = "Thai", tigrinya = "Tigrinya", turkish = "Turkish"
    case ukrainian = "Ukrainian", urdu = "Urdu", vietnamese = "Vietnamese", zulu = "Zulu"
}

extension Language {
    /// Languages the site's "excluded languages" setting lists, in its order.
    public static let allExcludedCases: [Self] = [
        .japanese, .english, .chinese, .dutch, .french, .german, .hungarian, .italian,
        .korean, .polish, .portuguese, .russian, .spanish, .thai, .vietnamese, .invalid, .other
    ]

    /// Lowercased raw-value lookup (excluding `.invalid`, whose `"n/a"` must not match lowercase tag text).
    static let byLowercased: [String: Language] = {
        var map = [String: Language](minimumCapacity: allCases.count)
        for language in allCases where language != .invalid {
            map[language.rawValue.lowercased()] = language
        }
        return map
    }()

    /// Short list-row code ("EN", "ZH", "JA"); `nil` for `.invalid` and `.other`.
    public var code: String? { Self.codes[self] }

    private static let codes: [Language: String] = [
        .afrikaans: "AF", .albanian: "SQ", .arabic: "AR", .bengali: "BN", .bosnian: "BS",
        .bulgarian: "BG", .burmese: "MY", .catalan: "CA", .cebuano: "CEB", .chinese: "ZH",
        .croatian: "HR", .czech: "CS", .danish: "DA", .dutch: "NL", .english: "EN",
        .esperanto: "EO", .estonian: "ET", .finnish: "FI", .french: "FR", .georgian: "KA",
        .german: "DE", .greek: "EL", .hebrew: "HE", .hindi: "HI", .hmong: "HMN",
        .hungarian: "HU", .indonesian: "ID", .italian: "IT", .japanese: "JA", .kazakh: "KK",
        .khmer: "KM", .korean: "KO", .kurdish: "KU", .lao: "LO", .latin: "LA",
        .mongolian: "MN", .ndebele: "ND", .nepali: "NE", .norwegian: "NO", .oromo: "OM",
        .pashto: "PS", .persian: "FA", .polish: "PL", .portuguese: "PT", .punjabi: "PA",
        .romanian: "RO", .russian: "RU", .sango: "SG", .serbian: "SR", .shona: "SN",
        .slovak: "SK", .slovenian: "SL", .somali: "SO", .spanish: "ES", .swahili: "SW",
        .swedish: "SV", .tagalog: "TL", .thai: "TH", .tigrinya: "TI", .turkish: "TR",
        .ukrainian: "UK", .urdu: "UR", .vietnamese: "VI", .zulu: "ZU"
    ]
}
