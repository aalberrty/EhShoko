import SwiftUI
import UIKit

/// The share sheet, for what `ShareLink` cannot carry without encoding it again, such as a
/// page's original image data (GIF, WebP).
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
