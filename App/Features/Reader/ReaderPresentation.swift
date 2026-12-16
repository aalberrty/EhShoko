import EhFeatures

// User-facing text and symbols for the reader's model types.

extension ReaderAutoPlayPolicy {
    var localizedName: String {
        switch seconds {
        case nil: L10n.Localizable.Enum.AutoPlayPolicy.Value.off
        case 1?: L10n.Localizable.Common.Value.second("1")
        case let seconds?: L10n.Localizable.Common.Value.seconds("\(seconds)")
        }
    }

    /// "Every 5 seconds", or its name while off.
    var intervalName: String {
        seconds.map { L10n.Localizable.Reader.Autoplay.every($0) } ?? localizedName
    }
}

extension ReaderImageAction {
    var localizedName: String {
        typealias Strings = L10n.Localizable.ReadingView.ContextMenu.Button
        return switch self {
        case .reload: Strings.reload
        case .copy: Strings.copy
        case .save: Strings.save
        case .saveOriginal: Strings.saveOriginal
        case .share: Strings.share
        }
    }

    var symbolName: String {
        switch self {
        case .reload: "arrow.counterclockwise"
        case .copy: "plus.square.on.square"
        case .save: "square.and.arrow.down"
        case .saveOriginal: "square.and.arrow.down.on.square"
        case .share: "square.and.arrow.up"
        }
    }
}

extension ReaderModel.Notice {
    var hud: HUDConfiguration {
        switch self {
        case .copiedToClipboard: .copiedToClipboard
        case .savedToPhotoLibrary: .savedToPhotoLibrary
        case .error: .error
        }
    }
}
