//
//  ContentView.swift
//  boringNotchApp
//
//  Created by Harsh Vardhan Goswami  on 02/08/24
//  Modified by Richard Kunkli on 24/08/2024.
//

import Combine
import Defaults
import KeyboardShortcuts
import SwiftUI
import SwiftUIIntrospect

@MainActor
struct ContentView: View {
    @EnvironmentObject var vm: BoringViewModel

    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @ObservedObject var musicManager = MusicManager.shared
    @ObservedObject var batteryModel = BatteryStatusViewModel.shared
    @State private var hoverTask: Task<Void, Never>?
    @State private var isHovering: Bool = false
    @State private var anyDropDebounceTask: Task<Void, Never>?

    @State private var gestureProgress: CGFloat = .zero

    @State private var haptics: Bool = false

    @State private var isAssembling: Bool
    /// How far the notch is pulled down as the last pixels hit it.
    @State private var stretch: CGFloat

    init() {
        let isAssembling = BoringViewCoordinator.shared.isAssembling
        _isAssembling = State(initialValue: isAssembling)
        _stretch = State(initialValue: isAssembling ? 1.22 : 1)
    }

    @State private var coverFlight = CoverFlight()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Default(.useMusicVisualizer) var useMusicVisualizer

    @Default(.showPets) private var hasPets

    // Shared interactive spring for movement/resizing to avoid conflicting animations
    private let animationSpring = Animation.interactiveSpring(response: 0.38, dampingFraction: 0.8, blendDuration: 0)

    private var topCornerRadius: CGFloat {
       ((vm.notchState == .open) && Defaults[.cornerRadiusScaling])
                ? cornerRadiusInsets.opened.top
                : cornerRadiusInsets.closed.top
    }

    private var currentNotchShape: NotchShape {
        NotchShape(
            topCornerRadius: topCornerRadius,
            bottomCornerRadius: ((vm.notchState == .open) && Defaults[.cornerRadiusScaling])
                ? cornerRadiusInsets.opened.bottom
                : cornerRadiusInsets.closed.bottom,
            wing: wing,
            wingTop: wingTop
        )
    }

    /// The song's name below the closed notch.
    private var showsSneakPeek: Bool {
        coordinator.isSneakPeekShown && vm.notchState == .closed && !vm.hideOnClosed && Defaults[.sneakPeekStyles] == .standard
    }

    private var screen: NSScreen? { vm.screenUUID.flatMap(NSScreen.screen(withUUID:)) ?? NSScreen.main }

    /// How far the open notch reaches out on each side, below the menu bar.
    private var wing: CGFloat {
        vm.notchState == .open ? max(0, (vm.notchSize.width - notchHeadWidth) / 2) : 0
    }

    /// The queue and the apps need the whole notch.
    private var showsPets: Bool { hasPets && coordinator.currentView != .dock && !vm.isShowingQueue }

    /// Without a camera there is an empty middle, and the two play there while the notch is closed.
    @ViewBuilder
    private var petsInGap: some View {
        if hasPets && (screen?.safeAreaInsets.top ?? 0) == 0 && vm.effectiveClosedNotchHeight >= CGFloat(PetScene.height) && !coordinator.expandingView.show {
            PetView(pixelSize: 1).padding(.bottom, max(0, (vm.effectiveClosedNotchHeight - CGFloat(PetScene.height)) / 2))
        }
    }

    private var wingTop: CGFloat {
        max(24, vm.effectiveClosedNotchHeight, screen.map { $0.frame.maxY - $0.visibleFrame.maxY } ?? 0)
    }

    private var computedChinWidth: CGFloat {
        var chinWidth: CGFloat = vm.closedNotchSize.width

        if coordinator.expandingView.type == .battery && coordinator.expandingView.show
            && vm.notchState == .closed && Defaults[.showPowerStatusNotifications]
        {
            chinWidth = 640
        } else if (!coordinator.expandingView.show || coordinator.expandingView.type == .music)
            && vm.notchState == .closed && (musicManager.isPlaying || !musicManager.isPlayerIdle)
            && coordinator.musicLiveActivityEnabled && !vm.hideOnClosed
        {
            chinWidth += (2 * closedSideWidth + 20)
        } else if !coordinator.expandingView.show && vm.notchState == .closed && !vm.hideOnClosed {
            chinWidth += (2 * closedSideWidth + 20)
        }

        return chinWidth
    }

