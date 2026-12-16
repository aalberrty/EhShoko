import EhModels
import SwiftUI

// The gallery and viewer pages: the sections of more than one setting.

struct CommentsSection: View, Equatable {
    let editor: EhSettingEditor
    let order: EhSetting.CommentsSortOrder
    let timing: EhSetting.CommentVotesShowTiming

    var body: some View {
        EhSettingSection(title: L10n.Localizable.EhSettingView.Section.Title.galleryComments) {
            OptionPicker(
                title: L10n.Localizable.EhSettingView.Title.commentsSortOrder,
                selection: editor.binding(\.commentsSortOrder, order), name: \.localizedName
            )
            OptionPicker(
                title: L10n.Localizable.EhSettingView.Title.commentsVotesShowTiming,
                selection: editor.binding(\.commentVotesShowTiming, timing), name: \.localizedName
            )
        }
    }
}

/// Only shown when the page offers the multi-page viewer.
struct MultiPageViewerSection: View, Equatable {
    let editor: EhSettingEditor
    let isOn: Bool?
    let style: EhSetting.MultiplePageViewerStyle?
    let showsPane: Bool?

    var body: some View {
        if let isOn = editor.binding(\.useMultiplePageViewer, isOn),
           let style = editor.binding(\.multiplePageViewerStyle, style),
           let showsPane = editor.binding(\.multiplePageViewerShowThumbnailPane, showsPane) {
            EhSettingSection(title: L10n.Localizable.EhSettingView.Section.Title.multiPageViewer) {
                Toggle(L10n.Localizable.EhSettingView.Title.useMultiPageViewer, isOn: isOn)
                OptionPicker(
                    title: L10n.Localizable.EhSettingView.Title.displayStyle, selection: style, name: \.localizedName
                )
                Toggle(L10n.Localizable.EhSettingView.Title.showThumbnailPane, isOn: showsPane)
            }
        }
    }
}
