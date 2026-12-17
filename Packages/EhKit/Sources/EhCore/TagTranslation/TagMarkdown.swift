import EhModels
import Foundation

/// The text, images and links directly inside the top-level paragraphs of a tag's Markdown.
struct TagMarkdown {
    private(set) var texts = [String]()
    private(set) var images = [URL]()
    private(set) var links = [URL]()

    init(_ markdown: String) {
        // Escaped, a bare address makes no link and tildes strike nothing through.
        let escaped = markdown.replacingOccurrences(of: "~", with: "\\~")
            .replacingOccurrences(of: "://", with: ":\\//")
        guard let parsed = try? AttributedString(markdown: escaped) else { return }
        for run in parsed.runs where run.presentationIntent?.components.map(\.kind) == [.paragraph] {
            // A bare mail address cannot be escaped.
            if let link = run.link, link.scheme != "mailto" {
                links.append(link)
            } else if let image = run.imageURL {
                // The database hides some addresses in the title: `![alt](# "https://…")`.
                if image.absoluteString.isValidURL {
                    images.append(image)
                } else if let title = run.alternateDescription, title.isValidURL, let url = URL(string: title) {
                    images.append(url)
                }
            } else if run.inlinePresentationIntent == nil {
                texts.append(String(parsed[run.range].characters))
            }
        }
    }

    /// What a tag value shows as its text, the value itself when it has none, and its first image.
    static func display(of value: String) -> (text: String, imageURL: URL?) {
        if let text = plainParagraphText(value) { return (text, nil) }
        let markdown = TagMarkdown(value)
        return (markdown.texts.first ?? value, markdown.images.first)
    }

    /// The paragraph text of a one-line value that cannot contain any Markdown construct, or
    /// `nil` when the parser is needed. Most of the database's 45,000 values take this path.
    static func plainParagraphText(_ value: String) -> String? {
        var start: String.UTF8View.Index?
        var end = value.utf8.startIndex
        for index in value.utf8.indices {
            let byte = value.utf8[index]
            switch byte {
            // Inline specials, line ends, tabs and NUL.
            case 0x0A, 0x0D, 0x5C, 0x60, 0x26, 0x5F, 0x2A, 0x5B, 0x5D, 0x3C, 0x21, 0x09, 0x00:
                return nil
            case 0x20, 0x0B, 0x0C:
                continue
            default:
                if start == nil {
                    // Characters that may open a block (quote, heading, list, rule, fence) or
                    // leading indentation that makes a code block.
                    guard value.utf8.distance(from: value.utf8.startIndex, to: index) < 4,
                          !"#>-+=~0123456789".utf8.contains(byte)
                    else { return nil }
                    start = index
                }
                end = value.utf8.index(after: index)
            }
        }
        guard let start else { return value.isEmpty ? "" : nil }
        // Leading vertical tabs or form feeds are not indentation; leave those to the parser.
        guard value.utf8[value.utf8.startIndex..<start].allSatisfy({ $0 == 0x20 }) else { return nil }
        return String(value[start..<end])
    }
}
