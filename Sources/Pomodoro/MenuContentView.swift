import SwiftUI

extension Phase {
    var color: Color {
        switch self {
        case .focus: return Color(red: 0.91, green: 0.30, blue: 0.24)
        case .shortBreak: return Color(red: 0.20, green: 0.66, blue: 0.45)
        case .longBreak: return Color(red: 0.25, green: 0.48, blue: 0.85)
        }
    }

    /// Calm indigo for focus progress. Red reads as urgency and stress when you stare at it for
    /// 25 minutes; indigo is associated with concentration and depth, and stays distinct from
    /// the break colors (green = rest, blue = long recharge).
    static let focusFill = Color(red: 0.38, green: 0.36, blue: 0.86)

    /// The accent used by the floating widget, whose whole card fills with it.
    var widgetColor: Color { self == .focus ? Phase.focusFill : color }
}

/// The popover shown when clicking the menu bar item.
struct MenuContentView: View {
    @EnvironmentObject private var timer: PomodoroTimer
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var stats: StatsStore
    @EnvironmentObject private var notes: NotesStore

    var body: some View {
        VStack(spacing: 14) {
            header
            dial
            cycleDots
            if timer.phase == .focus {
                intentionField
            }
            if let tip = timer.visibleBreakTip {
                breakIdea(tip)
            }
            controls
            commitmentRow
            if !notes.open.isEmpty {
                Divider()
                parkedThoughts
            }
            Divider()
            todaySummary
            if !stats.todaySessions.isEmpty {
                Divider()
                todaysWins
            }
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 290)
    }

