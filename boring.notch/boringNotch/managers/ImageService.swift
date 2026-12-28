//
//  ImageService.swift
//  boringNotch
//
//  Created by Alexander on 2025-09-13.
//

import Foundation
import Defaults

public protocol ImageServiceProtocol {
    func fetchImageData(from url: URL) async throws -> Data
}

public final class ImageService: ImageServiceProtocol {
    public static let shared = ImageService()

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        let cache = URLCache(memoryCapacity: 50 * 1024 * 1024, // 50MB
                             diskCapacity: 100 * 1024 * 1024, // 100MB
                             diskPath: "artwork_cache")
        config.urlCache = cache
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.httpShouldSetCookies = false
        self.session = URLSession(configuration: config)

        performLegacyCacheCleanupIfNeeded()
    }

    private func performLegacyCacheCleanupIfNeeded() {

        if !Defaults[.didClearLegacyURLCacheV1] {
            URLCache.shared.removeAllCachedResponses()
            Defaults[.didClearLegacyURLCacheV1] = true
        }
    }

    public func fetchImageData(from url: URL) async throws -> Data {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw URLError(.unsupportedURL)
        }
        let (data, _) = try await session.data(from: url)
        return data
    }

    /// The picture of a YouTube video. Browsers tell macOS its title and channel, but often not its picture or address.
    func fetchVideoCover(title: String, channel: String) async throws -> Data? {
        var request = URLRequest(url: URL(string: "https://www.youtube.com/youtubei/v1/search?prettyPrint=false")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // In the user's language, as YouTube translates some titles. It refuses some regions, such as en-TH
        let language = Locale(identifier: Locale.preferredLanguages.first ?? "en").language.languageCode?.identifier ?? "en"
        let client = ["clientName": "WEB", "clientVersion": "2.20250101.00.00", "hl": language]
        request.httpBody = try JSONSerialization.data(
            withJSONObject: ["context": ["client": client], "query": "\(title) \(channel)"])
        let page = try YouTubeMusicPage(await session.data(for: request).0)
        if let url = page.videoCover(title: title, channel: channel) { return try await fetchImageData(from: url) }
        for short in page.shorts(title: title).prefix(3) {
            let about = URL(string: "https://www.youtube.com/oembed?format=json&url=https://www.youtube.com/shorts/\(short.id)")
            guard let about, let owner = try? YouTubeMusicPage(await fetchImageData(from: about))["author_name"].string,
                  owner.trimmingCharacters(in: .whitespaces) == channel.trimmingCharacters(in: .whitespaces) else { continue }
            return try await fetchImageData(from: short.cover)
        }
        return nil
    }
}
