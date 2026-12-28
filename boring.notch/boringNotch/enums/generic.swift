//
//  generic.swift
//  boringNotch
//
//  Created by Harsh Vardhan  Goswami  on 04/08/24.
//

import Foundation
import Defaults

public enum Style {
    case notch
    case floating
}

public enum ContentType: Int, Codable, Hashable, Equatable {
    case normal
    case menu
    case settings
}

public enum NotchState {
    case closed
    case open
}

public enum NotchViews {
    case home
    case shelf
    case brightness
    case dock
    case usage

    /// Whether the settings leave this page in the notch.
    var isShown: Bool {
        switch self {
        case .home: true
        case .shelf: Defaults[.boringShelf]
        case .brightness: Defaults[.showBrightnessPage]
        case .dock: Defaults[.showAppsPage]
        case .usage: Defaults[.showUsagePage]
        }
    }
}

enum WindowHeightMode: String, Defaults.Serializable {
    case matchMenuBar = "Match menubar height"
    case matchRealNotchSize = "Match real notch height"
    case custom = "Custom height"
}

enum SliderColorEnum: String, CaseIterable, Defaults.Serializable {
    case white = "White"
    case albumArt = "Match album art"
    case accent = "Accent color"
}