    private let closedSpacing: CGFloat = 8

    private var closedSideWidth: CGFloat { vm.closedSideWidth }

    private var hasSong: Bool { musicManager.isPlaying || !musicManager.isPlayerIdle }

    /// The song's name and artist on both sides of the camera.
    private var showsInlineSneakPeek: Bool {
        coordinator.expandingView.show && coordinator.expandingView.type == .music && Defaults[.sneakPeekStyles] == .inline
    }

    private var closedMiddleWidth: CGFloat {
        showsInlineSneakPeek && vm.notchState == .closed ? 380 : vm.closedNotchSize.width - cornerRadiusInsets.closed.top
    }

    /// From the middle of the notch to the middle of either side of the closed one.
    private var closedSideOffset: CGFloat { closedMiddleWidth / 2 + closedSpacing + closedSideWidth / 2 }

    /// Whether the closed notch shows the song, or would if it were closed now.
    private var showsClosedSong: Bool {
        (!coordinator.expandingView.show || coordinator.expandingView.type == .music) && hasSong
            && coordinator.musicLiveActivityEnabled && !vm.hideOnClosed && !coordinator.helloAnimationRunning
    }

    private var showsClock: Bool {
        guard !coordinator.helloAnimationRunning else { return false }
        return vm.notchState == .open || showsClosedSong || (!coordinator.expandingView.show && !vm.hideOnClosed)
    }

    /// Stacks the day above the time whenever the notch is open or a song uses the left side.
    private var clockIsStacked: Bool {
        vm.notchState == .open || showsClosedSong
    }

    /// Other pages and the queue have no cover to fly to.
    private var coverIsAway: Bool {
        vm.notchState == .open && coordinator.currentView == .home && !vm.isShowingQueue && !reduceMotion
    }

    /// The clock and the cover are in both the closed and the open notch. They are drawn once, on top of both,
    /// so the day glides across to join the time and the cover flies to its place in Home.
    private var staysOnTop: some View {
        ZStack(alignment: .top) {
            DayAndTime(sideOffset: closedSideOffset, sideWidth: closedSideWidth, isStacked: clockIsStacked)
                .frame(height: vm.notchState == .open ? max(24, vm.effectiveClosedNotchHeight) : vm.effectiveClosedNotchHeight)
                .opacity(showsClock ? 1 : 0)
                .animation(vm.notchState == .open ? Motion.notchOpen : Motion.notchClose, value: clockIsStacked)
            FlyingCover(
                flight: coverFlight,
                side: max(0, vm.effectiveClosedNotchHeight - 12),
                // Left of the bars, with their spacing of 6
                x: -closedSideOffset - (max(0, vm.effectiveClosedNotchHeight - 12) + 6) / 2,
                isAway: coverIsAway,
                isShown: showsClosedSong && (vm.notchState == .closed || coverIsAway))
        }
        .allowsHitTesting(false)
    }

    /// The day, the time and the song come once the black behind them is whole.
    private var shownOnceAssembled: some ViewModifier { ShownOnceAssembled(isAssembling: isAssembling) }

