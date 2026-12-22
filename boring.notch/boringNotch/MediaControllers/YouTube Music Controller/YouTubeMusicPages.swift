//
//  YouTubeMusicPages.swift
//  boringNotch
//
//  Reads YouTube Music's own pages: home, search and artists.
//  `/browse` and `/watch` exist only in the player build from github.com/Micosz/pear-desktop.
//

import Foundation

/// A card on the "listen again" shelf: a song, album, playlist or artist.
struct YouTubeMusicPick: Identifiable, Equatable, Sendable {
    let id: Int
    let title: String
    let subtitle: String
    let artworkURL: URL?
    let videoID: String?
    let playlistID: String?
    let params: String?
    let artistID: String?
}

struct YouTubeMusicArtist: Equatable, Sendable {
    let id: String
    let name: String
    var artworkURL: URL?
}

struct YouTubeMusicSearchResult: Equatable, Sendable {
    var artist: YouTubeMusicArtist?
    var songs: [YouTubeMusicSong] = []
}

/// Pages are deeply nested and change often, so parts are looked up by name instead of by their full path.
struct YouTubeMusicPage {
    private let value: Any?

    init(_ data: Data) throws { value = try JSONSerialization.jsonObject(with: data) }
    private init(value: Any?) { self.value = value }

    subscript(key: String) -> YouTubeMusicPage { .init(value: (value as? [String: Any])?[key]) }
    var string: String? { value as? String }
    var array: [YouTubeMusicPage] { (value as? [Any] ?? []).map { .init(value: $0) } }
    var text: String { self["runs"].array.compactMap { $0["text"].string }.joined() }
    var exists: Bool { value != nil }

    /// Every value stored under `key` at any depth, in page order.
    func all(_ key: String) -> [YouTubeMusicPage] {
        if let object = value as? [String: Any] {
            if let found = object[key] { return [.init(value: found)] }
            return object.values.flatMap { YouTubeMusicPage(value: $0).all(key) }
        }
        return array.flatMap { $0.all(key) }
    }

    func first(_ key: String) -> YouTubeMusicPage { all(key).first ?? .init(value: nil) }

    private var artworkURL: URL? {
        let covers = first("thumbnails").array
        let cover = covers.first { ($0["width"].value as? Int ?? 0) >= 140 } ?? covers.last
        return cover?["url"].string.flatMap(URL.init(string:))
    }

    private var artistID: String? {
        all("browseId").lazy.compactMap(\.string).first { $0.hasPrefix("UC") }
    }

    // MARK: Pages

    /// Song rows of a search or artist page.
    var songs: [YouTubeMusicSong] {
        all("musicResponsiveListItemRenderer").enumerated().compactMap { index, row in
            let columns = row["flexColumns"].array.map { $0.first("text") }
            guard let videoID = row["playlistItemData"]["videoId"].string, columns.count > 1 else { return nil }
            // Search packs "artist • album • 3:27" in one column; artist pages keep the length on its own
            let details = columns[1].text.components(separatedBy: " • ")
            let fixed = row["fixedColumns"].array.first?.first("text").text
            return YouTubeMusicSong(
                id: index,
                videoID: videoID,
                playlistID: columns[0].first("watchEndpoint")["playlistId"].string,
                title: columns[0].text,
                artist: details[0],
                artistID: columns[1].artistID,
                length: fixed ?? details.last { $0.wholeMatch(of: #/[\d:]+:\d\d/#) != nil } ?? "",
                plays: columns.count > 2 ? columns[2].text : nil,
                artworkURL: row["thumbnail"].artworkURL
            )
        }
    }

    /// The artist shown as the top result, if the search matched one.
    var topArtist: YouTubeMusicArtist? {
        let card = first("musicCardShelfRenderer")
        guard let id = card["title"].artistID else { return nil }
        return YouTubeMusicArtist(id: id, name: card["title"].text, artworkURL: card["thumbnail"].artworkURL)
    }

    /// Home's first shelf that carries the account's own name above it is "listen again".
    var listenAgain: [YouTubeMusicPick] {
        let shelves = all("musicCarouselShelfRenderer")
        let shelf = shelves.first { $0["header"].first("strapline").exists } ?? shelves.first
        return (shelf?.all("musicTwoRowItemRenderer") ?? []).enumerated().compactMap { index, card in
            let play = card["thumbnailOverlay"].first("playNavigationEndpoint")
            let target = play["watchEndpoint"].exists ? play["watchEndpoint"] : play["watchPlaylistEndpoint"]
            let artistID = target.exists ? nil : card["navigationEndpoint"].artistID
            guard target.exists || artistID != nil else { return nil }
            return YouTubeMusicPick(
                id: index,
                title: card["title"].text,
                subtitle: card["subtitle"].text,
                artworkURL: card["thumbnailRenderer"].artworkURL,
                videoID: target["videoId"].string,
                playlistID: target["playlistId"].string,
                params: target["params"].string,
                artistID: artistID
            )
        }
    }

    /// An artist page's popular songs, and where their full list is.
    var popular: (songs: [YouTubeMusicSong], more: (browseID: String, params: String?)?) {
        let shelf = first("musicShelfRenderer")
        let more = shelf["bottomEndpoint"]["browseEndpoint"]
        return (shelf.songs, more["browseId"].string.map { ($0, more["params"].string) })
    }
}

extension YouTubeMusicHTTPClient {
    private func page(_ endpoint: String, _ body: [String: String], token: String) async throws -> YouTubeMusicPage {
        try YouTubeMusicPage(await sendCommand(endpoint: endpoint, body: body, token: token))
    }

    func listenAgain(token: String) async throws -> [YouTubeMusicPick] {
        try await page("/browse", ["browseId": "FEmusic_home"], token: token).listenAgain
    }

    func search(_ query: String, token: String) async throws -> YouTubeMusicSearchResult {
        // The filter is YouTube Music's own "Songs" chip
        async let songs = page("/search", ["query": query, "params": "EgWKAQIIAWoKEAkQBRAKEAMQBA=="], token: token).songs
        async let artist = page("/search", ["query": query], token: token).topArtist
        return try await YouTubeMusicSearchResult(artist: artist, songs: songs)
    }

    func popularSongs(ofArtist id: String, token: String) async throws -> [YouTubeMusicSong] {
        let popular = try await page("/browse", ["browseId": id], token: token).popular
        guard let more = popular.more else { return popular.songs }
        var body = ["browseId": more.browseID]
        body["params"] = more.params
        let full = try? await page("/browse", body, token: token).songs
        return full.flatMap { $0.isEmpty ? nil : $0 } ?? popular.songs
    }
}
