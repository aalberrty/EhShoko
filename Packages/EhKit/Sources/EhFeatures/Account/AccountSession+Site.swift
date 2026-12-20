import EhCore
import EhModels

// The site in use (`SettingsStore.galleryHost`): ExHentai whenever the account can get in,
// E-Hentai otherwise. Nothing else writes it, and nobody picks it.
//
// - Launch decides from the cookies alone, before the first screen and without a request:
//   ExHentai when they hold a usable `igneous` (`CookieStore.hasExhentaiLogin`). The launch's
//   upkeep then confirms it with the requests it already sends to the site in use.
// - A sign-in decides again; an `igneous` its upkeep (or the launch's) obtains moves the site
//   to ExHentai. Sign-out sets E-Hentai.
// - When ExHentai refuses the account (the pass expired, a refusal, the empty page), whichever
//   request met it, the site goes back to E-Hentai without a message, once, and stays there
//   until the next launch or sign-in, so a refusal can never make it go back and forth.
//
// Lists that loaded from the other site load again (`GalleryListModel`); a gallery opened from
// either site keeps acting on its own site (`EhClient.perform(siteOf:)`).
extension AccountSession {
    /// Chooses the site from the cookies. Launch calls it once the cookies are tidied, before
    /// the first screen; it reads the cookie jar in memory and sends nothing.
    public func chooseSite() {
        useSite(cookies.hasExhentaiLogin && !isExhentaiRefused ? .exhentai : .ehentai)
    }

    /// The upkeep obtained a usable `igneous`.
    func useExhentaiIfAllowed() {
        guard !isExhentaiRefused, cookies.hasExhentaiLogin else { return }
        useSite(.exhentai)
    }

    /// ExHentai refused a request. Called through `ExhentaiRefusals` from every operation of
    /// the client; only the first refusal since the launch or the last sign-in does anything.
    func exhentaiDidRefuse() {
        guard !isExhentaiRefused else { return }
        isExhentaiRefused = true
        logger.info("ExHentai refused the account; using E-Hentai until the next launch or sign-in.",
                    category: Self.logCategory)
        useSite(.ehentai)
    }

    func useSite(_ site: GalleryHost) {
        if settings.galleryHost != site {
            settings.galleryHost = site
        }
    }
}
