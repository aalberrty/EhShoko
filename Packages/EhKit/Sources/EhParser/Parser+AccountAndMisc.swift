import EhModels
import Foundation

// MARK: EhSetting

extension Parser {
    /// Parses the site settings page (`uconfig.php`).
    public static func parseEhSetting(doc: HTMLDocument) throws -> EhSetting {
        try doc.withHTML { root in
            guard let profileOuter = root.elem("div", id: "profile_outer"),
                  let settingsFormElem = root.firstElement(
                      named: "form",
                      where: { $0.attr("method")?.equalsLowerASCII("post") == true && $0.attr("id") == nil }
                  )
            else { throw AppError.parseFailed }
            let form = SettingsForm(slice: settingsFormElem.inner)
            var setting = EhSetting()
            try setting.readProfiles(from: SettingsForm(slice: profileOuter.inner))
            try setting.readImageOptions(from: form)
            try setting.readGalleryOptions(from: form)
            try setting.readFilterOptions(from: form)
            try setting.readThumbnailOptions(from: form)
            setting.readViewerOptions(from: form)
            return setting
        }
    }
}

private extension EhSetting {
    mutating func readProfiles(from form: SettingsForm) throws {
        ehProfiles = form.options(of: "profile_set").compactMap { opt in
            Int(opt.value).map { EhProfile(value: $0, name: opt.text, isSelected: opt.isSelected) }
        }.sorted()
        var buttons = [HTMLTag]()
        form.slice.forEachTag(named: "input") { tag in
            if tag.attr("type")?.equalsLowerASCII("button") == true { buttons.append(tag) }
        }
        guard ehProfiles.contains(where: \.isSelected), !buttons.isEmpty else { throw AppError.parseFailed }
        isCapableOfCreatingNewProfile = buttons.contains { $0.attrDecoded("value") == "Create New" }
    }

    mutating func readImageOptions(from form: SettingsForm) throws {
        loadThroughHathSetting = try form.choice("uh")
        capableLoadThroughHathSetting = try form.highestChoice("uh")
        try readImageLocation(from: form)
        imageResolution = try form.choice("xr")
        capableImageResolution = try form.highestChoice("xr")
        imageSizeWidth = try form.number("rx")
        imageSizeHeight = try form.number("ry")
        useOriginalImages = form.isChosen(1, for: "oi")
    }

    mutating func readImageLocation(from form: SettingsForm) throws {
        let options = form.options(of: "co")
        guard let selected = options.first(where: \.isSelected) ?? options.first else { throw AppError.parseFailed }
        hahRegion = selected.value
        hahRegions = options.map { SiteOption(value: $0.value, text: $0.text) }
        var bold = [String]()
        form.slice.eachElem("div", cls: "optouter") { opt in
            guard opt.inner.firstTag(named: "select", where: { $0.attr("name")?.equalsASCII("co") == true }) != nil
            else { return }
            opt.inner.forEachElement(named: "p") { para in
                para.inner.forEachElement(named: "strong") {
                    bold.append($0.inner.textContent().trimmingCharacters(in: .whitespacesAndNewlines))
                }
            }
        }
        detectedCountry = bold.first ?? ""
        detectedRegion = bold.dropFirst().first ?? ""
    }

    mutating func readGalleryOptions(from form: SettingsForm) throws {
        galleryName = try form.choice("tl")
        archiverBehavior = try form.choice("ar")
        displayMode = try form.choice("dm")
        showSearchRangeIndicator = try form.required(form.isChosen(0, for: "pp"))
        enableGalleryThumbnailSelector = try form.required(form.isChecked("xn_0"))
        favoriteCategories = try (0...9).map { try form.text("favorite_\($0)") }
        favoritesSortOrder = try form.choice("fs")
        ratingsColor = try form.required(form.inputs("ru").first).attrDecoded("value") ?? ""
        searchResultCount = try form.choice("rc")
        capableSearchResultCount = try form.highestChoice("rc")
        commentsSortOrder = try form.choice("cs")
        commentVotesShowTiming = try form.choice("sc")
        tagsSortOrder = try form.choice("tb")
        galleryPageNumbering = try form.choice("pn")
    }

