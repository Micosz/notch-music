//
//  YouTubeMusicAuthentication.swift
//  boringNotch
//
//  Created by Alexander on 2025-09-14.
//

import Foundation

// MARK: - Authentication Manager
/// Shared by everything that talks to the same player, so it asks only once whether to let this Mac in.
actor YouTubeMusicAuthManager {
    private static let lock = NSLock()
    private static var managers: [String: YouTubeMusicAuthManager] = [:]

    static func shared(for configuration: YouTubeMusicConfiguration) -> YouTubeMusicAuthManager {
        lock.withLock {
            if let manager = managers[configuration.baseURL] { return manager }
            let manager = YouTubeMusicAuthManager(httpClient: YouTubeMusicHTTPClient(baseURL: configuration.baseURL))
            managers[configuration.baseURL] = manager
            return manager
        }
    }

    private var accessToken: String?
    /// Runs until the question is answered, also while nobody waits for it, so no answer is lost.
    private var question: Task<Void, Never>?
    private var isRefused = false
    private var lastError: Error?
    private let httpClient: YouTubeMusicHTTPClient
    
    init(httpClient: YouTubeMusicHTTPClient) {
        self.httpClient = httpClient
    }
    
    var currentToken: String? {
        accessToken
    }
    
    /// Waits up to five seconds for an answer. After a refusal it fails at once, until `askAgain`.
    func authenticate() async throws -> String {
        var hasAsked = false
        for _ in 0..<250 {
            if let token = accessToken { return token }
            if isRefused { throw YouTubeMusicError.authenticationRequired }
            if question == nil {
                if hasAsked, let lastError { throw lastError }
                ask()
                hasAsked = true
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw YouTubeMusicError.awaitingApproval
    }
    
    func invalidateToken() {
        accessToken = nil
    }

    func askAgain() {
        isRefused = false
    }
    
    private func ask() {
        question = Task {
            do {
                accessToken = try await httpClient.authenticate()
            } catch {
                if case YouTubeMusicError.authenticationRequired = error { isRefused = true }
                lastError = error
            }
            question = nil
        }
    }
}

// MARK: - Authentication State
enum AuthenticationState: Sendable {
    case unauthenticated
    case authenticating
    case authenticated(String)
    case failed(Error)
    
    var isAuthenticated: Bool {
        if case .authenticated = self {
            return true
        }
        return false
    }
    
    var token: String? {
        if case .authenticated(let token) = self {
            return token
        }
        return nil
    }
}