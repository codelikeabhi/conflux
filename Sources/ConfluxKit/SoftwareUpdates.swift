import CryptoKit
import Foundation

/// A version is always the complete, three-component numeric release tag.
/// GitHub's prerelease flag determines the channel independently of the tag.
struct ReleaseVersion: Comparable, Sendable {
    let numbers: [Int]
    init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ (1...6).contains($0.count) }) else { return nil }
        let numbers = parts.compactMap { Int($0) }
        guard numbers.allSatisfy({ $0 >= 0 }), numbers.map(String.init).joined(separator: ".") == text
        else { return nil }
        self.numbers = numbers
    }
    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.numbers.lexicographicallyPrecedes(rhs.numbers)
    }
}

public struct SoftwareUpdate: Sendable, Equatable {
    public let version: String
    public let name: String
    let size: Int
    let digest: String
    static let repo = "https://github.com/codelikeabhi/conflux"
    private static let api =
        "https://api.github.com/repos/codelikeabhi/conflux/releases?per_page=100&page="
    var downloadURL: URL { URL(string: Self.repo + "/releases/download/v" + version + "/" + name)! }
    public var notesURL: URL { URL(string: Self.repo + "/releases/tag/v" + version)! }
    private struct Release: Decodable {
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]
    }
    private struct Asset: Decodable {
        let name: String
        let state: String
        let size: Int
        let digest: String?
        let browser_download_url: String
    }

    static func select(_ data: Data, after: String, previews: Bool) throws -> Self? {
        try select(JSONDecoder().decode([Release].self, from: data), after: after, previews: previews)
    }

    private static func select(_ releases: [Release], after: String, previews: Bool) throws -> Self? {
        guard let current = ReleaseVersion(after) else { throw MonitorError("Unknown app version.") }
        var latest: (ReleaseVersion, Release)?
        for r in releases where !r.draft && (previews || !r.prerelease) && r.tag_name.first == "v" {
            guard let v = ReleaseVersion(String(r.tag_name.dropFirst())), v > (latest?.0 ?? current)
            else { continue }
            latest = (v, r)
        }
        guard let (_, release) = latest else { return nil }
        let version = String(release.tag_name.dropFirst())
        let name = "Conflux-" + version + "-macOS-arm64.zip"
        let matches = release.assets.filter { $0.name == name }
        guard matches.count == 1, let asset = matches.first, asset.state == "uploaded",
            (1...64 * 1024 * 1024).contains(asset.size), let digest = asset.digest,
            digest.hasPrefix("sha256:"), digest.utf8.count == 71,
            digest.dropFirst(7).allSatisfy({ $0.isASCII && $0.isHexDigit }),
            asset.browser_download_url == repo + "/releases/download/" + release.tag_name + "/" + name
        else { throw MonitorError("No verifiable Mac download for this release.") }
        return Self(
            version: version, name: name, size: asset.size,
            digest: String(digest.dropFirst(7)).lowercased())
    }

    public static func check(after: String, previews: Bool) async throws -> Self? {
        try await check(after: after, previews: previews) { page in
            try await fetch(URL(string: api + String(page))!, limit: 8 << 20)
        }
    }

    static func check(after: String, previews: Bool, page: (Int) async throws -> Data) async throws
        -> Self?
    {
        var releases = [Release]()
        for index in 1...5 {
            let records = try JSONDecoder().decode([Release].self, from: await page(index))
            guard records.count <= 100 else { break }
            releases.append(contentsOf: records)
            if records.count < 100 { return try select(releases, after: after, previews: previews) }
        }
        throw MonitorError("Release list too large to verify.")
    }

    static func trusted(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", url.user == nil, url.password == nil,
            url.port == nil || url.port == 443, let host = url.host?.lowercased()
        else { return false }
        return [
            "api.github.com", "github.com", "objects.githubusercontent.com",
            "release-assets.githubusercontent.com",
        ].contains(host)
    }

    private final class Redirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(SoftwareUpdate.trusted(request.url) ? request : nil)
        }
    }

    private static func fetch(_ url: URL, limit: Int) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForResource = 180
        let session = URLSession(configuration: config, delegate: Redirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("Conflux-Update", forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, trusted(http.url),
            response.expectedContentLength <= limit
        else { throw MonitorError("Unexpected GitHub response.") }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw MonitorError("Update exceeds the download limit.") }
            data.append(byte)
        }
        try Task.checkCancellation()
        return data
    }

    func matches(_ data: Data) -> Bool {
        data.count == size
            && SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == digest
    }

    func save(_ data: Data, in folder: URL) throws -> URL {
        guard matches(data) else { throw MonitorError("Checksum mismatch. Download discarded.") }
        let sink = try TransferDestination(folder: folder, item: .init(name: name, size: size))
        try sink.write(data)
        try sink.commit()
        return sink.destination
    }

    public func download() async throws -> URL {
        let folder = try FileManager.default.url(
            for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil,
            create: true
        ).appendingPathComponent("Conflux/Updates", isDirectory: true)
        return try await download(in: folder)
    }

    func download(in folder: URL) async throws -> URL {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        let existing = folder.appendingPathComponent(name)
        if let values = try? existing.resourceValues(forKeys: [
            .isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey,
        ]),
            values.isRegularFile == true, values.isSymbolicLink == false, values.fileSize == size,
            matches(try Data(contentsOf: existing))
        {
            return existing
        }
        let data = try await Self.fetch(downloadURL, limit: size)
        try Task.checkCancellation()
        return try save(data, in: folder)
    }
}
