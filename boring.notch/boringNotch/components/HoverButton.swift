//
//  HoverButton.swift
//  boringNotch
//
//  Created by Kraigo on 04.09.2024.
//

import SwiftUI

struct HoverButton: View {
    var icon: String
    var iconColor: Color = .primary
    var scale: Image.Scale = .medium
    var action: () -> Void
    var contentTransition: ContentTransition = .symbolEffect(.replace.downUp)
    
    @State private var isHovering = false
    @State private var taps = 0

    var body: some View {
        let size = CGFloat(scale == .large ? 40 : 30)
        
        Button {
            taps += 1
            action()
        } label: {
            Rectangle()
                .fill(.clear)
                .contentShape(Rectangle())
                .frame(width: size, height: size)
                .overlay {
                    Capsule()
                        .fill(isHovering ? Color.gray.opacity(0.2) : .clear)
                        .frame(width: size, height: size)
                        .overlay {
                            Image(systemName: icon)
                                .foregroundColor(iconColor)
                                .contentTransition(contentTransition)
                                .font(scale == .large ? .largeTitle : .body)
                                .symbolEffect(.bounce, value: taps)
                                .scaleEffect(isHovering ? 1.14 : 1)
                        }
                }
        }
        .buttonStyle(PressStyle())
        .onHover { hovering in
            withAnimation(Motion.pop) {
                isHovering = hovering
            }
        }
    }
}
