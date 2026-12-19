#if DEBUG || HARNESS
import Foundation
import ImageIO
import os
import UIKit
import UniformTypeIdentifiers

/// Synthetic page image server for `ImagePipeline` (`reader-harness.invalid`).
nonisolated final class ReaderHarnessURLProtocol: URLProtocol, @unchecked Sendable {
    static let host = "reader-harness.invalid"
    private static let queue = DispatchQueue(
        label: "app.ehshoko.reader-harness", qos: .utility, attributes: .concurrent
    )
    private static let chunkCount = 10
    private let isStopped = OSAllocatedUnfairLock(initialState: false)

    static func url(forPage page: Int, session: String, attempt: Int, latency: Double, fails: Bool) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        let ext = ReaderHarnessImages.spec(forPage: page).fileExtension
        components.path = "/\(session)/\(page)-\(attempt).\(ext)"
        components.queryItems = [
            URLQueryItem(name: "latency", value: String(format: "%.2f", latency)),
            URLQueryItem(name: "fails", value: fails ? "1" : "0")
        ]
        return components.url
    }

    static func install() { ImagePipeline.installURLProtocol(ReaderHarnessURLProtocol.self) }
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == host }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { isStopped.withLock { $0 = true } }

    override func startLoading() {
        guard let url = request.url,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let page = Int(url.deletingPathExtension().lastPathComponent.split(separator: "-").first ?? "")
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let query = Dictionary((components.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { first, _ in first }
        let latency = Double(query["latency"] ?? "") ?? 0
        let fails = query["fails"] == "1"
        Self.queue.async {
            if fails {
                self.respond(to: url, status: 503, body: Data(), latency: latency)
            } else if let data = ReaderHarnessImages.data(forPage: page) {
                self.respond(to: url, status: 200, body: data, latency: latency)
            } else {
                self.finish { $0.urlProtocol(self, didFailWithError: URLError(.cannotDecodeContentData)) }
            }
        }
    }

    private func respond(to url: URL, status: Int, body: Data, latency: Double) {
        guard let response = HTTPURLResponse(
            url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Length": String(body.count)]
        ) else {
            finish { $0.urlProtocol(self, didFailWithError: URLError(.badServerResponse)) }
            return
        }
        deliver(
            body, from: 0, chunkSize: max(body.count / Self.chunkCount, 1),
            interval: latency / Double(Self.chunkCount), response: response
        )
    }

    private func deliver(_ body: Data, from offset: Int, chunkSize: Int, interval: Double, response: HTTPURLResponse) {
        guard !isStopped.withLock({ $0 }) else { return }
        if offset == 0 { client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed) }
        guard offset < body.count else {
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        let end = min(offset + chunkSize, body.count)
        client?.urlProtocol(self, didLoad: body.subdata(in: offset..<end))
        Self.queue.asyncAfter(deadline: .now() + interval) {
            self.deliver(body, from: end, chunkSize: chunkSize, interval: interval, response: response)
        }
    }

    private func finish(_ body: (any URLProtocolClient) -> Void) {
        guard !isStopped.withLock({ $0 }), let client else { return }
        body(client)
    }
}

/// On-demand synthetic JPEG/GIF page generator with grid, rulers, and page labels.
nonisolated enum ReaderHarnessImages {
    struct Spec {
        var pixelSize: CGSize
        var isAnimated = false
        var label: String
        var aspectRatio: CGFloat { pixelSize.width / pixelSize.height }
        var fileExtension: String { isAnimated ? "gif" : "jpg" }
    }

    static func spec(forPage page: Int) -> Spec {
        switch page {
        case 4: return Spec(pixelSize: CGSize(width: 800, height: 9_000), label: "long strip")
        case 5: return Spec(pixelSize: CGSize(width: 600, height: 800), isAnimated: true, label: "animated GIF")
        case 8: return Spec(pixelSize: CGSize(width: 2_400, height: 900), label: "wide")
        default: break
        }
        if page % 9 == 0 { return Spec(pixelSize: CGSize(width: 3_200, height: 4_500), label: "large original") }
        if page % 6 == 0 { return Spec(pixelSize: CGSize(width: 1_920, height: 1_280), label: "landscape") }
        if page % 4 == 3 { return Spec(pixelSize: CGSize(width: 1_280, height: 2_000), label: "tall") }
        return Spec(pixelSize: CGSize(width: 1_280, height: 1_810), label: "portrait")
    }

    static func data(forPage page: Int) -> Data? {
        let spec = spec(forPage: page)
        guard spec.isAnimated else { return render(page: page, spec: spec, frame: 0).jpegData(compressionQuality: 0.8) }
        let frameCount = 8
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, frameCount, nil)
        else { return nil }
        CGImageDestinationSetProperties(
            dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary
        )
        let delay = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.12]] as CFDictionary
        for frame in 0..<frameCount {
            guard let image = render(page: page, spec: spec, frame: frame).cgImage else { return nil }
            CGImageDestinationAddImage(dest, image, delay)
        }
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    private static func render(page: Int, spec: Spec, frame: Int) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = spec.pixelSize
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(hue: CGFloat((page * 47) % 360) / 360, saturation: 0.3, brightness: 0.96, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            drawGrid(in: context.cgContext, size: size)
            drawRulers(size: size)
            drawNumbers(page: page, spec: spec)
            if spec.isAnimated {
                UIColor.black.withAlphaComponent(0.6).setFill()
                let offsetX = CGFloat(frame) * (size.width - 120) / 7
                context.fill(CGRect(x: offsetX, y: size.height - 140, width: 120, height: 80))
            }
            UIColor.black.withAlphaComponent(0.5).setStroke()
            context.stroke(CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4))
        }
    }

    private static func drawGrid(in context: CGContext, size: CGSize) {
        context.setStrokeColor(UIColor.black.withAlphaComponent(0.15).cgColor)
        context.setLineWidth(1)
        for x in stride(from: 100, to: size.width, by: 100) {
            context.move(to: CGPoint(x: x + 0.5, y: 0))
            context.addLine(to: CGPoint(x: x + 0.5, y: size.height))
        }
        for y in stride(from: 100, to: size.height, by: 100) {
            context.move(to: CGPoint(x: 0, y: y + 0.5))
            context.addLine(to: CGPoint(x: size.width, y: y + 0.5))
        }
        context.strokePath()
    }

    /// Ruler text every 200 px; `checkLiveText` probes the unpatched line at `y = 200`.
    private static func drawRulers(size: CGSize) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 20, weight: .regular),
            .foregroundColor: UIColor.black.withAlphaComponent(0.7)
        ]
        for y in stride(from: 0, to: size.height, by: 200) {
            ("y \(Int(y))  The quick brown fox 0123456789" as NSString)
                .draw(at: CGPoint(x: 16, y: y + 8), withAttributes: attrs)
        }
    }

    private static func drawNumbers(page: Int, spec: Spec) {
        let size = spec.pixelSize
        let fontSize = min(size.width * 0.45, 600)
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let numAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize, weight: .heavy),
            .foregroundColor: UIColor.black.withAlphaComponent(0.8), .paragraphStyle: style
        ]
        let capAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 44, weight: .semibold),
            .foregroundColor: UIColor.black.withAlphaComponent(0.7), .paragraphStyle: style
        ]
        let blockHeight = fontSize * 1.2 + 70
        let count = max(Int((size.height / max(blockHeight * 1.6, 1_600)).rounded(.down)), 1)
        for index in 0..<count {
            let top = size.height * (CGFloat(index) + 0.5) / CGFloat(count) - blockHeight / 2
            ("\(page)" as NSString).draw(
                in: CGRect(x: 0, y: top, width: size.width, height: fontSize * 1.2), withAttributes: numAttrs
            )
            ("\(spec.label) · \(Int(size.width))×\(Int(size.height))" as NSString).draw(
                in: CGRect(x: 0, y: top + fontSize * 1.2, width: size.width, height: 60), withAttributes: capAttrs
            )
        }
    }
}
#endif
