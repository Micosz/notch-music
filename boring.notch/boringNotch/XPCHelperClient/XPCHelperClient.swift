import Foundation
import Cocoa
import AsyncXPCConnection

final class XPCHelperClient: NSObject {
    nonisolated static let shared = XPCHelperClient()
    
    private let serviceName = "theboringteam.boringnotch.BoringNotchXPCHelper"
    
    private var remoteService: RemoteXPCService<BoringNotchXPCHelperProtocol>?
    private var connection: NSXPCConnection?
    
    deinit {
        connection?.invalidate()
    }
    
    // MARK: - Connection Management (Main Actor Isolated)
    
    @MainActor
    private func ensureRemoteService() -> RemoteXPCService<BoringNotchXPCHelperProtocol> {
        if let existing = remoteService {
            return existing
        }
        
        let conn = NSXPCConnection(serviceName: serviceName)
        
        conn.interruptionHandler = { [weak self] in
            Task { @MainActor in
                self?.connection = nil
                self?.remoteService = nil
            }
        }
        
        conn.invalidationHandler = { [weak self] in
            Task { @MainActor in
                self?.connection = nil
                self?.remoteService = nil
            }
        }
        
        conn.resume()
        
        let service = RemoteXPCService<BoringNotchXPCHelperProtocol>(
            connection: conn,
            remoteInterface: BoringNotchXPCHelperProtocol.self
        )
        
        connection = conn
        remoteService = service
        return service
    }
    
    // MARK: - Accessibility
    
    /// What System Settings calls the page with this permission.
    static var accessibilityPage: String {
        if #available(macOS 27.3, *) { return "System & App Protection Override" }
        if #available(macOS 27, *) { return "Device Control and Data Access" }
        return "Accessibility"
    }

    /// `opensSettings`: newer versions of macOS may not show a window of their own that leads there.
    nonisolated func requestAccessibilityAuthorization(for bundleID: String? = nil, opensSettings: Bool = false) {
        Task {
            let service = await MainActor.run {
                ensureRemoteService()
            }
            try? await service.withService { service in
                service.requestAccessibilityAuthorization(for: bundleID)
            }
            if opensSettings, #available(macOS 27, *),
               let page = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(page)
            }
        }
    }
    
    // MARK: - Windows and tabs

    /// Nil without the Accessibility permission for this app.
    nonisolated func windows(of process: pid_t, isBrowser: Bool) async -> [OpenWindow]? {
        do {
            let service = await MainActor.run {
                ensureRemoteService()
            }
            let data: Data? = try await service.withContinuation { service, continuation in
                service.readWindows(of: process, isBrowser: isBrowser) { continuation.resume(returning: $0) }
            }
            return data.flatMap { try? JSONDecoder().decode([OpenWindow].self, from: $0) }
        } catch {
            return []
        }
    }

    nonisolated func showWindow(_ window: Int, tab: Int?, of process: pid_t) async {
        let service = await MainActor.run {
            ensureRemoteService()
        }
        _ = try? await service.withContinuation { (service, continuation: CheckedContinuation<Bool, Error>) in
            service.showWindow(window, tab: tab ?? -1, of: process) { continuation.resume(returning: true) }
        }
    }

    // MARK: - AI usage

    nonisolated func usage(of service: String) async -> Data? {
        let remote = await MainActor.run {
            ensureRemoteService()
        }
        return try? await remote.withContinuation { (helper, continuation: CheckedContinuation<Data?, Error>) in
            helper.readUsage(of: service) { continuation.resume(returning: $0) }
        }
    }

    nonisolated func spending(of service: String) async -> Data? {
        let remote = await MainActor.run {
            ensureRemoteService()
        }
        return try? await remote.withContinuation { (helper, continuation: CheckedContinuation<Data?, Error>) in
            helper.readSpending(of: service) { continuation.resume(returning: $0) }
        }
    }

    // MARK: - Screen Brightness
    
    nonisolated func isScreenBrightnessAvailable() async -> Bool {
        do {
            let service = await MainActor.run {
                ensureRemoteService()
            }
            return try await service.withContinuation { service, continuation in
                service.isScreenBrightnessAvailable { available in
                    continuation.resume(returning: available)
                }
            }
        } catch {
            return false
        }
    }
    
    nonisolated func currentScreenBrightness(of display: CGDirectDisplayID = CGMainDisplayID()) async -> Float? {
        do {
            let service = await MainActor.run {
                ensureRemoteService()
            }
            let result: NSNumber? = try await service.withContinuation { service, continuation in
                service.currentScreenBrightness(of: display) { value in
                    continuation.resume(returning: value)
                }
            }
            return result?.floatValue
        } catch {
            return nil
        }
    }
    
    nonisolated func setScreenBrightness(_ value: Float, of display: CGDirectDisplayID = CGMainDisplayID()) async -> Bool {
        do {
            let service = await MainActor.run {
                ensureRemoteService()
            }
            return try await service.withContinuation { service, continuation in
                service.setScreenBrightness(value, of: display) { success in
                    continuation.resume(returning: success)
                }
            }
        } catch {
            return false
        }
    }
}
