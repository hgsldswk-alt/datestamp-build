import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct LibraryPicker: UIViewControllerRepresentable {
    let limit: Int
    let picked: ([PHPickerResult]) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.filter = .images
        configuration.selection = .ordered
        configuration.selectionLimit = limit
        configuration.preferredAssetRepresentationMode = .current
        let controller = PHPickerViewController(configuration: configuration)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(picked) }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let picked: ([PHPickerResult]) -> Void
        init(_ picked: @escaping ([PHPickerResult]) -> Void) { self.picked = picked }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picked(results)
        }
    }
}

enum Library {
    static func source(_ result: PHPickerResult, at url: URL) async throws {
        let provider = result.itemProvider
        let candidates = provider.registeredTypeIdentifiers.filter { UTType($0)?.conforms(to: .image) == true }
        let preferred = [UTType.heic.identifier, UTType.jpeg.identifier, UTType.png.identifier]
        guard let kind = candidates.first(where: { preferred.contains($0) }) ?? candidates.first else {
            throw PhotoIssue.unreadable
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            provider.loadFileRepresentation(forTypeIdentifier: kind) { file, error in
                guard let file else {
                    continuation.resume(throwing: error.map { PhotoIssue.fileError($0, otherwise: .unavailable) } ?? .unavailable)
                    return
                }
                do {
                    try FileManager.default.copyItem(at: file, to: url)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: PhotoIssue.fileError(error, otherwise: .storage))
                }
            }
        }
    }

    static func asset(_ identifier: String?) -> PHAsset? {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard let identifier, status == .authorized || status == .limited else { return nil }
        return PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject
    }

    static func authorizeSave() async -> Bool {
        let current = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        let status = current == .notDetermined ? await PHPhotoLibrary.requestAuthorization(for: .addOnly) : current
        return status == .authorized || status == .limited
    }

    static func save(_ url: URL, date: Date?, location: GPS?) async throws {
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, fileURL: url, options: nil)
                request.creationDate = date
                request.location = location?.location
            }
        } catch {
            throw PhotoIssue.fileError(error, otherwise: .write)
        }
    }
}
