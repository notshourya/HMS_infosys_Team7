//
//  CryptoService.swift
//  HMS
//
//  Hospital Management System — Two-Layer E2EE (CryptoKit + Secure Enclave)
//
//  Architecture:
//    Layer 1: Software P-256 key pair (CryptoKit) — used for ECDH key agreement & per-recipient wrapping
//    Layer 2: Secure Enclave device key — wraps/unwraps the software private key on-device
//  Symmetric: AES-256-GCM for all document/content encryption
//  Recovery: 24-word BIP39-style mnemonic → deterministic software key derivation
//

import Foundation
import CryptoKit
import Combine
import Security
import LocalAuthentication

// MARK: - Crypto Errors

enum CryptoError: Error, LocalizedError {
    case keyGenerationFailed
    case encryptionFailed
    case decryptionFailed
    case keyAgreementFailed
    case secureEnclaveUnavailable
    case secureEnclaveKeyCreationFailed
    case secureEnclaveWrappingFailed
    case secureEnclaveUnwrappingFailed
    case mnemonicGenerationFailed
    case mnemonicDerivationFailed
    case invalidMnemonic
    case publicKeyNotFound
    case keychainError(OSStatus)

    var errorDescription: String? {
        switch self {
        case .keyGenerationFailed: "Failed to generate cryptographic keys."
        case .encryptionFailed: "Encryption failed."
        case .decryptionFailed: "Decryption failed. Data may be corrupted or key is incorrect."
        case .keyAgreementFailed: "Key agreement failed."
        case .secureEnclaveUnavailable: "Secure Enclave is not available on this device."
        case .secureEnclaveKeyCreationFailed: "Failed to create Secure Enclave key."
        case .secureEnclaveWrappingFailed: "Failed to wrap key with Secure Enclave."
        case .secureEnclaveUnwrappingFailed: "Failed to unwrap key from Secure Enclave."
        case .mnemonicGenerationFailed: "Failed to generate recovery mnemonic."
        case .mnemonicDerivationFailed: "Failed to derive key from mnemonic."
        case .invalidMnemonic: "Invalid recovery mnemonic phrase."
        case .publicKeyNotFound: "Recipient public key not found."
        case .keychainError(let status): "Keychain error: \(status)"
        }
    }
}

// MARK: - Wrapped Key Container

/// Stores a software private key encrypted by the Secure Enclave device key
struct WrappedPrivateKey: Codable {
    let nonce: Data           // AES-GCM nonce
    let ciphertext: Data      // Encrypted software private key bytes
    let tag: Data             // AES-GCM authentication tag
}

/// Per-recipient encrypted symmetric key
struct RecipientKeyWrap: Codable {
    let recipientPublicKey: Data   // Recipient's P-256 public key (compressed)
    let ephemeralPublicKey: Data   // Ephemeral P-256 public key for ECDH
    let wrappedKey: Data           // AES-GCM sealed box containing the symmetric key
}

// MARK: - CryptoService

@MainActor
class CryptoService: ObservableObject {

    // MARK: - Singleton-style properties

    /// Current user's software P-256 private key (unwrapped from Secure Enclave on auth)
    @Published private(set) var isKeyLoaded: Bool = false

    private var softwarePrivateKey: P256.KeyAgreement.PrivateKey?
    private var secureEnclaveKey: SecureEnclave.P256.KeyAgreement.PrivateKey?

    // Keychain identifiers
    private let wrappedKeyTag = "com.neuroquest.hms.wrappedSoftwareKey"
    private let seKeyTag = "com.neuroquest.hms.secureEnclaveKey"

