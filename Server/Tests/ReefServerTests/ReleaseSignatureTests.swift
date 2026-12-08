#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation
import Testing
@testable import ReefServerLib

/// Signatures of release files: only an unchanged file with the signature of the project's key is accepted.
struct ReleaseSignatureTests {
    /// A key made for the test (never the project's key) and its public part as written into the source.
    let key = Curve25519.Signing.PrivateKey()
    var publicKey: String { key.publicKey.rawRepresentation.base64EncodedString() }
    let archive = Data((0..<5000).map { UInt8($0 % 251) })

    func signature(_ data: Data) throws -> String { try key.signature(for: data).base64EncodedString() }

    @Test func validSignatureIsAccepted() throws {
        #expect(ReleaseSignature.isValid(archive, signature: try signature(archive), publicKey: publicKey))
        // as read from a .sig file with a line break at the end
        #expect(ReleaseSignature.isValid(archive, signature: try signature(archive) + "\n", publicKey: publicKey))
    }

    @Test func changedFileIsRefused() throws {
        let sig = try signature(archive)
        var changed = archive
        changed[100] ^= 1
        #expect(!ReleaseSignature.isValid(changed, signature: sig, publicKey: publicKey))
        #expect(!ReleaseSignature.isValid(archive + Data([0]), signature: sig, publicKey: publicKey))
    }

    @Test func otherKeyOrBrokenSignatureIsRefused() throws {
        let other = Curve25519.Signing.PrivateKey()
        let foreign = try other.signature(for: archive).base64EncodedString()
        #expect(!ReleaseSignature.isValid(archive, signature: foreign, publicKey: publicKey))
        #expect(!ReleaseSignature.isValid(archive, signature: "", publicKey: publicKey))
        #expect(!ReleaseSignature.isValid(archive, signature: "not base64 !", publicKey: publicKey))
        #expect(!ReleaseSignature.isValid(archive, signature: Data(count: 64).base64EncodedString(), publicKey: publicKey))
        #expect(!ReleaseSignature.isValid(archive, signature: try signature(archive), publicKey: "broken"))
    }

    /// The release workflow signs with openssl (`pkeyutl -sign -rawin`): a signature made that way, with an invented key,
    /// must be accepted, so the server and the workflow agree on the format.
    @Test func opensslSignatureIsAccepted() {
        // openssl genpkey -algorithm ed25519; text "ReefVista test archive\n" signed with openssl pkeyutl -sign -rawin
        let data = Data("ReefVista test archive\n".utf8)
        #expect(ReleaseSignature.isValid(data, signature: Self.opensslSignature, publicKey: Self.opensslPublicKey))
        #expect(!ReleaseSignature.isValid(Data("ReefVista test archive!\n".utf8), signature: Self.opensslSignature,
                                          publicKey: Self.opensslPublicKey))
    }
    static let opensslPublicKey = "x8y77JRvx/CQAmqs6WM7J+2q5WXuwz9NDJCDrj6KrEI="
    static let opensslSignature = "Sg4+xfP5XwUywulCXrURGpLPHXHAlQvs6QDuL8kA5e1jh73ANXaS5nuuak+4IifsH6olREYMaXqoB+1cER5kCA=="

    /// The project's key is a valid Ed25519 public key.
    @Test func projectKeyIsAKey() throws {
        let raw = try #require(Data(base64Encoded: ReleaseSignature.publicKey))
        #expect(throws: Never.self) { try Curve25519.Signing.PublicKey(rawRepresentation: raw) }
    }

    @Test func verifyReadsTheSigFileNextToTheFile() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "reefvista-signature-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "reefvista-server-2099.1.0-linux-amd64.tar.gz")
        try archive.write(to: file)
        try (try signature(archive) + "\n").write(to: folder.appending(path: file.lastPathComponent + ".sig"), atomically: true, encoding: .utf8)
        let valid = try ReleaseSignature.verify(file: file.path, publicKey: publicKey)
        #expect(valid)
    }
}
