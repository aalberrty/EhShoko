import EhModels

// The design setting as a whole (`Design/designs/README.md` section 3). Each part's property
// is read at that part's switch point only; these accessors are for Settings and the wizard,
// except `look`, which every reader of the look uses.

extension SettingsStore {
    /// The look the app wears. The one place that decides it: if colours and type should
    /// follow the first screen instead, this returns `designStart` and `.look` leaves
    /// `DesignPart.choosable`.
    public var look: DesignStyle { self.designLook }

    /// All eight choices. Reading it observes all eight properties, so only Settings and the
    /// wizard read it. Setting it remembers a result that is not a preset in `designCustom`.
    public var designChoices: DesignChoices {
        get {
            DesignChoices(
                bar: self.designBar, start: self.designStart, list: self.designList, gallery: self.designGallery,
                reader: self.designReader, search: self.designSearch, library: self.designLibrary, look: self.designLook
            )
        }
        set {
            update { setting in
                setting.assign(newValue)
                if newValue.preset == nil { setting.designCustom = newValue }
            }
        }
    }

    /// Sets all eight parts to `preset`. `designCustom` is kept, so the mix can come back.
    public func applyDesignPreset(_ preset: DesignStyle) {
        update { $0.assign(DesignChoices(preset: preset)) }
    }

    /// Sets one part; when the result is not a preset it becomes `designCustom`.
    public func setDesign(_ option: DesignOption, for part: DesignPart) {
        var choices = designChoices
        choices[part] = option
        designChoices = choices
    }

    /// Brings back the last mix, if one was made.
    public func restoreCustomDesign() {
        guard let custom = self.designCustom else { return }
        update { $0.assign(custom) }
    }
}

private extension Setting {
    mutating func assign(_ choices: DesignChoices) {
        designBar = choices.bar
        designStart = choices.start
        designList = choices.list
        designGallery = choices.gallery
        designReader = choices.reader
        designSearch = choices.search
        designLibrary = choices.library
        designLook = choices.look
    }
}
