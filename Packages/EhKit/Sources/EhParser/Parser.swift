import EhModels
import Foundation
import Kanna

/// Scrapes E-Hentai pages and decodes its API responses into `EhModels` values.
///
/// Every function is pure: no network, no globals, no shared mutable state. The client
/// calls them off the main actor. Kanna documents are not `Sendable`, so a document must be
/// created and parsed in the same task.
public enum Parser {}

// MARK: Document

extension Parser {
    /// Turns a response body into an HTML document, as legacy requests did with
    /// `Kanna.HTML(html:encoding: .utf8)`.
    ///
    /// - Parameter recoversInvalidUTF8: when the body is not valid UTF-8, retry with invalid
    ///   sequences replaced. Legacy only did this for the gallery detail page.
    /// - Throws: `AppError.parseFailed` when the body cannot be read as HTML.
    public static func htmlDocument(data: Data, recoversInvalidUTF8: Bool = false) throws -> HTMLDocument {
        do {
            return try Kanna.HTML(html: data, encoding: .utf8)
        } catch ParseError.EncodingMismatch where recoversInvalidUTF8 {
            guard let document = try? Kanna.HTML(html: data.utf8InvalidCharactersRipped, encoding: .utf8)
            else { throw AppError.parseFailed }
            return document
        } catch {
            throw AppError.parseFailed
        }
    }
}

// MARK: Date

extension Parser {
    /// Parses a site timestamp, which is always UTC and English.
    public static func parseDate(time: String, format: String) throws -> Date {
        if format == DateFormat.publish, let date = DateFormatters.publishDate(time) { return date }
        guard let date = DateFormatters.formatter(format: format).date(from: time)
        else { throw AppError.parseFailed }
        return date
    }
}

// MARK: Rating

extension Parser {
    /// The rating of the stars' image and of the text, and whether the stars show the user's own.
    public static func parseRating(node: Kanna.XMLElement) throws -> (Float, Float?, Bool) {
        let (stars, isUserRating) = try parseStars(node: node)
        let text = node.descendants("td").first { $0["id"] == "rating_label" }?.text?
            .replacingOccurrences(of: "Average: ", with: "")
            .replacingOccurrences(of: "Not Yet Rated", with: "0")
        return (stars, text.flatMap(Float.init), isUserRating)
    }

    /// The stars are a strip of images, moved by 16 pixels for each star missing and up by one
    /// row for a half one.
    static func parseStars(node: Kanna.XMLElement) throws -> (rating: Float, isUserRating: Bool) {
        let strip = node.descendants("div").first {
            $0.className?.contains("ir") == true && $0["style"]?.isEmpty == false
        }
        guard let strip, let style = strip["style"] else { throw AppError.parseFailed }

        var stars: Float?
        if style.contains("0px") { stars = 5.0 }
        if style.contains("-16px") { stars = 4.0 }
        if style.contains("-32px") { stars = 3.0 }
        if style.contains("-48px") { stars = 2.0 }
        if style.contains("-64px") { stars = 1.0 }
        if style.contains("-80px") { stars = 0.0 }

        guard var rating = stars else { throw AppError.parseFailed }
        if style.contains("-21px") { rating -= 0.5 }
        return (rating, strip.className != "ir")
    }
}
