#if DEBUG || HARNESS
import EhModels
import Foundation

/// Shared HTML helpers for synthetic site list and gallery pages parsed by `EhParser`.
nonisolated enum PartHarnessHTML {
    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func starOffsets(_ rating: Float) -> String {
        let shown = Int(rating.rounded(.up))
        return "\(-16 * (5 - max(min(shown, 5), 0)))px \(Float(shown) != rating ? -21 : -1)px"
    }

    static func utcDate(_ date: Date, format: String = "yyyy-MM-dd HH:mm") -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    static func tagRows(_ tags: [GalleryTag], cell: (GalleryTag, GalleryTag.Content) -> String) -> String {
        tags.map { tag in
            "<tr><td class=\"tc\">\(escape(tag.rawNamespace)):</td><td>"
                + tag.contents.map { cell(tag, $0) }.joined() + "</td></tr>"
        }.joined()
    }
}

/// Synthetic site serving Extended-mode list and favourites HTML from the 120 harness galleries.
actor PartHarnessSite {
    nonisolated enum Page: Equatable {
        case favorites, watched, list(isPaged: Bool), gallery(gid: String)

        init?(url: URL) {
            let parts = url.pathComponents
            if parts.count >= 3, parts[1] == "g" {
                self = .gallery(gid: parts[2])
                return
            }
            switch url.path {
            case "/favorites.php": self = .favorites
            case "/watched": self = .watched
            case "/popular", "/toplist.php": self = .list(isPaged: false)
            case "", "/": self = .list(isPaged: true)
            default: return nil
            }
        }
    }

    private nonisolated struct Favorite {
        let folder: Int
        let date: Date
    }

    private var galleries: [Gallery] = []
    private var favorites: [String: Favorite] = [:]
    private var sortsByPosted = false
    private var changedFavorites: [String: Int?] = [:]
    private nonisolated static let pageSize = 25
    private nonisolated static let folderColors = ["000", "f00", "fa0", "dd0", "080", "9f4", "4bf", "00f", "508", "e8e"]
    nonisolated static let loginPrompt = "<html><head><title>E-Hentai.org Login</title></head><body>"
        + "<div class=\"d\"><p>This page requires you to log on.</p></div></body></html>"

    func body(of page: Page, url: URL) async -> String {
        await prepare()
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
        let after = value("next")?.split(separator: "-").first.map(String.init)
        switch page {
        case .favorites:
            if value("inline_set") == "fs_p" { sortsByPosted = true }
            if value("inline_set") == "fs_f" { sortsByPosted = false }
            let folder = value("favcat").flatMap(Int.init)
            var shown = galleries.filter { favorites[$0.gid].map { folder == nil || $0.folder == folder } ?? false }
            if !sortsByPosted {
                shown.sort { (favorites[$0.gid]?.date ?? .distantPast) > (favorites[$1.gid]?.date ?? .distantPast) }
            }
            let (rows, next) = Self.page(of: shown, after: after)
            let cursor = next.map { gid in
                "favcat=\(value("favcat") ?? "all")&next=\(gid)-\(Int(favorites[gid]?.date.timeIntervalSince1970 ?? 0))"
            }
            return html(rows: rows, isFavorites: true, next: cursor)
        case .watched, .list(isPaged: true):
            let (rows, next) = Self.page(of: galleries, after: after)
            return html(rows: rows, isFavorites: false, next: next.map { "next=\($0)" })
        case .list(isPaged: false):
            return html(rows: Array(galleries.prefix(Self.pageSize)), isFavorites: false, next: nil)
        case .gallery: return ""
        }
    }

    func setFavorite(gid: String, folder: Int?) async {
        await prepare()
        favorites[gid] = folder.map { Favorite(folder: $0, date: Date()) }
        changedFavorites[gid] = .some(folder)
    }

    func favoriteChange(gid: String) -> Int?? { changedFavorites[gid] }

    private func prepare() async {
        guard galleries.isEmpty else { return }
        galleries = await ListHarnessGalleries.make(count: 120, session: "parts", coverLatency: 0.05)
        let reference = Date(timeIntervalSince1970: 1_790_100_000)
        for (index, gallery) in galleries.enumerated() where index.isMultiple(of: 2) {
            let date = reference.addingTimeInterval(-Double((index * 37) % 120) * 3_600)
            favorites[gallery.gid] = Favorite(folder: (index / 2) % 9, date: date)
        }
    }

    private nonisolated static func page(of galleries: [Gallery], after gid: String?) -> ([Gallery], next: String?) {
        let start = gid.flatMap { gid in galleries.firstIndex { $0.gid == gid }.map { $0 + 1 } } ?? 0
        let rows = Array(galleries.dropFirst(start).prefix(pageSize))
        return (rows, start + rows.count < galleries.count ? rows.last?.gid : nil)
    }

    private func html(rows: [Gallery], isFavorites: Bool, next: String?) -> String {
        let favBar = isFavorites
            ? "<div class=\"ido\"><div><div><a href=\"?inline_set=\(sortsByPosted ? "fs_f" : "fs_p")\">"
                + "\(sortsByPosted ? "Use Favorited" : "Use Posted")</a></div></div></div>\(Self.folderBar)" : ""
        let nav = next.map {
            "<div class=\"searchnav\"><div><a href=\"https://e-hentai.org/?\($0)\">Next &gt;</a></div></div>"
        } ?? ""
        return "<html><head><title>E-Hentai</title></head><body>\(favBar)\(Self.displayModes)"
            + "<table class=\"itg glte\"><tbody>\(rows.map { row($0, isFavorites: isFavorites) }.joined())"
            + "</tbody></table>\(nav)</body></html>"
    }

    /// Extended-mode gallery row. Keep no whitespace between `</div>` and `<a href=...>`:
    /// `EhParser` reads the node immediately following `gl3e` as the title link.
    private func row(_ gallery: Gallery, isFavorites: Bool) -> String {
        let url = "https://e-hentai.org/g/\(gallery.gid)/\(gallery.token)/"
        let fav = favorites[gallery.gid]
        let mark = fav.map { " style=\"border-color:#\(Self.folderColors[$0.folder])\"" } ?? ""
        let cover = PartHarnessHTML.escape(gallery.coverURL?.absoluteString ?? "")
        let uploader = gallery.uploader.map {
            let escaped = PartHarnessHTML.escape($0)
            return "<div><a href=\"https://e-hentai.org/uploader/\(escaped)\">\(escaped)</a></div>"
        } ?? ""
        let favDate = isFavorites ? fav.map { "<p>Favorited:</p><p>\(PartHarnessHTML.utcDate($0.date))</p>" } ?? "" : ""
        let tagHTML = PartHarnessHTML.tagRows(gallery.tags) { tag, item in
            let title = PartHarnessHTML.escape("\(tag.rawNamespace):\(item.text)")
            return "<div class=\"gt\" title=\"\(title)\">\(PartHarnessHTML.escape(item.text))</div>"
        }
        let posted = PartHarnessHTML.utcDate(gallery.postedDate)
        let stars = PartHarnessHTML.starOffsets(gallery.rating)
        let pages = "\(gallery.pageCount) \(gallery.pageCount == 1 ? "page" : "pages")"
        return "<tr><td class=\"gl1e\"><div><a href=\"\(url)\">"
            + "<img alt=\"\" src=\"\(cover)\" style=\"height:354px;width:250px\"></a></div></td>"
            + "<td class=\"gl2e\"><div><div class=\"gl3e\">"
            + "<div class=\"cn\" onclick=\"document.location='https://e-hentai.org/'\">"
            + "\(gallery.category.rawValue)</div>"
            + "<div onclick=\"popUp('\(url)')\" id=\"posted_\(gallery.gid)\"\(mark)>\(posted)</div>"
            + "<div class=\"ir\" style=\"background-position:\(stars);opacity:1\"></div>\(uploader)"
            + "<div>\(pages)</div>\(favDate)</div><a href=\"\(url)\">"
            + "<div class=\"glink\">\(PartHarnessHTML.escape(gallery.title))</div>"
            + "<div><table><tbody>\(tagHTML)</tbody></table></div></a></div></td></tr>"
    }

    private nonisolated static let folderBar = PartHarnessAccount.folders.map { folder in
        "<div class=\"fp\" onclick=\"document.location='https://e-hentai.org/favorites.php?favcat=\(folder.index)'\">"
            + "<div>\(folder.count)</div><div class=\"i\"></div><div>\(PartHarnessHTML.escape(folder.name))</div></div>"
    }.joined()

    private nonisolated static let displayModes = "<div id=\"dms\"><div>"
        + "<select onchange=\"document.location='?inline_set=dm_'+this.value\">"
        + "<option value=\"m\">Minimal</option><option value=\"p\">Minimal+</option>"
        + "<option value=\"l\">Compact</option><option value=\"e\" selected=\"selected\">Extended</option>"
        + "<option value=\"t\">Thumbnail</option></select></div></div>"
}