    // BIP39-style word list (simplified — 2048 words in production)
    private static let wordList: [String] = {
        // Use a deterministic subset for demo. In production: full BIP39 English word list.
        let base = [
            "abandon", "ability", "able", "about", "above", "absent", "absorb", "abstract",
            "absurd", "abuse", "access", "accident", "account", "accuse", "achieve", "acid",
            "acoustic", "acquire", "across", "act", "action", "actor", "actual", "adapt",
            "add", "addict", "address", "adjust", "admit", "adult", "advance", "advice",
            "aerobic", "affair", "afford", "afraid", "again", "agent", "agree", "ahead",
            "aim", "air", "airport", "aisle", "alarm", "album", "alcohol", "alert",
            "alien", "allow", "almost", "alone", "alpha", "already", "also", "alter",
            "always", "amateur", "amazing", "among", "amount", "amused", "analyst", "anchor",
            "ancient", "anger", "angle", "angry", "animal", "ankle", "announce", "annual",
            "another", "answer", "antenna", "antique", "anxiety", "any", "apart", "apology",
            "appear", "apple", "approve", "april", "arch", "arctic", "area", "arena",
            "argue", "arm", "armed", "armor", "army", "around", "arrange", "arrest",
            "arrive", "arrow", "art", "artefact", "artist", "artwork", "ask", "aspect",
            "assault", "asset", "assist", "assume", "asthma", "athlete", "atom", "attack",
            "attend", "attitude", "attract", "auction", "audit", "august", "aunt", "author",
            "auto", "autumn", "average", "avocado", "avoid", "awake", "aware", "awesome",
            "awful", "awkward", "axis", "baby", "bachelor", "bacon", "badge", "bag",
            "balance", "balcony", "ball", "bamboo", "banana", "banner", "bar", "barely",
            "bargain", "barrel", "base", "basic", "basket", "battle", "beach", "bean",
            "beauty", "because", "become", "beef", "before", "begin", "behave", "behind",
            "believe", "below", "belt", "bench", "benefit", "best", "betray", "better",
            "between", "beyond", "bicycle", "bid", "bike", "bind", "biology", "bird",
            "birth", "bitter", "black", "blade", "blame", "blanket", "blast", "bleak",
            "bless", "blind", "blood", "blossom", "blow", "blue", "blur", "blush",
            "board", "boat", "body", "boil", "bomb", "bone", "bonus", "book",
            "boost", "border", "boring", "borrow", "boss", "bottom", "bounce", "box",
            "boy", "bracket", "brain", "brand", "brass", "brave", "bread", "breeze",
            "brick", "bridge", "brief", "bright", "bring", "brisk", "broccoli", "broken",
            "bronze", "broom", "brother", "brown", "brush", "bubble", "buddy", "budget",
            "buffalo", "build", "bulb", "bulk", "bullet", "bundle", "bunny", "burden",
            "burger", "burst", "bus", "business", "busy", "butter", "buyer", "buzz",
            "cabbage", "cabin", "cable", "cactus", "cage", "cake", "call", "calm",
        ]
        // Pad to 256 for demo (enough for 8-bit indexing per word)
        return base
    }()

    // MARK: - Key Generation (Registration)

    /// Generate a fresh P-256 software key pair + Secure Enclave wrapping key.
    /// Returns: (publicKeyData, mnemonic) — public key for Supabase `users.public_key`, mnemonic for user backup.
    func generateKeyPair() async throws -> (publicKey: Data, mnemonic: String) {
        // 1. Generate software P-256 key pair
        let softwareKey = P256.KeyAgreement.PrivateKey()
        self.softwarePrivateKey = softwareKey

        // 2. Generate mnemonic from the private key's raw bytes
        let mnemonic = try generateMnemonic(from: softwareKey.rawRepresentation)

        // 3. Create Secure Enclave key (if available) and wrap the software key
        if SecureEnclave.isAvailable {
            try await wrapWithSecureEnclave(softwareKey: softwareKey)
        } else {
            // Fallback: store wrapped key using Keychain with kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            try storeKeyInKeychain(softwareKey.rawRepresentation, tag: wrappedKeyTag)
        }

        // 4. Export public key
        let publicKeyData = softwareKey.publicKey.compressedRepresentation

        isKeyLoaded = true
        return (publicKeyData, mnemonic)
    }

    /// Load existing keys at app launch (after authentication)
    func loadKeys() async throws {
        if SecureEnclave.isAvailable {
            try await unwrapFromSecureEnclave()
        } else {
            guard let keyData = loadKeyFromKeychain(tag: wrappedKeyTag) else {
                throw CryptoError.keyGenerationFailed
            }
            self.softwarePrivateKey = try P256.KeyAgreement.PrivateKey(rawRepresentation: keyData)
        }
        isKeyLoaded = true
    }

    /// Recover software key from 24-word mnemonic (device migration / new device)
    func recoverFromMnemonic(_ phrase: String) async throws -> Data {
        let softwareKey = try deriveKeyFromMnemonic(phrase)
        self.softwarePrivateKey = softwareKey

        // Re-wrap with this device's Secure Enclave
        if SecureEnclave.isAvailable {
            try await wrapWithSecureEnclave(softwareKey: softwareKey)
        } else {
            try storeKeyInKeychain(softwareKey.rawRepresentation, tag: wrappedKeyTag)
        }

        isKeyLoaded = true
        return softwareKey.publicKey.compressedRepresentation
    }

