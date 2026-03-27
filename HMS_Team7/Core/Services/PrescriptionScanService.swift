//
//  PrescriptionScanService.swift
//  HMS_Team7
//
//  Encrypts prescription scan images and uploads to Supabase Storage.
//  Decrypts + downloads for viewing.
//
//  Encryption: AES-256-GCM (CryptoKit)
//  Key storage: base64 in `prescriptions.scan_key` — protected by existing RLS.
//

import Foundation
import CryptoKit
import UIKit

enum PrescriptionScanError: Error, LocalizedError {
    case notConfigured
    case encryptionFailed
    case decryptionFailed
    case uploadFailed(String)
    case downloadFailed(String)
    case invalidImage
    case invalidKey

    var errorDescription: String? {
        switch self {
        case .notConfigured:       return "Supabase is not configured."
        case .encryptionFailed:    return "Failed to encrypt scan."
        case .decryptionFailed:    return "Failed to decrypt scan."
        case .uploadFailed(let m): return "Upload failed: \(m)"
        case .downloadFailed(let m): return "Download failed: \(m)"
        case .invalidImage:        return "Could not convert image to JPEG."
        case .invalidKey:          return "Invalid encryption key."
        }
    }
}

actor PrescriptionScanService {
    static let shared = PrescriptionScanService()
    private init() {}

    private let bucket = "prescriptions"

    // MARK: - Upload

    /// Encrypts `image` with AES-256-GCM and uploads ciphertext to Storage.
    /// Returns `(storagePath, base64Key)` to store on the prescription row.
    func uploadScan(
        image: UIImage,
        uploaderId: UUID,
        prescriptionId: UUID,
        accessToken: String
    ) async throws -> (path: String, keyBase64: String) {
        guard let jpegData = image.jpegData(compressionQuality: 0.85) else {
            throw PrescriptionScanError.invalidImage
        }

        // Encrypt
        let symmetricKey = SymmetricKey(size: .bits256)
        guard let sealedBox = try? AES.GCM.seal(jpegData, using: symmetricKey),
              let ciphertext = sealedBox.combined else {
            throw PrescriptionScanError.encryptionFailed
        }

        let keyBase64 = symmetricKey.withUnsafeBytes { Data($0).base64EncodedString() }
        let path = "\(uploaderId.uuidString)/\(prescriptionId.uuidString).enc"

        // Upload to Storage
        try await uploadToStorage(data: ciphertext, path: path, accessToken: accessToken)

        return (path, keyBase64)
    }

    /// Encrypts arbitrary file data and uploads ciphertext to Storage.
    /// Returns `(storagePath, base64Key)` to store on the prescription row.
    func uploadDocument(
        data: Data,
        fileExtension: String,
        uploaderId: UUID,
        prescriptionId: UUID,
        accessToken: String
    ) async throws -> (path: String, keyBase64: String) {
        guard !data.isEmpty else {
            throw PrescriptionScanError.invalidImage
        }

        let symmetricKey = SymmetricKey(size: .bits256)
        guard let sealedBox = try? AES.GCM.seal(data, using: symmetricKey),
              let ciphertext = sealedBox.combined else {
            throw PrescriptionScanError.encryptionFailed
        }

        let keyBase64 = symmetricKey.withUnsafeBytes { Data($0).base64EncodedString() }
        let normalizedExtension = fileExtension
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            .lowercased()
        let safeExtension = normalizedExtension.isEmpty ? "bin" : normalizedExtension
        let path = "\(uploaderId.uuidString)/\(prescriptionId.uuidString).\(safeExtension).enc"

        try await uploadToStorage(data: ciphertext, path: path, accessToken: accessToken)

        return (path, keyBase64)
    }

    // MARK: - Download + Decrypt

    /// Downloads encrypted scan from Storage and decrypts it.
    func downloadScan(path: String, keyBase64: String, accessToken: String) async throws -> UIImage {
        guard let keyData = Data(base64Encoded: keyBase64), keyData.count == 32 else {
            throw PrescriptionScanError.invalidKey
        }
        let symmetricKey = SymmetricKey(data: keyData)

        let ciphertext = try await downloadFromStorage(path: path, accessToken: accessToken)

        guard let sealedBox = try? AES.GCM.SealedBox(combined: ciphertext),
              let plaintext = try? AES.GCM.open(sealedBox, using: symmetricKey) else {
            throw PrescriptionScanError.decryptionFailed
        }

        guard let image = UIImage(data: plaintext) else {
            throw PrescriptionScanError.decryptionFailed
        }
        return image
    }

    /// Downloads encrypted attachment from Storage and decrypts it.
    func downloadDocument(path: String, keyBase64: String, accessToken: String) async throws -> Data {
        guard let keyData = Data(base64Encoded: keyBase64), keyData.count == 32 else {
            throw PrescriptionScanError.invalidKey
        }
        let symmetricKey = SymmetricKey(data: keyData)

        let ciphertext = try await downloadFromStorage(path: path, accessToken: accessToken)

        guard let sealedBox = try? AES.GCM.SealedBox(combined: ciphertext),
              let plaintext = try? AES.GCM.open(sealedBox, using: symmetricKey) else {
            throw PrescriptionScanError.decryptionFailed
        }

        return plaintext
    }

    // MARK: - Storage Helpers

    private func uploadToStorage(data: Data, path: String, accessToken: String) async throws {
        guard let base = SupabaseConfig.url else { throw PrescriptionScanError.notConfigured }
        let url = base.appendingPathComponent("storage/v1/object/\(bucket)/\(path)")

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.httpBody = data

        let (respData, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let body = String(data: respData, encoding: .utf8) ?? ""
            throw PrescriptionScanError.uploadFailed(body)
        }
    }

    private func downloadFromStorage(path: String, accessToken: String) async throws -> Data {
        guard let base = SupabaseConfig.url else { throw PrescriptionScanError.notConfigured }
        let url = base.appendingPathComponent("storage/v1/object/\(bucket)/\(path)")

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw PrescriptionScanError.downloadFailed(body)
        }
        return data
    }
}
