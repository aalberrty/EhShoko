import EhModels
import Foundation
import Kanna

// MARK: EhSetting

extension Parser {
    /// Parses the site settings page (`uconfig.php`). An option every account has and the page
    /// lacks fails the parse; those only some accounts have stay `nil`.
    public static func parseEhSetting(doc: HTMLDocument) throws -> EhSetting {
        let forms = doc.xpath("//form [@method='post']").filter { $0["id"] == nil }
        guard let profileOuter = doc.at_xpath("//div [@id='profile_outer']"), let node = forms.last
        else { throw AppError.parseFailed }

        let form = SettingsForm(node: node)
        var setting = EhSetting()
        try setting.readProfiles(from: SettingsForm(node: profileOuter))
        try setting.readImageOptions(from: form)
        try setting.readGalleryOptions(from: form)
        try setting.readFilterOptions(from: form)
        try setting.readThumbnailOptions(from: form)
        setting.readViewerOptions(from: form)
        return setting
    }
}

private extension EhSetting {
    mutating func readProfiles(from form: SettingsForm) throws {
        ehProfiles = form.options(of: "profile_set")
            .compactMap { option in
                Int(option.value).map {
                    EhProfile(value: $0, name: option.text, isSelected: option.isSelected)
                }
            }
            .sorted()
        let buttons = form.node.xpath("//input [@type='button']")
        guard ehProfiles.contains(where: \.isSelected), buttons.first != nil
        else { throw AppError.parseFailed }
        isCapableOfCreatingNewProfile = buttons.contains { $0["value"] == "Create New" }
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

    /// Where images load from. The page since mid-2026 says "You appear to be located in
    /// <strong>country</strong>, … from the <strong>region</strong> H@H Region." over a list
    /// of regions; older pages said "browsing the site from <strong>country</strong>" over a
    /// list of countries. Both are read the same way: the list as the page gives it, and the
    /// detected country and region from the paragraph's bold texts, which are not required.
    mutating func readImageLocation(from form: SettingsForm) throws {
        let options = form.options(of: "co")
        guard let selected = options.first(where: \.isSelected) ?? options.first
        else { throw AppError.parseFailed }
        hahRegion = selected.value
        hahRegions = options.map { SiteOption(value: $0.value, text: $0.text) }
        let bold = form.node
            .xpath("//div [@class='optouter'][.//select [@name='co']]//p//strong")
            .compactMap { $0.text?.trimmingCharacters(in: .whitespacesAndNewlines) }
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
        ratingsColor = try form.required(form.inputs("ru").first)["value"] ?? ""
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
        guard form.node.at_xpath("//div [@id='xlasel']") != nil,
              let uploaders = form.node.at_xpath("//textarea [@name='xu']")
        else { throw AppError.parseFailed }
        excludedLanguages = EhSetting.languageValues.map { form.isChecked("xl_\($0)") ?? false }
        excludedUploaders = uploaders.text ?? ""
    }

    mutating func readThumbnailOptions(from form: SettingsForm) throws {
        // The form's values, not `ThumbnailSize` raw values.
        let sizes: [String: ThumbnailSize] = ["0": .auto, "1": .normal, "2": .small]
        let buttons = form.inputs("ts")
        capableThumbnailConfigSizes = buttons
            .filter { $0["disabled"] != "disabled" }
            .compactMap { $0["value"].flatMap { sizes[$0] } }
        guard !capableThumbnailConfigSizes.isEmpty,
              let size = buttons.first(where: { $0["checked"] == "checked" })?["value"].flatMap({ sizes[$0] })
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

// MARK: Form controls

/// Reads a form's controls by `name`. A control the form lacks, or with a value the app does
/// not know, fails the parse unless the result is optional.
struct SettingsForm {
    let node: Kanna.XMLElement
    private let inputs: [String: [Kanna.XMLElement]]

    init(node: Kanna.XMLElement) {
        self.node = node
        inputs = Dictionary(grouping: node.xpath("//input")) { $0["name"] ?? "" }
    }

    func inputs(_ name: String) -> [Kanna.XMLElement] {
        inputs[name] ?? []
    }

    func required<Value>(_ value: Value?) throws -> Value {
        guard let value else { throw AppError.parseFailed }
        return value
    }

    func text(_ name: String) throws -> String {
        try required(inputs(name).first?["value"])
    }

    /// A text field's number, or `defaultValue` when its text is not a number.
    func number(_ name: String, default defaultValue: Float = 0) throws -> Float {
        try required(inputs(name).first)["value"].flatMap(Float.init) ?? defaultValue
    }

    /// Whether the checkbox is checked, or `nil` without one.
    func isChecked(_ name: String) -> Bool? {
        inputs(name).first.map { $0["checked"] == "checked" }
    }

    /// Whether the radio button with `value` is the checked one, or `nil` without any button.
    func isChosen(_ value: Int, for name: String) -> Bool? {
        let buttons = inputs(name)
        return buttons.isEmpty ? nil : checkedValue(of: buttons) == value
    }

    func choice<Choice: RawRepresentable<Int>>(_ name: String) throws -> Choice {
        try required(checkedValue(of: inputs(name)).flatMap(Choice.init))
    }

    /// The highest option the account may pick: the largest value among enabled radio buttons.
    func highestChoice<Choice: RawRepresentable<Int>>(_ name: String) throws -> Choice {
        let values = inputs(name)
            .filter { $0["disabled"] != "disabled" }
            .map { $0["value"].flatMap { Int($0) } ?? 0 }
        return try required(Choice(rawValue: values.max() ?? 0))
    }

    /// Every option of a `select`, in the page's order.
    func options(of name: String) -> [(text: String, value: String, isSelected: Bool)] {
        node.xpath("//select [@name='\(name)']//option").compactMap { option in
            guard let text = option.text, let value = option["value"] else { return nil }
            return (text, value, option["selected"] == "selected")
        }
    }

    private func checkedValue(of buttons: [Kanna.XMLElement]) -> Int? {
        buttons.last { $0["checked"] == "checked" }?["value"].flatMap { Int($0) }
    }
}
