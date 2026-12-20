import EhDatabase
import EhModels
import Foundation

// MARK: - Page summary

nonisolated public struct ReaderPageSummary: Equatable, Sendable {
    public var failedPageCount = 0
    public var currentPageHasImage = false
}

extension ReaderModel {
    public func failureReason(at page: Int) -> AppError? {
        resolver.failure(of: page)
    }

    /// Computes total distinct failed pages in O(1) from the tracked failure sets.
    func refreshFailedPageCount() {
        let count: Int
        if failedImagePages.isEmpty {
            count = failedResolvedPages.count
        } else if failedResolvedPages.isEmpty {
            count = failedImagePages.count
        } else {
            count = failedImagePages.count + failedResolvedPages.count(where: { !failedImagePages.contains($0) })
        }
        if count != pageSummary.failedPageCount {
            pageSummary.failedPageCount = count
            failedPageCount = count
        }
    }

    func refreshCurrentPageHasImage() {
        let hasImage = resolver.image(of: currentPage) != nil
        if hasImage != pageSummary.currentPageHasImage {
            pageSummary.currentPageHasImage = hasImage
            currentPageHasImage = hasImage
        }
    }

    func pageDidChange(_ page: Int) {
        if page == currentPage { refreshCurrentPageHasImage() }
    }

    func refreshPageSummary() {
        refreshFailedPageCount()
        refreshCurrentPageHasImage()
    }
}

// MARK: - Control panel, slider, auto-play & reload

extension ReaderModel {
    static let previewDelay: Duration = .milliseconds(150)

    public func sliderEditingChanged(_ isEditing: Bool) {
        guard isEditing != showsSliderPreview else { return }
        showsSliderPreview = isEditing
        setAutoPlay(.off)
        previewDebounce?.cancel()
        previewDebounce = nil
        if isEditing {
            loadStripPreviews()
        } else {
            jump(to: sliderPage)
        }
    }

    public func cancelSliderEditing() {
        guard showsSliderPreview else { return }
        showsSliderPreview = false
        previewDebounce?.cancel()
        previewDebounce = nil
        if sliderPage != currentPage { sliderPage = currentPage }
    }

    public func setSliderPage(_ page: Int) {
        let page = min(max(page, 1), max(pageCount, 1))
        guard page != sliderPage else { return }
        sliderPage = page
        if showsSliderPreview {
            scheduleStripPreviews()
        } else {
            jump(to: page)
        }
    }

    public var previewStripPages: [Int] {
        let reach = max(previewStripLength - 1, 0) / 2
        return Array((sliderPage - reach)...(sliderPage + reach))
    }

    public func loadStripThumbnails() {
        guard !showsSliderPreview else { return }
        loadStripPreviews()
    }

    private func jump(to page: Int) {
        guard page != currentPage || isAtEnd else { return }
        engine?.scrollToPage(page)
    }

    private func scheduleStripPreviews() {
        previewDebounce?.cancel()
        previewDebounce = Task { [weak self, clock] in
            do {
                try await clock.sleep(for: Self.previewDelay)
            } catch {
                return
            }
            self?.loadStripPreviews()
        }
    }

    private func loadStripPreviews() {
        for page in previewStripPages where page >= 1 && page <= pageCount && previewURLs[page] == nil {
            previews.load(previewPage: resolver.paging.previewPage(for: page))
        }
    }

    func previewPageDidLoad(_ listed: PreviewPage, previewPage: Int) {
        resolver.adopt(listed, previewPage: previewPage)
        if !listed.previewURLs.isEmpty {
            previewURLs.merge(listed.previewURLs) { _, new in new }
        }
        for page in GalleryPage.pages(gid: gallery.gid, listedOn: listed) {
            writer.add(page)
        }
        if showsSliderPreview {
            loadStripPreviews()
        }
    }