    mutating func readFilterOptions(from form: SettingsForm) throws {
        disabledCategories = try EhSetting.categoryNames.map { name in
            switch try form.text("ct_\(name)") {
            case "0": false
            case "1": true
            default: throw AppError.parseFailed
            }
        }
        tagFilteringThreshold = try form.number("ft")
        tagWatchingThreshold = try form.number("wt")
        showFilteredRemovalCount = try form.required(form.isChosen(0, for: "tf"))
        guard form.slice.firstTag(named: "div", where: { $0.attr("id")?.equalsASCII("xlasel") == true }) != nil,
              let uploaders = form.slice.firstElement(
                  named: "textarea", where: { $0.attr("name")?.equalsASCII("xu") == true }
              )
        else { throw AppError.parseFailed }
        excludedLanguages = EhSetting.languageValues.map { form.isChecked("xl_\($0)") ?? false }
        excludedUploaders = uploaders.inner.decodedString()
    }

    mutating func readThumbnailOptions(from form: SettingsForm) throws {
        let sizes: [String: ThumbnailSize] = ["0": .auto, "1": .normal, "2": .small]
        let buttons = form.inputs("ts")
        capableThumbnailConfigSizes = buttons
            .filter { !$0.hasAttr("disabled") }
            .compactMap { $0.attrDecoded("value").flatMap { sizes[$0] } }
        guard !capableThumbnailConfigSizes.isEmpty,
              let size = buttons.first(where: { $0.hasAttr("checked") })?
                  .attrDecoded("value").flatMap({ sizes[$0] })
        else { throw AppError.parseFailed }
        thumbnailConfigSize = size
        thumbnailLoadTiming = try form.choice("lt")
        thumbnailConfigRows = try form.choice("tr")
        capableThumbnailConfigRowCount = try form.highestChoice("tr")
        coverScaleFactor = try form.number("tp", default: 100)
        viewportVirtualWidth = try form.number("vp")
    }

    mutating func readViewerOptions(from form: SettingsForm) {
        useMultiplePageViewer = form.isChosen(1, for: "qb")
        multiplePageViewerStyle = try? form.choice("ms")
        multiplePageViewerShowThumbnailPane = form.isChosen(0, for: "mt")
    }
}

private struct SettingsForm {
    let slice: HTMLSlice
    private let inputsByName: [String: [HTMLTag]]

    init(slice: HTMLSlice) {
        self.slice = slice
        var grouped = [String: [HTMLTag]]()
        slice.forEachTag(named: "input") { grouped[$0.attrDecoded("name") ?? "", default: []].append($0) }
        self.inputsByName = grouped
    }

    func inputs(_ name: String) -> [HTMLTag] { inputsByName[name] ?? [] }
    func text(_ name: String) throws -> String { try required(inputs(name).first?.attrDecoded("value")) }
    func required<Value>(_ value: Value?) throws -> Value {
        guard let value else { throw AppError.parseFailed }
        return value
    }
    func number(_ name: String, default defaultValue: Float = 0) throws -> Float {
        try required(inputs(name).first).attrDecoded("value").flatMap(Float.init) ?? defaultValue
    }
    func isChecked(_ name: String) -> Bool? {
        inputs(name).first.map { $0.hasAttr("checked") }
    }
    func isChosen(_ value: Int, for name: String) -> Bool? {
        let buttons = inputs(name)
        return buttons.isEmpty ? nil : checkedValue(of: buttons) == value
    }
    func choice<Choice: RawRepresentable<Int>>(_ name: String) throws -> Choice {
        try required(checkedValue(of: inputs(name)).flatMap(Choice.init))
    }
    func highestChoice<Choice: RawRepresentable<Int>>(_ name: String) throws -> Choice {
        let values = inputs(name)
            .filter { !$0.hasAttr("disabled") }
            .map { $0.attrDecoded("value").flatMap(Int.init) ?? 0 }
        return try required(Choice(rawValue: values.max() ?? 0))
    }
    func options(of name: StaticString) -> [(text: String, value: String, isSelected: Bool)] {
        guard let select = slice.firstElement(named: "select", where: { $0.attr("name")?.equalsASCII(name) == true })
        else { return [] }
        var result = [(text: String, value: String, isSelected: Bool)]()
        select.inner.forEachElement(named: "option") { opt in
            guard let value = opt.attrDecoded("value") else { return }
            result.append((opt.inner.textContent(), value, opt.hasAttr("selected")))
        }
        return result
    }
    private func checkedValue(of buttons: [HTMLTag]) -> Int? {
        buttons.last { $0.hasAttr("checked") }?.attrDecoded("value").flatMap(Int.init)
    }
}

// MARK: Account, Folders, Forum Profile & Greeting

