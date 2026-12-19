import EhModels
import Foundation
import Synchronization

/// Pure request builder for one selected `GalleryHost`.
public struct EhRequestBuilder: Sendable, Hashable {
    public let host: GalleryHost
    public init(host: GalleryHost) { self.host = host }

    public var hostURL: URL { host.url }
    public var myTagsURL: URL { hostURL.appendingPathComponent("mytags") }

    public func galleryTorrentsURL(gid: String, token: String) -> URL {
        hostURL.appendingPathComponent("gallerytorrents.php")
            .appendingQueryItems([URLQueryItem(name: "gid", value: gid), URLQueryItem(name: "t", value: token)])
    }

    var apiURL: URL { hostURL.appendingPathComponent("api.php") }
    var uConfigURL: URL { hostURL.appendingPathComponent("uconfig.php") }
    var galleryPopupsURL: URL { hostURL.appendingPathComponent("gallerypopups.php") }
    var popularURL: URL { hostURL.appendingPathComponent("popular") }
    var watchedURL: URL { hostURL.appendingPathComponent("watched") }
    var favoritesURL: URL { hostURL.appendingPathComponent("favorites.php") }
}

// MARK: Lists

extension EhRequestBuilder {
    public func searchGalleries(keyword: String, filter: Filter, after lastID: String? = nil) -> URLRequest {
        list(hostURL, [URLQueryItem(name: "f_search", value: keyword)] + cursor(lastID), filter: filter)
    }

    public func frontpageGalleries(filter: Filter, after lastID: String? = nil) -> URLRequest {
        list(hostURL, cursor(lastID), filter: filter)
    }

    public func popularGalleries(filter: Filter) -> URLRequest {
        list(popularURL, [], filter: filter)
    }

    public func watchedGalleries(filter: Filter, keyword: String = "", after lastID: String? = nil) -> URLRequest {
        let search = keyword.isEmpty ? [] : [URLQueryItem(name: "f_search", value: keyword)]
        return list(watchedURL, cursor(lastID) + search, filter: filter)
    }

    public func favoritesGalleries(
        favIndex: Int, keyword: String = "", sortOrder: FavoritesSortOrder? = nil,
        after last: (gid: String, timestamp: String)? = nil
    ) -> URLRequest {
        var items = cursor(last.map { "\($0.gid)-\($0.timestamp)" })
        items.append(URLQueryItem(name: "favcat", value: favIndex == -1 ? "all" : String(favIndex)))
        if !keyword.isEmpty {
            items.append(URLQueryItem(name: "f_search", value: keyword))
            items += ["sn", "st", "sf"].map { URLQueryItem(name: $0, value: "on") }
        }
        if let sortOrder {
            items.append(URLQueryItem(name: "inline_set", value: sortOrder == .favoritedTime ? "fs_f" : "fs_p"))
        }
        return RequestEncoding.get(favoritesURL.appendingQueryItems(items))
    }

    public func toplistsGalleries(type: ToplistsType, pageNum: Int? = nil) -> URLRequest {
        var items = [URLQueryItem(name: "tl", value: String(type.categoryIndex))]
        if let pageNum { items.append(URLQueryItem(name: "p", value: String(pageNum))) }
        return RequestEncoding.get(EhEndpoints.toplist.appendingQueryItems(items))
    }

    private func list(_ base: URL, _ items: [URLQueryItem], filter: Filter) -> URLRequest {
        RequestEncoding.get(base.appendingQueryItems(items + FilterQuery.items(for: filter)))
    }

    private func cursor(_ next: String?) -> [URLQueryItem] {
        next.map { [URLQueryItem(name: "next", value: $0)] } ?? []
    }
}

// MARK: Account, gallery, operations & reader

extension EhRequestBuilder {
    public func login(username: String, password: String) -> URLRequest {
        RequestEncoding.postForm(EhEndpoints.login, fields: [
            ("b", "d"), ("bt", "1-1"), ("CookieDate", "1"),
            ("UserName", username), ("PassWord", password), ("ipb_login_submit", "Login!")
        ])
    }

