import Foundation

/// Invented pages shaped like answers of the site that no saved page is kept of: only their
/// structure, with no script, token or gallery content.
public enum SitePages {
    /// Cloudflare's challenge page, as forums.e-hentai.org served it on 2026-12-07: the title,
    /// the text shown without script and the challenge's options object, without the script.
    public static let challenge = """
        <!DOCTYPE html><html lang="en-US"><head><title>Just a moment...</title>\
        <meta http-equiv="Content-Type" content="text/html; charset=UTF-8"></head>\
        <body><div class="main-wrapper" role="main"><div class="main-content">\
        <noscript><div class="h2"><span id="challenge-error-text">Enable JavaScript and cookies \
        to continue</span></div></noscript></div></div>\
        <script>(function(){window._cf_chl_opt = {cZone: "example.org"};}());</script>\
        </body></html>
        """

    /// The headers the challenge comes with, its status being 403.
    public static let challengeHeaders = [
        "cf-mitigated": "challenge", "Content-Type": "text/html; charset=UTF-8"
    ]

    /// The notice a gallery page shows, with status 404, for a gallery that host does not show.
    public static let removalNotice = """
        <html><head><title>Gallery Not Available</title></head><body>\
        <div class="d"><p>This gallery has been removed or is unavailable.</p></div></body></html>
        """

    /// The notice of a gallery taken down after a copyright claim by "Owner Inc".
    public static let copyrightNotice = """
        <html><body><div class="d"><p>This gallery is unavailable due to a copyright claim by \
        Owner Inc.Sorry about that.</p></div></body></html>
        """
}