/// Synthetic gallery-detail HTML generated from a stored page after favourite mutations.
nonisolated enum PartHarnessGalleryPage {
    struct Stored: Sendable {
        let detail: GalleryDetail
        let tags: [GalleryTag]
        let comments: [GalleryComment]
        let previewURLs: [Int: URL]
        let favoriteFolder: String?
    }

    static func html(_ page: Stored) -> String {
        let detail = page.detail
        let title = PartHarnessHTML.escape(detail.title)
        let cover = detail.coverURL?.absoluteString ?? "https://ehgt.org/g/blank.gif"
        let uploader = PartHarnessHTML.escape(detail.uploader)
        let fav = page.favoriteFolder.map(PartHarnessHTML.escape) ?? "Add to Favorites"
        let isOwn = detail.userRating > 0
        let stars = PartHarnessHTML.starOffsets(isOwn ? detail.userRating : detail.rating)
        let tagHTML = PartHarnessHTML.tagRows(page.tags) { _, item in
            let vote = item.isVotedUp ? "tup" : item.isVotedDown ? "tdn" : ""
            let escaped = PartHarnessHTML.escape(item.text)
            return "<div class=\"\(item.isWeak ? "gtl" : "gt")\"><a class=\"\(vote)\" href=\"#\">\(escaped)</a></div>"
        }
        let archive = detail.archiveURL.map {
            let escaped = PartHarnessHTML.escape($0.absoluteString)
            return "<p class=\"g2 gsp\"><a href=\"#\" onclick=\"return popUp('\(escaped)',480,320)\">"
                + "Archive Download</a></p>"
        } ?? ""
        return "<html><head><title>\(title)</title></head><body><div class=\"gm\">"
            + "<div id=\"gleft\"><div id=\"gd1\"><div style=\"width:250px; height:354px; "
            + "background:transparent url(\(cover)) 0 0 no-repeat\"></div></div></div>"
            + "<div id=\"gd2\"><h1 id=\"gn\">\(title)</h1>"
            + "<h1 id=\"gj\">\(PartHarnessHTML.escape(detail.jpnTitle ?? ""))</h1></div>"
            + "<div id=\"gmid\"><div id=\"gd3\">"
            + "<div id=\"gdc\"><div class=\"cs\">\(detail.category.rawValue)</div></div>"
            + "<div id=\"gdn\"><a href=\"https://e-hentai.org/uploader/\(uploader)\">\(uploader)</a></div>"
            + "\(infoTable(detail))<div id=\"gdr\"><table><tr><td id=\"grt2\">"
            + "<div id=\"rating_image\" class=\"\(isOwn ? "ir irb" : "ir")\" style=\"background-position:\(stars)\">"
            + "</div></td><td id=\"grt3\"><span id=\"rating_count\">\(detail.ratingCount)</span></td></tr>"
            + "<tr><td id=\"rating_label\" colspan=\"3\">Average: \(String(format: "%.2f", detail.rating))</td></tr>"
            + "</table></div><div id=\"gdf\"><div style=\"float:left\">&nbsp; "
            + "<a id=\"favoritelink\" href=\"#\">\(fav)</a></div></div></div>"
            + "<div id=\"gd4\"><div id=\"taglist\"><table>\(tagHTML)</table></div></div>"
            + "<div id=\"gd5\">\(archive)"
            + "<p class=\"g2\"><a href=\"#\">Torrent Download (\(detail.torrentCount))</a></p>"
            + "</div></div></div>\(previews(page.previewURLs, pageCount: detail.pageCount))\(comments(page.comments))"
            + "<script type=\"text/javascript\">\nvar gid = \(detail.gid);\nvar apikey = \"0123456789abcdef01\";\n"
            + "var average_rating = \(detail.rating);\n</script></body></html>"
    }

    private static func infoTable(_ detail: GalleryDetail) -> String {
        let visible = switch detail.visibility {
        case .yes: "Yes"
        case .no(let reason): "No (\(PartHarnessHTML.escape(reason)))"
        }
        let parent = detail.parentURL.map { "<a href=\"\($0.absoluteString)\">\($0.lastPathComponent)</a>" } ?? "None"
        let unit = ["KB": "KiB", "MB": "MiB", "GB": "GiB"][detail.sizeType] ?? detail.sizeType
        let rows = [
            ("Posted:", PartHarnessHTML.utcDate(detail.postedDate)), ("Parent:", parent), ("Visible:", visible),
            ("Language:", "\(detail.language.rawValue) &nbsp;"), ("File Size:", "\(detail.sizeCount) \(unit)"),
            ("Length:", "\(detail.pageCount) pages"), ("Favorited:", "\(detail.favoritedCount) times")
        ]
        return "<div id=\"gdd\"><table>"
            + rows.map { "<tr><td class=\"gdt1\">\($0.0)</td><td class=\"gdt2\">\($0.1)</td></tr>" }.joined()
            + "</table></div>"
    }

    private static func previews(_ urls: [Int: URL], pageCount: Int) -> String {
        let pages = urls.keys.sorted()
        let items = pages.compactMap { page in
            urls[page].map {
                "<a><div title=\"Page \(page): \(page).jpg\" "
                    + "style=\"background:transparent url(\($0.absoluteString)) 0 0 no-repeat\"></div></a>"
            }
        }.joined()
        return "<p class=\"gpc\">Showing 1 - \(pages.count) of \(pageCount) images</p>"
            + "<div id=\"gdt\" class=\"gt100\">\(items)</div>"
    }

    private static func comments(_ comments: [GalleryComment]) -> String {
        let items = comments.map { comment in
            let posted = PartHarnessHTML.utcDate(comment.commentDate, format: "dd MMMM yyyy, HH:mm")
            let score = comment.score.map {
                "<div class=\"c5 nosel\"><span>\(PartHarnessHTML.escape($0))</span></div>"
            } ?? ""
            let text = PartHarnessHTML.escape(comment.contents.compactMap(\.text).joined())
                .replacingOccurrences(of: "\n", with: "<br>")
            return "<div class=\"c1\"><div class=\"c2\">"
                + "<div class=\"c3\">Posted on \(posted) by: &nbsp; \(PartHarnessHTML.escape(comment.author))</div>"
                + "\(controls(comment))\(score)</div>"
                + "<div class=\"c6\" id=\"comment_\(comment.commentID)\">\(text)</div></div>"
        }.joined()
        return "<div id=\"cdiv\" class=\"gm\">\(items)</div>"
    }

    private static func controls(_ comment: GalleryComment) -> String {
        guard comment.votable || comment.editable else { return "" }
        var out = "<div class=\"c4 nosel\">"
        if comment.votable {
            let id = comment.commentID
            let upStyle = comment.votedUp ? "color:blue" : ""
            let downStyle = comment.votedDown ? "color:blue" : ""
            out += "[<a id=\"comment_vote_up_\(id)\" style=\"\(upStyle)\" href=\"#\">Vote+</a>] "
                + "[<a id=\"comment_vote_down_\(id)\" style=\"\(downStyle)\" href=\"#\">Vote-</a>]"
        }
        if comment.editable { out += "[<a href=\"#\" onclick=\"edit_comment(\(comment.commentID))\">Edit</a>]" }
        return out + "</div>"
    }
}
#endif