    private var header: some View {
        HStack {
            Label(timer.phase.title, systemImage: timer.phase.symbol)
                .font(.headline)
                .foregroundStyle(timer.phase.color)
            Spacer()
            if AppState.shared.focusMode.isOn {
                Image(systemName: "moon.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("macOS Focus is on")
            }
            if timer.isBlockingActive {
                Label("Blocking", systemImage: "hand.raised.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("App blocking is active for this focus session")
            }
        }
    }

    private var dial: some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.18), lineWidth: 10)
            Circle()
                .trim(from: 0, to: timer.progress)
                .stroke(timer.phase.color, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.25), value: timer.progress)
            VStack(spacing: 2) {
                Text(timer.timeString)
                    .font(.system(size: 42, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 170, height: 170)
        .padding(.vertical, 4)
    }

    private var statusText: String {
        switch timer.state {
        case .idle: return "Ready"
        case .running: return timer.phase.isBreak ? "Relax" : "Stay focused"
        case .paused: return "Paused"
        }
    }

    private var cycleDots: some View {
        let total = settings.sessionsBeforeLongBreak
        let current = min(timer.completedInCycle + (timer.phase == .focus ? 1 : 0), total)
        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(0..<total, id: \.self) { i in
                    Circle()
                        .fill(i < timer.completedInCycle ? Phase.focus.color : Color.secondary.opacity(0.25))
                        .frame(width: 9, height: 9)
                }
            }
            Text(cycleCaption(current: max(current, 1), total: total))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func cycleCaption(current: Int, total: Int) -> String {
        switch timer.phase {
        case .longBreak:
            return "Full cycle complete 🎉"
        case .shortBreak:
            let left = timer.sessionsLeftInCycle
            return left == 1 ? "Just 1 more session to a full cycle" : "\(left) more sessions to a full cycle"
        case .focus:
            return "Session \(current) of \(total)"
        }
    }

    private func breakIdea(_ tip: String) -> some View {
        Label {
            Text(tip)
        } icon: {
            Image(systemName: timer.phase == .longBreak ? "figure.walk" : "leaf.fill")
                .foregroundStyle(timer.phase.color)
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(timer.phase.color.opacity(0.1)))
    }

    /// What this focus session is for. Click to set or change it.
    private var intentionField: some View {
        Button {
            AppState.shared.intention.ask(startAfter: false)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "target")
                    .foregroundStyle(Phase.focusFill)
                Text(timer.hasIntention ? timer.intention : "Set an intention for this session…")
                    .foregroundStyle(timer.hasIntention ? Color.primary : Color.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "pencil")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .font(.callout)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(Phase.focusFill.opacity(0.1)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("What will you get done by the end of this session?")
    }

    private var commitmentRow: some View {
        HStack(spacing: 6) {
            Image(systemName: timer.cycleCommitted ? "lock.fill" : "lock.open")
                .foregroundStyle(timer.cycleCommitted ? Phase.focus.color : .secondary)
            Text(timer.cycleCommitted ? "Committed to this full cycle" : "Not committed to this cycle")
                .foregroundStyle(timer.cycleCommitted ? .primary : .secondary)
            Spacer()
            if timer.cycleCommitted {
                Button("End") { timer.endCommitment() }
                    .help("Something came up? Drop the commitment for this cycle. No alarm after breaks.")
            } else {
                Button("Commit") { timer.commitToCycle() }
                    .help("Ring an alarm at the end of each short break until you start the next session")
            }
        }
        .font(.caption)
        .buttonStyle(.borderless)
    }

    private func hint(_ action: HotKeyAction) -> String {
        settings.shortcuts[action.rawValue].map { "  (\($0.display))" } ?? ""
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Button { timer.reset() } label: {
                Image(systemName: "arrow.counterclockwise").frame(width: 22)
            }
            .help("Restart this \(timer.phase.isBreak ? "break" : "session")" + hint(.restart))
            .disabled(timer.state == .idle)

            Button { timer.toggle() } label: {
                Label(timer.primaryActionTitle, systemImage: timer.state == .running ? "pause.fill" : "play.fill")
                    .frame(minWidth: 110)
            }
            .buttonStyle(.borderedProminent)
            .tint(timer.phase.color)
            .keyboardShortcut(.space, modifiers: [])
            .help(timer.primaryActionTitle + hint(.toggle))

            Button { timer.skip() } label: {
                Image(systemName: "forward.end.fill").frame(width: 22)
            }
            .help((timer.phase.isBreak ? "Skip break" : "Skip to break (won't count as completed)") + hint(.skip))
        }
        .controlSize(.large)
    }

    private var todaySummary: some View {
        let today = stats.today
        return VStack(spacing: 8) {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Today").font(.caption).foregroundStyle(.secondary)
                Text("\(today.pomodoros) \(today.pomodoros == 1 ? "pomodoro" : "pomodoros")")
                    .font(.title3.weight(.semibold))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("Focused").font(.caption).foregroundStyle(.secondary)
                Text(formatMinutes(today.focusSeconds)).font(.title3.weight(.semibold))
            }
        }
            if let goal = settings.activeDailyGoal {
                goalProgress(count: today.pomodoros, goal: goal)
            }
        }
    }

    /// Every intention achieved today. Scrolls once the list gets long.
    private var todaysWins: some View {
        let today = stats.todaySessions
        let wins = today.filter { $0.achieved == true }
        let answered = today.filter { $0.achieved != nil }.count
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Today's wins", systemImage: "checkmark.seal.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Phase.shortBreak.color)
                Spacer()
                if answered > 0 {
                    Text("\(wins.count) of \(answered) achieved")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            if wins.isEmpty {
                Text("No goals achieved yet today. Your next session is a fresh shot.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                let list = VStack(alignment: .leading, spacing: 5) {
                    ForEach(wins) { win in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Phase.shortBreak.color)
                            Text(win.intention)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(win.date, format: .dateTime.hour().minute())
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                }
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)

                if wins.count > 5 {
                    ScrollView { list }.frame(height: 130)
                } else {
                    list
                }
            }
        }
    }

    private func goalProgress(count: Int, goal: Int) -> some View {
        let fraction = min(1, Double(count) / Double(goal))
        let met = count >= goal
        return VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.18))
                    Capsule()
                        .fill(met ? Color.orange : Phase.focus.color)
                        .frame(width: geo.size.width * fraction)
                }
            }
            .frame(height: 6)
            Text(met ? "Daily goal reached 🏆" + (count > goal ? " · \(count - goal) bonus" : "")
                     : "\(goal - count) more to your daily goal of \(goal)")
                .font(.caption)
                .foregroundStyle(met ? Color.orange : Color.secondary)
        }
    }

    /// Hidden during a running focus session (only a count), shown in full otherwise.
    @ViewBuilder
    private var parkedThoughts: some View {
        let count = notes.open.count
        if timer.phase == .focus && timer.state == .running {
            Label("\(count) \(count == 1 ? "thought" : "thoughts") parked, they'll show on your break",
                  systemImage: "note.text")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Label("Parked thoughts", systemImage: "note.text")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                NotesList(items: notes.open, limit: 4)
                    .font(.callout)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var footer: some View {
        HStack {
            Button { AppState.shared.notepad.showCapture() } label: {
                Image(systemName: "square.and.pencil")
            }
            .help("Jot down a thought" + hint(.capture))
            Button("Statistics") { SettingsWindowController.shared.show(.stats) }
            Button("Settings…") { SettingsWindowController.shared.show(.timer) }
                .keyboardShortcut(",", modifiers: .command)
            Spacer()
            Menu {
                Button("Reset Cycle") { timer.resetCycle() }
                Divider()
                Button("Quit Pomodoro") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .buttonStyle(.borderless)
        .font(.callout)
    }
}

func formatMinutes(_ seconds: Double) -> String {
    let minutes = Int(seconds / 60)
    if minutes < 60 { return "\(minutes) min" }
    return "\(minutes / 60)h \(minutes % 60)m"
}
