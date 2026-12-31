import SwiftUI
import UniformTypeIdentifiers
import VisionKit

/// Wraps VisionKit's document camera for scanning pages.
struct DocumentScannerView: UIViewControllerRepresentable {
    let onScan: (URL) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onScan: onScan, onCancel: onCancel)
    }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onScan: (URL) -> Void
        let onCancel: () -> Void

        init(onScan: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
            self.onScan = onScan
            self.onCancel = onCancel
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onCancel()
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFailWithError error: Error
        ) {
            onCancel()
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFinishWith scan: VNDocumentCameraScan
        ) {
            guard scan.pageCount > 0,
                  let image = scan.imageOfPage(at: 0).cgImage
            else {
                onCancel()
                return
            }
            let url = FileManager.default.temporaryDirectory
                .appending(path: "scan-\(UUID().uuidString).jpg")
            guard let dest = CGImageDestinationCreateWithURL(
                url as CFURL, UTType.jpeg.identifier as CFString, 1, nil
            ) else {
                onCancel()
                return
            }
            CGImageDestinationAddImage(dest, image, nil)
            guard CGImageDestinationFinalize(dest) else {
                onCancel()
                return
            }
            onScan(url)
        }
    }
}