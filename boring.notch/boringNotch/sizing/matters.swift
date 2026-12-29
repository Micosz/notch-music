//
//  sizeMatters.swift
//  boringNotch
//
//  Created by Harsh Vardhan  Goswami  on 05/08/24.
//

import Defaults
import Foundation
import SwiftUI

let shadowPadding: CGFloat = 20
/// The part of the open notch in the menu bar's row. Pages reach out further below it, so the menus stay free.
let notchHeadWidth: CGFloat = 640
/// The bottom of the open notch, where the cat and the dog play.
var petStripHeight: CGFloat { Defaults[.showPets] ? 32 : 0 }
var openNotchSize: CGSize { .init(width: 780, height: 190 + petStripHeight) }
/// Home while it shows the clock, which needs less room than a song.
var clockNotchSize: CGSize { .init(width: 680, height: openNotchSize.height) }
/// The open notch grows to one of these while the queue pages are shown. Never narrower than Home, so the pointer stays inside.
enum QueueNotchSize {
    static let list = CGSize(width: openNotchSize.width, height: 310)
    static let covers = CGSize(width: openNotchSize.width, height: 236)

    /// Milliseconds a fast pointer has to come back after it shot out of the queue.
    static let grace = 900

    /// Whether the pointer is just past the right edge, where a fast move for the icons there ends up.
    static func isOvershoot(_ pointer: CGPoint, on screen: CGRect) -> Bool {
        let edge = screen.midX + list.width / 2
        return (edge - 2...edge + 260).contains(pointer.x) && pointer.y > screen.maxY - list.height
    }
}
/// The apps page: a long bar right under the menu bar, as wide as its apps need. An open folder makes it taller.
enum DockNotchSize {
    static let widest: CGFloat = 1240
    static let barHeight: CGFloat = 176

    static func fitting(_ count: Int, isFolder: Bool, on screenWidth: CGFloat) -> CGSize {
        let sides = 2 * (cornerRadiusInsets.opened.bottom + 12)
        let icons = CGFloat(count) * (isFolder ? FolderGrid.cell.width : DockWave.slot) + (isFolder ? 0 : 2 * DockWave.push)
        let width = max(openNotchSize.width, min(icons + sides, widest, screenWidth - 24))
        guard isFolder else { return CGSize(width: width, height: barHeight) }
        // The rows, the menu bar's height and the space around them. More rows than fit are scrolled to.
        let rows = CGFloat(FolderGrid.rows(for: count, in: width - sides))
        return CGSize(width: width, height: min(max(barHeight, rows * FolderGrid.cell.height + 54), QueueNotchSize.list.height))
    }
}
/// The brightness page, as tall as its sliders need. More displays than fit are scrolled to.
enum BrightnessNotchSize {
    static let rowHeight: CGFloat = 48
    static let spacing: CGFloat = 18
    static let top: CGFloat = 10

    static func fitting(_ displays: Int, below headerHeight: CGFloat) -> CGSize {
        let rows = CGFloat(max(1, displays))
        let sliders = rows * rowHeight + (rows - 1) * spacing
        // The header, the space below it, the sliders, the cat and the dog, and the space at the notch's edge
        let height = max(24, headerHeight) + 8 + top + sliders + 6 + petStripHeight + 12
        return CGSize(width: openNotchSize.width, height: min(height, QueueNotchSize.list.height))
    }
}
/// The page with what is left of each AI service, and what was used of one of them.
enum UsageNotchSize {
    static let top: CGFloat = 6
    static let cardHeight: CGFloat = 134
    static let spacing: CGFloat = 10
    static let spendingHeight: CGFloat = 112

    static func fitting(below headerHeight: CGFloat) -> CGSize {
        // As on the brightness page
        let height = max(24, headerHeight) + 8 + top + cardHeight + spacing + spendingHeight + 6 + petStripHeight + 12
        return CGSize(width: openNotchSize.width, height: height)
    }
}
/// Fits the largest notch, which is the apps page with the tabs of a window below it. The part around the notch is clear and lets clicks through.
let windowSize: CGSize = .init(width: DockNotchSize.widest, height: DockNotchSize.barHeight + WindowDrop.tallest + shadowPadding)
let cornerRadiusInsets: (opened: (top: CGFloat, bottom: CGFloat), closed: (top: CGFloat, bottom: CGFloat)) = (opened: (top: 19, bottom: 24), closed: (top: 6, bottom: 14))

enum MusicPlayerImageSizes {
    static let cornerRadiusInset: (opened: CGFloat, closed: CGFloat) = (opened: 13.0, closed: 4.0)
    static let size = (opened: CGSize(width: 90, height: 90), closed: CGSize(width: 20, height: 20))
}

@MainActor func getScreenFrame(_ screenUUID: String? = nil) -> CGRect? {
    var selectedScreen = NSScreen.main

    if let uuid = screenUUID {
        selectedScreen = NSScreen.screen(withUUID: uuid)
    }
    
    if let screen = selectedScreen {
        return screen.frame
    }
    
    return nil
}

@MainActor func getClosedNotchSize(screenUUID: String? = nil) -> CGSize {
    // Default notch size, to avoid using optionals
    var notchHeight: CGFloat = Defaults[.nonNotchHeight]
    var notchWidth: CGFloat = 185

    var selectedScreen = NSScreen.main

    if let uuid = screenUUID {
        selectedScreen = NSScreen.screen(withUUID: uuid)
    }

    // Check if the screen is available
    if let screen = selectedScreen {
        // Calculate and set the exact width of the notch
        if let topLeftNotchpadding: CGFloat = screen.auxiliaryTopLeftArea?.width,
           let topRightNotchpadding: CGFloat = screen.auxiliaryTopRightArea?.width
        {
            notchWidth = screen.frame.width - topLeftNotchpadding - topRightNotchpadding + 4
        }

        // Check if the Mac has a notch
        if screen.safeAreaInsets.top > 0 {
            // This is a display WITH a notch - use notch height settings
            notchHeight = Defaults[.notchHeight]
            if Defaults[.notchHeightMode] == .matchRealNotchSize {
                notchHeight = screen.safeAreaInsets.top
            } else if Defaults[.notchHeightMode] == .matchMenuBar {
                notchHeight = screen.frame.maxY - screen.visibleFrame.maxY
            }
        } else {
            // This is a display WITHOUT a notch - use non-notch height settings
            notchHeight = Defaults[.nonNotchHeight]
            if Defaults[.nonNotchHeightMode] == .matchMenuBar {
                notchHeight = screen.frame.maxY - screen.visibleFrame.maxY
            }
        }
    }

    return .init(width: notchWidth, height: notchHeight)
}
