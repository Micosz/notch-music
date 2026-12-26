//
//  YouTubeMusicNetworking.swift
//  boringNotch
//
//  Created by Alexander on 2025-09-14.
//

import Foundation

// MARK: - HTTP Client
final class YouTubeMusicHTTPClient: ObservableObject {
    private let session: URLSession
    private let baseURL: String
    private static let decoder = JSONDecoder()
    private static let encoder = JSONEncoder()
    
    init(baseURL: String) {
        self.baseURL = baseURL
        
        let config = URLSessionConfiguration.default
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 10
        
        self.session = URLSession(configuration: config)
    }
    
    /// Fails unless the player answers. Any answer will do, also a refusal.
    func ping() async throws {
        guard let url = URL(string: "\(baseURL)/api/v1/song") else { throw YouTubeMusicError.invalidURL }
        _ = try await session.data(for: URLRequest(url: url, timeoutInterval: 3))
    }

    // MARK: - Authentication
    func authenticate() async throws -> String {
        // Tells a computer that is off from one that is waiting for someone to press Allow
        try await ping()
        guard let url = URL(string: "\(baseURL)/auth/\(YouTubeMusicClientID.current)") else {
            throw YouTubeMusicError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"

        // The answer comes once someone presses a button in YouTube Music
        let patient = URLSessionConfiguration.ephemeral
        patient.timeoutIntervalForRequest = 300
        let patientSession = URLSession(configuration: patient)
        defer { patientSession.finishTasksAndInvalidate() }

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await patientSession.data(for: request)
        } catch let error as URLError where error.code == .timedOut {
            throw YouTubeMusicError.awaitingApproval
        }
        try validateResponse(response)

        let authResponse: AuthResponse = try Self.decoder.decode(AuthResponse.self, from: data)
        return authResponse.accessToken
    }
    
    // MARK: - Playback Info
    func getPlaybackInfo(token: String) async throws -> PlaybackResponse {
        let data = try await sendCommand(
            endpoint: "/song",
            method: "GET",
            token: token
        )
        return try Self.decoder.decode(PlaybackResponse.self, from: data)
    }

    // MARK: - Queue
    func getQueue(token: String) async throws -> [YouTubeMusicSong] {
        let data = try await sendCommand(endpoint: "/queue", method: "GET", token: token)
        // 204: the player has no queue yet
        return data.isEmpty ? [] : try Self.decoder.decode(QueueResponse.self, from: data).songs
    }

    // MARK: - Captions
    /// The captions of the video that plays, or its Thai ones, which YouTube may still have to translate.
    func getCaptions(inThai: Bool, token: String) async throws -> CaptionsResponse {
        let request = try createAuthenticatedRequest(
            endpoint: "/api/v1/captions" + (inThai ? "/thai" : ""), method: "GET", token: token)
        let patient = URLSessionConfiguration.ephemeral
        patient.timeoutIntervalForRequest = 60
        let patientSession = URLSession(configuration: patient)
        defer { patientSession.finishTasksAndInvalidate() }
        let (data, response) = try await patientSession.data(for: request)
        try validateResponse(response)
        return try Self.decoder.decode(CaptionsResponse.self, from: data)
    }

    // MARK: - Like / Favourites
    struct LikeStateResponse: Decodable, Sendable {
        let state: String?
    }


    func getLikeState(token: String) async throws -> LikeStateResponse {
        let data = try await sendCommand(endpoint: "/like-state", method: "GET", token: token)
        return try Self.decoder.decode(LikeStateResponse.self, from: data)
    }

    struct VolumeStateResponse: Decodable, Sendable {
        let state: Double
        let isMuted: Bool
    }

    func getVolumeState(token: String) async throws -> VolumeStateResponse {
        let data = try await sendCommand(endpoint: "/volume", method: "GET", token: token)
        return try Self.decoder.decode(VolumeStateResponse.self, from: data)
    }

    func toggleLike(token: String) async throws -> Data {
        return try await sendCommand(endpoint: "/like", method: "POST", token: token)
    }

    // MARK: - Commands
    func sendCommand(
        endpoint: String,
        method: String = "POST",
        body: (any Codable & Sendable)? = nil,
        token: String
    ) async throws -> Data {
        let request = try createAuthenticatedRequest(
            endpoint: "/api/v1\(endpoint)",
            method: method,
            body: body,
            token: token
        )
        
        let (data, response) = try await session.data(for: request)
        try validateResponse(response)
        
        return data
    }
    
