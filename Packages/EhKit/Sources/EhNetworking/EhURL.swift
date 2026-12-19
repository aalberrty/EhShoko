import EhModels
import Foundation

public struct EhLinkAnalysis: Sendable, Equatable {
    public var isGalleryImageURL: Bool
    public var pageIndex: Int?
    public var commentID: String?
}

public enum EhURL {
    public static let appScheme = "ehshoko"

    public static func resolvingAppScheme(_ url: URL) -> URL {
        url.scheme == appScheme ? (replacing(url) { $0.scheme = "https" } ?? url) : url
    }

    public static func appLink(for url: URL) -> URL? {
        isHandleable(url) ? replacing(url) { $0.scheme = appScheme } : nil
    }

    public static func isHandleable(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", galleryHost(of: url) != nil else { return false }
        let components = url.pathComponents
        return components.count >= 4 && (components[1] == "g" || components[1] == "s")
            && !components[2].isEmpty && !components[3].isEmpty
    }

    public static func isMPVURL(_ url: URL?) -> Bool {
        guard let components = url?.pathComponents, components.count >= 2 else { return false }
        return components[1] == "mpv"
    }

    public static func galleryID(of url: URL) -> String? {
        let components = url.pathComponents
        guard components.count >= 4 else { return nil }
        let last = components[3]
        return last.range(of: "-").map { String(last[..<$0.lowerBound]) } ?? components[2]
    }

    public static func analyze(_ url: URL) -> EhLinkAnalysis {
        guard isHandleable(url) else { return EhLinkAnalysis(isGalleryImageURL: false) }
        var analysis = EhLinkAnalysis(isGalleryImageURL: false)
        let last = url.pathComponents[3]
        if let range = last.range(of: "-") {
            analysis.pageIndex = Int(last[range.upperBound...])
            analysis.isGalleryImageURL = true
        }
        let string = url.absoluteString
        if let range = string.range(of: last + "/"),
           let anchor = string[range.upperBound...].range(of: "#c") {
            analysis.commentID = String(string[anchor.upperBound...])
            analysis.isGalleryImageURL = false
        }
        return analysis
    }

    public static func galleryHost(of url: URL) -> GalleryHost? {
        switch url.host()?.lowercased() {
        case "e-hentai.org": .ehentai
        case "exhentai.org": .exhentai
        default: nil
        }
    }

    public static func replacingHost(of url: URL, with host: GalleryHost) -> URL? {
        replacing(url) { $0.host = host.url.host() }
    }

    public static func isLoginCompletionURL(_ url: URL) -> Bool {
        guard url.query?.contains("CODE") == true else { return false }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return items.contains { $0.name == "CODE" && $0.value == "01" }
    }

    private static func replacing(_ url: URL, _ change: (inout URLComponents) -> Void) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        change(&components)
        return components.url
    }
}