    public func ehProfile(action: EhProfileAction? = nil, name: String? = nil, set: Int? = nil) -> URLRequest {
        var fields: [(String, String)] = []
        if let action { fields.append(("profile_action", action.rawValue)) }
        if let name { fields.append(("profile_name", name)) }
        if let set { fields.append(("profile_set", String(set))) }
        return RequestEncoding.postForm(uConfigURL, fields: fields)
    }

    public func submitEhSettingChanges(_ ehSetting: EhSetting) -> URLRequest {
        RequestEncoding.postForm(uConfigURL, fields: EhSettingForm.fields(for: ehSetting))
    }

    public func galleryDetail(galleryURL: URL) -> URLRequest {
        RequestEncoding.get(galleryURL.appendingQueryItems([URLQueryItem(name: "hc", value: "1")]))
    }

    public func galleryArchiveFunds(galleryURL: URL) -> URLRequest? {
        EhURL.replacingHost(of: galleryURL, with: .ehentai).map(RequestEncoding.get)
    }

    public func galleryTorrents(gid: String, token: String) -> URLRequest {
        RequestEncoding.get(galleryTorrentsURL(gid: gid, token: token))
    }

    public func galleryPreviewPage(galleryURL: URL, pageNum: Int) -> URLRequest {
        RequestEncoding.get(galleryURL.appendingQueryItems([URLQueryItem(name: "p", value: String(pageNum))]))
    }

    public func favorGallery(gid: String, token: String, favIndex: Int) -> URLRequest {
        let url = galleryPopupsURL.appendingQueryItems([
            URLQueryItem(name: "gid", value: gid),
            URLQueryItem(name: "t", value: token),
            URLQueryItem(name: "act", value: "addfav")
        ])
        return RequestEncoding.postForm(url, fields: [
            ("favcat", String(favIndex)), ("favnote", ""), ("apply", "Add to Favorites"), ("update", "1")
        ])
    }

    public func unfavorGallery(gid: String) -> URLRequest {
        RequestEncoding.postForm(favoritesURL, fields: [
            ("ddact", "delete"), ("modifygids[]", gid), ("apply", "Apply")
        ])
    }

    public func sendDownloadCommand(archiveURL: URL, resolution: String) -> URLRequest {
        RequestEncoding.postForm(archiveURL, fields: [("hathdl_xres", resolution)])
    }

    public func rateGallery(apiuid: Int, apikey: String, gid: Int, token: String, rating: Int) -> URLRequest {
        RequestEncoding.postJSON(apiURL, body: RateGalleryBody(
            method: "rategallery", apiuid: apiuid, apikey: apikey, gid: gid, token: token, rating: rating
        ))
    }

    public func commentGallery(content: String, galleryURL: URL) -> URLRequest {
        let escaped = content.replacingOccurrences(of: "\n", with: "%0A")
        return RequestEncoding.postForm(galleryURL, fields: [("commenttext_new", escaped)])
    }

    public func editGalleryComment(commentID: String, content: String, galleryURL: URL) -> URLRequest {
        let escaped = content.replacingOccurrences(of: "\n", with: "%0A")
        return RequestEncoding.postForm(galleryURL, fields: [
            ("edit_comment", commentID), ("commenttext_edit", escaped)
        ])
    }

    public func voteGalleryComment(
        apiuid: Int, apikey: String, gid: Int, token: String, commentID: Int, commentVote: Int
    ) -> URLRequest {
        RequestEncoding.postJSON(apiURL, body: VoteCommentBody(
            method: "votecomment", apiuid: apiuid, apikey: apikey, gid: gid, token: token,
            commentID: commentID, commentVote: commentVote
        ))
    }

    public func voteGalleryTag(
        apiuid: Int, apikey: String, gid: Int, token: String, tag: String, vote: Int
    ) -> URLRequest {
        RequestEncoding.postJSON(apiURL, body: VoteTagBody(
            method: "taggallery", apiuid: apiuid, apikey: apikey, gid: gid, token: token, tags: tag, vote: vote
        ))
    }

    public func galleryNormalImageURLRefetch(thumbnailURL: URL, skipServerIdentifier: String) -> URLRequest {
        RequestEncoding.get(thumbnailURL.appendingQueryItems([URLQueryItem(name: "nl", value: skipServerIdentifier)]))
    }

