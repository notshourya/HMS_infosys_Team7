//
//  MedicalRecordStorageService.swift
//  HMS_Team7
//
//  Encrypts patient-uploaded medical records and stores them in Supabase Storage.
//

import Foundation
import CryptoKit

enum MedicalRecordStorageError: Error, LocalizedError {
    case notConfigured
    case encryptionFailed
    case decryptionFailed
    case invalidDocument
    case invalidKey
    case uploadFailed(String)
    case downloadFailed(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Supabase is not configured."
        case .encryptionFailed: return "Failed to encrypt the medical record."
        case .decryptionFailed: return "Failed to decrypt the medical record."
        case .invalidDocument: return "The selected medical record is invalid."
        case .invalidKey: return "The encryption key is invalid."
        case .uploadFailed(let message): return "Upload failed: \(message)"
        case .downloadFailed(let message): return "Download failed: \(message)"
        }
    }
}

actor MedicalRecordStorageService {
    static let shared = MedicalRecordStorageService()
    private init() {}

    private let bucket = "medical-records"

    func uploadDocument(
        data: Data,
        fileExtension: String,
        uploaderId: UUID,
        recordId: UUID,
        accessToken: String
    ) async throws -> (path: String, keyBase64: String) {
        guard !data.isEmpty else {
            throw MedicalRecordStorageError.invalidDocument
        }

        let symmetricKey = SymmetricKey(size: .bits256)
        guard let sealedBox = try? AES.GCM.seal(data, using: symmetricKey),
              let ciphertext = sealedBox.combined else {
            throw MedicalRecordStorageError.encryptionFailed
        }

        let keyBase64 = symmetricKey.withUnsafeBytes { Data($0).base64EncodedString() }
        let normalizedExtension = fileExtension
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            .lowercased()
        let safeExtension = normalizedExtension.isEmpty ? "bin" : normalizedExtension
        let path = "\(uploaderId.uuidString)/\(recordId.uuidString).\(safeExtension).enc"

        try await uploadToStorage(data: ciphertext, path: path, accessToken: accessToken)
        return (path, keyBase64)
    }

    func downloadDocument(
        path: String,
        keyBase64: String,
        accessToken: String
    ) async throws -> Data {
        guard let keyData = Data(base64Encoded: keyBase64), keyData.count == 32 else {
            throw MedicalRecordStorageError.invalidKey
        }

        let symmetricKey = SymmetricKey(data: keyData)
        let ciphertext = try await downloadFromStorage(path: path, accessToken: accessToken)

        guard let sealedBox = try? AES.GCM.SealedBox(combined: ciphertext),
              let plaintext = try? AES.GCM.open(sealedBox, using: symmetricKey) else {
            throw MedicalRecordStorageError.decryptionFailed
        }

        return plaintext
    }

    private func uploadToStorage(data: Data, path: String, accessToken: String) async throws {
        guard let base = SupabaseConfig.url else { throw MedicalRecordStorageError.notConfigured }
        let url = base.appendingPathComponent("storage/v1/object/\(bucket)/\(path)")

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = data

        let (responseData, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let body = String(data: responseData, encoding: .utf8) ?? ""
            throw MedicalRecordStorageError.uploadFailed(body)
        }
    }

    private func downloadFromStorage(path: String, accessToken: String) async throws -> Data {
        guard let base = SupabaseConfig.url else { throw MedicalRecordStorageError.notConfigured }
        let url = base.appendingPathComponent("storage/v1/object/\(bucket)/\(path)")

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw MedicalRecordStorageError.downloadFailed(body)
        }

        return data
    }
}
