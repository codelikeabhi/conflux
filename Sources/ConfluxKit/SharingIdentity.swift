import CryptoKit
import Foundation
import Security

public struct SharingIdentity {
    let identity: SecIdentity
    public let fingerprint: String

    public static func normalize(_ value: String) -> String? {
        let raw = value.filter { !$0.isWhitespace && $0 != ":" }
        guard raw.count == 64, raw.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        return raw.uppercased()
    }

    static func digest(_ cert: SecCertificate) -> String {
        SHA256.hash(data: SecCertificateCopyData(cert) as Data).map { String(format: "%02X", $0) }.joined()
    }

    public static func load() throws -> Self {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true)
        return try load(in: support.appendingPathComponent("Conflux/Sharing"))
    }

    static func load(in directory: URL) throws -> Self {
        let fm = FileManager.default
        let permissions: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: permissions)
        let file = directory.appendingPathComponent("identity.pem")
        let invalid = MonitorError("Cannot load the Mac sharing identity.")
        if !fm.fileExists(atPath: file.path) {
            // Use the system certificate generator only on initial setup. The
            // temporary private key never leaves the owner's private directory.
            let work = directory.appendingPathComponent(UUID().uuidString)
            try fm.createDirectory(at: work, withIntermediateDirectories: false, attributes: permissions)
            defer { try? fm.removeItem(at: work) }
            let key = work.appendingPathComponent("key")
            let certificate = work.appendingPathComponent("certificate")
            func generate(_ arguments: [String]) throws {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
                process.arguments = arguments
                process.standardInput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                try process.run()
                process.waitUntilExit()
                guard process.terminationStatus == 0 else { throw invalid }
            }
            try generate(["genrsa", "-out", key.path, "2048"])
            try generate([
                "req", "-new", "-x509", "-sha256", "-days", "730",
                "-subj", "/CN=Conflux", "-key", key.path, "-out", certificate.path,
            ])
            let combined = try Data(contentsOf: key) + Data(contentsOf: certificate)
            try combined.write(to: file, options: .withoutOverwriting)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
        let pem = try String(contentsOf: file, encoding: .utf8)
        func decode(_ type: String) throws -> CFData {
            guard let start = pem.range(of: "-----BEGIN \(type)-----"),
                let end = pem.range(of: "-----END \(type)-----"), start.upperBound <= end.lowerBound,
                let data = Data(
                    base64Encoded: String(pem[start.upperBound..<end.lowerBound]),
                    options: .ignoreUnknownCharacters)
            else { throw invalid }
            return data as CFData
        }
        let attributes =
            [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPrivate] as CFDictionary
        guard let cert = SecCertificateCreateWithData(nil, try decode("CERTIFICATE")),
            let key = SecKeyCreateWithData(try decode("RSA PRIVATE KEY"), attributes, nil),
            let id = SecIdentityCreate(nil, cert, key)
        else { throw invalid }
        return Self(identity: id, fingerprint: digest(cert))
    }
}
