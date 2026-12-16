import EhModels

// Rules that tie settings together.

/// The blur radius auto-lock brings with it when there is no blur.
let autoLockBlurRadius: Double = 10

/// The site's ten favourites folders.
let favoriteFolders = 0...9

extension Setting {
    /// Satisfies the rules once `field` was changed: what it was changed to wins.
    mutating func enforceRules(after field: PartialKeyPath<Setting>) {
        switch field {
        case \.autoLockPolicy where autoLockPolicy != .never && backgroundBlurRadius == 0:
            backgroundBlurRadius = autoLockBlurRadius
        case \.backgroundBlurRadius where backgroundBlurRadius == 0:
            autoLockPolicy = .never
        case \.maximumScaleFactor:
            doubleTapScaleFactor = min(doubleTapScaleFactor, maximumScaleFactor)
        case \.doubleTapScaleFactor:
            maximumScaleFactor = max(maximumScaleFactor, doubleTapScaleFactor)
        case \.lastFavoriteFolder:
            keepFavoriteFolderInRange()
        default:
            break
        }
    }

    /// This value with every rule satisfied.
    ///
    /// When a whole value breaks a rule there is no "changed" field to tell which side wins, so
    /// this picks the outcome that keeps the user's explicit choices safest: auto-lock stays on
    /// (blur becomes 10) and the maximum zoom stays put (double-tap is lowered to it).
    func enforcingRules() -> Setting {
        var setting = self
        // What depends on the tags extension goes off with it (`Setting.enablesTagsExtension`).
        setting.enablesTagsExtension = enablesTagsExtension
        setting.enforceRules(after: \.autoLockPolicy)
        setting.enforceRules(after: \.maximumScaleFactor)
        setting.keepFavoriteFolderInRange()
        return setting
    }

    private mutating func keepFavoriteFolderInRange() {
        lastFavoriteFolder = min(max(lastFavoriteFolder, favoriteFolders.lowerBound), favoriteFolders.upperBound)
    }
}
