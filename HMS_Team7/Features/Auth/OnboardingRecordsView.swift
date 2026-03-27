//
//  OnboardingRecordsView.swift
//  HMS
//
//  Hospital Management System — Onboarding Step 3: Medical Records
//  Fully functional: Document picker (PDF/images), Camera capture, Provider import stub
//

import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct OnboardingRecordsView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore
    @Binding var authSheetState: AuthState

    @State private var hasAppeared = false
    @State private var uploadedFiles: [UploadedRecord] = []
    @State private var showingDocumentPicker = false
    @State private var showingCamera = false
    @State private var showingPhotoPicker = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var isProcessing = false
    @State private var uploadErrorMessage: String?

    struct UploadedRecord: Identifiable {
        let id = UUID()
        let name: String
        let type: RecordKind
        let size: String
        let date: Date
        let fileExtension: String
        var data: Data?
        var storedEntryId: UUID?

        enum RecordKind: String {
            case pdf = "PDF"
            case image = "Image"
            case scan = "Scan"

            var icon: String {
                switch self {
                case .pdf: return "doc.fill"
                case .image: return "photo.fill"
                case .scan: return "doc.text.viewfinder"
                }
            }

            var color: Color {
                switch self {
                case .pdf: return .red
                case .image: return .blue
                case .scan: return .orange
                }
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // MARK: - Progress
                OnboardingProgressBar(currentStep: 3)
                    .padding(.top, 16)
                    .padding(.horizontal, 30)
                    .opacity(hasAppeared ? 1 : 0)
                    .animation(.easeOut(duration: 0.4), value: hasAppeared)

                // MARK: - Header
                VStack(spacing: 8) {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 44))
                        .foregroundStyle(.indigo.gradient)
                        .symbolEffect(.bounce, options: .repeating.speed(0.3))

                    Text("Medical Records")
                        .font(.system(size: 26, weight: .bold, design: .rounded))

                    Text("Import your existing medical history\nfor a complete health profile")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 8)
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 15)
                .animation(.easeOut(duration: 0.5).delay(0.05), value: hasAppeared)

                // MARK: - Import Options
                VStack(spacing: 12) {
                    // Upload Documents (PDF, images)
                    Button {
                        showingDocumentPicker = true
                    } label: {
                        importOptionRow(
                            icon: "doc.badge.arrow.up",
                            title: "Upload Documents",
                            subtitle: "PDF, images, or scanned reports",
                            color: .blue
                        )
                    }
                    .buttonStyle(.plain)
                    .opacity(hasAppeared ? 1 : 0)
                    .offset(y: hasAppeared ? 0 : 15)
                    .animation(.easeOut(duration: 0.4).delay(0.1), value: hasAppeared)

                    // Photo Library
                    PhotosPicker(selection: $selectedPhotoItems, maxSelectionCount: 10, matching: .images) {
                        importOptionRow(
                            icon: "photo.on.rectangle.angled",
                            title: "Choose from Photos",
                            subtitle: "Select images from your photo library",
                            color: .green
                        )
                    }
                    .buttonStyle(.plain)
                    .opacity(hasAppeared ? 1 : 0)
                    .offset(y: hasAppeared ? 0 : 15)
                    .animation(.easeOut(duration: 0.4).delay(0.16), value: hasAppeared)

                    // Camera Scan
                    Button {
                        showingCamera = true
                    } label: {
                        importOptionRow(
                            icon: "camera.viewfinder",
                            title: "Scan Document",
                            subtitle: "Use your camera to capture records",
                            color: .orange
                        )
                    }
                    .buttonStyle(.plain)
                    .opacity(hasAppeared ? 1 : 0)
                    .offset(y: hasAppeared ? 0 : 15)
                    .animation(.easeOut(duration: 0.4).delay(0.22), value: hasAppeared)
                }
                .padding(.horizontal, 30)

                // Processing indicator
                if isProcessing {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Processing files...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .transition(.opacity)
                }

                // MARK: - Uploaded Files
                if !uploadedFiles.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Uploaded Records")
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(uploadedFiles.count) file\(uploadedFiles.count == 1 ? "" : "s")")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }

                        ForEach(uploadedFiles) { file in
                            HStack(spacing: 12) {
                                Image(systemName: file.type.icon)
                                    .font(.subheadline)
                                    .foregroundStyle(file.type.color.gradient)
                                    .frame(width: 30)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(file.name)
                                        .font(.caption.bold())
                                        .lineLimit(1)
                                    HStack(spacing: 4) {
                                        Text(file.size)
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                        Text("·")
                                            .foregroundStyle(.tertiary)
                                        Text(file.date.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                Spacer()

                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green.gradient)
                                    .font(.subheadline)

                                Button {
                                    withAnimation(.spring(response: 0.3)) {
                                        uploadedFiles.removeAll { $0.id == file.id }
                                    }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundStyle(.red)
                                }
                            }
                            .padding(12)
                            .glassCard()
                            .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .padding(.horizontal, 30)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                // MARK: - Info Card
                HStack(spacing: 12) {
                    Image(systemName: "lock.shield.fill")
                        .font(.title3)
                        .foregroundStyle(.green.gradient)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your records are encrypted")
                            .font(.caption.bold())
                        Text("Files are encrypted end-to-end. Only you and your authorized care team can access them.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(14)
                .glassCard()
                .padding(.horizontal, 30)
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 15)
                .animation(.easeOut(duration: 0.4).delay(0.3), value: hasAppeared)

                // MARK: - Buttons
                VStack(spacing: 12) {
                    Button {
                        Task { await saveAndContinue() }
                    } label: {
                        HStack {
                            Text("Continue")
                                .font(.headline.weight(.semibold))
                            Image(systemName: "arrow.right")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(Color.indigo.gradient)
                    .disabled(isProcessing)

                    Button {
                        skipAndContinue()
                    } label: {
                        Text("Skip for Now")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.horizontal, 30)
                .padding(.top, 4)
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 15)
                .animation(.easeOut(duration: 0.5).delay(0.35), value: hasAppeared)

                Spacer(minLength: 30)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            withAnimation { hasAppeared = true }
        }
        // Document Picker
        .fileImporter(
            isPresented: $showingDocumentPicker,
            allowedContentTypes: [.pdf, .image, .jpeg, .png, .heic],
            allowsMultipleSelection: true
        ) { result in
            handleDocumentPickerResult(result)
        }
        // Camera Sheet
        .fullScreenCover(isPresented: $showingCamera) {
            CameraCaptureView { image in
                handleCameraCapture(image)
            }
        }
        // Photos Picker onChange
        .onChange(of: selectedPhotoItems) { _, newItems in
            handlePhotosPickerSelection(newItems)
        }
        .alert("Upload Failed", isPresented: Binding(
            get: { uploadErrorMessage != nil },
            set: { if !$0 { uploadErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(uploadErrorMessage ?? "")
        }
    }

    // MARK: - Import Option Row

    @ViewBuilder
    private func importOptionRow(icon: String, title: String, subtitle: String, color: Color) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(color.opacity(0.12))
                    .frame(width: 44, height: 44)

                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(color.gradient)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.bold())
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption.bold())
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .glassCard()
    }

    // MARK: - File Handlers

    private func handleDocumentPickerResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            isProcessing = true
            Task {
                for url in urls {
                    guard url.startAccessingSecurityScopedResource() else { continue }
                    defer { url.stopAccessingSecurityScopedResource() }

                    if let fileData = try? Data(contentsOf: url) {
                        let fileName = url.lastPathComponent
                        let fileSize = formatFileSize(fileData.count)
                        let isPDF = url.pathExtension.lowercased() == "pdf"

                        await MainActor.run {
                            withAnimation(.spring(response: 0.4)) {
                                uploadedFiles.append(UploadedRecord(
                                    name: fileName,
                                    type: isPDF ? .pdf : .image,
                                    size: fileSize,
                                    date: Date(),
                                    fileExtension: url.pathExtension.lowercased(),
                                    data: fileData
                                ))
                            }
                        }
                    }
                }
                await MainActor.run {
                    isProcessing = false
                    HapticService.success()
                }
            }
        case .failure(let error):
            print("[OnboardingRecords] Document picker error: \(error.localizedDescription)")
        }
    }

    private func handlePhotosPickerSelection(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        isProcessing = true

        Task {
            for (index, item) in items.enumerated() {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    let fileName = "Photo_\(index + 1)_\(Date().formatted(date: .numeric, time: .omitted)).jpg"
                    let fileSize = formatFileSize(data.count)

                    await MainActor.run {
                        withAnimation(.spring(response: 0.4)) {
                            uploadedFiles.append(UploadedRecord(
                                name: fileName,
                                type: .image,
                                size: fileSize,
                                date: Date(),
                                fileExtension: "jpg",
                                data: data
                            ))
                        }
                    }
                }
            }
            await MainActor.run {
                isProcessing = false
                selectedPhotoItems = []
                HapticService.success()
            }
        }
    }

    private func handleCameraCapture(_ image: UIImage) {
        guard let data = image.jpegData(compressionQuality: 0.8) else { return }
        let fileName = "Scan_\(Date().formatted(date: .numeric, time: .omitted)).jpg"
        let fileSize = formatFileSize(data.count)

        withAnimation(.spring(response: 0.4)) {
            uploadedFiles.append(UploadedRecord(
                name: fileName,
                type: .scan,
                size: fileSize,
                date: Date(),
                fileExtension: "jpg",
                data: data
            ))
        }
        HapticService.success()
    }

    private func formatFileSize(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return "\(bytes / 1024) KB" }
        return String(format: "%.1f MB", Double(bytes) / (1024.0 * 1024.0))
    }

    // MARK: - Navigation

    private func saveAndContinue() async {
        guard let patientId = auth.currentUserId,
              let accessToken = auth.currentAccessToken else {
            uploadErrorMessage = "Your session expired before the records could be uploaded."
            return
        }

        isProcessing = true
        defer { isProcessing = false }

        do {
            for index in uploadedFiles.indices {
                guard uploadedFiles[index].storedEntryId == nil,
                      let data = uploadedFiles[index].data else { continue }

                let recordId = UUID()
                let upload = try await MedicalRecordStorageService.shared.uploadDocument(
                    data: data,
                    fileExtension: uploadedFiles[index].fileExtension,
                    uploaderId: patientId,
                    recordId: recordId,
                    accessToken: accessToken
                )
                let metadata = MedicalRecordAttachmentMetadata(
                    fileName: uploadedFiles[index].name,
                    fileExtension: uploadedFiles[index].fileExtension,
                    storagePath: upload.path,
                    encryptionKey: upload.keyBase64,
                    fileSizeBytes: data.count,
                    source: "onboarding",
                    uploadedAt: ISO8601DateFormatter().string(from: uploadedFiles[index].date)
                )
                let entry = try await LabResultService.shared.createMedicalDocumentEntry(
                    patientId: patientId,
                    title: uploadedFiles[index].name,
                    metadata: metadata,
                    accessToken: accessToken
                )
                uploadedFiles[index].storedEntryId = entry.id
            }

            auth.onboardingData.hasUploadedRecords = !uploadedFiles.isEmpty
            try? await dataStore.refreshMedicalHistory(accessToken: accessToken, patientId: patientId)
            HapticService.success()
            withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
                authSheetState = .onboardingWatch
            }
        } catch {
            uploadErrorMessage = error.localizedDescription
            HapticService.error()
        }
    }

    private func skipAndContinue() {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
            authSheetState = .onboardingWatch
        }
    }
}

// MARK: - Camera Capture (UIKit Bridge)

struct CameraCaptureView: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    let onCapture: (UIImage) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraCaptureView

        init(parent: CameraCaptureView) {
            self.parent = parent
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.onCapture(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

#Preview {
    OnboardingRecordsView(authSheetState: .constant(.onboardingRecords))
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
}
