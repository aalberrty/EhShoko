#if DEBUG || HARNESS
import EhCore
import EhFeatures
import UIKit

enum ReaderHarnessTranslationMode: Hashable { case off, original, translated }

/// Synthetic page-translation cache backed by `PageTranslationPatches` files on disk.
final class ReaderHarnessTranslation {
    static let directory = ReaderHarnessFiles.directory.appending(path: "Translation", directoryHint: .isDirectory)

    private(set) var overlays: [Int: PageTranslationOverlay] = [:]
    private(set) var failures: [Int] = []
    var damagedPages: Set<Int> = []
    private let folder: URL
    private var making: Task<Void, Never>?

    init() {
        folder = Self.directory.appending(path: UUID().uuidString.prefix(8).lowercased(), directoryHint: .isDirectory)
    }

    func overlay(at page: Int) -> PageTranslationOverlay? { overlays[page] }

    func make(pages: [Int], onPage: ((Int) -> Void)? = nil) async {
        for page in pages where !Task.isCancelled {
            let url = folder.appending(path: "\(page).patch")
            guard await ReaderHarnessPatches.write(page: page, to: url, isDamaged: damagedPages.contains(page)) else {
                continue
            }
            overlays[page] = PageTranslationOverlay(patchFile: url, variant: "harness.r1")
            onPage?(page)
        }
    }

    func startMaking(pages: [Int], onPage: @escaping (Int) -> Void) {
        making?.cancel()
        making = Task { [weak self] in await self?.make(pages: pages, onPage: onPage) }
    }

    func stop() { making?.cancel() }

    /// Clears the overlay and requests one redraw on first failure, matching the production reader model.
    func didFail(page: Int) -> Bool {
        failures.append(page)
        overlays[page] = nil
        return failures.count(where: { $0 == page }) == 1
    }

    func damageFile(of page: Int) async {
        guard let url = overlays[page]?.patchFile else { return }
        await ReaderHarnessPatches.damage(url)
    }

    static func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }
}

