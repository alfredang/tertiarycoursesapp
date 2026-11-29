import PhotosUI
import SwiftUI
import UIKit

/// One photo in the class's Google Drive folder (/mobileapi/trainer/photos).
struct ClassPhoto: Decodable, Hashable {
    let name: String
    let uploadedAt: String
    let mine: Bool?

    var date: Date? { ISO8601DateFormatter().date(from: uploadedAt) }
}

struct ClassPhotosReply: Decodable {
    /// false: the site has no Google Drive connection, so the section is hidden.
    let enabled: Bool
    let photos: [ClassPhoto]
    let message: String?
}

extension LearnerStore {
    func classPhotos(runId: Int) async throws -> ClassPhotosReply {
        try await API.shared.get("trainer/photos", query: ["run_id": String(runId)])
    }

    /// Sends one photo (already upright and resized) to the class's Drive folder.
    func uploadClassPhoto(runId: Int, jpeg: Data) async throws -> ClassPhotosReply {
        try await API.shared.post("trainer/photos", body: ["run_id": runId, "image": jpeg.base64EncodedString()])
    }
}

/// The trainer's Class Photos section: take photos with the camera or pick them from the
/// library; each one is saved to the class's folder on the academy's Google Drive, next to
/// the attendance sheets. Hidden on a site without a Drive connection. The class page loads
/// `reply` with the rest of the class (a `.task` here would never start while the section is
/// still empty).
struct ClassPhotosSection: View {
    let runId: Int
    @Binding var reply: ClassPhotosReply?
    @Binding var open: Set<String>

    @EnvironmentObject private var store: LearnerStore
    @State private var showCamera = false
    @State private var picked: [PhotosPickerItem] = []
    /// (done, total) while photos are being saved.
    @State private var progress: (Int, Int)?
    @State private var notice: String?
    @State private var problem: String?

    private var cameraAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        Group {
            if let reply, reply.enabled {
                FoldSection(title: "Class Photos", icon: "camera",
                            badge: reply.photos.isEmpty ? nil : "\(reply.photos.count)", open: $open) {
                    content(reply)
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                showCamera = false
                if let image { Task { await upload([image]) } }
            }
            .ignoresSafeArea()
        }
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            Task {
                var images: [UIImage] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        images.append(image)
                    }
                }
                picked = []
                await upload(images)
            }
        }
    }

    @ViewBuilder
    private func content(_ reply: ClassPhotosReply) -> some View {
        Text("Photos are saved to this class's folder on the academy's Google Drive, with the attendance sheets.")
            .font(.footnote).foregroundStyle(.secondary)
        HStack(spacing: 10) {
            if cameraAvailable {
                Button { showCamera = true } label: {
                    Label("Take Photo", systemImage: "camera.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.brand)
                .accessibilityIdentifier("takeClassPhoto")
            }
            PhotosPicker(selection: $picked, maxSelectionCount: 10, matching: .images) {
                Label("Choose Photos", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(Theme.accent)
            .accessibilityIdentifier("chooseClassPhotos")
        }
        .disabled(progress != nil)
        if let progress {
            HStack(spacing: 8) {
                ProgressView()
                Text(progress.1 > 1 ? "Saving photo \(min(progress.0 + 1, progress.1)) of \(progress.1)…" : "Saving photo…")
                    .font(.subheadline)
            }
        }
        if let notice { Label(notice, systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(Theme.success) }
        if let problem { Text(problem).font(.footnote).foregroundStyle(.red) }
        if reply.photos.isEmpty {
            Text("No photos yet.").font(.subheadline).foregroundStyle(.secondary)
        } else {
            Divider()
            ForEach(reply.photos, id: \.self) { photo in
                HStack(spacing: 10) {
                    Image(systemName: "photo").foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(photo.name).font(.subheadline).lineLimit(1).truncationMode(.middle)
                        Text([photo.date.map { $0.formatted(date: .abbreviated, time: .shortened) },
                              photo.mine == true ? "You" : nil].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func upload(_ images: [UIImage]) async {
        guard !images.isEmpty else { return }
        notice = nil
        problem = nil
        var saved = 0
        for (i, image) in images.enumerated() {
            progress = (i, images.count)
            guard let jpeg = Self.prepared(image) else { continue }
            do {
                reply = try await store.uploadClassPhoto(runId: runId, jpeg: jpeg)
                saved += 1
            } catch {
                problem = error.localizedDescription
                break
            }
        }
        progress = nil
        if saved > 0 { notice = saved == 1 ? "Photo saved to the class folder." : "\(saved) photos saved to the class folder." }
    }

    /// Upright pixels (the server keeps no orientation tag), at most 2000 px on the long side.
    static func prepared(_ image: UIImage) -> Data? {
        let side: CGFloat = 2000
        let size = image.size
        let scale = min(1, side / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let upright = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return upright.jpegData(compressionQuality: 0.82)
    }
}

/// The system camera, for one photo. `onDone(nil)` when the trainer cancels.
struct CameraPicker: UIViewControllerRepresentable {
    let onDone: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onDone: (UIImage?) -> Void
        init(onDone: @escaping (UIImage?) -> Void) { self.onDone = onDone }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onDone(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onDone(nil) }
    }
}