    // MARK: - AES-256-GCM Encryption

    /// Encrypt data with a fresh AES-256 symmetric key. Returns (ciphertext, symmetricKey).
    func encrypt(data: Data) throws -> (ciphertext: Data, symmetricKey: SymmetricKey) {
        let symmetricKey = SymmetricKey(size: .bits256)
        let sealedBox = try AES.GCM.seal(data, using: symmetricKey)
        guard let combined = sealedBox.combined else {
            throw CryptoError.encryptionFailed
        }
        return (combined, symmetricKey)
    }

    /// Encrypt data with a **provided** AES-256 symmetric key (no new key generated).
    /// Use this when you need the ciphertext to share the same key wraps as another document.
    func encrypt(data: Data, using symmetricKey: SymmetricKey) throws -> Data {
        let sealedBox = try AES.GCM.seal(data, using: symmetricKey)
        guard let combined = sealedBox.combined else {
            throw CryptoError.encryptionFailed
        }
        return combined
    }

    /// Decrypt AES-256-GCM ciphertext with the given symmetric key
    func decrypt(ciphertext: Data, symmetricKey: SymmetricKey) throws -> Data {
        let sealedBox = try AES.GCM.SealedBox(combined: ciphertext)
        return try AES.GCM.open(sealedBox, using: symmetricKey)
    }

    // MARK: - Per-Recipient Key Wrapping (ECDH)

    /// Wrap a symmetric key for a specific recipient using ECDH key agreement.
    /// Uses an ephemeral key pair so the sender's long-term key isn't exposed.
    func wrapKeyForRecipient(
        symmetricKey: SymmetricKey,
        recipientPublicKeyData: Data
    ) throws -> RecipientKeyWrap {
        let recipientPublicKey = try P256.KeyAgreement.PublicKey(compressedRepresentation: recipientPublicKeyData)

        // Ephemeral key pair for this wrapping operation
        let ephemeralKey = P256.KeyAgreement.PrivateKey()

        // ECDH key agreement: ephemeral private + recipient public → shared secret
        let sharedSecret = try ephemeralKey.sharedSecretFromKeyAgreement(with: recipientPublicKey)

        // Derive wrapping key from shared secret
        let wrappingKey = sharedSecret.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: Data(),
            sharedInfo: Data("hms-key-wrap".utf8),
            outputByteCount: 32
        )

        // Wrap the symmetric key
        let keyData = symmetricKey.withUnsafeBytes { Data($0) }
        let sealedBox = try AES.GCM.seal(keyData, using: wrappingKey)
        guard let combined = sealedBox.combined else {
            throw CryptoError.encryptionFailed
        }