/// Generates synthetic translation patches aligned to `ReaderHarnessImages`'s 100 px grid.
nonisolated enum ReaderHarnessPatches {
    /// Working bitmap capped at 4 MP like the translation pipeline, exercising non-1:1 patch scaling.
    static func workingSize(forPage page: Int) -> CGSize {
        let size = ReaderHarnessImages.spec(forPage: page).pixelSize
        let limit: CGFloat = 4_000_000
        guard size.width * size.height > limit else { return size }
        let scale = (limit / (size.width * size.height)).squareRoot()
        return CGSize(width: (size.width * scale).rounded(.down), height: (size.height * scale).rounded(.down))
    }

    static func patchBytes(ofPage page: Int) -> Int {
        (patches(forPage: page)?.patches ?? []).reduce(0) { $0 + Int($1.rect.width * $1.rect.height) * 4 }
    }

    static func patches(forPage page: Int) -> PageTranslationPatches? {
        let spec = ReaderHarnessImages.spec(forPage: page)
        guard !spec.isAnimated else { return nil }
        let size = spec.pixelSize
        let canvas = Canvas(pageSize: size, workingSize: workingSize(forPage: page))
        var patches = balloonPatches(page: page, size: size, canvas: canvas)
        patches += cornerPatches(size: size, canvas: canvas)
        if size.height >= 1_200, size.width >= 700 {
            let rect = CGRect(x: size.width / 2 - 300, y: 850, width: 600, height: 200)
            patches.append(canvas.patch(rect) { context in
                context.setFillColor(UIColor.blue.withAlphaComponent(0.5).cgColor)
                context.fillEllipse(in: CGRect(x: rect.minX + 10, y: rect.minY + 40, width: 120, height: 120))
                let textRect = rect.insetBy(dx: 90, dy: 70).offsetBy(dx: 60, dy: 0)
                draw("只有文字，底下是原图", in: textRect, size: 40, color: .red)
            })
        }
        if size.height >= 1_700 {
            let overlap: [(CGRect, UIColor, String)] = [
                (CGRect(x: 100, y: 1_300, width: 300, height: 200), .cyan, "1"),
                (CGRect(x: 250, y: 1_400, width: 300, height: 200), .yellow, "2")
            ]
            patches += overlap.map { rect, color, label in
                canvas.patch(rect) { context in
                    context.setFillColor(color.cgColor)
                    context.fill(rect)
                    draw(label, in: rect.insetBy(dx: 20, dy: 40), size: 100, color: .black)
                }
            }
        }
        return PageTranslationPatches(pageSize: canvas.workingSize, patches: patches.compactMap(\.self))
    }

    private static func balloonPatches(page: Int, size: CGSize, canvas: Canvas) -> [PageTranslationPatches.Patch?] {
        stride(from: 300, through: size.height - 500, by: 1_600).map { top in
            let rect = CGRect(x: 200, y: top, width: min(500, size.width - 300), height: 400)
            return canvas.patch(rect) { context in
                context.setFillColor(UIColor.white.cgColor)
                context.addPath(CGPath(roundedRect: rect, cornerWidth: 60, cornerHeight: 60, transform: nil))
                context.fillPath()
                drawGrid(in: context, rect: rect, color: .magenta)
                context.setLineWidth(6)
                let border = rect.insetBy(dx: 3, dy: 3)
                context.addPath(CGPath(roundedRect: border, cornerWidth: 57, cornerHeight: 57, transform: nil))
                context.strokePath()
                draw("译文 · 第 \(page) 页", in: rect.insetBy(dx: 20, dy: 130), size: 64, color: .black)
                draw("made-up text", in: rect.insetBy(dx: 20, dy: 230), size: 40, color: .darkGray)
            }
        }
    }

    private static func cornerPatches(size: CGSize, canvas: Canvas) -> [PageTranslationPatches.Patch?] {
        let corners = [
            CGPoint(x: 0, y: 0), CGPoint(x: size.width - 100, y: 0),
            CGPoint(x: 0, y: size.height - 100), CGPoint(x: size.width - 100, y: size.height - 100)
        ]
        return corners.map { corner in
            let rect = CGRect(origin: corner, size: CGSize(width: 100, height: 100))
            return canvas.patch(rect) { context in
                context.setFillColor(UIColor.systemTeal.cgColor)
                context.fill(rect)
                context.setStrokeColor(UIColor.red.cgColor)
                context.setLineWidth(1)
                context.stroke(CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4))
            }
        }
    }

    @concurrent
    static func write(page: Int, to url: URL, isDamaged: Bool) async -> Bool {
        guard let patches = patches(forPage: page) else { return false }
        do {
            try await patches.write(to: url)
        } catch {
            ReaderHarnessFiles.log("! the patch file of page \(page) was not written: \(error)")
            return false
        }
        if isDamaged { await damage(url) }
        return true
    }

    @concurrent
    static func damage(_ url: URL) async {
        guard let data = try? Data(contentsOf: url) else { return }
        try? data.prefix(data.count / 2).write(to: url, options: .atomic)
    }

    private static func drawGrid(in context: CGContext, rect: CGRect, color: UIColor) {
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(1)
        for x in stride(from: (rect.minX / 100).rounded(.up) * 100, to: rect.maxX, by: 100) {
            context.move(to: CGPoint(x: x + 0.5, y: rect.minY))
            context.addLine(to: CGPoint(x: x + 0.5, y: rect.maxY))
        }
        for y in stride(from: (rect.minY / 100).rounded(.up) * 100, to: rect.maxY, by: 100) {
            context.move(to: CGPoint(x: rect.minX, y: y + 0.5))
            context.addLine(to: CGPoint(x: rect.maxX, y: y + 0.5))
        }
        context.strokePath()
    }

    private static func draw(_ text: String, in rect: CGRect, size: CGFloat, color: UIColor) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        (text as NSString).draw(in: rect, withAttributes: [
            .font: UIFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: color, .paragraphStyle: style
        ])
    }

    nonisolated private struct Canvas {
        var pageSize: CGSize
        var workingSize: CGSize

        func patch(_ rect: CGRect, draw: (CGContext) -> Void) -> PageTranslationPatches.Patch? {
            let scaleX = workingSize.width / pageSize.width
            let scaleY = workingSize.height / pageSize.height
            let working = CGRect(
                x: rect.minX * scaleX, y: rect.minY * scaleY,
                width: rect.width * scaleX, height: rect.height * scaleY
            ).integral.intersection(CGRect(origin: .zero, size: workingSize))
            guard working.width >= 1, working.height >= 1 else { return nil }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = false
            format.preferredRange = .standard
            let image = UIGraphicsImageRenderer(size: working.size, format: format).image { renderer in
                let context = renderer.cgContext
                context.translateBy(x: -working.minX, y: -working.minY)
                context.scaleBy(x: scaleX, y: scaleY)
                context.clip(to: rect)
                draw(context)
            }
            return image.cgImage.map { PageTranslationPatches.Patch(rect: working, image: $0) }
        }
    }
}

extension ReaderPageView {
    var imageRect: CGRect {
        guard let size = imageView.image?.size, size.width > 0, size.height > 0 else { return .zero }
        let fitted = ReaderGeometry.aspectFitSize(aspectRatio: size.width / size.height, in: bounds.size)
        return CGRect(
            x: bounds.midX - fitted.width / 2, y: bounds.midY - fitted.height / 2,
            width: fitted.width, height: fitted.height
        )
    }
}

final class WeakBox<Object: AnyObject> {
    weak var object: Object?
    init(_ object: Object?) { self.object = object }
}
#endif
