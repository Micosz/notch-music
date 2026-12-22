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
    
    var body: some View {
        Button(action: onClick) {
            Image(systemName: icon)
                .symbolEffect(.bounce, value: selected)
                .scaleEffect(isHovering && !selected ? 1.18 : 1)
                .padding(.horizontal, 15)
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering in withAnimation(Motion.pop) { isHovering = hovering } }
    }
}

#Preview {
    TabButton(label: "Home", icon: "tray.fill", selected: true) {
        print("Tapped")
    }
}