extension Parser {
    /// The user's favorite folder names from the settings page, keyed by folder index 0–9.
    public static func parseFavoriteCategories(doc: HTMLDocument) throws -> [Int: String] {
        let categories: [Int: String] = doc.withHTML { root in
            var result = [Int: String]()
            root.forEachElement(named: "div", where: { $0.attr("id")?.equalsASCII("favsel") == true }) { favsel in
                favsel.inner.forEachTag(named: "input") { input in
                    guard let name = input.attrDecoded("name"), let value = input.attrDecoded("value"),
                          let type = FavoritesType(rawValue: name)
                    else { return }
                    result[type.index] = value
                }
            }
            return result
        }
        guard !categories.isEmpty else { throw AppError.parseFailed }
        return categories
    }

    /// Whether the settings page lists the app's own profile, and its value.
    public static func parseProfileIndex(doc: HTMLDocument) throws -> VerifyEhProfileResponse {
        try doc.withHTML { root in
            guard let select = root.firstElement(
                named: "select", where: { $0.attr("name")?.equalsASCII("profile_set") == true }
            ) else { throw AppError.parseFailed }
            var (optionCount, profileNotFound) = (0, true)
            var profileValue: Int?
            select.inner.forEachElement(named: "option") { opt in
                optionCount += 1
                if EhSetting.verifyAppProfileName(with: opt.inner.textContent()) {
                    profileNotFound = false
                    profileValue = opt.attrDecoded("value").flatMap(Int.init)
                }
            }
            guard optionCount >= 1 else { throw AppError.parseFailed }
            return VerifyEhProfileResponse(profileValue: profileValue, isProfileNotFound: profileNotFound)
        }
    }

    /// The ten folders listed above a favourites page (`div.fp` / `div.fp.fps`), with names and counts.
    public static func parseFavoriteFolders(doc: HTMLDocument) -> [FavoriteFolder] {
        doc.withHTML { root in
            var folders = [FavoriteFolder]()
            var position = 0
            // Match word "fp" so the active selected folder (`class="fp fps"` on `favorites.php?favcat=N`)
            // is included, while "Show All Favorites" (no child divs) is skipped before advancing `position`.
            root.forEachElement(named: "div", where: { $0.attr("class")?.containsWordASCII("fp") == true }) { block in
                var cells = [HTMLElement]()
                block.inner.forEachDirectChild(named: "div") { cells.append($0) }
                guard let first = cells.first, let last = cells.last,
                      let count = Int(first.inner.textContent().filter(\.isWholeNumber))
                else { return }
                let fallbackIndex = position
                position += 1
                let idx = block.attrDecoded("onclick").flatMap { onclick -> Int? in
                    guard let range = onclick.range(of: "favcat=") else { return nil }
                    return Int(onclick[range.upperBound...].prefix(while: \.isWholeNumber))
                } ?? fallbackIndex
                let name = last.inner.textContent().trimmingCharacters(in: .whitespacesAndNewlines)
                guard (0...9).contains(idx), !folders.contains(where: { $0.index == idx }) else { return }
                folders.append(FavoriteFolder(index: idx, name: name.isEmpty ? "Favorites \(idx)" : name, count: count))
            }
            return folders.sorted { $0.index < $1.index }
        }
    }

