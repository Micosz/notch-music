//
//  BoringNotchXPCHelper.swift
//  BoringNotchXPCHelper
//
//  Created by Alexander on 2025-11-16.
//

import AppKit
import Foundation
import ApplicationServices
import IOKit
import CoreGraphics

class BoringNotchXPCHelper: NSObject, BoringNotchXPCHelperProtocol {
    
    /// From macOS 27.3 on, the permission can be for chosen apps only. Looked up while running, as older SDKs do not have it.
    private static let targetOption = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "kAXTrustedCheckOptionTargetBundleIdentifier")
        .map { $0.assumingMemoryBound(to: CFString.self).pointee as String }

    @discardableResult
    private func isTrusted(for bundleID: String?, prompt: Bool) -> Bool {
        var options: [String: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt]
        if let bundleID, let target = Self.targetOption { options[target] = bundleID }
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    @objc func requestAccessibilityAuthorization(for bundleID: String?) {
        isTrusted(for: bundleID, prompt: true)
    }

    // MARK: - Windows and tabs

    private let windows = AppWindows()

    @objc func readWindows(of process: Int32, isBrowser: Bool, with reply: @escaping (Data?) -> Void) {
        let bundleID = NSRunningApplication(processIdentifier: process)?.bundleIdentifier
        guard isTrusted(for: bundleID, prompt: false) else { return reply(nil) }
        reply(try? JSONEncoder().encode(windows.read(process, isBrowser: isBrowser)))
    }

    @objc func showWindow(_ window: Int, tab: Int, of process: Int32, with reply: @escaping () -> Void) {
        windows.show(process, window: window, tab: tab < 0 ? nil : tab)
        reply()
    }

    // MARK: - AI usage

    /// Runs the tool inside CodexBar. Here because the notch's own sandbox would keep it from the accounts.
    @objc func readUsage(of service: String, with reply: @escaping (Data?) -> Void) {
        runCodexBar(["usage"], for: service, with: reply)
    }

    @objc func readSpending(of service: String, with reply: @escaping (Data?) -> Void) {
        runCodexBar(["cost", "--period", "all"], for: service, with: reply)
    }

    private func runCodexBar(_ command: [String], for service: String, with reply: @escaping (Data?) -> Void) {
        guard ["claude", "codex", "antigravity"].contains(service),
              let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.steipete.codexbar")
        else { return reply(nil) }
        DispatchQueue.global(qos: .utility).async {
            let process = Process(), output = Pipe()
            process.executableURL = app.appendingPathComponent("Contents/Helpers/CodexBarCLI")
            process.arguments = command + ["--provider", service, "--format", "json", "--json-only"]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return reply(nil) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 90) { if process.isRunning { process.terminate() } }
            reply(output.fileHandleForReading.readDataToEndOfFile())
        }
    }

    // MARK: - Screen Brightness (moved from client app into helper)

    @objc func isScreenBrightnessAvailable(with reply: @escaping (Bool) -> Void) {
        var b: Float = 0
        reply(displayServicesGetBrightness(displayID: CGMainDisplayID(), out: &b) || ioServiceFor(displayID: CGMainDisplayID()) != nil)
    }

    @objc func currentScreenBrightness(of display: UInt32, with reply: @escaping (NSNumber?) -> Void) {
        var b: Float = 0
        if displayServicesGetBrightness(displayID: display, out: &b) {
            reply(NSNumber(value: b))
            return
        }
        if let io = ioServiceFor(displayID: display) {
            var level: Float = 0
            if IODisplayGetFloatParameter(io, 0, kIODisplayBrightnessKey as CFString, &level) == kIOReturnSuccess {
                IOObjectRelease(io)
                reply(NSNumber(value: level))
                return
            }
            IOObjectRelease(io)
        }
        reply(nil)
    }

    @objc func setScreenBrightness(_ value: Float, of display: UInt32, with reply: @escaping (Bool) -> Void) {
        let clamped = max(0, min(1, value))
        if displayServicesSetBrightness(displayID: display, value: clamped) {
            reply(true)
            return
        }
        if let io = ioServiceFor(displayID: display) {
            let ok = IODisplaySetFloatParameter(io, 0, kIODisplayBrightnessKey as CFString, clamped) == kIOReturnSuccess
            IOObjectRelease(io)
            reply(ok)
            return
        }
        reply(false)
    }

    // MARK: - Private helpers for DisplayServices / IOKit access
    private func displayServicesGetBrightness(displayID: CGDirectDisplayID, out: inout Float) -> Bool {
        guard let sym = dlsym(DisplayServicesHandle.handle, "DisplayServicesGetBrightness") else { return false }
        typealias Fn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
        let fn = unsafeBitCast(sym, to: Fn.self)
        var tmp: Float = 0
        let r = fn(displayID, &tmp)
        if r == 0 { out = tmp; return true }
        return false
    }

    private func displayServicesSetBrightness(displayID: CGDirectDisplayID, value: Float) -> Bool {
        guard let sym = dlsym(DisplayServicesHandle.handle, "DisplayServicesSetBrightness") else { return false }
        typealias Fn = @convention(c) (CGDirectDisplayID, Float) -> Int32
        let fn = unsafeBitCast(sym, to: Fn.self)
        return fn(displayID, value) == 0
    }

    private func ioServiceFor(displayID: CGDirectDisplayID) -> io_service_t? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IODisplayConnect"), &iterator) == kIOReturnSuccess else { return nil }
        defer { IOObjectRelease(iterator) }

        while case let service = IOIteratorNext(iterator), service != 0 {
            let info = IODisplayCreateInfoDictionary(service, 0).takeRetainedValue() as NSDictionary
            if let vendorID = info[kDisplayVendorID] as? UInt32,
               let productID = info[kDisplayProductID] as? UInt32,
               vendorID == CGDisplayVendorNumber(displayID),
               productID == CGDisplayModelNumber(displayID) {
                return service
            }
            IOObjectRelease(service)
        }
        return nil
    }

    // MARK: - Helper handle for private framework
    private enum DisplayServicesHandle {
        static let handle: UnsafeMutableRawPointer? = {
            let paths = [
                "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
                "/System/Library/PrivateFrameworks/DisplayServices.framework/Versions/Current/DisplayServices"
            ]
            for p in paths {
                if let h = dlopen(p, RTLD_LAZY) { return h }
            }
            return nil
        }()
    }
}
