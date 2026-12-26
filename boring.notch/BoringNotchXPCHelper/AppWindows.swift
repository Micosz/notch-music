//
//  AppWindows.swift
//  BoringNotchXPCHelper
//
//  The windows of an app and a browser's tabs, read the way screen readers do.
//

import AppKit
import ApplicationServices

/// Remembers what it read last, so one of those windows or tabs can be brought up.
final class AppWindows {
    private var known: [pid_t: [(window: AXUIElement, tabs: [AXUIElement])]] = [:]

    func read(_ process: pid_t, isBrowser: Bool) -> [OpenWindow] {
        let app = AXUIElementCreateApplication(process)
        // A program that hangs must not hold up the notch
        AXUIElementSetMessagingTimeout(app, 1)
        var found = windows(of: app, isBrowser: isBrowser)
        // A browser may only start to tell once it is asked, and at times answers with nothing
        for _ in 0..<2 where isBrowser && found.allSatisfy({ $0.tabs.isEmpty }) {
            AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            usleep(200_000)
            found = windows(of: app, isBrowser: true)
        }
        known[process] = found
        return found.map { window, tabs in
            OpenWindow(
                title: window.text(kAXTitleAttribute) ?? "",
                tabs: tabs.map { OpenTab(name: $0.tabName, isCurrent: ($0.value(kAXValueAttribute) as? NSNumber)?.boolValue ?? false) })
        }
    }

    /// Brings the window in front of the app's others. The app itself is brought forward by the notch.
    func show(_ process: pid_t, window: Int, tab: Int?) {
        guard let windows = known[process], windows.indices.contains(window) else { return }
        let (element, tabs) = windows[window]
        if let tab, tabs.indices.contains(tab) { AXUIElementPerformAction(tabs[tab], kAXPressAction as CFString) }
        AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
    }

    private func windows(of app: AXUIElement, isBrowser: Bool) -> [(window: AXUIElement, tabs: [AXUIElement])] {
        (app.value(kAXWindowsAttribute) as? [AXUIElement] ?? [])
            // Minimized windows can call themselves dialogs
            .filter { $0.text(kAXSubroleAttribute) == kAXStandardWindowSubrole || ($0.value(kAXMinimizedAttribute) as? Bool) == true }
            .filter { $0.text(kAXTitleAttribute)?.isEmpty == false }
            .map { ($0, isBrowser ? tabs(in: $0) : []) }
    }

    private func tabs(in window: AXUIElement) -> [AXUIElement] {
        var tabs: [AXUIElement] = []
        // Zen keeps the tabs of its other workspaces beside the ones it shows, so there a tab has to be within `shown`
        var left: [(part: AXUIElement, shown: CGRect?)] = [(window, nil)]
        var looked = 0
        // Far more than the frame of a browser has
        while looked < min(left.count, 800) {
            var (part, shown) = left[looked]
            looked += 1
            if part.text("AXDOMIdentifier") == "zen-tabs-wrapper" { shown = part.frame }
            for child in part.value(kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                let role = child.text(kAXRoleAttribute)
                // Never into the page: it is large, and may have tabs of its own
                if role == "AXWebArea" { continue }
                if role == kAXRadioButtonRole, child.text(kAXSubroleAttribute) == "AXTabButton" {
                    if let shown, let tab = child.frame, !(shown.minX...shown.maxX).contains(tab.midX) { continue }
                    if !child.tabName.isEmpty { tabs.append(child) }
                } else {
                    left.append((child, shown))
                }
            }
        }
        return tabs
    }
}

private extension AXUIElement {
    func value(_ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, attribute as CFString, &value) == .success ? value : nil
    }

    func text(_ attribute: String) -> String? { value(attribute) as? String }

    /// Nil for what has no size.
    var frame: CGRect? {
        guard let value = value("AXFrame"), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var frame = CGRect.zero
        // Checked just above
        return AXValueGetValue(value as! AXValue, .cgRect, &frame) && !frame.isEmpty ? frame : nil
    }

    var tabName: String {
        let title = text(kAXTitleAttribute) ?? ""
        return OpenTab.clean(title.isEmpty ? text(kAXDescriptionAttribute) ?? "" : title)
    }
}
