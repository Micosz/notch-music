// Checks that the music bars in the closed notch stop their timer once they are taken off the screen. Run from the repo root:
// swiftc -o /tmp/music-bars-check checks/music-bars/main.swift boringNotch/components/Music/MusicVisualizer.swift && /tmp/music-bars-check
import AppKit

_ = NSApplication.shared
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 40), styleMask: .borderless, backing: .buffered, defer: true)

/// Processor time this process has used, in milliseconds.
func processorTime() -> Double {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    let seconds = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
    let microseconds = Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec)
    return seconds * 1000 + microseconds / 1000
}

/// Whether a timer is due within the 0.3 seconds that the bars wait between two moves.
func hasTimer() -> Bool {
    RunLoop.main.run(until: Date() + 0.05)
    let next = CFRunLoopGetNextTimerFireDate(CFRunLoopGetMain(), .defaultMode)
    return next > 0 && next < CFAbsoluteTimeGetCurrent() + 0.35
}

func showBars(_ count: Int, thenRemove: Bool) {
    autoreleasepool {
        for _ in 0..<count {
            let bars = AudioSpectrum()
            window.contentView!.addSubview(bars)
            bars.setPlaying(true)
            if thenRemove { bars.removeFromSuperview() }
        }
    }
}

precondition(!hasTimer(), "no timer before the bars are there")
showBars(1, thenRemove: false)
precondition(hasTimer(), "the bars move while music plays")
let bars = window.contentView!.subviews[0] as! AudioSpectrum
bars.setPlaying(false)
precondition(!hasTimer(), "the bars rest while music is paused")
bars.setPlaying(true)
bars.removeFromSuperview()
let isLeftBehind = hasTimer()
window.contentView!.addSubview(bars)
precondition(hasTimer(), "the bars move again when they come back")
bars.removeFromSuperview()

showBars(500, thenRemove: true)
let start = processorTime()
RunLoop.main.run(until: Date() + 5)
print("500 removed bars use \(String(format: "%.1f", processorTime() - start)) ms of processor time in 5 s")
precondition(!isLeftBehind && !hasTimer(), "removed bars leave no timer behind")
