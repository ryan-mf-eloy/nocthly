/// The names of what can be on a pasteboard, for what this module looks at.
enum PasteType {
    static let text = "public.utf8-plain-text"
    static let rtf = "public.rtf"
    static let html = "public.html"
    static let url = "public.url"
    static let urlName = "public.url-name"
    static let file = "public.file-url"
    static let png = "public.png"
    static let jpeg = "public.jpeg"
    static let gif = "com.compuserve.gif"
    static let tiff = "public.tiff"
    static let pdf = "com.adobe.pdf"
    static let color = "com.apple.cocoa.pasteboard.color"

    /// Pictures made of pixels, the best to keep first. One is enough: apps offer the same picture in several.
    static let pictures = [gif, png, jpeg, tiff]

    /// Everything that may be read and kept. Whatever else an app writes is only for itself.
    static let kept = Set([text, rtf, html, url, urlName, file, pdf, color] + pictures)

    // What says something about the copy and is never part of it.

    /// On what comes out of the history, so that it does not go in again as something new.
    static let fromHistory = "app.nocthly.from-history"
    /// The bundle identifier of the app that wrote it, when that app says so.
    static let source = "org.nspasteboard.source"
    /// The page of a browser it was copied from.
    static let page = "org.chromium.source-url"
    /// It was copied on another device and comes over the air when it is read.
    static let remote = "com.apple.is-remote-clipboard"
}