    var body: some View {
        // Calculate scale based on gesture progress only
        let gestureScale: CGFloat = {
            guard gestureProgress != 0 else { return 1.0 }
            let scaleFactor = 1.0 + gestureProgress * 0.01
            return max(0.6, scaleFactor)
        }()
        
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                let mainLayout = NotchLayout()
                    .modifier(shownOnceAssembled)
                    .frame(alignment: .top)
                    .padding(
                        .horizontal,
                        vm.notchState == .open
                        ? Defaults[.cornerRadiusScaling]
                        ? (cornerRadiusInsets.opened.top) : (cornerRadiusInsets.opened.bottom)
                        : cornerRadiusInsets.closed.bottom
                    )
                    .padding([.horizontal, .bottom], vm.notchState == .open ? 12 : 0)
                    .background {
                        ZStack {
                            Color.black
                            Aurora(cover: musicManager.albumArt, isShown: vm.notchState == .open && musicManager.isPlaying)
                        }
                    }
                    .overlay(alignment: .top) { staysOnTop.modifier(shownOnceAssembled) }
                    .clipShape(currentNotchShape)
                    .overlay {
                        EdgeLight(
                            shape: currentNotchShape,
                            color: musicManager.isPlaying ? Color(nsColor: musicManager.avgColor.vivid) : .white,
                            isOpen: vm.notchState == .open)
                    }
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(.black)
                            .frame(height: 1)
                            .padding(.horizontal, topCornerRadius + wing)
                    }
                    .shadow(
                        color: ((vm.notchState == .open || isHovering) && Defaults[.enableShadow])
                            ? .black.opacity(0.7) : .clear, radius: Defaults[.cornerRadiusScaling] ? 6 : 4
                    )
                    .padding(
                        .bottom,
                        vm.effectiveClosedNotchHeight == 0 ? 10 : 0
                    )
                    .scaleEffect(y: stretch, anchor: .top)
                    .opacity(isAssembling ? 0 : 1)
                    .overlay {
                        if isAssembling {
                            GeometryReader { geometry in
                                // Without the curves beside the notch
                                let size = CGSize(width: geometry.size.width - 2 * topCornerRadius, height: vm.effectiveClosedNotchHeight)
                                AssemblingNotch(size: size, corner: cornerRadiusInsets.closed.bottom, start: coordinator.assemblyStart)
                                    .frame(width: geometry.size.width + 700, height: 330)
                                    .offset(x: -350)
                            }
                        }
                    }
                
