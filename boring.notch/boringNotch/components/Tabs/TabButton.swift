//
//  TabButton.swift
//  boringNotch
//
//  Created by Hugo Persson on 2024-08-24.
//

import SwiftUI

struct TabButton: View {
    let label: String
    let icon: String
    let selected: Bool
    let onClick: () -> Void
    @State private var isHovering = false
    @State private var hoverTask: Task<Void, Never>?
    
    var body: some View {
        Button(action: onClick) {
            Image(systemName: icon)
                .symbolEffect(.bounce, value: selected)
                .scaleEffect(isHovering && !selected ? 1.18 : 1)
                .padding(.horizontal, 15)
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
        .onHover { hovering in
            withAnimation(Motion.pop) { isHovering = hovering }
            hoverTask?.cancel()
            guard hovering, !selected else { return }
            // A short wait, so just passing over the tabs does not switch pages
            hoverTask = Task {
                try? await Task.sleep(for: .milliseconds(150))
                if !Task.isCancelled { onClick() }
            }
        }
        .onDisappear { hoverTask?.cancel() }
    }
}

#Preview {
    TabButton(label: "Home", icon: "tray.fill", selected: true) {
        print("Tapped")
    }
}
