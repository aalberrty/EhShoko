// swiftlint:disable all
// Generated using SwiftGen — https://github.com/SwiftGen/SwiftGen

import Foundation

// swiftlint:disable superfluous_disable_command file_length implicit_return prefer_self_in_static_references

// MARK: - Strings

// swiftlint:disable explicit_type_interface function_parameter_count identifier_name line_length
// swiftlint:disable nesting type_body_length type_name vertical_whitespace_opening_braces
internal enum L10n {
  internal enum Constant {
    internal enum App {
      internal enum Acknowledgement {
        internal enum Link {
          internal static let grdb = L10n.tr("Constant", "app.acknowledgement.link.grdb", fallback: "https://github.com/groue/GRDB.swift")
          internal static let kanna = L10n.tr("Constant", "app.acknowledgement.link.kanna", fallback: "https://github.com/tid-kijyun/Kanna")
          internal static let kingfisher = L10n.tr("Constant", "app.acknowledgement.link.kingfisher", fallback: "https://github.com/onevcat/Kingfisher")
          internal static let sfSafeSymbols = L10n.tr("Constant", "app.acknowledgement.link.sfSafeSymbols", fallback: "https://github.com/SFSafeSymbols/SFSafeSymbols")
          internal static let swiftDependencies = L10n.tr("Constant", "app.acknowledgement.link.swiftDependencies", fallback: "https://github.com/pointfreeco/swift-dependencies")
          internal static let swiftGen = L10n.tr("Constant", "app.acknowledgement.link.swiftGen", fallback: "https://github.com/SwiftGen/SwiftGen")
          internal static let swiftyOpenCC = L10n.tr("Constant", "app.acknowledgement.link.swiftyOpenCC", fallback: "https://github.com/ddddxxx/SwiftyOpenCC")
        }
        internal enum Text {
          internal static let grdb = L10n.tr("Constant", "app.acknowledgement.text.grdb", fallback: "GRDB.swift")
          internal static let kanna = L10n.tr("Constant", "app.acknowledgement.text.kanna", fallback: "Kanna")
          internal static let kingfisher = L10n.tr("Constant", "app.acknowledgement.text.kingfisher", fallback: "Kingfisher")
          internal static let sfSafeSymbols = L10n.tr("Constant", "app.acknowledgement.text.sfSafeSymbols", fallback: "SFSafeSymbols")
          internal static let swiftDependencies = L10n.tr("Constant", "app.acknowledgement.text.swiftDependencies", fallback: "swift-dependencies")
          internal static let swiftGen = L10n.tr("Constant", "app.acknowledgement.text.swiftGen", fallback: "SwiftGen")
          internal static let swiftyOpenCC = L10n.tr("Constant", "app.acknowledgement.text.swiftyOpenCC", fallback: "SwiftyOpenCC")
        }
      }
      internal enum Contact {
        internal enum Link {
          internal static let gitHub = L10n.tr("Constant", "app.contact.link.gitHub", fallback: "https://github.com/aalberrty/EhShoko")
        }
        internal enum Text {
          internal static let gitHub = L10n.tr("Constant", "app.contact.text.gitHub", fallback: "GitHub")
        }
      }
      internal enum SpecialThanks {
        internal enum Link {
          internal static let ehTagTranslation = L10n.tr("Constant", "app.special_thanks.link.ehTagTranslation", fallback: "https://github.com/EhTagTranslation")
        }
        internal enum Text {
          internal static let ehTagTranslation = L10n.tr("Constant", "app.special_thanks.text.ehTagTranslation", fallback: "EhTagTranslation")
        }
      }
    }
    internal enum Website {
      internal enum Response {
        internal static let galleryUnavailable = L10n.tr("Constant", "website.response.gallery_unavailable", fallback: "This gallery has been removed or is unavailable.")
      }
    }
  }
  internal enum InfoPlist {
    internal static let nsFaceIDUsageDescription = L10n.tr("InfoPlist", "NSFaceIDUsageDescription", fallback: "EhShoko uses Face ID to unlock the app when Auto-Lock is on.")
    internal static let nsPhotoLibraryAddUsageDescription = L10n.tr("InfoPlist", "NSPhotoLibraryAddUsageDescription", fallback: "EhShoko saves the images you choose to your photo library.")
  }
  internal enum Localizable {
    internal enum AboutView {
      internal enum Section {
        internal enum Title {
          internal static let acknowledgements = L10n.tr("Localizable", "about_view.section.title.acknowledgements", fallback: "Open-source software")
          internal static let specialThanks = L10n.tr("Localizable", "about_view.section.title.special_thanks", fallback: "Thanks to")
        }
      }
      internal enum Title {
        internal static let ehShoko = L10n.tr("Localizable", "about_view.title.ehShoko", fallback: "EhShoko")
      }
    }
    internal enum AccountSettingView {
      internal enum Button {
        internal static let accountConfiguration = L10n.tr("Localizable", "account_setting_view.button.account_configuration", fallback: "Site settings")
        internal static let copyCookies = L10n.tr("Localizable", "account_setting_view.button.copy_cookies", fallback: "Copy cookies")
        internal static let login = L10n.tr("Localizable", "account_setting_view.button.login", fallback: "Sign in")
        internal static let logout = L10n.tr("Localizable", "account_setting_view.button.logout", fallback: "Sign out")
        internal static let tagsManagement = L10n.tr("Localizable", "account_setting_view.button.tags_management", fallback: "Edit My Tags")
      }
      internal enum Cookies {
        internal static let footer = L10n.tr("Localizable", "account_setting_view.cookies.footer", fallback: "Tap a field to paste a cookie value. Changes save automatically.")
      }
      internal enum Title {
        internal static let showsNewDawnGreeting = L10n.tr("Localizable", "account_setting_view.title.shows_new_dawn_greeting", fallback: "Show the daily reward")
      }
    }
    internal enum AppearanceSettingView {
      internal enum Menu {
        internal enum Title {
          internal static let infite = L10n.tr("Localizable", "appearance_setting_view.menu.title.infite", fallback: "No limit")
        }
      }
      internal enum Title {
        internal static let displaysJapaneseTitle = L10n.tr("Localizable", "appearance_setting_view.title.displays_japanese_title", fallback: "Prefer Japanese titles")
        internal static let maximumNumberOfTags = L10n.tr("Localizable", "appearance_setting_view.title.maximum_number_of_tags", fallback: "Tags to show")
        internal static let showsTagsInList = L10n.tr("Localizable", "appearance_setting_view.title.shows_tags_in_list", fallback: "Show tags in lists")
        internal static let theme = L10n.tr("Localizable", "appearance_setting_view.title.theme", fallback: "Theme")
      }
    }
    internal enum ArchivesView {
      internal enum Button {
        internal static let downloadToHathClient = L10n.tr("Localizable", "archives_view.button.download_to_hath_client", fallback: "Send to H@H client")
      }
      internal enum Title {
        internal static let archives = L10n.tr("Localizable", "archives_view.title.archives", fallback: "Archive")
      }
    }
    internal enum CommentsView {
      internal enum Title {
        internal static let comments = L10n.tr("Localizable", "comments_view.title.comments", fallback: "Comments")
      }
    }
    internal enum Common {
      internal static let add = L10n.tr("Localizable", "common.add", fallback: "Add")
      internal static let back = L10n.tr("Localizable", "common.back", fallback: "Back")
      internal static let cancel = L10n.tr("Localizable", "common.cancel", fallback: "Cancel")
      internal static let close = L10n.tr("Localizable", "common.close", fallback: "Close")
      internal static let `none` = L10n.tr("Localizable", "common.none", fallback: "None")
      internal enum Value {
        internal static func day(_ p1: Any) -> String {
          return L10n.tr("Localizable", "common.value.day", String(describing: p1), fallback: "%@ day")
        }
        internal static func days(_ p1: Any) -> String {
          return L10n.tr("Localizable", "common.value.days", String(describing: p1), fallback: "%@ days")
        }
        internal static func hour(_ p1: Any) -> String {
          return L10n.tr("Localizable", "common.value.hour", String(describing: p1), fallback: "%@ hour")
        }
        internal static func hours(_ p1: Any) -> String {
          return L10n.tr("Localizable", "common.value.hours", String(describing: p1), fallback: "%@ hours")
        }
        internal static func minute(_ p1: Any) -> String {
          return L10n.tr("Localizable", "common.value.minute", String(describing: p1), fallback: "%@ minute")
        }
        internal static func minutes(_ p1: Any) -> String {
          return L10n.tr("Localizable", "common.value.minutes", String(describing: p1), fallback: "%@ minutes")
        }
        internal static func pages(_ p1: Any) -> String {
          return L10n.tr("Localizable", "common.value.pages", String(describing: p1), fallback: "%@ pages")
        }
        internal static func records(_ p1: Any) -> String {
          return L10n.tr("Localizable", "common.value.records", String(describing: p1), fallback: "%@ entries")
        }
        internal static func second(_ p1: Any) -> String {
          return L10n.tr("Localizable", "common.value.second", String(describing: p1), fallback: "%@ second")
        }
        internal static func seconds(_ p1: Any) -> String {
          return L10n.tr("Localizable", "common.value.seconds", String(describing: p1), fallback: "%@ seconds")
        }
        internal static func stars(_ p1: Any) -> String {
          return L10n.tr("Localizable", "common.value.stars", String(describing: p1), fallback: "%@ stars")
        }
      }
    }
    internal enum ConfirmationDialog {
      internal enum Button {
        internal static let clear = L10n.tr("Localizable", "confirmation_dialog.button.clear", fallback: "Clear")
        internal static let delete = L10n.tr("Localizable", "confirmation_dialog.button.delete", fallback: "Delete")
        internal static let dropDatabase = L10n.tr("Localizable", "confirmation_dialog.button.drop_database", fallback: "Delete database")
        internal static let logout = L10n.tr("Localizable", "confirmation_dialog.button.logout", fallback: "Sign out")
        internal static let remove = L10n.tr("Localizable", "confirmation_dialog.button.remove", fallback: "Remove")
        internal static let reset = L10n.tr("Localizable", "confirmation_dialog.button.reset", fallback: "Reset")
      }
      internal enum Title {
        internal static let clear = L10n.tr("Localizable", "confirmation_dialog.title.clear", fallback: "Clear everything here? This can't be undone.")
        internal static let clearHistory = L10n.tr("Localizable", "confirmation_dialog.title.clear_history", fallback: "Clear browsing history? Downloaded page translations will also be removed. This can't be undone.")
        internal static let delete = L10n.tr("Localizable", "confirmation_dialog.title.delete", fallback: "Delete this? This can't be undone.")
        internal static let dropDatabase = L10n.tr("Localizable", "confirmation_dialog.title.drop_database", fallback: "Local history, reading progress, and saved searches will be erased. Your site account and favorites won't be affected.")
        internal static let logout = L10n.tr("Localizable", "confirmation_dialog.title.logout", fallback: "Sign out of your account?")
        internal static let removeCustomTranslations = L10n.tr("Localizable", "confirmation_dialog.title.remove_custom_translations", fallback: "Remove the translations you imported?")
        internal static let reset = L10n.tr("Localizable", "confirmation_dialog.title.reset", fallback: "Reset all filters to their defaults?")
      }
    }
    internal enum DetailView {
      internal enum ActionSection {
        internal enum Button {
          internal static let giveARating = L10n.tr("Localizable", "detail_view.action_section.button.give_a_rating", fallback: "Rate")
        }
      }
      internal enum ContextMenu {
        internal enum Button {
          internal static let detail = L10n.tr("Localizable", "detail_view.context_menu.button.detail", fallback: "Tag details")
          internal static let voteDown = L10n.tr("Localizable", "detail_view.context_menu.button.vote_down", fallback: "Vote down")
          internal static let voteUp = L10n.tr("Localizable", "detail_view.context_menu.button.vote_up", fallback: "Vote up")
          internal static let withdrawVote = L10n.tr("Localizable", "detail_view.context_menu.button.withdraw_vote", fallback: "Remove vote")
        }
      }
      internal enum Section {
        internal enum Title {
          internal static let comments = L10n.tr("Localizable", "detail_view.section.title.comments", fallback: "Comments")
        }
      }
      internal enum ToolbarItem {
        internal enum Button {
          internal static let share = L10n.tr("Localizable", "detail_view.toolbar_item.button.share", fallback: "Share")
        }
      }
    }
    internal enum EhSettingView {
      internal enum Button {
        internal static let createNew = L10n.tr("Localizable", "eh_setting_view.button.create_new", fallback: "New profile")
        internal static let deleteProfile = L10n.tr("Localizable", "eh_setting_view.button.delete_profile", fallback: "Delete profile")
        internal static let rename = L10n.tr("Localizable", "eh_setting_view.button.rename", fallback: "Rename")
        internal static let setAsDefault = L10n.tr("Localizable", "eh_setting_view.button.set_as_default", fallback: "Make default")
      }
      internal enum Description {
        internal static let excludedUploaders = L10n.tr("Localizable", "eh_setting_view.description.excluded_uploaders", fallback: "Hide galleries from these uploaders in all lists and searches. One username per line.")
        internal static func excludedUploadersCount(_ p1: Any, _ p2: Any) -> String {
          return L10n.tr("Localizable", "eh_setting_view.description.excluded_uploaders_count", String(describing: p1), String(describing: p2), fallback: "**%@ of %@** slots used.")
        }
        internal static let galleryCategory = L10n.tr("Localizable", "eh_setting_view.description.gallery_category", fallback: "Choose default categories for Frontpage and Search. Dimmed categories are hidden.")
        internal static func hahRegion(_ p1: Any, _ p2: Any) -> String {
          return L10n.tr("Localizable", "eh_setting_view.description.hah_region", String(describing: p1), String(describing: p2), fallback: "Detected location: **%1$@** (region: **%2$@**). Choose another if you use a VPN or get slow loads.")
        }
        internal static let imageSize = L10n.tr("Localizable", "eh_setting_view.description.image_size", fallback: "Caps displayed image dimensions without resampling (0 = no limit).")
        internal static let ratingsColor = L10n.tr("Localizable", "eh_setting_view.description.ratings_color", fallback: "Five letters, one per star: R (red), G (green), B (blue), or Y (yellow). Default is RRGGB.")
        internal static let tagFilteringThreshold = L10n.tr("Localizable", "eh_setting_view.description.tag_filtering_threshold", fallback: "Hide galleries whose total tag weight falls below this number.")
        internal static let tagWatchingThreshold = L10n.tr("Localizable", "eh_setting_view.description.tag_watching_threshold", fallback: "Show galleries in Watched once their watched tags reach this total weight.")
        internal static let virtualWidth = L10n.tr("Localizable", "eh_setting_view.description.virtual_width", fallback: "Overrides mobile web layout width (0 = automatic; 640–1400 px works well at 100%% scale).")
      }
      internal enum Promt {
        internal static let ratingsColor = L10n.tr("Localizable", "eh_setting_view.promt.ratings_color", fallback: "RRGGB")
      }
      internal enum Section {
        internal enum Title {
          internal static let archiverSettings = L10n.tr("Localizable", "eh_setting_view.section.title.archiver_settings", fallback: "Archiver")
          internal static let coverScaling = L10n.tr("Localizable", "eh_setting_view.section.title.cover_scaling", fallback: "Cover size")
          internal static let excludedLanguages = L10n.tr("Localizable", "eh_setting_view.section.title.excluded_languages", fallback: "Hidden languages")
          internal static let excludedUploaders = L10n.tr("Localizable", "eh_setting_view.section.title.excluded_uploaders", fallback: "Hidden uploaders")
          internal static let favorites = L10n.tr("Localizable", "eh_setting_view.section.title.favorites", fallback: "Favorites")
          internal static let filteredRemovalCount = L10n.tr("Localizable", "eh_setting_view.section.title.filtered_removal_count", fallback: "Filtered count")
          internal static let frontPageSettings = L10n.tr("Localizable", "eh_setting_view.section.title.front_page_settings", fallback: "Frontpage and search")
          internal static let galleryComments = L10n.tr("Localizable", "eh_setting_view.section.title.gallery_comments", fallback: "Comments")
          internal static let galleryNameDisplay = L10n.tr("Localizable", "eh_setting_view.section.title.gallery_name_display", fallback: "Gallery titles")
          internal static let galleryPageThumbnailLabeling = L10n.tr("Localizable", "eh_setting_view.section.title.gallery_page_thumbnail_labeling", fallback: "Thumbnail labels")
          internal static let galleryTags = L10n.tr("Localizable", "eh_setting_view.section.title.gallery_tags", fallback: "Tags")
          internal static let imageLoadSettings = L10n.tr("Localizable", "eh_setting_view.section.title.image_load_settings", fallback: "Image loading")
          internal static let imageSizeSettings = L10n.tr("Localizable", "eh_setting_view.section.title.image_size_settings", fallback: "Image size")
          internal static let multiPageViewer = L10n.tr("Localizable", "eh_setting_view.section.title.multi_page_viewer", fallback: "Multi-page viewer")
          internal static let optionalUIElements = L10n.tr("Localizable", "eh_setting_view.section.title.optional_UI_elements", fallback: "Optional elements")
          internal static let originalImages = L10n.tr("Localizable", "eh_setting_view.section.title.original_images", fallback: "Loads full-quality files when Resolution is Automatic and under 10 MB (4 MB for galleries over a year old).")
          internal static let profileSettings = L10n.tr("Localizable", "eh_setting_view.section.title.profile_settings", fallback: "Profiles")
          internal static let ratings = L10n.tr("Localizable", "eh_setting_view.section.title.ratings", fallback: "Ratings")
          internal static let searchResultCount = L10n.tr("Localizable", "eh_setting_view.section.title.search_result_count", fallback: "Results per page")
          internal static let showSearchRangeIndicator = L10n.tr("Localizable", "eh_setting_view.section.title.show_search_range_indicator", fallback: "Result range")
          internal static let tagFilteringThreshold = L10n.tr("Localizable", "eh_setting_view.section.title.tag_filtering_threshold", fallback: "Tag filter threshold")
          internal static let tagWatchingThreshold = L10n.tr("Localizable", "eh_setting_view.section.title.tag_watching_threshold", fallback: "Tag watch threshold")
          internal static let thumbnailSettings = L10n.tr("Localizable", "eh_setting_view.section.title.thumbnail_settings", fallback: "Thumbnails")
          internal static let viewportOverride = L10n.tr("Localizable", "eh_setting_view.section.title.viewport_override", fallback: "Page width")
        }
      }
      internal enum Title {
        internal static let archiverBehavior = L10n.tr("Localizable", "eh_setting_view.title.archiver_behavior", fallback: "Behavior")
        internal static let commentsSortOrder = L10n.tr("Localizable", "eh_setting_view.title.comments_sort_order", fallback: "Sort comments")
        internal static let commentsVotesShowTiming = L10n.tr("Localizable", "eh_setting_view.title.comments_votes_show_timing", fallback: "Show votes")
        internal static let displayMode = L10n.tr("Localizable", "eh_setting_view.title.display_mode", fallback: "Layout")
        internal static let displayStyle = L10n.tr("Localizable", "eh_setting_view.title.display_style", fallback: "Layout")
        internal static let enableGalleryThumbnailSelector = L10n.tr("Localizable", "eh_setting_view.title.enable_gallery_thumbnail_selector", fallback: "Show the thumbnail selector on gallery pages")
        internal static let favoritesSortOrder = L10n.tr("Localizable", "eh_setting_view.title.favorites_sort_order", fallback: "Sort order")
        internal static let galleryName = L10n.tr("Localizable", "eh_setting_view.title.gallery_name", fallback: "Title")
        internal static let hahRegion = L10n.tr("Localizable", "eh_setting_view.title.hah_region", fallback: "H@H region")
        internal static let horizontal = L10n.tr("Localizable", "eh_setting_view.title.horizontal", fallback: "Width")
        internal static func hostSettings(_ p1: Any) -> String {
          return L10n.tr("Localizable", "eh_setting_view.title.host_settings", String(describing: p1), fallback: "Settings on %@")
        }
        internal static let imageResolution = L10n.tr("Localizable", "eh_setting_view.title.image_resolution", fallback: "Resolution")
        internal static let imageSize = L10n.tr("Localizable", "eh_setting_view.title.image_size", fallback: "Maximum size")
        internal static let loadImagesThroughTheHathNetwork = L10n.tr("Localizable", "eh_setting_view.title.load_images_through_the_hath_network", fallback: "Load images through H@H")
        internal static let ratingsColor = L10n.tr("Localizable", "eh_setting_view.title.ratings_color", fallback: "Star colors")
        internal static let resultCount = L10n.tr("Localizable", "eh_setting_view.title.result_count", fallback: "Results")
        internal static let scaleFactor = L10n.tr("Localizable", "eh_setting_view.title.scale_factor", fallback: "Scale")
        internal static let selectedProfile = L10n.tr("Localizable", "eh_setting_view.title.selected_profile", fallback: "Profile in use")
        internal static let showFilteredRemovalCount = L10n.tr("Localizable", "eh_setting_view.title.show_filtered_removal_count", fallback: "Show filtered count")
        internal static let showLabelBelowGalleryThumbnails = L10n.tr("Localizable", "eh_setting_view.title.show_label_below_gallery_thumbnails", fallback: "Labels")
        internal static let showSearchRangeIndicator = L10n.tr("Localizable", "eh_setting_view.title.show_search_range_indicator", fallback: "Show the result range")
        internal static let showThumbnailPane = L10n.tr("Localizable", "eh_setting_view.title.show_thumbnail_pane", fallback: "Show the thumbnail pane")
        internal static let tagFilteringThreshold = L10n.tr("Localizable", "eh_setting_view.title.tag_filtering_threshold", fallback: "Threshold")
        internal static let tagWatchingThreshold = L10n.tr("Localizable", "eh_setting_view.title.tag_watching_threshold", fallback: "Threshold")
        internal static let tagsSortOrder = L10n.tr("Localizable", "eh_setting_view.title.tags_sort_order", fallback: "Sort tags")
        internal static let thumbnailLoadTiming = L10n.tr("Localizable", "eh_setting_view.title.thumbnail_load_timing", fallback: "Load thumbnails")
        internal static let thumbnailRowCount = L10n.tr("Localizable", "eh_setting_view.title.thumbnail_row_count", fallback: "Rows")
        internal static let thumbnailSize = L10n.tr("Localizable", "eh_setting_view.title.thumbnail_size", fallback: "Size")
        internal static let useMultiPageViewer = L10n.tr("Localizable", "eh_setting_view.title.use_multi_page_viewer", fallback: "Use the multi-page viewer")
        internal static let useOriginalImages = L10n.tr("Localizable", "eh_setting_view.title.use_original_images", fallback: "Use original images")
        internal static let vertical = L10n.tr("Localizable", "eh_setting_view.title.vertical", fallback: "Height")
        internal static let virtualWidth = L10n.tr("Localizable", "eh_setting_view.title.virtual_width", fallback: "Width")
      }
      internal enum ToolbarItem {
        internal enum Button {
          internal static let done = L10n.tr("Localizable", "eh_setting_view.toolbar_item.button.done", fallback: "Done")
          internal static let openWeb = L10n.tr("Localizable", "eh_setting_view.toolbar_item.button.open_web", fallback: "Open on web")
          internal static let save = L10n.tr("Localizable", "eh_setting_view.toolbar_item.button.save", fallback: "Save")
        }
      }
    }
    internal enum Enum {
      internal enum ArchiveResolution {
        internal enum Value {
          internal static let original = L10n.tr("Localizable", "enum.archive_resolution.value.original", fallback: "Original")
        }
      }
      internal enum AutoLockPolicy {
        internal enum Value {
          internal static let instantly = L10n.tr("Localizable", "enum.auto_lock_policy.value.instantly", fallback: "Immediately")
          internal static let never = L10n.tr("Localizable", "enum.auto_lock_policy.value.never", fallback: "Never")
        }
      }
      internal enum AutoPlayPolicy {
        internal enum Value {
          internal static let off = L10n.tr("Localizable", "enum.auto_play_policy.value.off", fallback: "Off")
        }
      }
      internal enum BanInterval {
        internal enum Description {
          internal static let and = L10n.tr("Localizable", "enum.ban_interval.description.and", fallback: "and")
        }
      }
      internal enum Category {
        internal enum Value {
          internal static let artistCG = L10n.tr("Localizable", "enum.category.value.artist_CG", fallback: "Artist CG")
          internal static let asianPorn = L10n.tr("Localizable", "enum.category.value.asian_porn", fallback: "Asian Porn")
          internal static let cosplay = L10n.tr("Localizable", "enum.category.value.cosplay", fallback: "Cosplay")
          internal static let doujinshi = L10n.tr("Localizable", "enum.category.value.doujinshi", fallback: "Doujinshi")
          internal static let gameCG = L10n.tr("Localizable", "enum.category.value.game_CG", fallback: "Game CG")
          internal static let imageSet = L10n.tr("Localizable", "enum.category.value.image_set", fallback: "Image Set")
          internal static let manga = L10n.tr("Localizable", "enum.category.value.manga", fallback: "Manga")
          internal static let misc = L10n.tr("Localizable", "enum.category.value.misc", fallback: "Misc")
          internal static let nonH = L10n.tr("Localizable", "enum.category.value.non_h", fallback: "Non-H")
          internal static let `private` = L10n.tr("Localizable", "enum.category.value.private", fallback: "Private")
          internal static let western = L10n.tr("Localizable", "enum.category.value.western", fallback: "Western")
        }
      }
      internal enum EhSetting {
        internal enum ArchiverBehavior {
          internal enum Value {
            internal static let autoSelectOriginalAutoStart = L10n.tr("Localizable", "enum.eh_setting.archiver_behavior.value.auto_select_original_auto_start", fallback: "Original, start automatically")
            internal static let autoSelectOriginalManualStart = L10n.tr("Localizable", "enum.eh_setting.archiver_behavior.value.auto_select_original_manual_start", fallback: "Original, start manually")
            internal static let autoSelectResampleAutoStart = L10n.tr("Localizable", "enum.eh_setting.archiver_behavior.value.auto_select_resample_auto_start", fallback: "Resampled, start automatically")
            internal static let autoSelectResampleManualStart = L10n.tr("Localizable", "enum.eh_setting.archiver_behavior.value.auto_select_resample_manual_start", fallback: "Resampled, start manually")
            internal static let manualSelectAutoStart = L10n.tr("Localizable", "enum.eh_setting.archiver_behavior.value.manual_select_auto_start", fallback: "Choose manually, start automatically")
            internal static let manualSelectManualStart = L10n.tr("Localizable", "enum.eh_setting.archiver_behavior.value.manual_select_manual_start", fallback: "Choose and start manually (default)")
          }
        }
        internal enum CommentsSortOrder {
          internal enum Value {
            internal static let highestScore = L10n.tr("Localizable", "enum.eh_setting.comments_sort_order.value.highest_score", fallback: "Highest score first")
            internal static let oldest = L10n.tr("Localizable", "enum.eh_setting.comments_sort_order.value.oldest", fallback: "Oldest first")
            internal static let recent = L10n.tr("Localizable", "enum.eh_setting.comments_sort_order.value.recent", fallback: "Newest first")
          }
        }
        internal enum CommentsVotesShowTiming {
          internal enum Value {
            internal static let always = L10n.tr("Localizable", "enum.eh_setting.comments_votes_show_timing.value.always", fallback: "Always")
            internal static let onHoverOrClick = L10n.tr("Localizable", "enum.eh_setting.comments_votes_show_timing.value.on_hover_or_click", fallback: "On hover or click")
          }
        }
        internal enum DisplayMode {
          internal enum Value {
            internal static let compact = L10n.tr("Localizable", "enum.eh_setting.display_mode.value.compact", fallback: "Compact")
            internal static let extended = L10n.tr("Localizable", "enum.eh_setting.display_mode.value.extended", fallback: "Extended")
            internal static let minimal = L10n.tr("Localizable", "enum.eh_setting.display_mode.value.minimal", fallback: "Minimal")
            internal static let minimalPlus = L10n.tr("Localizable", "enum.eh_setting.display_mode.value.minimalPlus", fallback: "Minimal+")
            internal static let thumbnail = L10n.tr("Localizable", "enum.eh_setting.display_mode.value.thumbnail", fallback: "Thumbnail")
          }
        }
        internal enum ExcludedLanguagesCategory {
          internal enum Value {
            internal static let original = L10n.tr("Localizable", "enum.eh_setting.excluded_languages_category.value.original", fallback: "Original")
            internal static let rewrite = L10n.tr("Localizable", "enum.eh_setting.excluded_languages_category.value.rewrite", fallback: "Rewrite")
            internal static let translated = L10n.tr("Localizable", "enum.eh_setting.excluded_languages_category.value.translated", fallback: "Translated")
          }
        }
        internal enum FavoritesSortOrder {
          internal enum Value {
            internal static let favoritedTime = L10n.tr("Localizable", "enum.eh_setting.favorites_sort_order.value.favorited_time", fallback: "Date favorited")
            internal static let lastUpdateTime = L10n.tr("Localizable", "enum.eh_setting.favorites_sort_order.value.last_update_time", fallback: "Date updated")
          }
        }
        internal enum GalleryName {
          internal enum Value {
            internal static let `default` = L10n.tr("Localizable", "enum.eh_setting.gallery_name.value.default", fallback: "Default title")
            internal static let japanese = L10n.tr("Localizable", "enum.eh_setting.gallery_name.value.japanese", fallback: "Japanese title, when there is one")
          }
        }
        internal enum GalleryPageNumbering {
          internal enum Value {
            internal static let `none` = L10n.tr("Localizable", "enum.eh_setting.gallery_page_numbering.value.none", fallback: "None")
            internal static let pageNumberAndName = L10n.tr("Localizable", "enum.eh_setting.gallery_page_numbering.value.page_number_and_name", fallback: "Page number and file name")
            internal static let pageNumberOnly = L10n.tr("Localizable", "enum.eh_setting.gallery_page_numbering.value.page_number_only", fallback: "Page number")
          }
        }
        internal enum ImageResolution {
          internal enum Value {
            internal static let auto = L10n.tr("Localizable", "enum.eh_setting.image_resolution.value.auto", fallback: "Automatic")
          }
        }
        internal enum LoadThroughHathSetting {
          internal enum Description {
            internal static let anyClient = L10n.tr("Localizable", "enum.eh_setting.load_through_hath_setting.description.any_client", fallback: "The recommended choice.")
            internal static let defaultPortOnly = L10n.tr("Localizable", "enum.eh_setting.load_through_hath_setting.description.default_port_only", fallback: "Slower. Use if a firewall or proxy blocks non-standard ports.")
            internal static let legacyNo = L10n.tr("Localizable", "enum.eh_setting.load_through_hath_setting.description.legacy_no", fallback: "Donors only. Unencrypted HTTP for legacy browsers.")
            internal static let modernNo = L10n.tr("Localizable", "enum.eh_setting.load_through_hath_setting.description.modern_no", fallback: "Donors only. Lower page limits; use only if H@H fails.")
          }
          internal enum Value {
            internal static let anyClient = L10n.tr("Localizable", "enum.eh_setting.load_through_hath_setting.value.any_client", fallback: "Any client")
            internal static let defaultPortOnly = L10n.tr("Localizable", "enum.eh_setting.load_through_hath_setting.value.default_port_only", fallback: "Clients on the default port only")
            internal static let legacyNo = L10n.tr("Localizable", "enum.eh_setting.load_through_hath_setting.value.legacy_no", fallback: "No (legacy, HTTP)")
            internal static let modernNo = L10n.tr("Localizable", "enum.eh_setting.load_through_hath_setting.value.modern_no", fallback: "No (modern, HTTPS)")
          }
        }
        internal enum MultiplePageViewerStyle {
          internal enum Value {
            internal static let alignCenterAlwaysScale = L10n.tr("Localizable", "enum.eh_setting.multiple_page_viewer_style.value.align_center_always_scale", fallback: "Center; always scale")
            internal static let alignCenterScaleIfOverWidth = L10n.tr("Localizable", "enum.eh_setting.multiple_page_viewer_style.value.align_center_scale_if_over_width", fallback: "Center; shrink if too wide")
            internal static let alignLeftScaleIfOverWidth = L10n.tr("Localizable", "enum.eh_setting.multiple_page_viewer_style.value.align_left_scale_if_over_width", fallback: "Align left; shrink if too wide")
          }
        }
        internal enum TagsSortOrder {
          internal enum Value {
            internal static let alphabetical = L10n.tr("Localizable", "enum.eh_setting.tags_sort_order.value.alphabetical", fallback: "Alphabetically")
            internal static let tagPower = L10n.tr("Localizable", "enum.eh_setting.tags_sort_order.value.tag_power", fallback: "By tag power")
          }
        }
        internal enum ThumbnailLoadTiming {
          internal enum Value {
            internal static let onMouseOver = L10n.tr("Localizable", "enum.eh_setting.thumbnail_load_timing.value.on_mouse_over", fallback: "On hover")
            internal static let onPageLoad = L10n.tr("Localizable", "enum.eh_setting.thumbnail_load_timing.value.on_page_load", fallback: "With the page")
          }
        }
        internal enum ThumbnailSize {
          internal enum Value {
            internal static let auto = L10n.tr("Localizable", "enum.eh_setting.thumbnail_size.value.auto", fallback: "Automatic")
            internal static let large = L10n.tr("Localizable", "enum.eh_setting.thumbnail_size.value.large", fallback: "Large")
            internal static let normal = L10n.tr("Localizable", "enum.eh_setting.thumbnail_size.value.normal", fallback: "Normal")
            internal static let small = L10n.tr("Localizable", "enum.eh_setting.thumbnail_size.value.small", fallback: "Small")
          }
        }
      }
      internal enum FilterRange {
        internal enum Value {
          internal static let global = L10n.tr("Localizable", "enum.filter_range.value.global", fallback: "Lists")
          internal static let search = L10n.tr("Localizable", "enum.filter_range.value.search", fallback: "Search")
          internal static let watched = L10n.tr("Localizable", "enum.filter_range.value.watched", fallback: "Watched")
        }
      }
      internal enum GalleryVisibility {
        internal enum Value {
          internal static func no(_ p1: Any) -> String {
            return L10n.tr("Localizable", "enum.gallery_visibility.value.no", String(describing: p1), fallback: "No (%@)")
          }
          internal static let yes = L10n.tr("Localizable", "enum.gallery_visibility.value.yes", fallback: "Yes")
          internal enum No {
            internal enum Reason {
              internal static let expunged = L10n.tr("Localizable", "enum.gallery_visibility.value.no.reason.expunged", fallback: "Expunged")
            }
          }
        }
      }
      internal enum PreferredColorScheme {
        internal enum Value {
          internal static let automatic = L10n.tr("Localizable", "enum.preferred_color_scheme.value.automatic", fallback: "Automatic")
          internal static let dark = L10n.tr("Localizable", "enum.preferred_color_scheme.value.dark", fallback: "Dark")
          internal static let light = L10n.tr("Localizable", "enum.preferred_color_scheme.value.light", fallback: "Light")
        }
      }
      internal enum ReadingDirection {
        internal enum Value {
          internal static let leftToRight = L10n.tr("Localizable", "enum.reading_direction.value.left_to_right", fallback: "Left to right")
          internal static let rightToLeft = L10n.tr("Localizable", "enum.reading_direction.value.right_to_left", fallback: "Right to left")
          internal static let vertical = L10n.tr("Localizable", "enum.reading_direction.value.vertical", fallback: "Top to bottom")
        }
      }
      internal enum SettingStateRoute {
        internal enum Value {
          internal static let about = L10n.tr("Localizable", "enum.setting_state_route.value.about", fallback: "About EhShoko")
          internal static let general = L10n.tr("Localizable", "enum.setting_state_route.value.general", fallback: "General")
          internal static let laboratory = L10n.tr("Localizable", "enum.setting_state_route.value.laboratory", fallback: "Laboratory")
          internal static let reading = L10n.tr("Localizable", "enum.setting_state_route.value.reading", fallback: "Reading")
        }
      }
      internal enum TagNamespace {
        internal enum Value {
          internal static let artist = L10n.tr("Localizable", "enum.tag_namespace.value.artist", fallback: "Artist")
          internal static let character = L10n.tr("Localizable", "enum.tag_namespace.value.character", fallback: "Character")
          internal static let cosplayer = L10n.tr("Localizable", "enum.tag_namespace.value.cosplayer", fallback: "Cosplayer")
          internal static let female = L10n.tr("Localizable", "enum.tag_namespace.value.female", fallback: "Female")
          internal static let group = L10n.tr("Localizable", "enum.tag_namespace.value.group", fallback: "Group")
          internal static let language = L10n.tr("Localizable", "enum.tag_namespace.value.language", fallback: "Language")
          internal static let male = L10n.tr("Localizable", "enum.tag_namespace.value.male", fallback: "Male")
          internal static let mixed = L10n.tr("Localizable", "enum.tag_namespace.value.mixed", fallback: "Mixed")
          internal static let other = L10n.tr("Localizable", "enum.tag_namespace.value.other", fallback: "Other")
          internal static let parody = L10n.tr("Localizable", "enum.tag_namespace.value.parody", fallback: "Parody")
          internal static let reclass = L10n.tr("Localizable", "enum.tag_namespace.value.reclass", fallback: "Reclass")
          internal static let temp = L10n.tr("Localizable", "enum.tag_namespace.value.temp", fallback: "Temp")
        }
      }
      internal enum ToplistsType {
        internal enum Value {
          internal static let allTime = L10n.tr("Localizable", "enum.toplists_type.value.all_time", fallback: "All time")
          internal static let pastMonth = L10n.tr("Localizable", "enum.toplists_type.value.past_month", fallback: "Past month")
          internal static let pastYear = L10n.tr("Localizable", "enum.toplists_type.value.past_year", fallback: "Past year")
          internal static let yesterday = L10n.tr("Localizable", "enum.toplists_type.value.yesterday", fallback: "Yesterday")
        }
      }
    }
    internal enum ErrorView {
      internal enum Button {
        internal static let dropDatabase = L10n.tr("Localizable", "error_view.button.drop_database", fallback: "Delete database")
        internal static let retry = L10n.tr("Localizable", "error_view.button.retry", fallback: "Try again")
      }
      internal enum Headline {
        internal static let challenge = L10n.tr("Localizable", "error_view.headline.challenge", fallback: "Browser check needed")
        internal static let copyrightClaim = L10n.tr("Localizable", "error_view.headline.copyright_claim", fallback: "Removed for copyright")
        internal static let databaseCorrupted = L10n.tr("Localizable", "error_view.headline.database_corrupted", fallback: "Database damaged")
        internal static let exhentaiAccessDenied = L10n.tr("Localizable", "error_view.headline.exhentai_access_denied", fallback: "ExHentai refused the sign-in")
        internal static let expunged = L10n.tr("Localizable", "error_view.headline.expunged", fallback: "Gallery unavailable")
        internal static let ipBanned = L10n.tr("Localizable", "error_view.headline.ip_banned", fallback: "IP temporarily blocked")
        internal static let loginNotAccepted = L10n.tr("Localizable", "error_view.headline.login_not_accepted", fallback: "Sign-in not accepted")
        internal static let loginRequired = L10n.tr("Localizable", "error_view.headline.login_required", fallback: "Sign-in required")
        internal static let networkingFailed = L10n.tr("Localizable", "error_view.headline.networking_failed", fallback: "Connection failed")
        internal static let notFound = L10n.tr("Localizable", "error_view.headline.not_found", fallback: "Nothing found")
        internal static let notOnEhentai = L10n.tr("Localizable", "error_view.headline.not_on_ehentai", fallback: "Not on E-Hentai")
        internal static let parseFailed = L10n.tr("Localizable", "error_view.headline.parse_failed", fallback: "Unreadable page")
        internal static let serverError = L10n.tr("Localizable", "error_view.headline.server_error", fallback: "Server error")
        internal static let unknown = L10n.tr("Localizable", "error_view.headline.unknown", fallback: "Something went wrong")
      }
      internal enum Title {
        internal static let challenge = L10n.tr("Localizable", "error_view.title.challenge", fallback: "The site requested a browser check. Sign in on the web page in Settings, then try again.")
        internal static func copyrightClaim(_ p1: Any) -> String {
          return L10n.tr("Localizable", "error_view.title.copyright_claim", String(describing: p1), fallback: "This gallery was taken down after a copyright claim by %@.")
        }
        internal static let databaseCorrupted = L10n.tr("Localizable", "error_view.title.database_corrupted", fallback: "EhShoko's local database can't be opened. Delete it to start fresh, or report the issue on GitHub.")
        internal static let exhentaiAccessDenied = L10n.tr("Localizable", "error_view.title.exhentai_access_denied", fallback: "Your session may have expired, or this account can't access ExHentai. EhShoko will use E-Hentai until you sign in again in Settings.")
        internal static let galleryUnavailable = L10n.tr("Localizable", "error_view.title.gallery_unavailable", fallback: "This gallery was removed or can't be viewed.")
        internal static func ipBanned(_ p1: Any) -> String {
          return L10n.tr("Localizable", "error_view.title.ip_banned", String(describing: p1), fallback: "Your IP address is temporarily blocked for loading too many pages too quickly. The block lifts in %@.")
        }
        internal static let loginRequired = L10n.tr("Localizable", "error_view.title.login_required", fallback: "Your session is missing or has expired. Sign in in Settings to view this page.")
        internal static let network = L10n.tr("Localizable", "error_view.title.network", fallback: "Couldn't connect to the site.")
        internal static let notFound = L10n.tr("Localizable", "error_view.title.not_found", fallback: "There's nothing here.")
        internal static let notOnEhentai = L10n.tr("Localizable", "error_view.title.not_on_ehentai", fallback: "This gallery doesn't exist on E-Hentai. Try opening it with an account that can access ExHentai.")
        internal static let parsing = L10n.tr("Localizable", "error_view.title.parsing", fallback: "EhShoko couldn't read the page from the site. The site may have changed or be temporarily unavailable.")
        internal static func serverError(_ p1: Any) -> String {
          return L10n.tr("Localizable", "error_view.title.server_error", String(describing: p1), fallback: "The server returned error %@. It may be temporarily unavailable.")
        }
        internal static let tryLater = L10n.tr("Localizable", "error_view.title.try_later", fallback: "Try again in a little while.")
        internal static let unknown = L10n.tr("Localizable", "error_view.title.unknown", fallback: "Something went wrong.")
      }
    }
    internal enum FiltersView {
      internal enum Confirmation {
        internal static func resetRange(_ p1: Any) -> String {
          return L10n.tr("Localizable", "filters_view.confirmation.reset_range", String(describing: p1), fallback: "Reset %@ filters to defaults?")
        }
      }
      internal enum Section {
        internal enum Footer {
          internal static let separateFilters = L10n.tr("Localizable", "filters_view.section.footer.separate_filters", fallback: "Lists, Watched, and Search each keep their own filters.")
        }
        internal enum Title {
          internal static let advanced = L10n.tr("Localizable", "filters_view.section.title.advanced", fallback: "More options")
          internal static let defaultFilter = L10n.tr("Localizable", "filters_view.section.title.default_filter", fallback: "Site account filters")
          internal static let narrowDown = L10n.tr("Localizable", "filters_view.section.title.narrow_down", fallback: "Narrow down")
        }
      }
      internal enum Title {
        internal static let advancedSettings = L10n.tr("Localizable", "filters_view.title.advanced_settings", fallback: "Enable extra filters")
        internal static let any = L10n.tr("Localizable", "filters_view.title.any", fallback: "Any")
        internal static let disableLanguageFilter = L10n.tr("Localizable", "filters_view.title.disable_language_filter", fallback: "Ignore language filter")
        internal static let disableTagsFilter = L10n.tr("Localizable", "filters_view.title.disable_tags_filter", fallback: "Ignore tag filter")
        internal static let disableUploaderFilter = L10n.tr("Localizable", "filters_view.title.disable_uploader_filter", fallback: "Ignore uploader filter")
        internal static let filters = L10n.tr("Localizable", "filters_view.title.filters", fallback: "Filters")
        internal static let minimumRating = L10n.tr("Localizable", "filters_view.title.minimum_rating", fallback: "Minimum rating")
        internal static let onlyShowGalleriesWithTorrents = L10n.tr("Localizable", "filters_view.title.only_show_galleries_with_torrents", fallback: "Only galleries with torrents")
        internal static func optionsOn(_ p1: Int) -> String {
          return L10n.tr("Localizable", "filters_view.title.options_on", p1, fallback: "%d changed")
        }
        internal static let pagesSeparator = L10n.tr("Localizable", "filters_view.title.pages_separator", fallback: "to")
        internal static let searchDownvotedTags = L10n.tr("Localizable", "filters_view.title.search_downvoted_tags", fallback: "Include downvoted tags")
        internal static let searchExpungedGalleries = L10n.tr("Localizable", "filters_view.title.search_expunged_galleries", fallback: "Include expunged galleries")
        internal static let searchGalleryDescription = L10n.tr("Localizable", "filters_view.title.search_gallery_description", fallback: "Search descriptions")
        internal static let searchGalleryName = L10n.tr("Localizable", "filters_view.title.search_gallery_name", fallback: "Search titles")
        internal static let searchGalleryTags = L10n.tr("Localizable", "filters_view.title.search_gallery_tags", fallback: "Search tags")
        internal static let searchLowPowerTags = L10n.tr("Localizable", "filters_view.title.search_low_power_tags", fallback: "Include low-power tags")
        internal static let searchTorrentFilenames = L10n.tr("Localizable", "filters_view.title.search_torrent_filenames", fallback: "Search torrent file names")
        internal static let setMinimumRating = L10n.tr("Localizable", "filters_view.title.set_minimum_rating", fallback: "Limit by rating")
        internal static let setPagesRange = L10n.tr("Localizable", "filters_view.title.set_pages_range", fallback: "Limit by pages")
      }
    }
    internal enum FrontpageView {
      internal enum Title {
        internal static let frontpage = L10n.tr("Localizable", "frontpage_view.title.frontpage", fallback: "Frontpage")
      }
    }
    internal enum Gallery {
      internal static func all(_ p1: Int) -> String {
        return L10n.tr("Localizable", "gallery.all", p1, fallback: "All %d")
      }
      internal static let `continue` = L10n.tr("Localizable", "gallery.continue", fallback: "Continue")
      internal static let offline = L10n.tr("Localizable", "gallery.offline", fallback: "Offline · saved copy")
      internal static let previews = L10n.tr("Localizable", "gallery.previews", fallback: "Previews")
      internal static let read = L10n.tr("Localizable", "gallery.read", fallback: "Read")
      internal static let readAgain = L10n.tr("Localizable", "gallery.read_again", fallback: "Read again")
      internal static let tags = L10n.tr("Localizable", "gallery.tags", fallback: "Tags")
      internal static func uploadedBy(_ p1: Any, _ p2: Any) -> String {
        return L10n.tr("Localizable", "gallery.uploaded_by", String(describing: p1), String(describing: p2), fallback: "By %1$@ · %2$@")
      }
      internal enum Action {
        internal static let archive = L10n.tr("Localizable", "gallery.action.archive", fallback: "Archive")
        internal static let info = L10n.tr("Localizable", "gallery.action.info", fallback: "Info")
        internal static let rate = L10n.tr("Localizable", "gallery.action.rate", fallback: "Rate")
        internal static let similar = L10n.tr("Localizable", "gallery.action.similar", fallback: "Similar galleries")
        internal static let torrents = L10n.tr("Localizable", "gallery.action.torrents", fallback: "Torrents")
        internal enum Torrents {
          internal static func count(_ p1: Int) -> String {
            return L10n.tr("Localizable", "gallery.action.torrents.count", p1, fallback: "Torrents · %d")
          }
        }
      }
      internal enum Comments {
        internal static let signIn = L10n.tr("Localizable", "gallery.comments.sign_in", fallback: "Sign in to comment")
        internal static let uploader = L10n.tr("Localizable", "gallery.comments.uploader", fallback: "Uploader")
        internal static let write = L10n.tr("Localizable", "gallery.comments.write", fallback: "Write a comment")
        internal enum Empty {
          internal static let title = L10n.tr("Localizable", "gallery.comments.empty.title", fallback: "No comments yet")
        }
      }
      internal enum Continue {
        internal static func page(_ p1: Int, _ p2: Int) -> String {
          return L10n.tr("Localizable", "gallery.continue.page", p1, p2, fallback: "page %1$d of %2$d")
        }
        internal static func short(_ p1: Int, _ p2: Int) -> String {
          return L10n.tr("Localizable", "gallery.continue.short", p1, p2, fallback: "%1$d/%2$d")
        }
      }
      internal enum Figure {
        internal static let favorited = L10n.tr("Localizable", "gallery.figure.favorited", fallback: "Favorited")
        internal static let language = L10n.tr("Localizable", "gallery.figure.language", fallback: "Language")
        internal static let pages = L10n.tr("Localizable", "gallery.figure.pages", fallback: "Pages")
        internal static let parody = L10n.tr("Localizable", "gallery.figure.parody", fallback: "Parody")
        internal static let people = L10n.tr("Localizable", "gallery.figure.people", fallback: "people")
        internal static let person = L10n.tr("Localizable", "gallery.figure.person", fallback: "person")
        internal static let posted = L10n.tr("Localizable", "gallery.figure.posted", fallback: "Posted")
        internal static let rating = L10n.tr("Localizable", "gallery.figure.rating", fallback: "Rating")
        internal static let size = L10n.tr("Localizable", "gallery.figure.size", fallback: "Size")
        internal static let translated = L10n.tr("Localizable", "gallery.figure.translated", fallback: "Translated")
        internal static let uploader = L10n.tr("Localizable", "gallery.figure.uploader", fallback: "Uploader")
        internal static func vote(_ p1: Int) -> String {
          return L10n.tr("Localizable", "gallery.figure.vote", p1, fallback: "%d vote")
        }
        internal static func votes(_ p1: Int) -> String {
          return L10n.tr("Localizable", "gallery.figure.votes", p1, fallback: "%d votes")
        }
        internal enum Pages {
          internal static func read(_ p1: Int) -> String {
            return L10n.tr("Localizable", "gallery.figure.pages.read", p1, fallback: "%d read")
          }
        }
      }
      internal enum Previews {
        internal static let columns = L10n.tr("Localizable", "gallery.previews.columns", fallback: "Columns")
      }
      internal enum SavedCopy {
        internal static let refreshFailed = L10n.tr("Localizable", "gallery.saved_copy.refresh_failed", fallback: "Couldn't refresh · saved copy")
      }
      internal enum Tags {
        internal static func count(_ p1: Int) -> String {
          return L10n.tr("Localizable", "gallery.tags.count", p1, fallback: "Tags · %d")
        }
        internal static func more(_ p1: Int) -> String {
          return L10n.tr("Localizable", "gallery.tags.more", p1, fallback: "+%d")
        }
        internal static let vote = L10n.tr("Localizable", "gallery.tags.vote", fallback: "Vote")
        internal static let voteHint = L10n.tr("Localizable", "gallery.tags.vote_hint", fallback: "Tap a tag to vote")
      }
    }
    internal enum GalleryInfosView {
      internal enum Title {
        internal static let archiveURL = L10n.tr("Localizable", "gallery_infos_view.title.archive_URL", fallback: "Archive link")
        internal static let averageRating = L10n.tr("Localizable", "gallery_infos_view.title.average_rating", fallback: "Avg. rating")
        internal static let category = L10n.tr("Localizable", "gallery_infos_view.title.category", fallback: "Category")
        internal static let coverURL = L10n.tr("Localizable", "gallery_infos_view.title.cover_URL", fallback: "Cover link")
        internal static let favorited = L10n.tr("Localizable", "gallery_infos_view.title.favorited", fallback: "Favorited")
        internal static let favoritedTimes = L10n.tr("Localizable", "gallery_infos_view.title.favorited_times", fallback: "Favorites")
        internal static let fileSize = L10n.tr("Localizable", "gallery_infos_view.title.file_size", fallback: "Size")
        internal static let galleryInfos = L10n.tr("Localizable", "gallery_infos_view.title.gallery_infos", fallback: "Gallery details")
        internal static let galleryURL = L10n.tr("Localizable", "gallery_infos_view.title.gallery_URL", fallback: "Gallery link")
        internal static let id = L10n.tr("Localizable", "gallery_infos_view.title.id", fallback: "ID")
        internal static let japaneseTitle = L10n.tr("Localizable", "gallery_infos_view.title.japanese_title", fallback: "Japanese title")
        internal static let language = L10n.tr("Localizable", "gallery_infos_view.title.language", fallback: "Language")
        internal static let myRating = L10n.tr("Localizable", "gallery_infos_view.title.my_rating", fallback: "Your rating")
        internal static let pageCount = L10n.tr("Localizable", "gallery_infos_view.title.page_count", fallback: "Pages")
        internal static let parentURL = L10n.tr("Localizable", "gallery_infos_view.title.parent_URL", fallback: "Parent link")
        internal static let postedDate = L10n.tr("Localizable", "gallery_infos_view.title.posted_date", fallback: "Posted")
        internal static let ratingCount = L10n.tr("Localizable", "gallery_infos_view.title.rating_count", fallback: "Ratings")
        internal static let title = L10n.tr("Localizable", "gallery_infos_view.title.title", fallback: "Title")
        internal static let token = L10n.tr("Localizable", "gallery_infos_view.title.token", fallback: "Token")
        internal static let torrentCount = L10n.tr("Localizable", "gallery_infos_view.title.torrent_count", fallback: "Torrents")
        internal static let torrentURL = L10n.tr("Localizable", "gallery_infos_view.title.torrent_URL", fallback: "Torrent link")
        internal static let uploader = L10n.tr("Localizable", "gallery_infos_view.title.uploader", fallback: "Uploader")
        internal static let visibility = L10n.tr("Localizable", "gallery_infos_view.title.visibility", fallback: "Visible")
      }
      internal enum Value {
        internal static let no = L10n.tr("Localizable", "gallery_infos_view.value.no", fallback: "No")
        internal static let `none` = L10n.tr("Localizable", "gallery_infos_view.value.none", fallback: "None")
        internal static let yes = L10n.tr("Localizable", "gallery_infos_view.value.yes", fallback: "Yes")
      }
    }
    internal enum GeneralSettingView {
      internal enum Button {
        internal static let clearImageCaches = L10n.tr("Localizable", "general_setting_view.button.clear_image_caches", fallback: "Clear image cache")
        internal static let importCustomTranslations = L10n.tr("Localizable", "general_setting_view.button.import_custom_translations", fallback: "Import translation file…")
        internal static let logs = L10n.tr("Localizable", "general_setting_view.button.logs", fallback: "Logs")
        internal static let removeCustomTranslations = L10n.tr("Localizable", "general_setting_view.button.remove_custom_translations", fallback: "Remove imported translations")
      }
      internal enum Confirmation {
        internal static let clearCache = L10n.tr("Localizable", "general_setting_view.confirmation.clear_cache", fallback: "Clear the image cache?")
      }
      internal enum Error {
        internal static let invalidTagsFile = L10n.tr("Localizable", "general_setting_view.error.invalid_tags_file", fallback: "Couldn't read that file. Choose a valid EhTagTranslation JSON file.")
      }
      internal enum Footer {
        internal static let autoLockBlur = L10n.tr("Localizable", "general_setting_view.footer.auto_lock_blur", fallback: "App Switcher blur stays active while Auto-Lock is enabled.")
        internal static let autoLockPasscode = L10n.tr("Localizable", "general_setting_view.footer.auto_lock_passcode", fallback: "Set a device passcode in iOS Settings to use Auto-Lock.")
        internal static let tagsUnavailable = L10n.tr("Localizable", "general_setting_view.footer.tags_unavailable", fallback: "No built-in tag database for this language. Import a custom JSON file below.")
      }
      internal enum Section {
        internal enum Title {
          internal static let caches = L10n.tr("Localizable", "general_setting_view.section.title.caches", fallback: "Storage")
          internal static let navigation = L10n.tr("Localizable", "general_setting_view.section.title.navigation", fallback: "Links")
          internal static let security = L10n.tr("Localizable", "general_setting_view.section.title.security", fallback: "Privacy")
          internal static let tags = L10n.tr("Localizable", "general_setting_view.section.title.tags", fallback: "Tags")
        }
      }
      internal enum Title {
        internal static let autoLock = L10n.tr("Localizable", "general_setting_view.title.auto_lock", fallback: "Auto-Lock")
        internal static let backgroundBlurRadius = L10n.tr("Localizable", "general_setting_view.title.background_blur_radius", fallback: "Blur in App Switcher")
        internal static let detectsLinksFromClipboard = L10n.tr("Localizable", "general_setting_view.title.detects_links_from_clipboard", fallback: "Check the clipboard for links")
        internal static let enablesTagsExtension = L10n.tr("Localizable", "general_setting_view.title.enables_tags_extension", fallback: "Download tag translations")
        internal static let general = L10n.tr("Localizable", "general_setting_view.title.general", fallback: "General")
        internal static let language = L10n.tr("Localizable", "general_setting_view.title.language", fallback: "Language")
        internal static let redirectsLinksToTheSelectedHost = L10n.tr("Localizable", "general_setting_view.title.redirects_links_to_the_selected_host", fallback: "Open links on the site in use")
        internal static let showsImagesInTags = L10n.tr("Localizable", "general_setting_view.title.shows_images_in_tags", fallback: "Show images in tags")
        internal static let showsTagsSearchSuggestion = L10n.tr("Localizable", "general_setting_view.title.shows_tags_search_suggestion", fallback: "Suggest tags while searching")
        internal static let translatesTags = L10n.tr("Localizable", "general_setting_view.title.translates_tags", fallback: "Translate tags")
      }
      internal enum Value {
        internal static let defaultLanguageDescription = L10n.tr("Localizable", "general_setting_view.value.default_language_description", fallback: "Unknown")
      }
    }
    internal enum HistoryView {
      internal enum Title {
        internal static let history = L10n.tr("Localizable", "history_view.title.history", fallback: "History")
      }
    }
    internal enum HomeView {
      internal enum Title {
        internal static let home = L10n.tr("Localizable", "home_view.title.home", fallback: "Home")
      }
    }
    internal enum Hud {
      internal static let saved = L10n.tr("Localizable", "hud.saved", fallback: "Saved")
      internal enum Caption {
        internal static let copiedToClipboard = L10n.tr("Localizable", "hud.caption.copied_to_clipboard", fallback: "Copied")
        internal static let savedToPhotoLibrary = L10n.tr("Localizable", "hud.caption.saved_to_photo_library", fallback: "Saved to Photos")
      }
      internal enum Error {
        internal static let hathFailed = L10n.tr("Localizable", "hud.error.hath_failed", fallback: "Couldn't send to H@H")
        internal static let imageAction = L10n.tr("Localizable", "hud.error.image_action", fallback: "Couldn't complete image action")
        internal static let noLink = L10n.tr("Localizable", "hud.error.no_link", fallback: "No gallery link on clipboard")
        internal static let openLink = L10n.tr("Localizable", "hud.error.open_link", fallback: "Couldn't open link")
      }
      internal enum Title {
        internal static let communicating = L10n.tr("Localizable", "hud.title.communicating", fallback: "Sending…")
        internal static let error = L10n.tr("Localizable", "hud.title.error", fallback: "Error")
        internal static let loading = L10n.tr("Localizable", "hud.title.loading", fallback: "Loading…")
        internal static let success = L10n.tr("Localizable", "hud.title.success", fallback: "Done")
      }
    }
    internal enum JumpPageView {
      internal enum Button {
        internal static let cancel = L10n.tr("Localizable", "jump_page_view.button.cancel", fallback: "Cancel")
        internal static let confirm = L10n.tr("Localizable", "jump_page_view.button.confirm", fallback: "Go")
      }
      internal enum Message {
        internal static func range(_ p1: Int) -> String {
          return L10n.tr("Localizable", "jump_page_view.message.range", p1, fallback: "Enter a page from 1 to %d")
        }
      }
      internal enum Title {
        internal static let jumpPage = L10n.tr("Localizable", "jump_page_view.title.jump_page", fallback: "Go to page")
      }
    }
    internal enum LaboratorySettingView {
      internal enum Title {
        internal static let laboratory = L10n.tr("Localizable", "laboratory_setting_view.title.laboratory", fallback: "Laboratory")
      }
    }
    internal enum Library {
      internal static let all = L10n.tr("Localizable", "library.all", fallback: "All")
      internal static func summary(_ p1: Any, _ p2: Int) -> String {
        return L10n.tr("Localizable", "library.summary", String(describing: p1), p2, fallback: "%1$@ galleries in %2$d folders")
      }
      internal enum All {
        internal static let title = L10n.tr("Localizable", "library.all.title", fallback: "All Favorites")
      }
      internal enum Order {
        internal static let favorited = L10n.tr("Localizable", "library.order.favorited", fallback: "newest favorited first")
        internal static let posted = L10n.tr("Localizable", "library.order.posted", fallback: "newest posted first")
      }
    }
    internal enum List {
      internal static func added(_ p1: Any) -> String {
        return L10n.tr("Localizable", "list.added", String(describing: p1), fallback: "added %@")
      }
      internal static let empty = L10n.tr("Localizable", "list.empty", fallback: "No galleries")
      internal static let end = L10n.tr("Localizable", "list.end", fallback: "End of list")
      internal static let find = L10n.tr("Localizable", "list.find", fallback: "Find in this list")
      internal static func galleries(_ p1: Int) -> String {
        return L10n.tr("Localizable", "list.galleries", p1, fallback: "%d galleries")
      }
      internal static func gallery(_ p1: Int) -> String {
        return L10n.tr("Localizable", "list.gallery", p1, fallback: "%d gallery")
      }
      internal static func opened(_ p1: Any) -> String {
        return L10n.tr("Localizable", "list.opened", String(describing: p1), fallback: "opened %@")
      }
      internal static func page(_ p1: Int) -> String {
        return L10n.tr("Localizable", "list.page", p1, fallback: "%d page")
      }
      internal static func pages(_ p1: Int) -> String {
        return L10n.tr("Localizable", "list.pages", p1, fallback: "%d pages")
      }
      internal static func rank(_ p1: Int) -> String {
        return L10n.tr("Localizable", "list.rank", p1, fallback: "No. %d")
      }
      internal static let sort = L10n.tr("Localizable", "list.sort", fallback: "Sort")
      internal enum Action {
        internal static let favorite = L10n.tr("Localizable", "list.action.favorite", fallback: "Favorite")
        internal static let more = L10n.tr("Localizable", "list.action.more", fallback: "More")
        internal static let move = L10n.tr("Localizable", "list.action.move", fallback: "Move")
        internal static let read = L10n.tr("Localizable", "list.action.read", fallback: "Read")
        internal static let remove = L10n.tr("Localizable", "list.action.remove", fallback: "Remove")
        internal static func searchArtist(_ p1: Any) -> String {
          return L10n.tr("Localizable", "list.action.search_artist", String(describing: p1), fallback: "Search %@")
        }
        internal static let unfavorite = L10n.tr("Localizable", "list.action.unfavorite", fallback: "Remove from favorites")
      }
      internal enum Cover {
        internal static let missing = L10n.tr("Localizable", "list.cover.missing", fallback: "Cover not saved")
        internal static let unavailable = L10n.tr("Localizable", "list.cover.unavailable", fallback: "Cover unavailable")
      }
      internal enum Covers {
        internal static let hide = L10n.tr("Localizable", "list.covers.hide", fallback: "Hide covers")
        internal static let show = L10n.tr("Localizable", "list.covers.show", fallback: "Show covers")
      }
      internal enum Day {
        internal static let today = L10n.tr("Localizable", "list.day.today", fallback: "Today")
        internal static let yesterday = L10n.tr("Localizable", "list.day.yesterday", fallback: "Yesterday")
      }
      internal enum Density {
        internal static func columns(_ p1: Int) -> String {
          return L10n.tr("Localizable", "list.density.columns", p1, fallback: "%d columns")
        }
        internal static func hint(_ p1: Int, _ p2: Int) -> String {
          return L10n.tr("Localizable", "list.density.hint", p1, p2, fallback: "pinch for %1$d or %2$d")
        }
        internal static let large = L10n.tr("Localizable", "list.density.large", fallback: "Large covers")
        internal static let medium = L10n.tr("Localizable", "list.density.medium", fallback: "Medium covers")
        internal static let small = L10n.tr("Localizable", "list.density.small", fallback: "Small covers")
      }
      internal enum Empty {
        internal static let ledger = L10n.tr("Localizable", "list.empty.ledger", fallback: "Nothing here yet")
      }
      internal enum Favorited {
        internal static func hud(_ p1: Any) -> String {
          return L10n.tr("Localizable", "list.favorited.hud", String(describing: p1), fallback: "Added to %@")
        }
        internal enum Failed {
          internal static let hud = L10n.tr("Localizable", "list.favorited.failed.hud", fallback: "Couldn't update favorites")
        }
        internal enum Moved {
          internal static func hud(_ p1: Any) -> String {
            return L10n.tr("Localizable", "list.favorited.moved.hud", String(describing: p1), fallback: "Moved to %@")
          }
        }
        internal enum Removed {
          internal static let hud = L10n.tr("Localizable", "list.favorited.removed.hud", fallback: "Removed from favorites")
        }
      }
      internal enum Filter {
        internal static func minRating(_ p1: Int) -> String {
          return L10n.tr("Localizable", "list.filter.min_rating", p1, fallback: "★ %d+")
        }
        internal static func summary(_ p1: Int, _ p2: Int) -> String {
          return L10n.tr("Localizable", "list.filter.summary", p1, p2, fallback: "%1$d of %2$d")
        }
        internal enum Pages {
          internal static func atLeast(_ p1: Int) -> String {
            return L10n.tr("Localizable", "list.filter.pages.at_least", p1, fallback: "%d+ pages")
          }
          internal static func range(_ p1: Int, _ p2: Int) -> String {
            return L10n.tr("Localizable", "list.filter.pages.range", p1, p2, fallback: "%1$d–%2$d pages")
          }
        }
        internal enum Summary {
          internal static func categories(_ p1: Int, _ p2: Int) -> String {
            return L10n.tr("Localizable", "list.filter.summary.categories", p1, p2, fallback: "%1$d of %2$d categories")
          }
        }
      }
      internal enum Find {
        internal static let clear = L10n.tr("Localizable", "list.find.clear", fallback: "Clear filter")
        internal static func empty(_ p1: Any) -> String {
          return L10n.tr("Localizable", "list.find.empty", String(describing: p1), fallback: "No matches for “%@”")
        }
      }
      internal enum More {
        internal static let failed = L10n.tr("Localizable", "list.more.failed", fallback: "Couldn't load more")
      }
      internal enum Offline {
        internal static let body = L10n.tr("Localizable", "list.offline.body", fallback: "Showing loaded items. History and cached pages are still available.")
        internal static let history = L10n.tr("Localizable", "list.offline.history", fallback: "Open History")
        internal static let short = L10n.tr("Localizable", "list.offline.short", fallback: "Offline · showing loaded items")
        internal static let title = L10n.tr("Localizable", "list.offline.title", fallback: "Offline · showing loaded items")
      }
      internal enum Page {
        internal static func divider(_ p1: Int) -> String {
          return L10n.tr("Localizable", "list.page.divider", p1, fallback: "Page %d")
        }
        internal static let jump = L10n.tr("Localizable", "list.page.jump", fallback: "Go to page…")
        internal static func menu(_ p1: Any, _ p2: Int, _ p3: Int) -> String {
          return L10n.tr("Localizable", "list.page.menu", String(describing: p1), p2, p3, fallback: "%1$@ · page %2$d of %3$d")
        }
        internal static let next = L10n.tr("Localizable", "list.page.next", fallback: "Next page")
        internal static let previous = L10n.tr("Localizable", "list.page.previous", fallback: "Previous page")
      }
      internal enum Pages {
        internal static func short(_ p1: Int) -> String {
          return L10n.tr("Localizable", "list.pages.short", p1, fallback: "%dp")
        }
      }
      internal enum Search {
        internal enum Empty {
          internal static let body = L10n.tr("Localizable", "list.search.empty.body", fallback: "Try relaxing a filter or removing a term:")
          internal static func filters(_ p1: Any) -> String {
            return L10n.tr("Localizable", "list.search.empty.filters", String(describing: p1), fallback: "Search filters: %@")
          }
          internal static let note = L10n.tr("Localizable", "list.search.empty.note", fallback: "Search keeps its own filters, separate from Lists and Watched.")
          internal static let title = L10n.tr("Localizable", "list.search.empty.title", fallback: "No galleries match")
        }
        internal enum Loosen {
          internal static func categories(_ p1: Int) -> String {
            return L10n.tr("Localizable", "list.search.loosen.categories", p1, fallback: "Include all %d categories")
          }
          internal static func rating(_ p1: Int) -> String {
            return L10n.tr("Localizable", "list.search.loosen.rating", p1, fallback: "Remove ★ %d+ minimum")
          }
          internal static func term(_ p1: Any) -> String {
            return L10n.tr("Localizable", "list.search.loosen.term", String(describing: p1), fallback: "Search without %@")
          }
        }
      }
      internal enum Signin {
        internal static let cookies = L10n.tr("Localizable", "list.signin.cookies", fallback: "Use cookies instead")
        internal static let note = L10n.tr("Localizable", "list.signin.note", fallback: "Browsing, search, and reading work without an account.")
        internal enum Favorites {
          internal static let title = L10n.tr("Localizable", "list.signin.favorites.title", fallback: "Sign in to see your favorites")
        }
        internal enum Watched {
          internal static let body = L10n.tr("Localizable", "list.signin.watched.body", fallback: "New galleries matching the tags you follow.")
          internal static let title = L10n.tr("Localizable", "list.signin.watched.title", fallback: "Sign in to see Watched")
        }
      }
      internal enum Sorted {
        internal static let favorited = L10n.tr("Localizable", "list.sorted.favorited", fallback: "Sorted by date favorited")
        internal static let posted = L10n.tr("Localizable", "list.sorted.posted", fallback: "Sorted by date posted")
      }
    }
    internal enum LoadingView {
      internal enum Title {
        internal static let loading = L10n.tr("Localizable", "loading_view.title.loading", fallback: "Loading…")
        internal static let preparingDatabase = L10n.tr("Localizable", "loading_view.title.preparing_database", fallback: "Getting your data ready…")
      }
    }
    internal enum LocalAuthorization {
      internal static let reason = L10n.tr("Localizable", "local_authorization.reason", fallback: "Unlock EhShoko to continue.")
      internal static let tapToUnlock = L10n.tr("Localizable", "local_authorization.tap_to_unlock", fallback: "Tap to unlock")
    }
    internal enum LoginView {
      internal enum Button {
        internal static let useCookies = L10n.tr("Localizable", "login_view.button.use_cookies", fallback: "Use cookies instead")
        internal static let webLogin = L10n.tr("Localizable", "login_view.button.web_login", fallback: "Sign in on the web page")
      }
      internal enum Challenge {
        internal static let body = L10n.tr("Localizable", "login_view.challenge.body", fallback: "Sign in on the E-Hentai web page to complete the security check. EhShoko will save your session.")
        internal static let title = L10n.tr("Localizable", "login_view.challenge.title", fallback: "Browser check required")
      }
      internal enum Failed {
        internal static let notAccepted = L10n.tr("Localizable", "login_view.failed.not_accepted", fallback: "Incorrect username or password, or sign-in wasn't accepted. Check your details or sign in on the web page.")
      }
      internal enum Title {
        internal static let login = L10n.tr("Localizable", "login_view.title.login", fallback: "Sign in")
        internal static let password = L10n.tr("Localizable", "login_view.title.password", fallback: "Password")
        internal static let username = L10n.tr("Localizable", "login_view.title.username", fallback: "Username")
      }
      internal enum Web {
        internal static let finishing = L10n.tr("Localizable", "login_view.web.finishing", fallback: "Finishing sign-in…")
      }
    }
    internal enum LogsView {
      internal enum Button {
        internal static let openFolder = L10n.tr("Localizable", "logs_view.button.open_folder", fallback: "Open in Files")
      }
      internal enum Detail {
        internal static let empty = L10n.tr("Localizable", "logs_view.detail.empty", fallback: "This log is empty")
        internal static let loadEarlier = L10n.tr("Localizable", "logs_view.detail.load_earlier", fallback: "Load earlier entries")
      }
      internal enum Empty {
        internal static let title = L10n.tr("Localizable", "logs_view.empty.title", fallback: "No logs yet")
      }
      internal enum Title {
        internal static let latest = L10n.tr("Localizable", "logs_view.title.latest", fallback: "Current")
        internal static let logs = L10n.tr("Localizable", "logs_view.title.logs", fallback: "Logs")
      }
    }
    internal enum NewDawnView {
      internal enum Title {
        internal static let first = L10n.tr("Localizable", "new_dawn_view.title.first", fallback: "A new day")
        internal static let second = L10n.tr("Localizable", "new_dawn_view.title.second", fallback: "First visit today")
      }
    }
    internal enum NotLoginView {
      internal enum Button {
        internal static let login = L10n.tr("Localizable", "not_login_view.button.login", fallback: "Sign in")
      }
    }
    internal enum Offer {
      internal static let body = L10n.tr("Localizable", "offer.body", fallback: "EhShoko comes in three designs. Watch each one, pick a preset, or mix your own—you can change it anytime in Settings.")
      internal static let notNow = L10n.tr("Localizable", "offer.not_now", fallback: "Not now")
      internal static let title = L10n.tr("Localizable", "offer.title", fallback: "Choose your experience")
      internal static func use(_ p1: Any) -> String {
        return L10n.tr("Localizable", "offer.use", String(describing: p1), fallback: "Use %@")
      }
    }
    internal enum PopularView {
      internal enum Title {
        internal static let popular = L10n.tr("Localizable", "popular_view.title.popular", fallback: "Popular")
      }
    }
    internal enum PostCommentView {
      internal enum Title {
        internal static let editComment = L10n.tr("Localizable", "post_comment_view.title.edit_comment", fallback: "Edit comment")
        internal static let postComment = L10n.tr("Localizable", "post_comment_view.title.post_comment", fallback: "New comment")
      }
    }
    internal enum PreviewsView {
      internal enum Title {
        internal static let previews = L10n.tr("Localizable", "previews_view.title.previews", fallback: "Previews")
      }
    }
    internal enum QuickSearchView {
      internal enum Empty {
        internal static let action = L10n.tr("Localizable", "quick_search_view.empty.action", fallback: "New search")
        internal static let body = L10n.tr("Localizable", "quick_search_view.empty.body", fallback: "Save frequent tag queries to run them in one tap.")
        internal static let title = L10n.tr("Localizable", "quick_search_view.empty.title", fallback: "No saved searches")
      }
      internal enum Placeholder {
        internal static let `optional` = L10n.tr("Localizable", "quick_search_view.placeholder.optional", fallback: "Optional")
      }
      internal enum Title {
        internal static let content = L10n.tr("Localizable", "quick_search_view.title.content", fallback: "Search terms")
        internal static let editWord = L10n.tr("Localizable", "quick_search_view.title.edit_word", fallback: "Edit search")
        internal static let name = L10n.tr("Localizable", "quick_search_view.title.name", fallback: "Name")
        internal static let newWord = L10n.tr("Localizable", "quick_search_view.title.new_word", fallback: "New search")
        internal static let quickSearch = L10n.tr("Localizable", "quick_search_view.title.quick_search", fallback: "Quick search")
      }
    }
    internal enum Reader {
      internal static let autoplay = L10n.tr("Localizable", "reader.autoplay", fallback: "Auto-play")
      internal static let end = L10n.tr("Localizable", "reader.end", fallback: "End")
      internal static let liveText = L10n.tr("Localizable", "reader.live_text", fallback: "Live Text")
      internal static let settings = L10n.tr("Localizable", "reader.settings", fallback: "Settings")
      internal static let translate = L10n.tr("Localizable", "reader.translate", fallback: "Translate")
      internal enum Action {
        internal static let save = L10n.tr("Localizable", "reader.action.save", fallback: "Save")
      }
      internal enum Autoplay {
        internal static func every(_ p1: Int) -> String {
          return L10n.tr("Localizable", "reader.autoplay.every", p1, fallback: "every %d s")
        }
      }
      internal enum Closing {
        internal static func comments(_ p1: Int) -> String {
          return L10n.tr("Localizable", "reader.closing.comments", p1, fallback: "Comments · %d")
        }
        internal static let failed = L10n.tr("Localizable", "reader.closing.failed", fallback: "Couldn't load")
        internal static let favorited = L10n.tr("Localizable", "reader.closing.favorited", fallback: "Favorited")
        internal static let gallery = L10n.tr("Localizable", "reader.closing.gallery", fallback: "Gallery page")
        internal static func kicker(_ p1: Int) -> String {
          return L10n.tr("Localizable", "reader.closing.kicker", p1, fallback: "The end · %d pages")
        }
        internal static func more(_ p1: Any) -> String {
          return L10n.tr("Localizable", "reader.closing.more", String(describing: p1), fallback: "More by %@")
        }
        internal static let signin = L10n.tr("Localizable", "reader.closing.signin", fallback: "Sign in to rate and favorite")
        internal enum Kicker {
          internal static func one(_ p1: Int) -> String {
            return L10n.tr("Localizable", "reader.closing.kicker.one", p1, fallback: "The end · %d page")
          }
        }
        internal enum Rating {
          internal static func `none`(_ p1: Any, _ p2: Int) -> String {
            return L10n.tr("Localizable", "reader.closing.rating.none", String(describing: p1), p2, fallback: "Tap or drag to rate · %1$@ (%2$d)")
          }
          internal static func yours(_ p1: Any, _ p2: Int) -> String {
            return L10n.tr("Localizable", "reader.closing.rating.yours", String(describing: p1), p2, fallback: "Rated · %1$@ avg (%2$d)")
          }
        }
      }
      internal enum Page {
        internal static let failed = L10n.tr("Localizable", "reader.page.failed", fallback: "This page didn't load")
        internal static func label(_ p1: Int) -> String {
          return L10n.tr("Localizable", "reader.page.label", p1, fallback: "Page %d")
        }
        internal static func loading(_ p1: Any, _ p2: Any) -> String {
          return L10n.tr("Localizable", "reader.page.loading", String(describing: p1), String(describing: p2), fallback: "%1$@ of %2$@")
        }
        internal static func of(_ p1: Int, _ p2: Int) -> String {
          return L10n.tr("Localizable", "reader.page.of", p1, p2, fallback: "Page %1$d of %2$d")
        }
        internal static func reloadFailed(_ p1: Int) -> String {
          return L10n.tr("Localizable", "reader.page.reload_failed", p1, fallback: "Retry all %d failed")
        }
        internal enum Reason {
          internal static func status(_ p1: Int) -> String {
            return L10n.tr("Localizable", "reader.page.reason.status", p1, fallback: "Image server error %d.")
          }
          internal static let timedOut = L10n.tr("Localizable", "reader.page.reason.timed_out", fallback: "The image server timed out.")
          internal static let unreadable = L10n.tr("Localizable", "reader.page.reason.unreadable", fallback: "The image couldn't be read.")
        }
      }
      internal enum Pages {
        internal static func of(_ p1: Int, _ p2: Int, _ p3: Int) -> String {
          return L10n.tr("Localizable", "reader.pages.of", p1, p2, p3, fallback: "Pages %1$d–%2$d of %3$d")
        }
      }
      internal enum Translate {
        internal static let compare = L10n.tr("Localizable", "reader.translate.compare", fallback: "Compare")
        internal static let group = L10n.tr("Localizable", "reader.translate.group", fallback: "Translation")
        internal static let original = L10n.tr("Localizable", "reader.translate.original", fallback: "Original")
        internal static func `switch`(_ p1: Any) -> String {
          return L10n.tr("Localizable", "reader.translate.switch", String(describing: p1), fallback: "Translate to %@")
        }
        internal static let target = L10n.tr("Localizable", "reader.translate.target", fallback: "Simplified Chinese")
        internal static let translated = L10n.tr("Localizable", "reader.translate.translated", fallback: "Translated")
        internal static func unavailable(_ p1: Any) -> String {
          return L10n.tr("Localizable", "reader.translate.unavailable", String(describing: p1), fallback: "Can't translate on this %@")
        }
        internal enum A11y {
          internal static func cached(_ p1: Int) -> String {
            return L10n.tr("Localizable", "reader.translate.a11y.cached", p1, fallback: "%d pages already translated")
          }
          internal static let off = L10n.tr("Localizable", "reader.translate.a11y.off", fallback: "Translation off")
          internal static let on = L10n.tr("Localizable", "reader.translate.a11y.on", fallback: "Translation on")
          internal static let wipe = L10n.tr("Localizable", "reader.translate.a11y.wipe", fallback: "Compare original and translation")
          internal enum Cached {
            internal static let one = L10n.tr("Localizable", "reader.translate.a11y.cached.one", fallback: "1 page already translated")
          }
        }
        internal enum Status {
          internal static func downloading(_ p1: Any, _ p2: Any) -> String {
            return L10n.tr("Localizable", "reader.translate.status.downloading", String(describing: p1), String(describing: p2), fallback: "Downloading · %1$@ / %2$@")
          }
          internal static func failed(_ p1: Int) -> String {
            return L10n.tr("Localizable", "reader.translate.status.failed", p1, fallback: "Couldn't translate page %d")
          }
          internal static let hold = L10n.tr("Localizable", "reader.translate.status.hold", fallback: "Hold to peek original")
          internal static let preparing = L10n.tr("Localizable", "reader.translate.status.preparing", fallback: "Preparing translation…")
          internal static func translating(_ p1: Int) -> String {
            return L10n.tr("Localizable", "reader.translate.status.translating", p1, fallback: "Translating page %d…")
          }
          internal enum Preparing {
            internal static let longWait = L10n.tr("Localizable", "reader.translate.status.preparing.long_wait", fallback: "First run after an update takes up to a minute.")
          }
        }
        internal enum Wipe {
          internal static let original = L10n.tr("Localizable", "reader.translate.wipe.original", fallback: "Original")
          internal static let translated = L10n.tr("Localizable", "reader.translate.wipe.translated", fallback: "Translated")
        }
      }
    }
    internal enum ReadingSettingView {
      internal enum Section {
        internal enum Title {
          internal static let appearance = L10n.tr("Localizable", "reading_setting_view.section.title.appearance", fallback: "Display")
        }
      }
      internal enum Title {
        internal static let direction = L10n.tr("Localizable", "reading_setting_view.title.direction", fallback: "Reading direction")
        internal static let doubleTapScaleFactor = L10n.tr("Localizable", "reading_setting_view.title.double_tap_scale_factor", fallback: "Double-tap zoom")
        internal static let enablesLandscape = L10n.tr("Localizable", "reading_setting_view.title.enables_landscape", fallback: "Allow landscape")
        internal static let maximumScaleFactor = L10n.tr("Localizable", "reading_setting_view.title.maximum_scale_factor", fallback: "Maximum zoom")
        internal static let preloadLimit = L10n.tr("Localizable", "reading_setting_view.title.preload_limit", fallback: "Pages to preload")
        internal static let reading = L10n.tr("Localizable", "reading_setting_view.title.reading", fallback: "Reading")
        internal static let separatorHeight = L10n.tr("Localizable", "reading_setting_view.title.separator_height", fallback: "Gap between pages")
      }
    }
    internal enum ReadingView {
      internal enum ContextMenu {
        internal enum Button {
          internal static let copy = L10n.tr("Localizable", "reading_view.context_menu.button.copy", fallback: "Copy")
          internal static let reload = L10n.tr("Localizable", "reading_view.context_menu.button.reload", fallback: "Reload")
          internal static let save = L10n.tr("Localizable", "reading_view.context_menu.button.save", fallback: "Save to Photos")
          internal static let saveOriginal = L10n.tr("Localizable", "reading_view.context_menu.button.save_original", fallback: "Save original")
          internal static let share = L10n.tr("Localizable", "reading_view.context_menu.button.share", fallback: "Share")
        }
      }
      internal enum ToolbarItem {
        internal enum Button {
          internal static let readingSetting = L10n.tr("Localizable", "reading_view.toolbar_item.button.reading_setting", fallback: "Reader settings")
          internal static let reloadAllImages = L10n.tr("Localizable", "reading_view.toolbar_item.button.reload_all_images", fallback: "Reload all pages")
          internal static let retryAllFailedImages = L10n.tr("Localizable", "reading_view.toolbar_item.button.retry_all_failed_images", fallback: "Retry failed pages")
        }
        internal enum Title {
          internal static let dualPageMode = L10n.tr("Localizable", "reading_view.toolbar_item.title.dual_page_mode", fallback: "Two-page spread")
          internal static let exceptTheCover = L10n.tr("Localizable", "reading_view.toolbar_item.title.except_the_cover", fallback: "Separate cover")
        }
      }
    }
    internal enum Search {
      internal static let hint = L10n.tr("Localizable", "search.hint", fallback: "Search by title or tag")
      internal static let scope = L10n.tr("Localizable", "search.scope", fallback: "Scope")
      internal static let suggestions = L10n.tr("Localizable", "search.suggestions", fallback: "Suggestions")
      internal static func titlesFor(_ p1: Any) -> String {
        return L10n.tr("Localizable", "search.titles_for", String(describing: p1), fallback: "Search for “%@”")
      }
      internal enum Group {
        internal static let recent = L10n.tr("Localizable", "search.group.recent", fallback: "Recent")
        internal static let saved = L10n.tr("Localizable", "search.group.saved", fallback: "Saved")
        internal static let tags = L10n.tr("Localizable", "search.group.tags", fallback: "Tags")
      }
      internal enum Key {
        internal static let exact = L10n.tr("Localizable", "search.key.exact", fallback: "Exact match")
        internal static let exclude = L10n.tr("Localizable", "search.key.exclude", fallback: "Exclude")
        internal static func insert(_ p1: Any) -> String {
          return L10n.tr("Localizable", "search.key.insert", String(describing: p1), fallback: "Insert %@")
        }
      }
      internal enum Link {
        internal static let body = L10n.tr("Localizable", "search.link.body", fallback: "Open in EhShoko")
        internal static let `open` = L10n.tr("Localizable", "search.link.open", fallback: "Open")
        internal static let title = L10n.tr("Localizable", "search.link.title", fallback: "Link on clipboard")
      }
      internal enum Scope {
        internal static let everywhere = L10n.tr("Localizable", "search.scope.everywhere", fallback: "Everywhere")
        internal static let favorites = L10n.tr("Localizable", "search.scope.favorites", fallback: "Favorites")
        internal static let signin = L10n.tr("Localizable", "search.scope.signin", fallback: "Sign in to search here")
        internal static let watched = L10n.tr("Localizable", "search.scope.watched", fallback: "Watched")
      }
      internal enum Token {
        internal static func excluded(_ p1: Any) -> String {
          return L10n.tr("Localizable", "search.token.excluded", String(describing: p1), fallback: "Not %@")
        }
      }
    }
    internal enum SearchView {
      internal enum Section {
        internal enum Title {
          internal static let quickSearch = L10n.tr("Localizable", "search_view.section.title.quick_search", fallback: "Quick search")
          internal static let recentlySeen = L10n.tr("Localizable", "search_view.section.title.recently_seen", fallback: "Recently viewed")
        }
      }
      internal enum Title {
        internal static let search = L10n.tr("Localizable", "search_view.title.search", fallback: "Search")
      }
    }
    internal enum Searchable {
      internal enum Prompt {
        internal static let filter = L10n.tr("Localizable", "searchable.prompt.filter", fallback: "Filter titles")
      }
    }
    internal enum SettingView {
      internal enum Title {
        internal static let setting = L10n.tr("Localizable", "setting_view.title.setting", fallback: "Settings")
      }
    }
    internal enum Settings {
      internal static let design = L10n.tr("Localizable", "settings.design", fallback: "Experience")
      internal static let translation = L10n.tr("Localizable", "settings.translation", fallback: "Translation")
      internal enum Account {
        internal static let cookies = L10n.tr("Localizable", "settings.account.cookies", fallback: "Cookies")
        internal static let signedIn = L10n.tr("Localizable", "settings.account.signed_in", fallback: "Signed in")
        internal static let signedOut = L10n.tr("Localizable", "settings.account.signed_out", fallback: "Not signed in")
        internal static let site = L10n.tr("Localizable", "settings.account.site", fallback: "Site account settings")
        internal enum SignedIn {
          internal static func credits(_ p1: Any) -> String {
            return L10n.tr("Localizable", "settings.account.signed_in.credits", String(describing: p1), fallback: "%@ Credits")
          }
        }
      }
      internal enum Design {
        internal static let accent = L10n.tr("Localizable", "settings.design.accent", fallback: "Accent color")
        internal static func changed(_ p1: Int, _ p2: Any) -> String {
          return L10n.tr("Localizable", "settings.design.changed", p1, String(describing: p2), fallback: "%1$d changes from %2$@")
        }
        internal static let custom = L10n.tr("Localizable", "settings.design.custom", fallback: "Custom")
        internal static let customise = L10n.tr("Localizable", "settings.design.customise", fallback: "Customize")
        internal static func everyPage(_ p1: Any) -> String {
          return L10n.tr("Localizable", "settings.design.every_page", String(describing: p1), fallback: "%@ on every page")
        }
        internal static func from(_ p1: Any, _ p2: Any) -> String {
          return L10n.tr("Localizable", "settings.design.from", String(describing: p1), String(describing: p2), fallback: "%1$@ from %2$@")
        }
        internal static let look = L10n.tr("Localizable", "settings.design.look", fallback: "Look")
        internal static let ownMix = L10n.tr("Localizable", "settings.design.own_mix", fallback: "Your own mix")
        internal static let pages = L10n.tr("Localizable", "settings.design.pages", fallback: "Layout")
        internal static let preset = L10n.tr("Localizable", "settings.design.preset", fallback: "Preset")
        internal static let setup = L10n.tr("Localizable", "settings.design.setup", fallback: "Set up step by step")
        internal enum Accent {
          internal static let custom = L10n.tr("Localizable", "settings.design.accent.custom", fallback: "Custom…")
          internal static let own = L10n.tr("Localizable", "settings.design.accent.own", fallback: "Preset default")
        }
        internal enum Bar {
          internal static let command = L10n.tr("Localizable", "settings.design.bar.command", fallback: "Menu & search")
          internal static let tabs = L10n.tr("Localizable", "settings.design.bar.tabs", fallback: "Tabs")
        }
        internal enum Caption {
          internal static let bar = L10n.tr("Localizable", "settings.design.caption.bar", fallback: "How you move between lists and reach search, Continue and Settings.")
          internal static let gallery = L10n.tr("Localizable", "settings.design.caption.gallery", fallback: "A gallery's page and what opens from it: comments, previews, tag details.")
          internal static let library = L10n.tr("Localizable", "settings.design.caption.library", fallback: "How your favorites folders are shown.")
          internal static let list = L10n.tr("Localizable", "settings.design.caption.list", fallback: "Every list of galleries: Frontpage, Watched, Toplists, History, favorites folders and search results.")
          internal static let look = L10n.tr("Localizable", "settings.design.caption.look", fallback: "Colors, fonts, and accent across the whole app.")
          internal static let reader = L10n.tr("Localizable", "settings.design.caption.reader", fallback: "The reader's controls. Pages are read the same way in all three.")
          internal static let search = L10n.tr("Localizable", "settings.design.caption.search", fallback: "Where you type a search: the field, suggestions, quick and recent searches.")
          internal static let start = L10n.tr("Localizable", "settings.design.caption.start", fallback: "What you see first, before or above the first list.")
        }
        internal enum Desc {
          internal enum Bar {
            internal static let command = L10n.tr("Localizable", "settings.design.desc.bar.command", fallback: "List menu, wide search, filters")
            internal static let tabs = L10n.tr("Localizable", "settings.design.desc.bar.tabs", fallback: "Four tabs and search, Continue above")
          }
          internal enum Gallery {
            internal static let ledger = L10n.tr("Localizable", "settings.design.desc.gallery.ledger", fallback: "A fact table, tags as text")
            internal static let shelf = L10n.tr("Localizable", "settings.design.desc.gallery.shelf", fallback: "Stats, action tiles, grouped tags")
            internal static let wall = L10n.tr("Localizable", "settings.design.desc.gallery.wall", fallback: "A cover card over its own colors")
          }
          internal enum Library {
            internal static let ledger = L10n.tr("Localizable", "settings.design.desc.library.ledger", fallback: "A folder grid and a plain list")
            internal static let shelf = L10n.tr("Localizable", "settings.design.desc.library.shelf", fallback: "Folder chips over the list")
            internal static let wall = L10n.tr("Localizable", "settings.design.desc.library.wall", fallback: "Folders as piles of covers")
          }
          internal enum List {
            internal static let ledger = L10n.tr("Localizable", "settings.design.desc.list.ledger", fallback: "Dense rows, or titles only")
            internal static let shelf = L10n.tr("Localizable", "settings.design.desc.list.shelf", fallback: "Detailed rows")
            internal static let wall = L10n.tr("Localizable", "settings.design.desc.list.wall", fallback: "A wall of covers, pinch for density")
          }
          internal enum Look {
            internal static let ledger = L10n.tr("Localizable", "settings.design.desc.look.ledger", fallback: "Warm paper, serif titles")
            internal static let shelf = L10n.tr("Localizable", "settings.design.desc.look.shelf", fallback: "System colors, indigo")
            internal static let wall = L10n.tr("Localizable", "settings.design.desc.look.wall", fallback: "Monochrome, color from covers")
          }
          internal enum Reader {
            internal static let ledger = L10n.tr("Localizable", "settings.design.desc.reader.ledger", fallback: "A control sheet that pulls up")
            internal static let shelf = L10n.tr("Localizable", "settings.design.desc.reader.shelf", fallback: "A top bar and a bottom panel")
            internal static let wall = L10n.tr("Localizable", "settings.design.desc.reader.wall", fallback: "Single bar at the bottom")
          }
          internal enum Search {
            internal static let ledger = L10n.tr("Localizable", "settings.design.desc.search.ledger", fallback: "Namespace keys, grouped results")
            internal static let shelf = L10n.tr("Localizable", "settings.design.desc.search.shelf", fallback: "Scopes on top, the field over the keys")
            internal static let wall = L10n.tr("Localizable", "settings.design.desc.search.wall", fallback: "Anchored to the bottom")
          }
          internal enum Start {
            internal static let ledger = L10n.tr("Localizable", "settings.design.desc.start.ledger", fallback: "An index of lists, folders, searches")
            internal static let shelf = L10n.tr("Localizable", "settings.design.desc.start.shelf", fallback: "Home: Continue, Popular, Frontpage")
            internal static let wall = L10n.tr("Localizable", "settings.design.desc.start.wall", fallback: "Straight into the list")
          }
        }
        internal enum Gallery {
          internal static let header = L10n.tr("Localizable", "settings.design.gallery.header", fallback: "On this page")
        }
        internal enum Lists {
          internal static let header = L10n.tr("Localizable", "settings.design.lists.header", fallback: "In lists")
          internal static let tagsNote = L10n.tr("Localizable", "settings.design.lists.tags_note", fallback: "Ledger's rows never show tags.")
        }
        internal enum Part {
          internal static let bar = L10n.tr("Localizable", "settings.design.part.bar", fallback: "Bottom bar")
          internal static let gallery = L10n.tr("Localizable", "settings.design.part.gallery", fallback: "Gallery page")
          internal static let library = L10n.tr("Localizable", "settings.design.part.library", fallback: "Library")
          internal static let list = L10n.tr("Localizable", "settings.design.part.list", fallback: "Lists")
          internal static let look = L10n.tr("Localizable", "settings.design.part.look", fallback: "Colors and type")
          internal static let reader = L10n.tr("Localizable", "settings.design.part.reader", fallback: "Reader")
          internal static let search = L10n.tr("Localizable", "settings.design.part.search", fallback: "Search")
          internal static let start = L10n.tr("Localizable", "settings.design.part.start", fallback: "First screen")
        }
        internal enum Setup {
          internal static let apply = L10n.tr("Localizable", "settings.design.setup.apply", fallback: "Apply")
          internal static let backToSummary = L10n.tr("Localizable", "settings.design.setup.back_to_summary", fallback: "Back to summary")
          internal static let current = L10n.tr("Localizable", "settings.design.setup.current", fallback: "Current")
          internal static func customChanged(_ p1: Int, _ p2: Any) -> String {
            return L10n.tr("Localizable", "settings.design.setup.custom_changed", p1, String(describing: p2), fallback: "Custom · %1$d pages changed from %2$@")
          }
          internal static let next = L10n.tr("Localizable", "settings.design.setup.next", fallback: "Next")
          internal static let noChanges = L10n.tr("Localizable", "settings.design.setup.no_changes", fallback: "This is what you already have.")
          internal static let nothingYet = L10n.tr("Localizable", "settings.design.setup.nothing_yet", fallback: "Nothing is applied until you tap Apply. Tap any row to edit it.")
          internal static let skip = L10n.tr("Localizable", "settings.design.setup.skip", fallback: "Skip")
          internal static func soFar(_ p1: Any) -> String {
            return L10n.tr("Localizable", "settings.design.setup.so_far", String(describing: p1), fallback: "So far: %@")
          }
          internal static func step(_ p1: Int, _ p2: Int) -> String {
            return L10n.tr("Localizable", "settings.design.setup.step", p1, p2, fallback: "%1$d of %2$d")
          }
          internal static let summary = L10n.tr("Localizable", "settings.design.setup.summary", fallback: "Summary")
          internal static let title = L10n.tr("Localizable", "settings.design.setup.title", fallback: "Experience setup")
          internal static func withColours(_ p1: Any, _ p2: Any) -> String {
            return L10n.tr("Localizable", "settings.design.setup.with_colours", String(describing: p1), String(describing: p2), fallback: "%1$@ with %2$@'s colors")
          }
          internal enum CustomChanged {
            internal static func one(_ p1: Any) -> String {
              return L10n.tr("Localizable", "settings.design.setup.custom_changed.one", String(describing: p1), fallback: "Custom · 1 page changed from %@")
            }
          }
          internal enum Differ {
            internal static func many(_ p1: Int, _ p2: Any, _ p3: Any) -> String {
              return L10n.tr("Localizable", "settings.design.setup.differ.many", p1, String(describing: p2), String(describing: p3), fallback: "%1$d areas differ from %2$@: %3$@.")
            }
            internal static func one(_ p1: Any, _ p2: Any) -> String {
              return L10n.tr("Localizable", "settings.design.setup.differ.one", String(describing: p1), String(describing: p2), fallback: "1 area differs from %1$@: %2$@.")
            }
          }
          internal enum Discard {
            internal static let confirm = L10n.tr("Localizable", "settings.design.setup.discard.confirm", fallback: "Discard")
            internal static let keep = L10n.tr("Localizable", "settings.design.setup.discard.keep", fallback: "Keep editing")
            internal static let title = L10n.tr("Localizable", "settings.design.setup.discard.title", fallback: "Discard your changes?")
          }
          internal enum Start {
            internal static let body = L10n.tr("Localizable", "settings.design.setup.start.body", fallback: "Watch how each preset works. Pick one as a starting point, or keep your current setup.")
            internal static let keep = L10n.tr("Localizable", "settings.design.setup.start.keep", fallback: "Keep what I have")
            internal static let replace = L10n.tr("Localizable", "settings.design.setup.start.replace", fallback: "Choosing a preset here replaces what you picked in later steps.")
            internal static let title = L10n.tr("Localizable", "settings.design.setup.start.title", fallback: "Start from a preset")
          }
        }
        internal enum Stage {
          internal static let pause = L10n.tr("Localizable", "settings.design.stage.pause", fallback: "Pause")
          internal static let play = L10n.tr("Localizable", "settings.design.stage.play", fallback: "Play")
          internal enum A11y {
            internal static let ledger = L10n.tr("Localizable", "settings.design.stage.a11y.ledger", fallback: "An index of lists that leads into dense rows. Swiping a row shows its actions. A gallery reads like a page of text, and the reader's controls are a sheet that pulls up.")
            internal static let shelf = L10n.tr("Localizable", "settings.design.stage.a11y.shelf", fallback: "Tabs at the bottom with a Continue bar above them. Scrolling tucks the bar away. A cover opens its gallery, and the reader has a bar at the top and a panel at the bottom.")
            internal static let wall = L10n.tr("Localizable", "settings.design.stage.a11y.wall", fallback: "A wall of covers and one bar at the bottom. Pinching changes the size of the covers, swiping the bar changes the list, and the bar turns into the gallery's actions. The reader has one bar that scrubs through pages.")
            internal enum Shelf {
              internal static let still = L10n.tr("Localizable", "settings.design.stage.a11y.shelf.still", fallback: "Tabs at the bottom with a Continue bar above them. A cover opens its gallery, and the reader has a bar at the top and a panel at the bottom.")
            }
          }
          internal enum Ledger {
            internal static let _1 = L10n.tr("Localizable", "settings.design.stage.ledger.1", fallback: "From the Index into a list")
            internal static let _2 = L10n.tr("Localizable", "settings.design.stage.ledger.2", fallback: "Swipe a row for actions")
            internal static let _3 = L10n.tr("Localizable", "settings.design.stage.ledger.3", fallback: "A gallery reads like a page")
            internal static let _4 = L10n.tr("Localizable", "settings.design.stage.ledger.4", fallback: "Read: pull the sheet up")
          }
          internal enum Shelf {
            internal static let _1 = L10n.tr("Localizable", "settings.design.stage.shelf.1", fallback: "Scroll: the bar tucks away")
            internal static let _2 = L10n.tr("Localizable", "settings.design.stage.shelf.2", fallback: "Tap a tab to switch lists")
            internal static let _3 = L10n.tr("Localizable", "settings.design.stage.shelf.3", fallback: "A cover opens its gallery")
            internal static let _4 = L10n.tr("Localizable", "settings.design.stage.shelf.4", fallback: "Read: a bar above, a panel below")
          }
          internal enum Wall {
            internal static let _1 = L10n.tr("Localizable", "settings.design.stage.wall.1", fallback: "Pinch for bigger covers")
            internal static let _2 = L10n.tr("Localizable", "settings.design.stage.wall.2", fallback: "Swipe the bar to the next list")
            internal static let _3 = L10n.tr("Localizable", "settings.design.stage.wall.3", fallback: "The bar becomes the actions")
            internal static let _4 = L10n.tr("Localizable", "settings.design.stage.wall.4", fallback: "Read: drag to scrub pages")
          }
        }
      }
      internal enum Row {
        internal enum About {
          internal static func desc(_ p1: Any, _ p2: Any) -> String {
            return L10n.tr("Localizable", "settings.row.about.desc", String(describing: p1), String(describing: p2), fallback: "Version %1$@ (%2$@)")
          }
        }
      }
      internal enum Translation {
        internal static let `default` = L10n.tr("Localizable", "settings.translation.default", fallback: "Default")
        internal static let detector = L10n.tr("Localizable", "settings.translation.detector", fallback: "Find text")
        internal static func headline(_ p1: Any, _ p2: Any) -> String {
          return L10n.tr("Localizable", "settings.translation.headline", String(describing: p1), String(describing: p2), fallback: "Japanese → %1$@, on this %2$@")
        }
        internal static let installed = L10n.tr("Localizable", "settings.translation.installed", fallback: "Installed")
        internal static let licences = L10n.tr("Localizable", "settings.translation.licences", fallback: "Models and licenses")
        internal static let models = L10n.tr("Localizable", "settings.translation.models", fallback: "Models")
        internal static func needs(_ p1: Any) -> String {
          return L10n.tr("Localizable", "settings.translation.needs", String(describing: p1), fallback: "Needs %@")
        }
        internal static let notPublic = L10n.tr("Localizable", "settings.translation.not_public", fallback: "Private source only")
        internal static let reader = L10n.tr("Localizable", "settings.translation.reader", fallback: "Read text")
        internal static let readyHint = L10n.tr("Localizable", "settings.translation.ready_hint", fallback: "Turn on Translate from the reader controls while reading a gallery.")
        internal static let repaint = L10n.tr("Localizable", "settings.translation.repaint", fallback: "Repaint artwork")
        internal static let soundEffects = L10n.tr("Localizable", "settings.translation.sound_effects", fallback: "Translate drawn sound effects")
        internal static let source = L10n.tr("Localizable", "settings.translation.source", fallback: "Private model source")
        internal static let storage = L10n.tr("Localizable", "settings.translation.storage", fallback: "Storage")
        internal static let translator = L10n.tr("Localizable", "settings.translation.translator", fallback: "Translate")
        internal enum Basis {
          internal static let mac = L10n.tr("Localizable", "settings.translation.basis.mac", fallback: "On a Mac")
        }
        internal enum Check {
          internal static let again = L10n.tr("Localizable", "settings.translation.check.again", fallback: "Check again")
        }
        internal enum Compare {
          internal static func rank(_ p1: Int, _ p2: Int) -> String {
            return L10n.tr("Localizable", "settings.translation.compare.rank", p1, p2, fallback: "Rank %1$d of %2$d")
          }
        }
        internal enum Credit {
          internal static let author = L10n.tr("Localizable", "settings.translation.credit.author", fallback: "Author")
          internal static let changes = L10n.tr("Localizable", "settings.translation.credit.changes", fallback: "Modified by EhShoko")
          internal static let licence = L10n.tr("Localizable", "settings.translation.credit.licence", fallback: "License")
          internal static let nc = L10n.tr("Localizable", "settings.translation.credit.nc", fallback: "Non-commercial use only")
          internal static let source = L10n.tr("Localizable", "settings.translation.credit.source", fallback: "Source")
        }
        internal enum Figure {
          internal static let foundBalloon = L10n.tr("Localizable", "settings.translation.figure.found_balloon", fallback: "Balloon text found")
          internal static let memory = L10n.tr("Localizable", "settings.translation.figure.memory", fallback: "Memory")
          internal static let picture = L10n.tr("Localizable", "settings.translation.figure.picture", fallback: "Matches reference artwork")
          internal static let readExact = L10n.tr("Localizable", "settings.translation.figure.read_exact", fallback: "Lines read accurately")
          internal static let `right` = L10n.tr("Localizable", "settings.translation.figure.right", fallback: "Accurate translations")
          internal static let timeBlock = L10n.tr("Localizable", "settings.translation.figure.time_block", fallback: "Time per text block")
          internal static let timePage = L10n.tr("Localizable", "settings.translation.figure.time_page", fallback: "Time per page")
          internal static let timeTile = L10n.tr("Localizable", "settings.translation.figure.time_tile", fallback: "Time per artwork tile")
        }
        internal enum Measured {
          internal static func footer(_ p1: Int, _ p2: Any) -> String {
            return L10n.tr("Localizable", "settings.translation.measured.footer", p1, String(describing: p2), fallback: "Accuracy tested on %1$d sample pages; speed and memory measured on %2$@. Real-world results will vary.")
          }
        }
        internal enum NotPublic {
          internal static let why = L10n.tr("Localizable", "settings.translation.not_public.why", fallback: "Its license doesn't allow EhShoko to distribute it. Add a private model source to use it.")
        }
        internal enum SoundEffects {
          internal static func unavailable(_ p1: Any) -> String {
            return L10n.tr("Localizable", "settings.translation.sound_effects.unavailable", String(describing: p1), fallback: "%@ doesn't distinguish sound effects from dialogue.")
          }
        }
        internal enum Source {
          internal static let address = L10n.tr("Localizable", "settings.translation.source.address", fallback: "Address")
          internal static let footer = L10n.tr("Localizable", "settings.translation.source.footer", fallback: "Optional. Only needed for self-hosted or private model sources.")
          internal static let removeToken = L10n.tr("Localizable", "settings.translation.source.remove_token", fallback: "Remove token")
          internal static let token = L10n.tr("Localizable", "settings.translation.source.token", fallback: "Access token")
          internal enum Address {
            internal static let invalid = L10n.tr("Localizable", "settings.translation.source.address.invalid", fallback: "Not valid")
          }
          internal enum Token {
            internal static let kept = L10n.tr("Localizable", "settings.translation.source.token.kept", fallback: "Saved")
          }
        }
        internal enum Status {
          internal static func checking(_ p1: Any) -> String {
            return L10n.tr("Localizable", "settings.translation.status.checking", String(describing: p1), fallback: "Checking compatibility on this %@…")
          }
          internal static func downloading(_ p1: Any, _ p2: Any) -> String {
            return L10n.tr("Localizable", "settings.translation.status.downloading", String(describing: p1), String(describing: p2), fallback: "Downloading · %1$@ of %2$@")
          }
          internal static let noSource = L10n.tr("Localizable", "settings.translation.status.no_source", fallback: "Add a private model source below")
          internal static let `none` = L10n.tr("Localizable", "settings.translation.status.none", fallback: "Not downloaded")
          internal static func paused(_ p1: Any, _ p2: Any) -> String {
            return L10n.tr("Localizable", "settings.translation.status.paused", String(describing: p1), String(describing: p2), fallback: "Paused · %1$@ of %2$@")
          }
          internal static let preparing = L10n.tr("Localizable", "settings.translation.status.preparing", fallback: "Preparing models…")
          internal static let ready = L10n.tr("Localizable", "settings.translation.status.ready", fallback: "Ready · works offline")
          internal static func unavailable(_ p1: Any) -> String {
            return L10n.tr("Localizable", "settings.translation.status.unavailable", String(describing: p1), fallback: "Not available on this %@")
          }
          internal static func waitingHeat(_ p1: Any) -> String {
            return L10n.tr("Localizable", "settings.translation.status.waiting_heat", String(describing: p1), fallback: "Waiting for this %@ to cool down…")
          }
          internal static let waitingLowPower = L10n.tr("Localizable", "settings.translation.status.waiting_low_power", fallback: "Turn off Low Power Mode to continue.")
        }
        internal enum Storage {
          internal static let clearPages = L10n.tr("Localizable", "settings.translation.storage.clear_pages", fallback: "Clear translated pages")
          internal static let deleteAll = L10n.tr("Localizable", "settings.translation.storage.delete_all", fallback: "Delete all models")
          internal static func models(_ p1: Any) -> String {
            return L10n.tr("Localizable", "settings.translation.storage.models", String(describing: p1), fallback: "Models on this %@")
          }
          internal static let pages = L10n.tr("Localizable", "settings.translation.storage.pages", fallback: "Translated pages")
          internal enum ClearPages {
            internal static let confirm = L10n.tr("Localizable", "settings.translation.storage.clear_pages.confirm", fallback: "Clear all cached translated pages?")
          }
          internal enum DeleteAll {
            internal static let message = L10n.tr("Localizable", "settings.translation.storage.delete_all.message", fallback: "Translation stops working until the models are downloaded again.")
          }
        }
        internal enum Value {
          internal static func milliseconds(_ p1: Any) -> String {
            return L10n.tr("Localizable", "settings.translation.value.milliseconds", String(describing: p1), fallback: "%@ ms")
          }
          internal static let notMeasured = L10n.tr("Localizable", "settings.translation.value.not_measured", fallback: "Not measured")
          internal static func seconds(_ p1: Any) -> String {
            return L10n.tr("Localizable", "settings.translation.value.seconds", String(describing: p1), fallback: "%@ s")
          }
          internal static func tally(_ p1: Int, _ p2: Int) -> String {
            return L10n.tr("Localizable", "settings.translation.value.tally", p1, p2, fallback: "%1$d of %2$d")
          }
        }
      }
    }
    internal enum Shell {
      internal enum Account {
        internal static let button = L10n.tr("Localizable", "shell.account.button", fallback: "Account and settings")
      }
      internal enum Bar {
        internal static let accessibility = L10n.tr("Localizable", "shell.bar.accessibility", fallback: "Navigation")
      }
      internal enum Continue {
        internal static func page(_ p1: Int, _ p2: Int) -> String {
          return L10n.tr("Localizable", "shell.continue.page", p1, p2, fallback: "Continue · page %1$d of %2$d")
        }
        internal static func progress(_ p1: Int, _ p2: Int, _ p3: Int) -> String {
          return L10n.tr("Localizable", "shell.continue.progress", p1, p2, p3, fallback: "Page %1$d of %2$d · %3$d%%")
        }
        internal static let reading = L10n.tr("Localizable", "shell.continue.reading", fallback: "Continue reading")
        internal static let title = L10n.tr("Localizable", "shell.continue.title", fallback: "Continue")
      }
      internal enum Library {
        internal static let favorites = L10n.tr("Localizable", "shell.library.favorites", fallback: "Favorites")
      }
      internal enum Place {
        internal static let favorites = L10n.tr("Localizable", "shell.place.favorites", fallback: "Favorites")
        internal static let home = L10n.tr("Localizable", "shell.place.home", fallback: "Home")
        internal static let index = L10n.tr("Localizable", "shell.place.index", fallback: "Index")
      }
      internal enum Search {
        internal static let prompt = L10n.tr("Localizable", "shell.search.prompt", fallback: "Search")
        internal enum Prompt {
          internal static let favorites = L10n.tr("Localizable", "shell.search.prompt.favorites", fallback: "Search Favorites")
          internal static let link = L10n.tr("Localizable", "shell.search.prompt.link", fallback: "Search or paste a link")
          internal static let watched = L10n.tr("Localizable", "shell.search.prompt.watched", fallback: "Search Watched")
        }
      }
      internal enum Tab {
        internal static let library = L10n.tr("Localizable", "shell.tab.library", fallback: "Library")
        internal static let top = L10n.tr("Localizable", "shell.tab.top", fallback: "Top")
        internal static let watched = L10n.tr("Localizable", "shell.tab.watched", fallback: "Watched")
      }
    }
    internal enum Start {
      internal enum Ledger {
        internal static func favoritesTotal(_ p1: Any) -> String {
          return L10n.tr("Localizable", "start.ledger.favorites_total", String(describing: p1), fallback: "%@ in all")
        }
        internal static let lists = L10n.tr("Localizable", "start.ledger.lists", fallback: "Lists")
        internal static let quickSearches = L10n.tr("Localizable", "start.ledger.quick_searches", fallback: "Quick searches")
        internal static let signIn = L10n.tr("Localizable", "start.ledger.sign_in", fallback: "Sign in")
        internal static let signInFavorites = L10n.tr("Localizable", "start.ledger.sign_in_favorites", fallback: "Sign in to see your favorites")
      }
      internal enum Shelf {
        internal static let popular = L10n.tr("Localizable", "start.shelf.popular", fallback: "Popular")
        internal static let popularFailed = L10n.tr("Localizable", "start.shelf.popular_failed", fallback: "Couldn't load")
        internal static let seeAll = L10n.tr("Localizable", "start.shelf.see_all", fallback: "See all")
      }
    }
    internal enum Struct {
      internal enum CookieValue {
        internal enum LocalizedString {
          internal static let expired = L10n.tr("Localizable", "struct.cookie_value.localized_string.expired", fallback: "Expired")
          internal static let mystery = L10n.tr("Localizable", "struct.cookie_value.localized_string.mystery", fallback: "Not valid")
          internal static let `none` = L10n.tr("Localizable", "struct.cookie_value.localized_string.none", fallback: "Not set")
          internal static let valid = L10n.tr("Localizable", "struct.cookie_value.localized_string.valid", fallback: "Valid")
        }
      }
      internal enum Greeting {
        internal enum Mark {
          internal static let and = L10n.tr("Localizable", "struct.greeting.mark.and", fallback: " and ")
          internal static let end = L10n.tr("Localizable", "struct.greeting.mark.end", fallback: "")
          internal static let separator = L10n.tr("Localizable", "struct.greeting.mark.separator", fallback: ", ")
          internal static let start = L10n.tr("Localizable", "struct.greeting.mark.start", fallback: "You earned ")
        }
      }
      internal enum HathArchive {
        internal enum Price {
          internal static let free = L10n.tr("Localizable", "struct.hath_archive.price.free", fallback: "Free")
        }
      }
      internal enum User {
        internal enum FavoriteCategory {
          internal static func `default`(_ p1: Any) -> String {
            return L10n.tr("Localizable", "struct.user.favorite_category.default", String(describing: p1), fallback: "Favorites %@")
          }
        }
      }
    }
    internal enum TabItem {
      internal enum Title {
        internal static let home = L10n.tr("Localizable", "tab_item.title.home", fallback: "Home")
      }
    }
    internal enum TagDetailView {
      internal enum Section {
        internal enum Title {
          internal static let images = L10n.tr("Localizable", "tag_detail_view.section.title.images", fallback: "Images")
          internal static let links = L10n.tr("Localizable", "tag_detail_view.section.title.links", fallback: "Links")
        }
      }
    }
    internal enum Tip {
      internal enum Favorite {
        internal static func message(_ p1: Any) -> String {
          return L10n.tr("Localizable", "tip.favorite.message", String(describing: p1), fallback: "Tap saves to %@.")
        }
        internal static let title = L10n.tr("Localizable", "tip.favorite.title", fallback: "Hold to choose a folder")
      }
    }
    internal enum ToolbarItem {
      internal enum Button {
        internal static let filters = L10n.tr("Localizable", "toolbar_item.button.filters", fallback: "Filters")
        internal static let quickSearch = L10n.tr("Localizable", "toolbar_item.button.quick_search", fallback: "Quick search")
      }
    }
    internal enum ToplistsView {
      internal enum Title {
        internal static let toplists = L10n.tr("Localizable", "toplists_view.title.toplists", fallback: "Toplists")
      }
    }
    internal enum TorrentsView {
      internal enum Title {
        internal static let torrents = L10n.tr("Localizable", "torrents_view.title.torrents", fallback: "Torrents")
      }
    }
    internal enum Translation {
      internal enum Check {
        internal enum Figure {
          internal static func chip(_ p1: Any, _ p2: Any) -> String {
            return L10n.tr("Localizable", "translation.check.figure.chip", String(describing: p1), String(describing: p2), fallback: "Measured on an iPad with the A12X: %1$@ a page on average, and %2$@ of extra memory.")
          }
          internal static func memory(_ p1: Any, _ p2: Any) -> String {
            return L10n.tr("Localizable", "translation.check.figure.memory", String(describing: p1), String(describing: p2), fallback: "Used %1$@ of memory (limit: %2$@).")
          }
          internal static func misplaced(_ p1: Int, _ p2: Int) -> String {
            return L10n.tr("Localizable", "translation.check.figure.misplaced", p1, p2, fallback: "Redrew %1$d of %2$d balloons in place.")
          }
          internal static func misread(_ p1: Int, _ p2: Int) -> String {
            return L10n.tr("Localizable", "translation.check.figure.misread", p1, p2, fallback: "Read %1$d of %2$d balloons as written.")
          }
          internal static func missed(_ p1: Int, _ p2: Int) -> String {
            return L10n.tr("Localizable", "translation.check.figure.missed", p1, p2, fallback: "Detected %1$d of %2$d speech bubbles.")
          }
          internal static func slow(_ p1: Any, _ p2: Any, _ p3: Any, _ p4: Int) -> String {
            return L10n.tr("Localizable", "translation.check.figure.slow", String(describing: p1), String(describing: p2), String(describing: p3), p4, fallback: "Took %1$@ on this device (%2$@ on %3$@; limit: %4$d×).")
          }
          internal static func untranslated(_ p1: Int, _ p2: Int) -> String {
            return L10n.tr("Localizable", "translation.check.figure.untranslated", p1, p2, fallback: "Translated %1$d of %2$d balloons.")
          }
        }
        internal enum Reason {
          internal static func chip(_ p1: Any) -> String {
            return L10n.tr("Localizable", "translation.check.reason.chip", String(describing: p1), fallback: "The %@ chip is too slow for on-device page translation.")
          }
          internal static let interrupted = L10n.tr("Localizable", "translation.check.reason.interrupted", fallback: "Check stopped before finishing (likely out of memory).")
          internal static let memory = L10n.tr("Localizable", "translation.check.reason.memory", fallback: "Used too much memory on the test page.")
          internal static let misplaced = L10n.tr("Localizable", "translation.check.reason.misplaced", fallback: "On a test page, the translation was drawn in the wrong place.")
          internal static let misread = L10n.tr("Localizable", "translation.check.reason.misread", fallback: "On a test page, it misread the text.")
          internal static let missed = L10n.tr("Localizable", "translation.check.reason.missed", fallback: "Missed speech bubbles on the test page.")
          internal static let models = L10n.tr("Localizable", "translation.check.reason.models", fallback: "The models did not load for the check.")
          internal static let slow = L10n.tr("Localizable", "translation.check.reason.slow", fallback: "Too slow on the test page.")
          internal static let untranslated = L10n.tr("Localizable", "translation.check.reason.untranslated", fallback: "On a test page, text was left untranslated.")
        }
      }
      internal enum Download {
        internal static let body = L10n.tr("Localizable", "translation.download.body", fallback: "Translates Japanese into Simplified Chinese right on the page. One-time download — works offline on device.")
        internal static let checksum = L10n.tr("Localizable", "translation.download.checksum", fallback: "A downloaded file was corrupted and removed. Try again.")
        internal static let failed = L10n.tr("Localizable", "translation.download.failed", fallback: "Download failed.")
        internal static let footer = L10n.tr("Localizable", "translation.download.footer", fallback: "Translation starts automatically when ready.")
        internal static let keepReading = L10n.tr("Localizable", "translation.download.keep_reading", fallback: "Keep Reading")
        internal static let nc = L10n.tr("Localizable", "translation.download.nc", fallback: "Some models are for non-commercial use only. View credits in Settings › Translation.")
        internal static let noSource = L10n.tr("Localizable", "translation.download.no_source", fallback: "Add a model source in Settings first.")
        internal static func noSpace(_ p1: Any, _ p2: Any) -> String {
          return L10n.tr("Localizable", "translation.download.no_space", String(describing: p1), String(describing: p2), fallback: "Not enough space: %1$@ needed, %2$@ free")
        }
        internal static let offline = L10n.tr("Localizable", "translation.download.offline", fallback: "No connection. The download continues when you are back online.")
        internal static let openSettings = L10n.tr("Localizable", "translation.download.open_settings", fallback: "Open Settings")
        internal static let pause = L10n.tr("Localizable", "translation.download.pause", fallback: "Pause")
        internal static let preparing = L10n.tr("Localizable", "translation.download.preparing", fallback: "Only needed once after an update.")
        internal static func progress(_ p1: Any, _ p2: Any) -> String {
          return L10n.tr("Localizable", "translation.download.progress", String(describing: p1), String(describing: p2), fallback: "%1$@ of %2$@")
        }
        internal static func remaining(_ p1: Any) -> String {
          return L10n.tr("Localizable", "translation.download.remaining", String(describing: p1), fallback: "about %@ left")
        }
        internal static let resume = L10n.tr("Localizable", "translation.download.resume", fallback: "Resume")
        internal static func start(_ p1: Any) -> String {
          return L10n.tr("Localizable", "translation.download.start", String(describing: p1), fallback: "Download %@")
        }
        internal static func title(_ p1: Any) -> String {
          return L10n.tr("Localizable", "translation.download.title", String(describing: p1), fallback: "Translate pages on this %@")
        }
      }
    }
    internal enum WatchedView {
      internal enum Title {
        internal static let watched = L10n.tr("Localizable", "watched_view.title.watched", fallback: "Watched")
      }
    }
    internal enum Website {
      internal enum Response {
        internal static let hathClientNotFound = L10n.tr("Localizable", "website.response.hath_client_not_found", fallback: "No H@H client linked to your account.")
        internal static let hathClientNotOnline = L10n.tr("Localizable", "website.response.hath_client_not_online", fallback: "H@H client is offline. Start it and try again.")
        internal static let invalidResolution = L10n.tr("Localizable", "website.response.invalid_resolution", fallback: "Unavailable at this resolution.")
      }
    }
  }
}
// swiftlint:enable explicit_type_interface function_parameter_count identifier_name line_length
// swiftlint:enable nesting type_body_length type_name vertical_whitespace_opening_braces

// MARK: - Implementation Details

extension L10n {
  private static func tr(_ table: String, _ key: String, _ args: CVarArg..., fallback value: String) -> String {
    let format = BundleToken.bundle.localizedString(forKey: key, value: value, table: table)
    return String(format: format, locale: Locale.current, arguments: args)
  }
}

// swiftlint:disable convenience_type
private final class BundleToken {
  static let bundle: Bundle = {
    #if SWIFT_PACKAGE
    return Bundle.module
    #else
    return Bundle(for: BundleToken.self)
    #endif
  }()
}
// swiftlint:enable convenience_type