                mainLayout
                    // Leans out gently to meet the pointer before it opens
                    .scaleEffect(isHovering && vm.notchState == .closed ? 1.03 : 1, anchor: .top)
                    .animation(Motion.notchHover, value: isHovering)
                    .frame(width: vm.notchState == .open ? vm.notchSize.width : nil, height: vm.notchState == .open ? vm.notchSize.height : nil, alignment: .top)
                    .animation(
                        vm.notchState == .open ? Motion.notchOpen : Motion.notchClose,
                        value: vm.notchState)
                    .animation(.smooth, value: gestureProgress)
                    // Without the space beside the menu bar, or its menus would open behind the notch
                    .contentShape(NotchShape(topCornerRadius: 0, bottomCornerRadius: 0, wing: wing, wingTop: wingTop))
                    .onHover { hovering in
                        handleHover(hovering)
                    }
                    .onTapGesture {
                        if vm.notchState == .closed { openFromPointer() }
                    }
                    .conditionalModifier(Defaults[.enableGestures]) { view in
                        view
                            .panGesture(direction: .down) { translation, phase in
                                handleDownGesture(translation: translation, phase: phase)
                            }
                    }
                    .conditionalModifier(Defaults[.closeGestureEnabled] && Defaults[.enableGestures]) { view in
                        view
                            .panGesture(direction: .up) { translation, phase in
                                handleUpGesture(translation: translation, phase: phase)
                            }
                    }
                    .onReceive(NotificationCenter.default.publisher(for: .sharingDidFinish)) { _ in
                        closeIfLeft()
                    }
                    .onChange(of: vm.notchState) { _, newState in
                        if newState == .open {
                            coverFlight.opened(flies: coverIsAway && showsClosedSong)
                        } else {
                            coverFlight.closed()
                        }
                        if newState == .closed && isHovering {
                            withAnimation {
                                isHovering = false
                            }
                        }
                    }
                    .onChange(of: vm.isBatteryPopoverActive) {
                        closeIfLeft()
                    }
                    .sensoryFeedback(.alignment, trigger: haptics)
                    .contextMenu {
                        Button("Settings") {
                            DispatchQueue.main.async {
                                SettingsWindowController.shared.showWindow()
                            }
                        }
                        .keyboardShortcut(KeyEquivalent(","), modifiers: .command)
                    }
                if vm.chinHeight > 0 {
                    Rectangle()
                        .fill(Color.black.opacity(0.01))
                        .frame(width: computedChinWidth, height: vm.chinHeight)
                }
            }
        }
        .padding(.bottom, 8)
        .frame(maxWidth: windowSize.width, maxHeight: windowSize.height, alignment: .top)
        .coordinateSpace(.named(CoverFlight.space))
        .compositingGroup()
        .scaleEffect(
            x: gestureScale,
            y: gestureScale,
            anchor: .top
        )
        .animation(.smooth, value: gestureProgress)
        // The window is larger than the notch; files must not be caught any further out than its head
        .background(alignment: .top) {
            dragDetector.frame(width: notchHeadWidth, height: openNotchSize.height + shadowPadding)
        }
        .preferredColorScheme(.dark)
        .task {
            guard isAssembling else { return }
            try? await Task.sleep(for: .seconds(coordinator.assemblyStart.addingTimeInterval(Moon.assembly).timeIntervalSinceNow))
            isAssembling = false
            withAnimation(.spring(response: 0.32, dampingFraction: 0.4)) { stretch = 1 }
        }
        .environmentObject(vm)
        .translatesTimedText(isOpen: vm.notchState == .open)
        .onChange(of: coordinator.currentView) { oldView, newView in
            // Home and the shelf tell their size themselves
            if [oldView, newView].contains(where: { [.dock, .brightness, .usage].contains($0) }) {
                withAnimation(Motion.glide) { vm.resizeToPage() }
            }
        }
        .onChange(of: vm.anyDropZoneTargeting) { _, isTargeted in
            anyDropDebounceTask?.cancel()

            if isTargeted {
                if vm.notchState == .closed && Defaults[.boringShelf] {
                    coordinator.currentView = .shelf
                    doOpen()
                }
                return
            }

            anyDropDebounceTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }

                if vm.dropEvent {
                    vm.dropEvent = false
                    return
                }

                vm.dropEvent = false
                if !SharingStateManager.shared.preventNotchClose {
                    doClose()
                }
            }
        }
    }

    @ViewBuilder
    func NotchLayout() -> some View {
        VStack(alignment: .leading) {
            VStack(alignment: .leading) {
                if coordinator.helloAnimationRunning {
                    Spacer()
                    HelloAnimation(onFinish: {
                        vm.closeHello()
                    }).frame(
                        width: getClosedNotchSize().width,
                        height: 80
                    )
                    .padding(.top, 40)
                    Spacer()
                } else {
                    if coordinator.expandingView.type == .battery && coordinator.expandingView.show
                        && vm.notchState == .closed && Defaults[.showPowerStatusNotifications]
                    {
                        HStack(spacing: 0) {
                            HStack {
                                Text(batteryModel.statusText)
                                    .font(.subheadline)
                                    .foregroundStyle(.white)
                            }

                            Rectangle()
                                .fill(.black)
                                .frame(width: vm.closedNotchSize.width + 10)

                            HStack {
                                BoringBatteryView(
                                    batteryWidth: 30,
                                    isCharging: batteryModel.isCharging,
                                    isInLowPowerMode: batteryModel.isInLowPowerMode,
                                    isPluggedIn: batteryModel.isPluggedIn,
                                    levelBattery: batteryModel.levelBattery,
                                    isForNotification: true
                                )
                            }
                            .frame(width: 76, alignment: .trailing)
                        }
                        .frame(height: vm.effectiveClosedNotchHeight, alignment: .center)
                      } else if vm.notchState == .closed && showsClosedSong {
                          MusicLiveActivity()
                              .frame(alignment: .center)
                              .transition(.blurReplace)
                      } else if !coordinator.expandingView.show && vm.notchState == .closed && !vm.hideOnClosed {
                          ClockLiveActivity()
                              .transition(.blurReplace)
                       } else if vm.notchState == .open {
                           BoringHeader()
                               .frame(height: max(24, vm.effectiveClosedNotchHeight))
                               .padding(.horizontal, wing)
                               .opacity(gestureProgress != 0 ? 1.0 - min(abs(gestureProgress) * 0.1, 0.3) : 1.0)
                               .transition(
                                   .asymmetric(
                                       insertion: .opacity.animation(.easeOut(duration: 0.20)),
                                       removal: .opacity.animation(.easeIn(duration: 0.10))
                                   )
                               )
                       } else {
                           Rectangle().fill(.clear).frame(width: vm.closedNotchSize.width - 20, height: vm.effectiveClosedNotchHeight)
                       }

                      if showsSneakPeek {
                          HStack(alignment: .center) {
                              Image(systemName: "music.note")
                              GeometryReader { geo in
                                  MarqueeText(.constant(musicManager.songTitle + " - " + musicManager.artistName),  textColor: Defaults[.playerColorTinting] ? Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.6) : .gray, minDuration: 1, frameWidth: geo.size.width)
                              }
                          }
                          .foregroundStyle(.gray)
                          .padding(.bottom, 10)
                      }
                  }
              }
              .conditionalModifier(showsSneakPeek) { view in
                  view
                      .fixedSize()
              }
              .zIndex(2)
            if vm.notchState == .open {
                // On top of each other, so the pages pass without pushing one another
                ZStack(alignment: .top) {
                    switch coordinator.currentView {
                    case .home:
                        NotchHomeView(coverFlight: coverFlight)
                            .transition(.drift(x: -70))
                    case .shelf:
                        ShelfView()
                            .transition(.drift(x: 70))
                    case .brightness:
                        BrightnessView()
                            .transition(.drift(x: 70))
                    case .usage:
                        UsageView()
                            .transition(.drift(x: 70))
                    case .dock:
                        DockView(
                            onCount: { count, isFolder, drop in
                                withAnimation(Motion.glide) {
                                    var size = DockNotchSize.fitting(
                                        count, isFolder: isFolder, on: screen?.frame.width ?? openNotchSize.width)
                                    size.height += drop
                                    vm.resizeDock(to: size)
                                }
                            },
                            // None, rather than nil, so it does not ask for the permission either
                            windows: { await Defaults[.showAppWindows] ? XPCHelperClient.shared.windows(of: $0, isBrowser: $1) : [] },
                            goTo: { process, window, tab in
                                // Out of the way of what was asked for
                                doClose()
                                Task {
                                    await XPCHelperClient.shared.showWindow(window, tab: tab, of: process.processIdentifier)
                                    guard let url = process.bundleURL else { return }
                                    _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                                }
                            },
                            permissionPage: XPCHelperClient.accessibilityPage,
                            askPermission: { XPCHelperClient.shared.requestAccessibilityAuthorization(for: $0.bundleIdentifier, opensSettings: $1) }
                        )
                            .transition(.drift(x: 70))
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.bottom, showsPets ? petStripHeight : 0)
                .overlay(alignment: .bottom) {
                    // Down to just above the notch's edge
                    if showsPets { PetView(pixelSize: 2).offset(y: 8).transition(.opacity) }
                }
                .transition(.notchContent)
                .zIndex(1)
                .allowsHitTesting(vm.notchState == .open)
                .opacity(gestureProgress != 0 ? 1.0 - min(abs(gestureProgress) * 0.1, 0.3) : 1.0)
            }
        }
        .onDrop(of: [.fileURL, .url, .utf8PlainText, .plainText, .data], delegate: GeneralDropTargetDelegate(isTargeted: $vm.generalDropTargeting))
    }

    func ClockLiveActivity() -> some View {
        HStack(spacing: closedSpacing) {
            Color.clear.frame(width: closedSideWidth)
            Rectangle()
                .fill(.black)
                .frame(width: vm.closedNotchSize.width - cornerRadiusInsets.closed.top)
                .overlay(alignment: .bottom) { petsInGap }
            Color.clear.frame(width: closedSideWidth)
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .frame(height: vm.effectiveClosedNotchHeight)
    }

    @ViewBuilder
    func MusicLiveActivity() -> some View {
        HStack(spacing: closedSpacing) {
            HStack(spacing: 6) {
                Color.clear.frame(width: max(0, vm.effectiveClosedNotchHeight - 12))

                HStack {
                    if useMusicVisualizer {
                        Rectangle()
                            .fill(
                                Defaults[.coloredSpectrogram]
                                    ? Color(nsColor: musicManager.avgColor).gradient
                                    : Color.gray.gradient
                            )
                            .frame(width: 50, alignment: .center)
                            .mask {
                                AudioSpectrumView(isPlaying: $musicManager.isPlaying)
                                    .frame(width: 16, height: 12)
                            }
                    } else {
                        LottieAnimationContainer()
                            .frame(width: max(0, vm.effectiveClosedNotchHeight - 12), height: max(0, vm.effectiveClosedNotchHeight - 12))
                            .clipped()
                    }
                }
                .frame(
                    width: max(0, vm.effectiveClosedNotchHeight - 12),
                    height: max(0, vm.effectiveClosedNotchHeight - 12),
                    alignment: .center
                )
            }
            .frame(width: closedSideWidth)

            Rectangle()
                .fill(.black)
                .overlay(
                    HStack(alignment: .top) {
                        if coordinator.expandingView.show
                            && coordinator.expandingView.type == .music
                        {
                            MarqueeText(
                                .constant(musicManager.songTitle),
                                textColor: Defaults[.coloredSpectrogram]
                                    ? Color(nsColor: musicManager.avgColor) : Color.gray,
                                minDuration: 0.4,
                                frameWidth: 100
                            )
                            .opacity(
                                (coordinator.expandingView.show
                                    && Defaults[.sneakPeekStyles] == .inline)
                                    ? 1 : 0
                            )
                            Spacer(minLength: vm.closedNotchSize.width)
                            // Song Artist
                            Text(musicManager.artistName)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .foregroundStyle(
                                    Defaults[.coloredSpectrogram]
                                        ? Color(nsColor: musicManager.avgColor)
                                        : Color.gray
                                )
                                .opacity(
                                    (coordinator.expandingView.show
                                        && coordinator.expandingView.type == .music
                                        && Defaults[.sneakPeekStyles] == .inline)
                                        ? 1 : 0
                                )
                        }
                    }
                )
                .frame(width: closedMiddleWidth)
                .overlay(alignment: .bottom) { petsInGap }
                // Or the artist's name slides over the time as the notch narrows again
                .clipped()

            Color.clear.frame(width: closedSideWidth)
        }
        .frame(
            height: vm.effectiveClosedNotchHeight,
            alignment: .center
        )
    }

    @ViewBuilder
    var dragDetector: some View {
        if Defaults[.boringShelf] && vm.notchState == .closed {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        .onDrop(of: [.fileURL, .url, .utf8PlainText, .plainText, .data], isTargeted: $vm.dragDetectorTargeting) { providers in
            vm.dropEvent = true
            ShelfStateViewModel.shared.load(providers)
            return true
        }
        } else {
            EmptyView()
        }
    }

    /// Opens Home from the left half of the closed notch and Apps from the right.
    private func openFromPointer() {
        let keepShelf = Defaults[.boringShelf] && !ShelfStateViewModel.shared.isEmpty && Defaults[.openShelfByDefault]
        if !keepShelf && !coordinator.openLastTabByDefault {
            coordinator.currentView = vm.page()
        }
        doOpen()
    }

    private func doOpen() {
        withAnimation(Motion.notchOpen) {
            vm.open()
        }
    }

    private func doClose() {
        withAnimation(Motion.notchClose) {
            vm.close()
        }
    }

    /// Closes the notch once something that held it open is done, unless the pointer is back.
    private func closeIfLeft() {
        guard vm.notchState == .open, !isHovering, !vm.isBatteryPopoverActive else { return }
        hoverTask?.cancel()
        hoverTask = Task {
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled, vm.notchState == .open, !isHovering, !vm.isBatteryPopoverActive,
                  !SharingStateManager.shared.preventNotchClose else { return }
            doClose()
        }
    }

    // MARK: - Hover Management

    private func handleHover(_ hovering: Bool) {
        if coordinator.firstLaunch || isAssembling { return }
        hoverTask?.cancel()
        
        if hovering {
            vm.pointerEntered()
            withAnimation(animationSpring) {
                isHovering = true
            }
            
            if vm.notchState == .closed && Defaults[.enableHaptics] {
                haptics.toggle()
            }
            
            guard vm.notchState == .closed,
                  !coordinator.isSneakPeekShown,
                  Defaults[.openNotchOnHover] else { return }
            
            hoverTask = Task {
                try? await Task.sleep(for: .seconds(Defaults[.minimumHoverDuration]))
                guard !Task.isCancelled else { return }
                
                await MainActor.run {
                    guard self.vm.notchState == .closed,
                          self.isHovering,
                          !self.coordinator.isSneakPeekShown else { return }
                    
                    self.openFromPointer()
                }
            }
        } else {
            // The queue's icons sit at the edge, so give a pointer that overshoots them time to come back.
            // One that cuts the corner beside the menu bar, from a tab to the page below, needs a little too.
            let grace = vm.notchState == .closed ? 100 : vm.isShowingQueue ? QueueNotchSize.grace : 300
            hoverTask = Task {
                // The pointer leaves for an open menu, which belongs to the notch
                repeat { try? await Task.sleep(for: .milliseconds(grace)) }
                while RunLoop.main.currentMode == .eventTracking && !Task.isCancelled
                // A brightness slider or a dragged app may still be held outside the notch
                var wasHeld = false
                while [.brightness, .dock].contains(coordinator.currentView), NSEvent.pressedMouseButtons & 1 != 0, !Task.isCancelled {
                    wasHeld = true
                    try? await Task.sleep(for: .milliseconds(100))
                }
                // Let go back inside, where macOS tells of the pointer again only once it moves
                if wasHeld, vm.isMouseHovering() { return }
                // The queue shrank back to Home under the pointer: stay open until it moves off or clicks something else
                while vm.isPointerLeftBehind, NSEvent.pressedMouseButtons == 0, !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(50))
                }
                guard !Task.isCancelled else { return }
                
                await MainActor.run {
                    withAnimation(animationSpring) {
                        self.isHovering = false
                    }
                    
                    if self.vm.notchState == .open && !self.vm.isBatteryPopoverActive && !SharingStateManager.shared.preventNotchClose {
                        self.doClose()
                    }
                }
            }
        }
    }

    // MARK: - Gesture Handling

    private func handleDownGesture(translation: CGFloat, phase: NSEvent.Phase) {
        guard vm.notchState == .closed else { return }

        if phase == .ended {
            withAnimation(animationSpring) { gestureProgress = .zero }
            return
        }

        withAnimation(animationSpring) {
            gestureProgress = (translation / Defaults[.gestureSensitivity]) * 20
        }

        if translation > Defaults[.gestureSensitivity] {
            if Defaults[.enableHaptics] {
                haptics.toggle()
            }
            withAnimation(animationSpring) {
                gestureProgress = .zero
            }
            openFromPointer()
        }
    }

    private func handleUpGesture(translation: CGFloat, phase: NSEvent.Phase) {
        guard vm.notchState == .open && !vm.isHoveringQueue else { return }
        // Scrolls an open folder instead
        guard coordinator.currentView != .dock || vm.notchSize.height <= DockNotchSize.barHeight else { return }

        withAnimation(animationSpring) {
            gestureProgress = (translation / Defaults[.gestureSensitivity]) * -20
        }

        if phase == .ended {
            withAnimation(animationSpring) {
                gestureProgress = .zero
            }
        }

        if translation > Defaults[.gestureSensitivity] {
            withAnimation(animationSpring) {
                isHovering = false
            }
            if !SharingStateManager.shared.preventNotchClose { 
                gestureProgress = .zero
                doClose()
            }

            if Defaults[.enableHaptics] {
                haptics.toggle()
            }
        }
    }
}

struct GeneralDropTargetDelegate: DropDelegate {
    @Binding var isTargeted: Bool

    func dropEntered(info: DropInfo) {
        isTargeted = true
    }

    func dropExited(info: DropInfo) {
        isTargeted = false
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        return DropProposal(operation: .cancel)
    }

    func performDrop(info: DropInfo) -> Bool {
        return false
    }
}

#Preview {
    let vm = BoringViewModel()
    vm.open()
    return ContentView()
        .environmentObject(vm)
        .frame(width: vm.notchSize.width, height: vm.notchSize.height)
}