    static let forumBaseURL = URL(string: "https://forums.e-hentai.org/index.php")
    public static func parseForumProfile(doc: HTMLDocument) throws -> ForumProfile {
        try doc.withHTML { root in
            guard let name = root.elem("div", id: "profilename")?.inner.textContent()
                .trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty
            else { throw AppError.parseFailed }
            var avatarURL: URL?
            root.forEachTag(named: "img") { img in
                if let url = img.attrDecoded("src").flatMap(forumUploadURL) { avatarURL = url }
            }
            return ForumProfile(displayName: name, avatarURL: avatarURL)
        }
    }
    static func forumUploadURL(_ source: String) -> URL? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed, relativeTo: forumBaseURL)?.absoluteURL,
              url.scheme?.lowercased() == "https", url.host()?.lowercased() == "forums.e-hentai.org",
              url.path(percentEncoded: false).hasPrefix("/uploads/")
        else { return nil }
        return url
    }

    public static func parseGreeting(doc: HTMLDocument, now: Date = Date()) throws -> Greeting {
        try doc.withHTML { root in
            guard let pane = root.elem("div", id: "eventpane") else { throw AppError.parseFailed }
            return try parseGreeting(in: pane.inner, now: now)
        }
    }

    static func parseGreeting(in pane: HTMLSlice, now: Date = Date()) throws -> Greeting {
        var greeting = Greeting()
        try pane.scanElements(named: "p") { para in
            let text = para.inner.textContent()
            guard text.contains("You gain") else { return true }
            var values = [String]()
            para.inner.forEachElement(named: "strong") { values.append($0.inner.textContent()) }
            let types = gainedTypes(text: text, gainedValues: values)
            let ints = values.compactMap {
                Int($0.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: " ", with: ""))
            }
            guard ints.count == types.count else { throw AppError.parseFailed }
            for (idx, kind) in types.enumerated() {
                switch kind {
                case "EXP": greeting.gainedEXP = ints[idx]
                case "Credits": greeting.gainedCredits = ints[idx]
                case "GP": greeting.gainedGP = ints[idx]
                case "Hath": greeting.gainedHath = ints[idx]
                default: break
                }
            }
            return false
        }
        greeting.updateTime = now
        return greeting
    }

    private static func gainedTypes(text: String, gainedValues: [String]) -> [String] {
        let kinds = ["EXP", "Credits", "GP", "Hath"]
        var remaining = text[...]
        var types = [String]()
        for (index, value) in gainedValues.enumerated() {
            guard let range = remaining.range(of: value) else { break }
            let prefix = remaining[..<range.upperBound]
            if index > 0, let kind = kinds.first(where: prefix.contains) { types.append(kind) }
            remaining = remaining[range.upperBound...]
            if index == gainedValues.count - 1, let kind = kinds.first(where: remaining.contains) {
                types.append(kind)
            }
        }
        return types
    }
}

// MARK: Archive, Torrents & Ban

extension Parser {
    public static func parseGalleryArchive(doc: HTMLDocument) throws -> GalleryArchive {
        try doc.withHTML { root in
            guard let table = root.firstElement(named: "table") else { throw AppError.parseFailed }
            var archives = [GalleryArchive.HathArchive]()
            table.inner.forEachElement(named: "td") { cell in
                if let item = parseHathArchive(in: cell.inner) { archives.append(item) }
            }
            return GalleryArchive(hathArchives: archives)
        }
    }

    private static func parseHathArchive(in cell: HTMLSlice) -> GalleryArchive.HathArchive? {
        var resolution: ArchiveResolution?
        var (fileSize, gpPrice): (String?, String?) = (nil, nil)
        cell.scanElements(named: "p") { para in
            let text = para.inner.textContent()
            if let res = ArchiveResolution(rawValue: text) {
                resolution = res
            } else if text.contains("N/A") {
                fileSize = "N/A"; gpPrice = "N/A"
                if resolution != nil { return false }
            } else if text.contains("KiB") || text.contains("MiB") || text.contains("GiB") {
                fileSize = text
            } else {
                gpPrice = text
            }
            return true
        }
        guard let resolution, let fileSize, let gpPrice else { return nil }
        return GalleryArchive.HathArchive(resolution: resolution, fileSize: fileSize, gpPrice: gpPrice)
    }

    public static func parseGalleryArchiveResponse(
        doc: HTMLDocument
    ) throws -> (archive: GalleryArchive, galleryPoints: String?, credits: String?) {
        let archive = try parseGalleryArchive(doc: doc)
        guard let (galleryPoints, credits) = try? parseCurrentFunds(doc: doc) else { return (archive, nil, nil) }
        return (archive, galleryPoints, credits)
    }

    public static func parseCurrentFunds(doc: HTMLDocument) throws -> (String, String) {
        let found: (String, String)? = doc.withHTML { root in
            var funds: (String, String)?
            root.scanElements(named: "p") { para in
                let text = para.inner.textContent()
                guard let rangeA = text.range(of: "GP"), let cred = text.between("[?]", and: "Credits") else {
                    return true
                }
                let gpVal = text[..<rangeA.lowerBound]
                    .trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")
                let credVal = cred.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")
                funds = (gpVal, credVal)
                return false
            }
            return funds
        }
        guard let found else { throw AppError.parseFailed }
        return found
    }

    public static func parseDownloadCommandResponse(doc: HTMLDocument) throws -> String {
        let response: String? = doc.withHTML { root in
            guard let dbDiv = root.elem("div", id: "db") else { return nil }
            var parts = [String]()
            dbDiv.inner.forEachElement(named: "p") { parts.append($0.inner.textContent()) }
            return condenseDownloadResponse(parts.joined(separator: " "))
        }
        guard let response else { throw AppError.parseFailed }
        return response
    }

