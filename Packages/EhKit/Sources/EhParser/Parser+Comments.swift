import EhModels
import Foundation

// MARK: Comments

extension Parser {
    /// The comments on a gallery detail page.
    public static func parseComments(doc: HTMLDocument) -> [GalleryComment] {
        doc.withHTML { root in
            var cdivs = [HTMLSlice]()
            root.forEachElement(named: "div", where: { $0.attr("id")?.equalsASCII("cdiv") == true }) {
                cdivs.append($0.inner)
            }
            return parseComments(in: cdivs)
        }
    }

    static func parseComments(in cdivs: [HTMLSlice]) -> [GalleryComment] {
        var comments = [GalleryComment]()
        for cdiv in cdivs {
            cdiv.eachElem("div", cls: "c1") {
                if let comment = parseComment(in: $0.inner) { comments.append(comment) }
            }
        }
        return comments
    }

    private static func parseComment(in box: HTMLSlice) -> GalleryComment? {
        guard let header = box.elem("div", cls: "c3")?.inner.textContent(),
              let bodyElem = box.elem("div", cls: "c6"),
              let commentID = bodyElem.attrDecoded("id")?.replacingOccurrences(of: "comment_", with: ""),
              let rangeA = header.range(of: "Posted on "),
              let rangeB = header.range(of: " by: \u{00A0} ", range: rangeA.upperBound..<header.endIndex),
              let commentDate = DateParse.commentDate(String(header[rangeA.upperBound..<rangeB.lowerBound]))
        else { return nil }
        let score = box.elem("div", cls: "c5 nosel")?.inner.firstElement(named: "span")?.inner.textContent()
        let flags = parseCommentActions(in: box)
        return GalleryComment(
            votedUp: flags.votedUp, votedDown: flags.votedDown, votable: flags.votable, editable: flags.editable,
            score: score, author: String(header[rangeB.upperBound...]),
            contents: parseCommentContent(in: bodyElem.inner), commentID: commentID, commentDate: commentDate
        )
    }

    private static func parseCommentActions(
        in box: HTMLSlice
    ) -> (votedUp: Bool, votedDown: Bool, votable: Bool, editable: Bool) {
        var (votedUp, votedDown, votable, editable) = (false, false, false, false)
        box.elem("div", cls: "c4 nosel")?.inner.forEachTag(named: "a") { link in
            guard let linkID = link.attr("id"), let style = link.attr("style") else {
                if link.attr("onclick")?.containsASCII("edit_comment") == true { editable = true }
                return
            }
            if linkID.containsASCII("vote_up") { votable = true }
            if linkID.containsASCII("vote_up") && style.containsASCII("blue") { votedUp = true }
            if linkID.containsASCII("vote_down") && style.containsASCII("blue") { votedDown = true }
        }
        return (votedUp, votedDown, votable, editable)
    }

    public static func parseCommentContent(html: String) -> [CommentContent] {
        var copy = html
        return copy.withUTF8 { buf in
            parseCommentContent(in: HTMLSlice(raw: UnsafeRawBufferPointer(buf), start: 0, end: buf.count))
        }
    }

    private static func parseCommentContent(in slice: HTMLSlice) -> [CommentContent] {
        var contents = [CommentContent]()
        var textBuf = ""
        var pos = slice.start
        while let token = slice.nextToken(from: pos) {
            if token.start > pos { textBuf.append(slice.sub(pos, token.start).decodedString()) }
            switch token {
            case .skip(_, let skipEnd), .close(_, _, let skipEnd): pos = skipEnd
            case .open(let tag): pos = handleCommentTag(tag, in: slice, textBuf: &textBuf, contents: &contents)
            }
        }
        if pos < slice.end { textBuf.append(slice.sub(pos, slice.end).decodedString()) }
        flushCommentText(&textBuf, into: &contents)
        return contents
    }

    private static func handleCommentTag(
        _ tag: HTMLTag, in slice: HTMLSlice, textBuf: inout String, contents: inout [CommentContent]
    ) -> Int {
        if tag.name.equalsLowerASCII("div") || tag.name.equalsLowerASCII("span") {
            return slice.closeElement(tag).outerEnd
        }
        if tag.name.equalsLowerASCII("br") {
            textBuf.append("\n")
            return tag.openEnd
        }
        if tag.name.equalsLowerASCII("a") {
            flushCommentText(&textBuf, into: &contents)
            let elem = slice.closeElement(tag)
            appendCommentAnchor(elem, into: &contents)
            return elem.outerEnd
        }
        if tag.name.equalsLowerASCII("img") {
            flushCommentText(&textBuf, into: &contents)
            if let src = tag.attrDecoded("src"), let url = URL(string: src) {
                if let prev = contents.last, prev.type == .singleImg {
                    contents[contents.count - 1] = CommentContent(
                        type: .doubleImg, imgURL: prev.imgURL, secondImgURL: url
                    )
                } else {
                    contents.append(CommentContent(type: .singleImg, imgURL: url))
                }
            }
        }
        return tag.openEnd
    }

    private static func flushCommentText(_ textBuf: inout String, into contents: inout [CommentContent]) {
        let trimmed = textBuf.trimmingCharacters(in: .whitespacesAndNewlines)
        textBuf.removeAll(keepingCapacity: true)
        if !trimmed.isEmpty { contents.append(CommentContent(type: .plainText, text: trimmed)) }
    }

    private static func appendCommentAnchor(_ elem: HTMLElement, into contents: inout [CommentContent]) {
        guard let href = elem.attrDecoded("href"), let url = URL(string: href) else { return }
        if let imgSrc = elem.inner.firstTag(named: "img")?.attrDecoded("src"), let imgURL = URL(string: imgSrc) {
            let item: CommentContent
            if let prev = contents.last, prev.type == .linkedImg {
                contents.removeLast()
                item = CommentContent(
                    type: .doubleLinkedImg, link: prev.link, imgURL: prev.imgURL, secondLink: url, secondImgURL: imgURL
                )
            } else {
                item = CommentContent(type: .linkedImg, link: url, imgURL: imgURL)
            }
            contents.append(item)
        } else {
            let trimmed = elem.inner.textContent().trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { contents.append(CommentContent(type: .linkedText, text: trimmed, link: url)) }
        }
    }
}