    public func galleryMPVImageURL(
        gid: Int, index: Int, mpvKey: String, mpvImageKey: String, skipServerIdentifier: String?
    ) -> URLRequest {
        RequestEncoding.postJSON(apiURL, body: MPVImageDispatchBody(
            method: "imagedispatch", gid: gid, page: index,
            imgkey: mpvImageKey, mpvkey: mpvKey, nl: skipServerIdentifier
        ))
    }
}

// MARK: Fixed endpoints

public enum EhEndpoints {
    public static let ehentai = GalleryHost.ehentai.url
    public static let exhentai = GalleryHost.exhentai.url
    public static let forum = URL(string: "https://forums.e-hentai.org/index.php")!
    public static let login = forum.appendingQueryItems([
        URLQueryItem(name: "act", value: "Login"), URLQueryItem(name: "CODE", value: "01")
    ])
    public static let webLogin = forum.appendingQueryItems([URLQueryItem(name: "act", value: "Login")])
    public static let news = ehentai.appendingPathComponent("news.php")
    public static let toplist = ehentai.appendingPathComponent("toplist.php")

    private static let github = URL(string: "https://github.com/")!
    private static let githubAPI = URL(string: "https://api.github.com/repos/")!

    static func tagTranslatorRelease(language: TranslatableLanguage) -> URL {
        githubAPI.appendingPathComponent("\(language.repoName)/releases/latest")
    }

    static func tagTranslatorDownload(language: TranslatableLanguage) -> URL {
        github.appendingPathComponent("\(language.repoName)/releases/latest/download/\(language.remoteFilename)")
    }
}

// MARK: Encoding, filter query & settings form

enum RequestEncoding {
    private static let formComponentAllowed: CharacterSet = {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+")
        return allowed
    }()

    private static let jsonEncoder: Mutex<JSONEncoder> = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return Mutex(encoder)
    }()

    static func formBody(_ fields: [(String, String)]) -> Data? {
        fields.map { escape($0) + "=" + escape($1) }.joined(separator: "&").data(using: .utf8)
    }

    private static func escape(_ component: String) -> String {
        component.addingPercentEncoding(withAllowedCharacters: formComponentAllowed) ?? ""
    }

    static func jsonBody(_ value: some Encodable & Sendable) -> Data? {
        jsonEncoder.withLock { try? $0.encode(value) }
    }

    static func get(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        return request
    }

    static func postForm(_ url: URL, fields: [(String, String)]) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = formBody(fields)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        return request
    }

    static func postJSON(_ url: URL, body: some Encodable & Sendable) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = jsonBody(body)
        return request
    }
}

enum FilterQuery {
    static func items(for filter: Filter) -> [URLQueryItem] {
        var values: [URLQueryItem] = []
        var switches: [URLQueryItem] = []
        func addValue(_ name: String, _ value: String) { values.append(URLQueryItem(name: name, value: value)) }
        func addSwitch(_ name: String, _ isOn: Bool = true) {
            if isOn { switches.append(URLQueryItem(name: name, value: "on")) }
        }

        let mask = filter.categoryMask
        if mask != 0, mask != 1023 { addValue("f_cats", String(mask)) }
        guard filter.advanced else { return values }
        switches.append(URLQueryItem(name: "advsearch", value: "1"))

        addSwitch("f_sname", filter.galleryName)
        addSwitch("f_stags", filter.galleryTags)
        addSwitch("f_sdesc", filter.galleryDesc)
        addSwitch("f_storr", filter.torrentFilenames)
        addSwitch("f_sto", filter.onlyWithTorrents)
        addSwitch("f_sdt1", filter.lowPowerTags)
        addSwitch("f_sdt2", filter.downvotedTags)
        addSwitch("f_sh", filter.expungedGalleries)
        if filter.minRatingActivated, (2...5).contains(filter.minRating) {
            addSwitch("f_sr")
            addValue("f_srdd", String(filter.minRating))
        }
        if filter.pageRangeActivated {
            addSwitch("f_sp")
            let range = filter.effectivePageRange
            if let minPages = range.min { addValue("f_spf", String(minPages)) }
            if let maxPages = range.max { addValue("f_spt", String(maxPages)) }
        }
        addSwitch("f_sfl", filter.disableLanguage)
        addSwitch("f_sfu", filter.disableUploader)
        addSwitch("f_sft", filter.disableTags)
        return values + switches
    }
}