    public func setAutoPlay(_ policy: ReaderAutoPlayPolicy) {
        autoPlayTask?.cancel()
        autoPlayTask = nil
        if autoPlay != policy { autoPlay = policy }
        guard let seconds = policy.seconds else { return }
        autoPlayTask = Task { [weak self, clock] in
            while true {
                do {
                    try await clock.sleep(for: .seconds(seconds))
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                if engine?.advance() != true {
                    autoPlayTask = nil
                    autoPlay = .off
                    return
                }
            }
        }
    }

    public func showSettings() {
        destination = .settings
    }

    public func reloadAllImages() {
        resolver.reset()
        previews.reset()
        previewURLs = [:]
        failedImagePages = []
        failedResolvedPages = []
        staleCandidates = []
        sizedPages = []
        writer.deletePages()
        refreshPageSummary()
        engine?.reloadData()
    }

    public func retryAllFailedImages() {
        let pages = failedImagePages
        failedImagePages = []
        failedResolvedPages = []
        resolver.retryAllFailed()
        refreshFailedPageCount()
        for page in pages.sorted() {
            engine?.reloadPage(page)
        }
        previews.retryFailed()
    }
}

// MARK: - Image context menu actions

extension ReaderModel {
    public func imageActions(for page: Int) -> [ReaderImageAction] {
        guard let image = resolver.image(of: page) else { return [.reload] }
        var actions: [ReaderImageAction] = [.reload, .copy, .save]
        if image.originalImageURL != nil {
            actions.append(.saveOriginal)
        }
        actions.append(.share)
        return actions
    }

    public func perform(_ action: ReaderImageAction, page: Int) {
        if action == .reload {
            failedImagePages.remove(page)
            staleCandidates.remove(page)
            resolver.refetch(page)
            refreshFailedPageCount()
            return
        }
        guard let image = resolver.image(of: page),
              let url = action == .saveOriginal ? image.originalImageURL : image.imageURL
        else { return }
        lastActionID += 1
        let id = lastActionID
        actionTasks[id] = Task { [weak self] in
            await self?.run(action, url: url, page: page)
            self?.actionTasks[id] = nil
        }
    }

    private func run(_ action: ReaderImageAction, url: URL, page: Int) async {
        let data: Data
        do {
            data = try await imageCache.imageData(url)
        } catch {
            if !Task.isCancelled { notice = .error }
            return
        }
        guard !Task.isCancelled else { return }
        switch action {
        case .reload:
            break
        case .copy:
            await clipboard.copyImage(data)
            notice = .copiedToClipboard
        case .save, .saveOriginal:
            notice = await photoLibrary.saveImage(data) ? .savedToPhotoLibrary : .error
        case .share:
            do {
                let file = try await ReaderShareFile.write(data, gid: gallery.gid, page: page)
                removeSharedFile()
                sharedFile = file
                destination = .share(file)
            } catch {
                notice = .error
            }
        }
    }

    func removeSharedFile() {
        guard let file = sharedFile else { return }
        sharedFile = nil
        Task { await ReaderShareFile.remove(file) }
    }
}

// MARK: - Closing page & parsed titles

nonisolated public struct ReaderParsedTitles: Equatable, Sendable {
    public var title: ParsedTitle
    public var japaneseTitle: ParsedTitle?

    public func preferred(japanese prefersJapanese: Bool) -> ParsedTitle {
        prefersJapanese ? japaneseTitle ?? title : title
    }
}

extension ReaderModel {
    public func trailerVisibilityDidChange(_ isCurrent: Bool) {
        if isAtEnd != isCurrent {
            isAtEnd = isCurrent
            translation.atEndDidChange()
        }
        if isCurrent, autoPlay != .off {
            setAutoPlay(.off)
        }
    }

    public func title(prefersJapanese: Bool) -> String {
        detail?.title(prefersJapanese: prefersJapanese) ?? gallery.title
    }

    public func parsedTitle(prefersJapanese: Bool) -> ParsedTitle {
        parsedTitles?.preferred(japanese: prefersJapanese) ?? ParsedTitle(raw: title(prefersJapanese: prefersJapanese))
    }

    public func shortTitle(prefersJapanese: Bool) -> String {
        parsedTitle(prefersJapanese: prefersJapanese).core
    }

    func parseTitles() async {
        let title = detail?.title ?? gallery.title
        let japaneseTitle = detail?.jpnTitle
        let parsed = await Self.parse(title: title, japaneseTitle: japaneseTitle)
        guard !isClosed, parsed != parsedTitles else { return }
        parsedTitles = parsed
    }

    @concurrent
    nonisolated private static func parse(title: String, japaneseTitle: String?) async -> ReaderParsedTitles {
        ReaderParsedTitles(title: TitleParser.parse(title), japaneseTitle: japaneseTitle.map(TitleParser.parse))
    }
}
