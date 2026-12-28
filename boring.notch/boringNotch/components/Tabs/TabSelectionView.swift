//
//  TabSelectionView.swift
//  boringNotch
//
//  Created by Hugo Persson on 2024-08-25.
//

import SwiftUI

struct TabModel: Identifiable {
    let id = UUID()
    let label: String
    let icon: String
    let view: NotchViews
}

/// From left to right, so Home is the one beside the camera, where the pointer comes in.
let tabs = [
    TabModel(label: "Shelf", icon: "tray.fill", view: .shelf),
    TabModel(label: "Brightness", icon: "sun.max.fill", view: .brightness),
    TabModel(label: "AI usage", icon: "gauge.with.dots.needle.50percent", view: .usage),
    TabModel(label: "Apps", icon: "square.grid.2x2.fill", view: .dock),
    TabModel(label: "Home", icon: "house.fill", view: .home)
]

var shownTabs: [TabModel] { tabs.filter(\.view.isShown) }

struct TabSelectionView: View {
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @Namespace var animation
    var body: some View {
        HStack(spacing: 0) {
            ForEach(shownTabs) { tab in
                    TabButton(label: tab.label, icon: tab.icon, selected: coordinator.currentView == tab.view, openSides: openSides(of: tab)) {
                        withAnimation(Motion.glide) {
                            coordinator.currentView = tab.view
                        }
                    }
                    .foregroundStyle(tab.view == coordinator.currentView ? .white : .gray)
                    .background {
                        Group {
                            if tab.view == coordinator.currentView {
                                Capsule()
                                    .fill(coordinator.currentView == tab.view ? Color(nsColor: .secondarySystemFill) : Color.clear)
                                    .matchedGeometryEffect(id: "capsule", in: animation)
                            } else {
                                Capsule()
                                    .fill(coordinator.currentView == tab.view ? Color(nsColor: .secondarySystemFill) : Color.clear)
                                    .matchedGeometryEffect(id: "capsule", in: animation)
                                    .hidden()
                            }
                        }
                        .frame(height: 26)
                    }
            }
        }
    }

    private func openSides(of tab: TabModel) -> Edge.Set {
        var sides: Edge.Set = []
        if tab.id == shownTabs.first?.id { sides.insert(.leading) }
        if tab.id == shownTabs.last?.id { sides.insert(.trailing) }
        return sides
    }
}

#Preview {
    BoringHeader().environmentObject(BoringViewModel())
}