enum EhSettingForm {
    static func fields(for setting: EhSetting) -> [(String, String)] {
        var fields: [(String, String)] = [
            ("uh", String(setting.loadThroughHathSetting.rawValue)), ("co", setting.hahRegion),
            ("xr", String(setting.imageResolution.rawValue)), ("rx", String(Int(setting.imageSizeWidth))),
            ("ry", String(Int(setting.imageSizeHeight))), ("tl", String(setting.galleryName.rawValue)),
            ("ar", String(setting.archiverBehavior.rawValue)), ("dm", String(setting.displayMode.rawValue)),
            ("pp", setting.showSearchRangeIndicator ? "0" : "1"), ("fs", String(setting.favoritesSortOrder.rawValue)),
            ("ru", setting.ratingsColor), ("ft", String(Int(setting.tagFilteringThreshold))),
            ("wt", String(Int(setting.tagWatchingThreshold))), ("tf", setting.showFilteredRemovalCount ? "0" : "1"),
            ("xu", setting.excludedUploaders), ("rc", String(setting.searchResultCount.rawValue)),
            ("lt", String(setting.thumbnailLoadTiming.rawValue)),
            ("tr", String(setting.thumbnailConfigRows.rawValue)),
            ("tp", String(Int(setting.coverScaleFactor))), ("vp", String(Int(setting.viewportVirtualWidth))),
            ("cs", String(setting.commentsSortOrder.rawValue)),
            ("sc", String(setting.commentVotesShowTiming.rawValue)),
            ("tb", String(setting.tagsSortOrder.rawValue)), ("pn", String(setting.galleryPageNumbering.rawValue)),
            ("apply", "Apply")
        ]
        if setting.enableGalleryThumbnailSelector { fields.append(("xn_0", "on")) }
        switch setting.thumbnailConfigSize {
        case .auto: fields.append(("ts", "0"))
        case .normal: fields.append(("ts", "1"))
        case .small: fields.append(("ts", "2"))
        case .large: break
        }
        for (index, name) in EhSetting.categoryNames.enumerated()
        where setting.disabledCategories.indices.contains(index) {
            fields.append(("ct_\(name)", setting.disabledCategories[index] ? "1" : "0"))
        }
        for index in 0...9 where setting.favoriteCategories.indices.contains(index) {
            fields.append(("favorite_\(index)", setting.favoriteCategories[index]))
        }
        for (index, excluded) in setting.excludedLanguages.enumerated()
        where excluded && EhSetting.languageValues.indices.contains(index) {
            fields.append(("xl_\(EhSetting.languageValues[index])", "on"))
        }
        if let original = setting.useOriginalImages { fields.append(("oi", original ? "1" : "0")) }
        if let mpv = setting.useMultiplePageViewer { fields.append(("qb", mpv ? "1" : "0")) }
        if let style = setting.multiplePageViewerStyle { fields.append(("ms", String(style.rawValue))) }
        if let pane = setting.multiplePageViewerShowThumbnailPane { fields.append(("mt", pane ? "0" : "1")) }
        return fields
    }
}

private struct RateGalleryBody: Encodable, Sendable {
    let method: String; let apiuid: Int; let apikey: String; let gid: Int; let token: String; let rating: Int
}

private struct VoteCommentBody: Encodable, Sendable {
    let method: String; let apiuid: Int; let apikey: String
    let gid: Int; let token: String; let commentID: Int; let commentVote: Int
    enum CodingKeys: String, CodingKey {
        case method, apiuid, apikey, gid, token
        case commentID = "comment_id", commentVote = "comment_vote"
    }
}

private struct VoteTagBody: Encodable, Sendable {
    let method: String; let apiuid: Int; let apikey: String
    let gid: Int; let token: String; let tags: String; let vote: Int
}

private struct MPVImageDispatchBody: Encodable, Sendable {
    let method: String; let gid: Int; let page: Int; let imgkey: String; let mpvkey: String; let nl: String?
}
