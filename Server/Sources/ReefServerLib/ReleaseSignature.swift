#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

// Signed releases (since 2026-12-09): the release workflow signs every file of a release with the project's Ed25519 key
// (secret REEFVISTA_SIGNING_KEY, created with .github/make-signing-key.sh) and publishes the signature next to it as
// `<file>.sig` (Base64 text of the 64-byte signature, made with `openssl pkeyutl -sign -rawin`). A server only installs an
// archive whose signature fits the public key built into it; `reefserver verify` checks a downloaded archive by hand.
// The checksums (.sha256) alone prove nothing: whoever could change an archive on the release page could change them too.

public enum ReleaseSignature {
    /// Public key of the project (Base64 of the 32-byte Ed25519 key); the private key exists only as the repository secret.
    public static let publicKey = "3DReGA9WwzcAxHG9hTQVGx5Z3cJgGmiIWVnU1ppbTgQ="

    /// Extension of the signature file next to an archive.
    public static let fileExtension = "sig"

    /// `true` when `signature` (the text of a .sig file) is a valid signature of `data` by `publicKey`.
    public static func isValid(_ data: Data, signature: String, publicKey: String = publicKey) -> Bool {
        guard let keyData = Data(base64Encoded: publicKey.trimmingCharacters(in: .whitespacesAndNewlines)),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
              let signatureData = Data(base64Encoded: signature.trimmingCharacters(in: .whitespacesAndNewlines)),
              signatureData.count == 64 else { return false }
        return key.isValidSignature(signatureData, for: data)
    }

    /// Checks a file against its signature file (default: the same path with `.sig`).
    public static func verify(file: String, signatureFile: String? = nil, publicKey: String = publicKey) throws -> Bool {
        let data = try Data(contentsOf: URL(filePath: file))
        let signature = try String(contentsOf: URL(filePath: signatureFile ?? "\(file).\(fileExtension)"), encoding: .utf8)
        return isValid(data, signature: signature, publicKey: publicKey)
    }
}
