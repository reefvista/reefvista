#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation
import Hummingbird
import HummingbirdTesting
import ReefCore
import Testing
@testable import ReefServerLib

/// Update button: offered only for install.sh installations, nothing is unpacked without a fitting signature, the program in the
/// archive must be the announced version, and the next start reports whether the update worked.
@Suite("Self update")
struct SelfUpdateTests {
    let release = UpdateRelease(version: "2099.1.0", stage: "beta.2", label: "2099.1.0 Beta 2",
                                url: "https://github.com/reefvista/reefvista/releases/tag/v2099.1.0-beta.2", published: nil)

    func temporary(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appending(path: "reefvista-\(name)-\(UUID().uuidString)")
    }

    @Test func onlyInstallationsByInstallScriptUpdateThemselves() {
        let marked = UpdateConfig.detect(ingressProxy: "", environment: ["REEFVISTA_INSTALLED_BY": "install.sh"], fileExists: { _ in false })
        let unmarked = UpdateConfig.detect(ingressProxy: "", environment: [:], fileExists: { _ in false })
        let docker = UpdateConfig.detect(ingressProxy: "", environment: ["REEFVISTA_INSTALLED_BY": "install.sh"],
                                         fileExists: { $0 == "/.dockerenv" })
        let addon = UpdateConfig.detect(ingressProxy: "172.30.32.2", environment: ["REEFVISTA_INSTALLED_BY": "install.sh"],
                                        fileExists: { _ in false })
        #expect(marked.selfUpdate)
        #expect(!unmarked.selfUpdate && !docker.selfUpdate && !addon.selfUpdate)
    }

