//
//  NotchShape.swift
//  boringNotch
//
// Created by Kai Azim on 2023-08-24.
// Original source: https://github.com/MrKai77/DynamicNotchKit
// Modified by Alexander on 2025-05-18.

import SwiftUI

struct NotchShape: Shape {
    private var topCornerRadius: CGFloat
    private var bottomCornerRadius: CGFloat
    /// How far the notch reaches out on each side below `wingTop`, so it leaves the menu bar free.
    private var wing: CGFloat
    private let wingTop: CGFloat

    init(
        topCornerRadius: CGFloat? = nil,
        bottomCornerRadius: CGFloat? = nil,
        wing: CGFloat = 0,
        wingTop: CGFloat = 0
    ) {
        self.topCornerRadius = topCornerRadius ?? 6
        self.bottomCornerRadius = bottomCornerRadius ?? 14
        self.wing = wing
        self.wingTop = wingTop
    }

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get {
            .init(.init(topCornerRadius, bottomCornerRadius), wing)
        }
        set {
            topCornerRadius = newValue.first.first
            bottomCornerRadius = newValue.first.second
            wing = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        // A spring may overshoot below zero
        let wing = max(0, wing)
        let shoulder = rect.minY + wingTop
        let inner = min(8, wing / 2, max(0, wingTop - topCornerRadius))
        let outer = min(bottomCornerRadius, wing / 2)

        path.move(
            to: CGPoint(
                x: rect.minX + wing,
                y: rect.minY
            )
        )

        path.addQuadCurve(
            to: CGPoint(
                x: rect.minX + wing + topCornerRadius,
                y: rect.minY + topCornerRadius
            ),
            control: CGPoint(
                x: rect.minX + wing + topCornerRadius,
                y: rect.minY
            )
        )

        if wing > 0 {
            let head = rect.minX + wing + topCornerRadius
            let side = rect.minX + topCornerRadius
            path.addLine(to: CGPoint(x: head, y: shoulder - inner))
            path.addQuadCurve(to: CGPoint(x: head - inner, y: shoulder), control: CGPoint(x: head, y: shoulder))
            path.addLine(to: CGPoint(x: side + outer, y: shoulder))
            path.addQuadCurve(to: CGPoint(x: side, y: shoulder + outer), control: CGPoint(x: side, y: shoulder))
        }

        path.addLine(
            to: CGPoint(
                x: rect.minX + topCornerRadius,
                y: rect.maxY - bottomCornerRadius
            )
        )

        path.addQuadCurve(
            to: CGPoint(
                x: rect.minX + topCornerRadius + bottomCornerRadius,
                y: rect.maxY
            ),
            control: CGPoint(
                x: rect.minX + topCornerRadius,
                y: rect.maxY
            )
        )

        path.addLine(
            to: CGPoint(
                x: rect.maxX - topCornerRadius - bottomCornerRadius,
                y: rect.maxY
            )
        )

        path.addQuadCurve(
            to: CGPoint(
                x: rect.maxX - topCornerRadius,
                y: rect.maxY - bottomCornerRadius
            ),
            control: CGPoint(
                x: rect.maxX - topCornerRadius,
                y: rect.maxY
            )
        )

        if wing > 0 {
            let head = rect.maxX - wing - topCornerRadius
            let side = rect.maxX - topCornerRadius
            path.addLine(to: CGPoint(x: side, y: shoulder + outer))
            path.addQuadCurve(to: CGPoint(x: side - outer, y: shoulder), control: CGPoint(x: side, y: shoulder))
            path.addLine(to: CGPoint(x: head + inner, y: shoulder))
            path.addQuadCurve(to: CGPoint(x: head, y: shoulder - inner), control: CGPoint(x: head, y: shoulder))
        }

        path.addLine(
            to: CGPoint(
                x: rect.maxX - wing - topCornerRadius,
                y: rect.minY + topCornerRadius
            )
        )

        path.addQuadCurve(
            to: CGPoint(
                x: rect.maxX - wing,
                y: rect.minY
            ),
            control: CGPoint(
                x: rect.maxX - wing - topCornerRadius,
                y: rect.minY
            )
        )

        path.addLine(
            to: CGPoint(
                x: rect.minX + wing,
                y: rect.minY
            )
        )

        return path
    }
}

#Preview {
    NotchShape(topCornerRadius: 6, bottomCornerRadius: 14)
        .frame(width: 200, height: 32)
        .padding(10)
}