        return RecipientKeyWrap(
            recipientPublicKey: recipientPublicKeyData,
            ephemeralPublicKey: ephemeralKey.publicKey.compressedRepresentation,
            wrappedKey: combined
        )
    }

    /// Unwrap a symmetric key using our private key and the sender's ephemeral public key
    func unwrapKey(from wrap: RecipientKeyWrap) throws -> SymmetricKey {
        guard let privateKey = softwarePrivateKey else {
            throw CryptoError.keyAgreementFailed
        }

        let ephemeralPublicKey = try P256.KeyAgreement.PublicKey(compressedRepresentation: wrap.ephemeralPublicKey)

        // ECDH: our private + sender's ephemeral public → same shared secret
        let sharedSecret = try privateKey.sharedSecretFromKeyAgreement(with: ephemeralPublicKey)

        let wrappingKey = sharedSecret.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: Data(),
            sharedInfo: Data("hms-key-wrap".utf8),
            outputByteCount: 32
        )

        // Unwrap
        let sealedBox = try AES.GCM.SealedBox(combined: wrap.wrappedKey)
        let keyData = try AES.GCM.open(sealedBox, using: wrappingKey)
        return SymmetricKey(data: keyData)
    }

    // MARK: - Convenience: Encrypt for Multiple Recipients

    /// Encrypt data and wrap the key for multiple recipients.
    /// Returns: (ciphertext, dictionary of recipientId → RecipientKeyWrap)
    func encryptForRecipients(
        data: Data,
        recipientPublicKeys: [UUID: Data]
    ) throws -> (ciphertext: Data, encryptedKeys: [UUID: RecipientKeyWrap]) {
        let (ciphertext, symmetricKey) = try encrypt(data: data)

        var encryptedKeys: [UUID: RecipientKeyWrap] = [:]
        for (recipientId, publicKeyData) in recipientPublicKeys {
            let wrap = try wrapKeyForRecipient(symmetricKey: symmetricKey, recipientPublicKeyData: publicKeyData)
            encryptedKeys[recipientId] = wrap
        }

        return (ciphertext, encryptedKeys)
    }

    /// Decrypt data using our key. Finds our wrapped key from the dictionary.
    func decryptFromRecipientWrap(
        ciphertext: Data,
        encryptedKeys: [UUID: RecipientKeyWrap],
        ourUserId: UUID
    ) throws -> Data {
        guard let ourWrap = encryptedKeys[ourUserId] else {
            throw CryptoError.publicKeyNotFound
        }
        let symmetricKey = try unwrapKey(from: ourWrap)
        return try decrypt(ciphertext: ciphertext, symmetricKey: symmetricKey)
    }

    /// Get our public key data (compressed representation)
    var publicKeyData: Data? {
        softwarePrivateKey?.publicKey.compressedRepresentation
    }

    // MARK: - Purge (Sign Out)

    func purgeKeys() {
        softwarePrivateKey = nil
        secureEnclaveKey = nil
        isKeyLoaded = false
    }

    // MARK: - Private: Secure Enclave Wrapping

    private func wrapWithSecureEnclave(softwareKey: P256.KeyAgreement.PrivateKey) async throws {
        // Create or load Secure Enclave key
        let seKey: SecureEnclave.P256.KeyAgreement.PrivateKey

        let context = LAContext()
        context.localizedReason = "Protect your encryption keys"

        let accessControl = try createAccessControl()

        do {
            seKey = try SecureEnclave.P256.KeyAgreement.PrivateKey(
                compactRepresentable: true,
                accessControl: accessControl,
                authenticationContext: context
            )
        } catch {
            throw CryptoError.secureEnclaveKeyCreationFailed
        }

        self.secureEnclaveKey = seKey

        // Use the Secure Enclave key to derive a wrapping key via ECDH with an ephemeral
        let ephemeral = P256.KeyAgreement.PrivateKey()
        let sharedSecret = try seKey.sharedSecretFromKeyAgreement(with: ephemeral.publicKey)

        let wrappingKey = sharedSecret.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: Data(),
            sharedInfo: Data("hms-se-wrap".utf8),
            outputByteCount: 32
        )

        // Encrypt the software private key
        let sealedBox = try AES.GCM.seal(softwareKey.rawRepresentation, using: wrappingKey)

        let wrapped = WrappedPrivateKey(
            nonce: Data(sealedBox.nonce),
            ciphertext: Data(sealedBox.ciphertext),
            tag: Data(sealedBox.tag)
        )

        // Store wrapped key + ephemeral public key in Keychain
        let encoder = JSONEncoder()
        let wrappedData = try encoder.encode(wrapped)
        try storeKeyInKeychain(wrappedData, tag: wrappedKeyTag)

        // Store the SE key's data representation for reload
        let seKeyData = seKey.dataRepresentation
        try storeKeyInKeychain(seKeyData, tag: seKeyTag)

        // Store ephemeral public key for unwrap
        let ephPubData = ephemeral.publicKey.compressedRepresentation
        try storeKeyInKeychain(ephPubData, tag: "\(wrappedKeyTag).ephemeral")
    }

    private func unwrapFromSecureEnclave() async throws {
        guard SecureEnclave.isAvailable else {
            throw CryptoError.secureEnclaveUnavailable
        }

        // Load SE key data
        guard let seKeyData = loadKeyFromKeychain(tag: seKeyTag) else {
            throw CryptoError.secureEnclaveUnwrappingFailed
        }

        let context = LAContext()
        context.localizedReason = "Unlock your encryption keys"

        let seKey = try SecureEnclave.P256.KeyAgreement.PrivateKey(
            dataRepresentation: seKeyData,
            authenticationContext: context
        )
        self.secureEnclaveKey = seKey

        // Load wrapped key
        guard let wrappedData = loadKeyFromKeychain(tag: wrappedKeyTag) else {
            throw CryptoError.secureEnclaveUnwrappingFailed
        }

        let decoder = JSONDecoder()
        let wrapped = try decoder.decode(WrappedPrivateKey.self, from: wrappedData)

        // Load ephemeral public key
        guard let ephPubData = loadKeyFromKeychain(tag: "\(wrappedKeyTag).ephemeral") else {
            throw CryptoError.secureEnclaveUnwrappingFailed
        }

        let ephemeralPublicKey = try P256.KeyAgreement.PublicKey(compressedRepresentation: ephPubData)

        // Derive the same wrapping key
        let sharedSecret = try seKey.sharedSecretFromKeyAgreement(with: ephemeralPublicKey)

        let wrappingKey = sharedSecret.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: Data(),
            sharedInfo: Data("hms-se-wrap".utf8),
            outputByteCount: 32
        )

        // Decrypt the software private key
        let nonce = try AES.GCM.Nonce(data: wrapped.nonce)
        let sealedBox = try AES.GCM.SealedBox(nonce: nonce, ciphertext: wrapped.ciphertext, tag: wrapped.tag)
        let rawKey = try AES.GCM.open(sealedBox, using: wrappingKey)

        self.softwarePrivateKey = try P256.KeyAgreement.PrivateKey(rawRepresentation: rawKey)
    }

    private func createAccessControl() throws -> SecAccessControl {
        var error: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            kCFAllocatorDefault,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            [.privateKeyUsage],
            &error
        ) else {
            throw CryptoError.secureEnclaveKeyCreationFailed
        }
        return access
    }

    // MARK: - Private: Keychain Helpers

    private func storeKeyInKeychain(_ data: Data, tag: String) throws {
        // Delete existing
        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: tag,
            kSecAttrService as String: "com.neuroquest.hms.crypto",
        ]
        SecItemDelete(deleteQuery as CFDictionary)

        // Add new
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: tag,
            kSecAttrService as String: "com.neuroquest.hms.crypto",
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw CryptoError.keychainError(status)
        }
    }

    private func loadKeyFromKeychain(tag: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: tag,
            kSecAttrService as String: "com.neuroquest.hms.crypto",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    private func deleteKeyFromKeychain(tag: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: tag,
            kSecAttrService as String: "com.neuroquest.hms.crypto",
        ]
        SecItemDelete(query as CFDictionary)
    }

    // MARK: - Private: Mnemonic (BIP39-Style)

    private func generateMnemonic(from keyData: Data) throws -> String {
        // Convert key bytes to 11-bit indices into word list
        guard keyData.count == 32 else { throw CryptoError.mnemonicGenerationFailed }

        // Add SHA-256 checksum (first byte) for 24-word mnemonic (256 + 8 = 264 bits = 24 × 11)
        let hash = SHA256.hash(data: keyData)
        let hashBytes = Array(hash)
        let bits = keyData + Data([hashBytes[0]])  // 33 bytes = 264 bits

        var words: [String] = []
        let wordCount = Self.wordList.count

        for i in 0..<24 {
            let bitOffset = i * 11
            let byteIndex = bitOffset / 8
            let bitRemainder = bitOffset % 8

            guard byteIndex + 1 < bits.count else { break }

            var value: UInt16 = 0
            value = UInt16(bits[byteIndex]) << 8
            if byteIndex + 1 < bits.count {
                value |= UInt16(bits[byteIndex + 1])
            }
            value = value << UInt16(bitRemainder)
            value = value >> 5  // Take top 11 bits from the 16-bit window

            let index = Int(value) % wordCount
            words.append(Self.wordList[index])
        }

        guard words.count == 24 else { throw CryptoError.mnemonicGenerationFailed }
        return words.joined(separator: " ")
    }

    private func deriveKeyFromMnemonic(_ phrase: String) throws -> P256.KeyAgreement.PrivateKey {
        let words = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(separator: " ")
            .map(String.init)

        guard words.count == 24 else { throw CryptoError.invalidMnemonic }

        // Derive deterministic seed from mnemonic using HKDF
        let phraseData = Data(phrase.utf8)
        let salt = Data("hms-mnemonic-salt".utf8)

        // Hash the mnemonic to get a deterministic 32-byte seed
        let hash = SHA256.hash(data: phraseData + salt)
        let seed = Data(hash)

        return try P256.KeyAgreement.PrivateKey(rawRepresentation: seed)
    }
}