    @Test func archiveOfTheRelease() {
        #expect(SelfUpdate.tag(release) == "v2099.1.0-beta.2")
        #expect(SelfUpdate.archiveName(release, installation: "macos", machine: "arm64") == "reefvista-server-2099.1.0-beta.2-macos.tar.gz")
        #expect(SelfUpdate.archiveName(release, installation: "linux", machine: "x86_64")
                == "reefvista-server-2099.1.0-beta.2-linux-x86_64.tar.gz")
        #expect(SelfUpdate.archiveName(release, installation: "linux", machine: "aarch64")
                == "reefvista-server-2099.1.0-beta.2-linux-aarch64.tar.gz")
        #expect(SelfUpdate.archiveName(release, installation: "linux", machine: "riscv64") == nil)
        #expect(SelfUpdate.archiveName(release, installation: "docker", machine: "x86_64") == nil)
        let final = UpdateRelease(version: "2099.1.0", stage: nil, label: "2099.1.0", url: "", published: nil)
        #expect(SelfUpdate.archiveName(final, installation: "macos", machine: "arm64") == "reefvista-server-2099.1.0-macos.tar.gz")
    }

    /// An archive as package-server.sh makes it, with a stand-in program that reports `version`.
    func archive(programVersion: String, installation: String) throws -> (Data, URL) {
        let name = try #require(SelfUpdate.archiveName(release, installation: installation, machine: SelfUpdate.machine)
                                .map { String($0.dropLast(".tar.gz".count)) })
        let stage = temporary("stage")
        let folder = stage.appending(path: name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: stage) }
        try "#!/bin/bash\necho installed\n".write(to: folder.appending(path: "install.sh"), atomically: true, encoding: .utf8)
        try "#!/bin/bash\necho \"reefserver \(programVersion) (API 9)\"\n".write(to: folder.appending(path: "reefserver"),
                                                                                  atomically: true, encoding: .utf8)
        for f in ["install.sh", "reefserver"] {
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.appending(path: f).path)
        }
        let file = temporary("archive").appendingPathExtension("tar.gz")
        #expect(SelfUpdate.run("/usr/bin/tar", ["-czf", file.path, "-C", stage.path, name]) != nil)
        defer { try? FileManager.default.removeItem(at: file) }
        return (try Data(contentsOf: file), folder)
    }

    var installation: String {
        #if os(macOS)
        "macos"
        #else
        "linux"
        #endif
    }

    @Test func signedArchiveWithTheAnnouncedVersionIsPrepared() async throws {
        let key = Curve25519.Signing.PrivateKey()
        let (data, _) = try archive(programVersion: release.label, installation: installation)
        let signature = try key.signature(for: data).base64EncodedString()
        let work = temporary("update")
        defer { try? FileManager.default.removeItem(at: work) }
        var asked: [String] = []
        let script = try await SelfUpdate.prepare(release, installation: installation, folder: work,
                                                  publicKey: key.publicKey.rawRepresentation.base64EncodedString()) { url, _ in
            asked.append(url.absoluteString)
            return url.pathExtension == "sig" ? Data(signature.utf8) : data
        }
        #expect(script.lastPathComponent == "install.sh")
        #expect(FileManager.default.isExecutableFile(atPath: script.path))
        // only the project's release page is asked
        #expect(asked.count == 2 && asked.allSatisfy { $0.hasPrefix("https://github.com/reefvista/reefvista/releases/download/v2099.1.0-beta.2/") })
    }

    @Test func wrongSignatureIsNotUnpacked() async throws {
        let key = Curve25519.Signing.PrivateKey(), other = Curve25519.Signing.PrivateKey()
        let (data, _) = try archive(programVersion: release.label, installation: installation)
        let signature = try other.signature(for: data).base64EncodedString()
        let work = temporary("update")
        defer { try? FileManager.default.removeItem(at: work) }
        await #expect(throws: HTTPError.self) {
            _ = try await SelfUpdate.prepare(release, installation: installation, folder: work,
                                             publicKey: key.publicKey.rawRepresentation.base64EncodedString()) { url, _ in
                url.pathExtension == "sig" ? Data(signature.utf8) : data
            }
        }
        #expect(!FileManager.default.fileExists(atPath: work.path))
    }

    @Test func otherVersionInTheArchiveIsRefused() async throws {
        let key = Curve25519.Signing.PrivateKey()
        let (data, _) = try archive(programVersion: "2099.1.0 Beta 1", installation: installation)
        let signature = try key.signature(for: data).base64EncodedString()
        let work = temporary("update")
        defer { try? FileManager.default.removeItem(at: work) }
        await #expect(throws: HTTPError.self) {
            _ = try await SelfUpdate.prepare(release, installation: installation, folder: work,
                                             publicKey: key.publicKey.rawRepresentation.base64EncodedString()) { url, _ in
                url.pathExtension == "sig" ? Data(signature.utf8) : data
            }
        }
    }

    @Test func buttonOnlyWhereTheServerCanInstall() async throws {
        let store = try Store(pathname: temporary("store").appendingPathExtension("sqlite").path)
        let list = Data(UpdateCheckTests.releases.utf8)
        let plain = UpdateConfig(supported: true, installation: "linux") { list }
        var marked = UpdateConfig(supported: true, installation: "linux", selfUpdate: true) { list }
        marked.folder = temporary("data").path
        try await store.setUpdateCheck(enabled: true, includeBetas: nil)
        try await store.checkForUpdate(plain)
        #expect(try await store.updateState(plain).newer)
        #expect(try await !store.updateState(plain).canInstall)
        #expect(try await store.updateState(marked).canInstall)
        // the route refuses where the server cannot install
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin, updates: plain))
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/update/install", method: .post) { r in #expect(r.status == .conflict) }
        }
        // nothing newer found: no button either
        try await store.setUpdateCheck(enabled: false, includeBetas: nil)
        #expect(try await !store.updateState(marked).canInstall)
    }

    @Test func nextStartReportsTheResult() async throws {
        let store = try Store(pathname: temporary("store").appendingPathExtension("sqlite").path)
        let now = Date().timeIntervalSince1970
        // the server runs the target version: installed
        try await store.saveUpdateInstall(UpdateInstall(label: AppVersion.label, version: AppVersion.version, stage: AppVersion.stage,
                                                        state: "running", startedAt: now, log: "/tmp/update.log"))
        try await store.settleUpdateInstall()
        #expect(try await store.updateInstall()?.state == "installed")
        // the previous version came back: failed
        try await store.saveUpdateInstall(UpdateInstall(label: "2099.1.0 Beta 2", version: "2099.1.0", stage: "beta.2",
                                                        state: "running", startedAt: now, log: "/tmp/update.log"))
        try await store.settleUpdateInstall()
        let failed = try await store.updateInstall()
        #expect(failed?.state == "failed" && failed?.finishedAt != nil)
        // a run that never restarted the server counts as failed after a while
        try await store.saveUpdateInstall(UpdateInstall(label: "2099.1.0 Beta 2", version: "2099.1.0", stage: "beta.2",
                                                        state: "running", startedAt: now - 3_600, log: nil))
        #expect(try await store.updateInstall()?.state == "failed")
        // a finished update is no longer shown after a week
        try await store.saveUpdateInstall(UpdateInstall(label: "2099.1.0 Beta 2", version: "2099.1.0", stage: "beta.2", state: "failed",
                                                        startedAt: now - 9 * 86_400, finishedAt: now - 8 * 86_400, log: nil))
        #expect(try await store.updateInstall() == nil)
    }
}
