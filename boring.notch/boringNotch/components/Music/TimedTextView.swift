//
//  TimedTextView.swift
//  boringNotch
//

import NaturalLanguage
import SwiftUI
import Translation

/// What is being said or sung, with the Thai below it. Keeps its height while nothing is, so the page does not jump.
struct TimedTextView: View {
    static let height: CGFloat = 32

    @ObservedObject private var music = MusicManager.shared

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.25, paused: !music.isPlaying)) { timeline in
            let shown = music.timedText.shown(at: music.estimatedPlaybackPosition(at: timeline.date))
            let asksForLanguage = music.timedText.needsThai && music.needsLanguage
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.offset) { index, text in
                    Text(text)
                        .font(.system(size: 12, weight: index == 0 ? .medium : .regular))
                        .foregroundStyle(index == 0 ? .white : Color(white: 0.72))
                        // Alone, a long line may take the place of the other
                        .lineLimit(shown.count == 1 && !asksForLanguage ? 2 : 1)
                        .minimumScaleFactor(0.65)
                }
                if asksForLanguage {
                    Button { music.languageRequests += 1 } label: {
                        Label("กดโหลดภาษาเพื่อดูคำแปลไทย", systemImage: "arrow.down.circle")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(white: 0.72))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: Self.height)
        }
    }
}

extension View {
    /// Has this Mac translate what the player had no Thai for. Belongs to a view that stays when the notch
    /// closes, as macOS puts its question about downloading a language on it.
    @ViewBuilder
    func translatesTimedText(isOpen: Bool) -> some View {
        if #available(macOS 15, *) { modifier(TimedTextTranslation(isOpen: isOpen)) } else { self }
    }
}

@available(macOS 15, *)
private struct TimedTextTranslation: ViewModifier {
    let isOpen: Bool

    @ObservedObject private var music = MusicManager.shared
    @State private var configuration: TranslationSession.Configuration?
    @State private var lines: [TimedLine] = []
    /// The language of what plays.
    @State private var source: Locale.Language?
    private static let thai = Locale.Language(identifier: "th")
    /// Asked for once each time the notch is started, so a no stays a no until the button is pressed.
    @MainActor private static var askedLanguages: Set<Locale.Language> = []

    func body(content: Content) -> some View {
        content
            .task(id: isOpen && music.timedText.needsThai ? music.timedText.lines : []) {
                await prepare(music.timedText)
            }
            .onChange(of: music.languageRequests) {
                if isOpen, let source { start(music.timedText, from: source) }
            }
            .translationTask(configuration) { await translate(with: $0) }
    }

    private func prepare(_ text: TimedText) async {
        guard isOpen, text.needsThai else { return }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text.lines.prefix(200).map(\.text).joined(separator: "\n"))
        guard let name = recognizer.dominantLanguage, name != .thai else { return }
        let source = Locale.Language(identifier: name.rawValue)
        self.source = source
        // The download goes on after macOS's question is closed, so look until it is done
        while music.timedText.needsThai {
            let status = await LanguageAvailability().status(from: source, to: Self.thai)
            guard !Task.isCancelled, status != .unsupported else { return }
            music.needsLanguage = status == .supported
            let isRunning = lines == text.lines
            if status == .installed && !isRunning { return start(text, from: source) }
            if status == .supported && Self.askedLanguages.insert(source).inserted { start(text, from: source) }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
        }
    }

    private func start(_ text: TimedText, from source: Locale.Language) {
        lines = text.lines
        if configuration?.source == source {
            configuration?.invalidate()
        } else {
            configuration = .init(source: source, target: Self.thai)
        }
    }

    private func translate(with session: TranslationSession) async {
        let lines = lines
        // From the line that plays, as a long video takes a while
        let now = lines.lastIndex { $0.start <= music.estimatedPlaybackPosition() } ?? 0
        var rest = lines[now...] + lines[..<now]
        while !rest.isEmpty {
            let part = Array(rest.prefix(40))
            rest = rest.dropFirst(part.count)
            guard music.timedText.lines == lines,
                  let answers = try? await session.translations(from: part.map { .init(sourceText: $0.text) }) else { break }
            let thai = zip(part, answers).map { TimedLine(start: $0.start, end: $0.end, text: $1.targetText) }
            music.addThai(thai, to: lines, isLast: rest.isEmpty)
        }
        // Lets a song that was left halfway be translated when it comes back
        if self.lines == lines { self.lines = [] }
    }
}