    // MARK: - Private Helpers
    private func createAuthenticatedRequest(
        endpoint: String,
        method: String,
        body: (any Codable & Sendable)? = nil,
        token: String
    ) throws -> URLRequest {
        guard let url = URL(string: "\(baseURL)\(endpoint)") else {
            throw YouTubeMusicError.invalidURL
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        
        if let body = body {
            request.httpBody = try Self.encoder.encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        
        return request
    }
    
    private func validateResponse(_ response: URLResponse) throws {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw YouTubeMusicError.invalidResponse
        }
        
        switch httpResponse.statusCode {
        case 200..<300:
            break
        case 401, 403:
            throw YouTubeMusicError.authenticationRequired
        default:
            throw YouTubeMusicError.httpError(httpResponse.statusCode)
        }
    }
}

// MARK: - WebSocket Client
actor YouTubeMusicWebSocketClient {
    private var task: URLSessionWebSocketTask?
    private let session: URLSession
    private let onMessage: @Sendable (Data) async -> Void
    private let onDisconnect: @Sendable () async -> Void
    
    private var lastHeard = Date.distantPast
    
    init(
        onMessage: @escaping @Sendable (Data) async -> Void,
        onDisconnect: @escaping @Sendable () async -> Void,
        session: URLSession = .shared
    ) {
        self.onMessage = onMessage
        self.onDisconnect = onDisconnect
        self.session = session
    }
    
    func connect(to url: URL) async {
        await disconnect()
        
        let newTask = session.webSocketTask(with: url)
        task = newTask
        newTask.resume()
        
        Task { await listenForMessages() }
        Task { await keepAlive(newTask) }
    }

    /// A computer that loses power or sleeps never says goodbye, so the connection looks open for ever.
    private func keepAlive(_ current: URLSessionWebSocketTask) async {
        while true {
            try? await Task.sleep(for: .seconds(15))
            guard task === current else { return }
            let asked = Date()
            current.sendPing { error in
                if error == nil { Task { await self.heard() } }
            }
            try? await Task.sleep(for: .seconds(5))
            guard task === current else { return }
            if lastHeard < asked { current.cancel(with: .goingAway, reason: nil) }
        }
    }

    private func heard() { lastHeard = Date() }
    
    func disconnect() async {
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
    }
    
    private func listenForMessages() async {
        guard let currentTask = task else { return }
        
        while !Task.isCancelled && task != nil {
            do {
                let message = try await currentTask.receive()
                
                let data: Data
                switch message {
                case .data(let d):
                    data = d
                case .string(let s):
                    data = s.data(using: .utf8) ?? Data()
                @unknown default:
                    continue
                }
                
                heard()
                await onMessage(data)
            } catch {
                break
            }
        }
        task = nil
        await onDisconnect()
    }
}

// MARK: - WebSocket URL Helper
struct WebSocketURLBuilder {
    /// The player reads the token from the address only.
    static func buildURL(from baseURL: String, token: String) -> URL? {
        guard var components = URLComponents(string: baseURL) else { return nil }

        switch components.scheme {
        case "http":
            components.scheme = "ws"
        case "https":
            components.scheme = "wss"
        default:
            break
        }

        components.path = "/api/v1/ws"
        components.queryItems = [URLQueryItem(name: "token", value: token)]
        return components.url
    }
}

// MARK: - Errors
enum YouTubeMusicError: Error, LocalizedError, Sendable {
    case invalidURL
    case invalidResponse
    case httpError(Int)
    case authenticationRequired
    case awaitingApproval
    case webSocketNotConnected
    case encodingFailed
    case decodingFailed
    
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid URL"
        case .invalidResponse:
            return "Invalid response"
        case .httpError(let code):
            return "HTTP error: \(code)"
        case .authenticationRequired:
            return "Authentication required"
        case .awaitingApproval:
            return "Waiting for approval in YouTube Music"
        case .webSocketNotConnected:
            return "WebSocket not connected"
        case .encodingFailed:
            return "Failed to encode data"
        case .decodingFailed:
            return "Failed to decode data"
        }
    }
}

/// Why the player cannot be used, as shown in the notch.
enum YouTubeMusicFailure: Equatable {
    case notAllowed, waiting, unreachable

    init(_ error: Error) {
        self = switch error {
        case YouTubeMusicError.authenticationRequired: .notAllowed
        case YouTubeMusicError.awaitingApproval: .waiting
        default: .unreachable
        }
    }

    /// The PC comes back by itself. After a refusal each new try would show the question again.
    func keepsTrying(onPC: Bool) -> Bool { onPC && self != .notAllowed }

    func message(onPC: Bool) -> (title: String, hint: String) {
        switch self {
        case .notAllowed where onPC: ("คอมยังไม่อนุญาต", "กดลองใหม่ แล้วไปกดอนุญาตที่คอม")
        case .notAllowed: ("ยังไม่ได้รับอนุญาต", "กดลองใหม่ แล้วเลือกอนุญาตในหน้าต่างของ YouTube Music")
        case .waiting where onPC: ("รอคอมอนุญาต", "กดอนุญาตในหน้าต่างของ YouTube Music ที่คอม")
        case .waiting: ("กำลังรอคำตอบจาก YouTube Music", "กดอนุญาตในหน้าต่างที่ขึ้นมา แล้วกดลองใหม่")
        case .unreachable where onPC: ("ต่อคอมไม่ได้", "เช็คว่าคอมเปิดอยู่ ใช้เน็ตบ้านเดียวกัน และ Mac เปิดสิทธิ์ Local Network ให้ notch แล้ว")
        case .unreachable: ("เชื่อมต่อ YouTube Music ไม่ได้", "เปิด Plugins → API Server ในแอป YouTube Music")
        }
    }
}
