//
//  BoringNotchXPCHelperProtocol.swift
//  BoringNotchXPCHelper
//
//  Created by Alexander on 2025-11-16.
//

import Foundation

/// The protocol that this service will vend as its API. This protocol will also need to be visible to the process hosting the service.
@objc protocol BoringNotchXPCHelperProtocol {
    func isAccessibilityAuthorized(with reply: @escaping (Bool) -> Void)
    /// For one app where macOS can allow that, or else for the whole Mac.
    func requestAccessibilityAuthorization(for bundleID: String?)
    func ensureAccessibilityAuthorization(_ promptIfNeeded: Bool, with reply: @escaping (Bool) -> Void)
    // Keyboard backlight / CoreBrightness access (performed by the helper)
    func isKeyboardBrightnessAvailable(with reply: @escaping (Bool) -> Void)
    func currentKeyboardBrightness(with reply: @escaping (NSNumber?) -> Void)
    func setKeyboardBrightness(_ value: Float, with reply: @escaping (Bool) -> Void)
    // Screen brightness access (performed by the helper)
    func isScreenBrightnessAvailable(with reply: @escaping (Bool) -> Void)
    func currentScreenBrightness(of display: UInt32, with reply: @escaping (NSNumber?) -> Void)
    func setScreenBrightness(_ value: Float, of display: UInt32, with reply: @escaping (Bool) -> Void)
    // The windows and tabs of other apps
    /// Replies with a list of `OpenWindow` as JSON, or nil without the Accessibility permission for this app.
    func readWindows(of process: Int32, isBrowser: Bool, with reply: @escaping (Data?) -> Void)
    /// Counted as in the last reply for this app. A negative tab leaves the window on the tab it has.
    func showWindow(_ window: Int, tab: Int, of process: Int32, with reply: @escaping () -> Void)
}

/// A window of an app, and a browser's tabs in it.
struct OpenWindow: Codable, Equatable {
    let title: String
    let tabs: [OpenTab]
}

struct OpenTab: Codable, Equatable {
    let name: String
    let isCurrent: Bool

    /// Chrome adds how much memory a tab uses, in the user's language.
    static func clean(_ name: String) -> String {
        name.replacingOccurrences(of: #" - [^-]+ - [\d.,]+\s?[KMG]?B$"#, with: "", options: .regularExpression)
    }
}

/*
 To use the service from an application or other process, use NSXPCConnection to establish a connection to the service by doing something like this:

     connectionToService = NSXPCConnection(serviceName: "theboringteam.boringnotch.BoringNotchXPCHelper")
     connectionToService.remoteObjectInterface = NSXPCInterface(with: (any BoringNotchXPCHelperProtocol).self)
     connectionToService.resume()

 Once you have a connection to the service, you can use it like this:

     if let proxy = connectionToService.remoteObjectProxy as? BoringNotchXPCHelperProtocol {
         proxy.performCalculation(firstNumber: 23, secondNumber: 19) { result in
             NSLog("Result of calculation is: \(result)")
         }
     }

 And, when you are finished with the service, clean up the connection like this:

     connectionToService.invalidate()
*/