    private static func condenseDownloadResponse(_ raw: String) -> String {
        guard let resPart = raw.between("A ", and: "resolution") ?? raw.between("An ", and: "resolution"),
              let clientPart = raw.between("client", and: "Downloads")
        else { return raw }
        let res = String(resPart).trimmingCharacters(in: .whitespacesAndNewlines).firstLetterCapitalized
        guard ArchiveResolution(rawValue: res) != nil else { return raw }
        let client = String(clientPart).trimmingCharacters(in: .whitespacesAndNewlines)
        return client.isEmpty ? res : "\(res) -> \(client)"
    }

    public static func parseGalleryTorrents(doc: HTMLDocument) -> [GalleryTorrent] {
        doc.withHTML { root in
            var torrents = [GalleryTorrent]()
            root.forEachElement(named: "form") { form in
                var fields = TorrentFields()
                form.inner.forEachElement(named: "tr") { row in
                    row.inner.forEachElement(named: "td") { fields.apply(cell: $0.inner) }
                }
                if let torrent = fields.build() { torrents.append(torrent) }
            }
            return torrents
        }
    }

    public static func parseBanInterval(doc: HTMLDocument) -> BanInterval? {
        doc.withHTML { root in
            guard root.containsASCII("The ban expires in ") else { return nil }
            return parseBanInterval(text: root.firstElement(named: "body")?.inner.textContent() ?? root.textContent())
        }
    }

    public static func parseBanInterval(text: String) -> BanInterval? {
        guard let range = text.range(of: "The ban expires in ") else { return nil }
        return parseBanInterval(expireDescription: String(text[range.upperBound...]))
    }

    static func parseBanInterval(expireDescription: String) -> BanInterval {
        if let days = leadingNumber(expireDescription, before: "days") {
            return .days(days, hours: andNumber(expireDescription, before: "hours"))
        }
        if let hours = leadingNumber(expireDescription, before: "hours") {
            return .hours(hours, minutes: andNumber(expireDescription, before: "minutes"))
        }
        if let minutes = leadingNumber(expireDescription, before: "minutes") {
            return .minutes(minutes, seconds: andNumber(expireDescription, before: "seconds"))
        }
        return .unrecognized(content: expireDescription)
    }

    private static func leadingNumber(_ text: String, before unit: String) -> Int? {
        text.range(of: unit).flatMap { Int(text[..<$0.lowerBound].trimmingCharacters(in: .whitespaces)) }
    }
    private static func andNumber(_ text: String, before unit: String) -> Int? {
        text.between("and", and: unit).flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    }
}

private struct TorrentFields {
    var postedTime, fileSize, uploader, fileName, hash: String?
    var seedCount, peerCount, downloadCount: Int?
    var torrentURL: URL?

    mutating func apply(cell: HTMLSlice) {
        let text = cell.textContent()
        if let val = strip("Posted: ", from: text) { postedTime = val }
        if let val = strip("Size: ", from: text) { fileSize = val }
        if let val = strip("Seeds: ", from: text) { seedCount = Int(val) }
        if let val = strip("Peers: ", from: text) { peerCount = Int(val) }
        if let val = strip("Downloads: ", from: text) { downloadCount = Int(val) }
        if let val = strip("Uploader: ", from: text) { uploader = val }
        guard let link = cell.firstElement(named: "a"), let href = link.attrDecoded("href"),
              let url = URL(string: href), let range = url.lastPathComponent.range(of: ".torrent")
        else { return }
        hash = String(url.lastPathComponent[..<range.lowerBound])
        torrentURL = url
        fileName = link.inner.textContent()
    }

    private func strip(_ marker: String, from text: String) -> String? {
        text.contains(marker) ? text.replacingOccurrences(of: marker, with: "") : nil
    }

    func build() -> GalleryTorrent? {
        guard let postedTime, let postedDate = DateParse.publishDate(postedTime),
              let fileSize, let seedCount, let peerCount, let downloadCount,
              let uploader, let fileName, let hash, let torrentURL
        else { return nil }
        return GalleryTorrent(
            postedDate: postedDate, fileSize: fileSize, seedCount: seedCount, peerCount: peerCount,
            downloadCount: downloadCount, uploader: uploader, fileName: fileName, hash: hash, torrentURL: torrentURL
        )
    }
}
