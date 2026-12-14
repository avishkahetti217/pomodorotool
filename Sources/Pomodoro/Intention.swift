import AppKit
import SwiftUI

/// The "what will you get done this session?" box. A Spotlight-style, non-activating panel
/// like the notepad, so answering doesn't pull you out of the app you're working in.
@MainActor
final class IntentionController: NSObject, NSWindowDelegate {
    private let timer: PomodoroTimer
    private var panel: WidgetPanel?

    init(timer: PomodoroTimer) {
        self.timer = timer
    }

    /// `startAfter`: pressing Return also starts the focus session.
    func ask(startAfter: Bool) {
        close()
        let view = IntentionPromptView(
            initial: timer.hasIntention ? timer.intention : (timer.carriedIntention ?? ""),
            startAfter: startAfter,
            onSave: { [weak self] text in
                guard let self else { return }
                self.timer.intention = text.trimmingCharacters(in: .whitespacesAndNewlines)
                self.timer.carriedIntention = nil
                self.close()
                if startAfter { self.timer.start() }
            },
            onCancel: { [weak self] in self?.close() }
        )
        let host = FirstMouseHostingView(rootView: view)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)

        let panel = WidgetPanel(size: size)
        panel.contentView = host
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.becomesKeyOnlyIfNeeded = false
        panel.delegate = self

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: area.midX - size.width / 2,
                                         y: area.minY + area.height * 0.68))
        }
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
    }

    private func close() {
        guard let panel else { return }
        self.panel = nil
        panel.delegate = nil
        panel.orderOut(nil)
    }

    /// Clicking elsewhere dismisses it without starting.
    func windowDidResignKey(_ notification: Notification) {
        close()
    }
}

struct IntentionPromptView: View {
    let startAfter: Bool
    let onSave: (String) -> Void
    let onCancel: () -> Void
    @State private var text: String
    @FocusState private var focused: Bool

    init(initial: String, startAfter: Bool, onSave: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.startAfter = startAfter
        self.onSave = onSave
        self.onCancel = onCancel
        _text = State(initialValue: initial)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14)
        VStack(alignment: .leading, spacing: 8) {
            Text("By the end of this session I will…")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Image(systemName: "target")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Phase.focus.color)
                TextField("e.g. finish the login form validation", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 18))
                    .focused($focused)
                    .onSubmit { onSave(text) }
                    .onExitCommand(perform: onCancel)
            }
            Text(startAfter ? "↩ start focus  ·  ↩ on empty to start without one  ·  esc cancel"
                            : "↩ save  ·  esc cancel")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(width: 520)
        .background(VisualEffectBackground(cornerRadius: 14))
        .overlay(shape.strokeBorder(Phase.focus.color.opacity(0.35)))
        .clipShape(shape)
        .onAppear {
            DispatchQueue.main.async { focused = true }
        }
    }
}

/// "Did you get it done?" shown on the reward card when the session had an intention.
struct IntentionReview: View {
    let intention: String
    let sessionID: UUID?
    let onAnswered: () -> Void
    @State private var answer: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                Text(intention).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "target").foregroundStyle(Phase.focus.color)
            }
            .font(.caption)

            if let answer {
                Text(answer ? "Nice, logged as done ✓" : "Logged. Carry it into the next one.")
                    .font(.caption)
                    .foregroundStyle(answer ? Phase.shortBreak.color : .secondary)
            } else {
                HStack(spacing: 6) {
                    Text("Got it done?").font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button("Not quite") { record(false) }
                    Button("Yes") { record(true) }
                        .buttonStyle(.borderedProminent)
                        .tint(Phase.shortBreak.color)
                }
                .controlSize(.small)
            }
        }
    }

    private func record(_ achieved: Bool) {
        if let sessionID { AppState.shared.stats.setOutcome(achieved, for: sessionID) }
        withAnimation { answer = achieved }
        if !achieved {
            // Prefill it in the next session's prompt.
            AppState.shared.timer.carriedIntention = intention
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: onAnswered)
    }
}
