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
                    .foregroundStyle(Phase.focusFill)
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
        .overlay(shape.strokeBorder(Phase.focusFill.opacity(0.35)))
        .clipShape(shape)
        .onAppear {
            DispatchQueue.main.async { focused = true }
        }
    }
}

/// What the end-of-session review needs.
struct IntentionReviewRequest {
    let intention: String
    let sessionID: UUID
    let todayCount: Int
    let nextPhase: Phase
    let nextMinutes: Int
}

/// A centered, can't-miss "Did you achieve it?" window shown when a focus session with an
/// intention ends. It stays until answered (Esc answers later), above the break screen too.
@MainActor
final class IntentionReviewController {
    private let stats: StatsStore
    private let timer: PomodoroTimer
    private var panel: WidgetPanel?

    init(stats: StatsStore, timer: PomodoroTimer) {
        self.stats = stats
        self.timer = timer
    }

    func show(_ request: IntentionReviewRequest) {
        close()
        let view = IntentionReviewView(
            request: request,
            onAnswer: { [weak self] achieved in self?.answer(achieved, request) },
            onLater: { [weak self] in self?.close() }
        )
        let host = FirstMouseHostingView(rootView: view)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)

        let panel = WidgetPanel(size: size)
        panel.contentView = host
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.becomesKeyOnlyIfNeeded = false

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: area.midX - size.width / 2,
                                         y: area.midY - size.height / 2 + area.height * 0.08))
        }
        self.panel = panel
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.25
            panel.animator().alphaValue = 1
        }
    }

    private func answer(_ achieved: Bool, _ request: IntentionReviewRequest) {
        stats.setOutcome(achieved, for: request.sessionID)
        // Not done: offer it again as the next session's intention.
        if !achieved { timer.carriedIntention = request.intention }
        // Let the confirmation show for a moment.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in self?.close() }
    }

    private func close() {
        guard let panel else { return }
        self.panel = nil
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.2
            panel.animator().alphaValue = 0
        }, completionHandler: {
            panel.orderOut(nil)
        })
    }
}

struct IntentionReviewView: View {
    let request: IntentionReviewRequest
    let onAnswer: (Bool) -> Void
    let onLater: () -> Void
    @State private var answer: Bool?
    @State private var appeared = false

    private let doneColor = Phase.shortBreak.color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20)
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                Text("Session complete")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.8)
                Text("Did you achieve your goal?")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
            }

            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "target")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Phase.focusFill)
                Text(request.intention)
                    .font(.system(size: 18, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 12).fill(Phase.focusFill.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Phase.focusFill.opacity(0.35)))

            if let answer {
                Label(answer ? "Logged as achieved. Well done!" : "Logged. It'll be suggested for your next session.",
                      systemImage: answer ? "checkmark.seal.fill" : "arrow.uturn.forward.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(answer ? doneColor : .secondary)
                    .frame(height: 44)
                    .transition(.opacity)
            } else {
                HStack(spacing: 12) {
                    Button { record(false) } label: {
                        Label("Not yet", systemImage: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .keyboardShortcut("n", modifiers: [])

                    Button { record(true) } label: {
                        Label("Yes, achieved", systemImage: "checkmark")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(doneColor)
                    .keyboardShortcut(.defaultAction)
                }
                .controlSize(.large)
            }

            HStack {
                Text("\(request.todayCount) \(request.todayCount == 1 ? "pomodoro" : "pomodoros") today · \(request.nextMinutes)-min \(request.nextPhase == .longBreak ? "long break" : request.nextPhase.isBreak ? "break" : "session") next")
                Spacer()
                if answer == nil {
                    Text("↩ yes · N not yet · esc later")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(width: 460)
        .background(VisualEffectBackground(cornerRadius: 20))
        .overlay(shape.strokeBorder(Phase.focusFill.opacity(0.45), lineWidth: 1.5))
        .clipShape(shape)
        .scaleEffect(appeared ? 1 : 0.94)
        .onExitCommand(perform: onLater)
        .onAppear {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { appeared = true }
        }
    }

    private func record(_ achieved: Bool) {
        guard answer == nil else { return }
        withAnimation(.easeOut(duration: 0.2)) { answer = achieved }
        onAnswer(achieved)
    }
}
