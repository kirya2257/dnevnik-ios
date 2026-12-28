import ActivityKit
import Foundation
import SwiftUI
import WidgetKit

@main
struct DnevnikWidgetBundle: WidgetBundle {
    var body: some Widget {
        LessonLiveActivity()
    }
}

/// Live Activity «Текущий урок / Перемена».
///
/// - Идёт урок: эмодзи, предмет, номер урока, учитель, кабинет, средний балл и
///   обратный отсчёт до звонка.
/// - Перемена / до первого урока: яркая оранжево-розовая карточка с колокольчиком
///   и конфетти, надписью «Перемена» и «Готовься к уроку», следующим уроком и
///   отсчётом до звонка.
/// - После последнего урока (до 14:00): праздничная плашка «Уроки закончились».
/// - Нажатие в любом месте открывает приложение на главной (`dnevnik://home`).
@available(iOS 16.1, *)
struct LessonLiveActivity: Widget {
    private let deepLink = URL(string: "dnevnik://home")
    private let accent = Color(red: 0.25, green: 0.43, blue: 0.96)
    private let breakAccent = Color(red: 1.0, green: 0.55, blue: 0.2)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LessonActivityAttributes.self) { context in
            if context.state.phase == .lesson {
                LessonLockScreenView(attributes: context.attributes, state: context.state)
                    .widgetURL(deepLink)
            } else {
                BreakLockScreenView(state: context.state)
                    .widgetURL(deepLink)
            }
        } dynamicIsland: { context in
            let isBreak = context.state.phase != .lesson
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if isBreak {
                        BreakEmojiBadge(state: context.state)
                            .padding(.leading, 2)
                            .padding(.trailing, 8)
                    } else {
                        LessonEmojiBadge(emoji: context.state.emoji, size: 28)
                            .padding(.leading, 2)
                            .padding(.trailing, 8)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if isBreak {
                        BreakCountdownView(state: context.state)
                            .padding(.trailing, 2)
                    } else {
                        LessonAverageView(avg: context.state.avg)
                            .padding(.trailing, 2)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    if isBreak {
                        BreakTitleView(state: context.state)
                    } else {
                        LessonTitleView(
                            subject: context.state.subject,
                            lessonNumber: context.state.lessonNumber,
                            totalLessons: context.attributes.totalLessons
                        )
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if isBreak {
                        BreakMetaView(state: context.state)
                            .padding(.top, 4)
                    } else {
                        LessonMetaView(state: context.state, finished: LessonClock.finished(context.state))
                            .padding(.top, 4)
                    }
                }
            } compactLeading: {
                if isBreak {
                    BreakCompactLeading(state: context.state)
                } else {
                    LessonCompactLeading(emoji: context.state.emoji, subject: context.state.subject)
                }
            } compactTrailing: {
                if isBreak {
                    BreakCompactTrailing(state: context.state)
                } else {
                    LessonCompactTrailing(lessonNumber: context.state.lessonNumber)
                }
            } minimal: {
                if isBreak {
                    Text(BreakText.isDone(context.state) ? "🎉" : "🔔")
                        .font(.system(size: 15))
                } else {
                    LessonMinimalView(emoji: context.state.emoji, finished: LessonClock.finished(context.state))
                }
            }
            .widgetURL(deepLink)
            .keylineTint(isBreak ? breakAccent : accent)
        }
    }
}

// MARK: - Время урока

@available(iOS 16.1, *)
enum LessonClock {
    /// Урок закончился.
    static func finished(_ state: LessonActivityAttributes.ContentState, now: Date = Date()) -> Bool {
        state.lessonEnd <= now
    }
}

/// Тексты для состояния перемены / до первого урока / после уроков.
@available(iOS 16.1, *)
enum BreakText {
    static func isDone(_ state: LessonActivityAttributes.ContentState) -> Bool {
        state.phase == .breakTime && !state.hasUpcomingLesson
    }

    static func title(_ state: LessonActivityAttributes.ContentState) -> String {
        if state.phase == .before { return "Скоро урок" }
        if isDone(state) { return "Уроки закончились" }
        return "Перемена"
    }

    static func subtitle(_ state: LessonActivityAttributes.ContentState) -> String {
        if state.phase == .before { return "Первый урок скоро начнётся" }
        if isDone(state) { return "Отдыхай до 14:00" }
        return "Готовься к уроку"
    }

    static func countdownCaption(_ state: LessonActivityAttributes.ContentState) -> String {
        if isDone(state) { return "до 14:00" }
        if state.phase == .before { return "до начала" }
        return "до звонка"
    }

    static func metaLine(_ state: LessonActivityAttributes.ContentState) -> String {
        var parts: [String] = ["Урок №\(state.lessonNumber)"]
        if !state.room.isEmpty { parts.append("каб. \(state.room)") }
        if !state.teacher.isEmpty { parts.append(state.teacher) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Тексты и формат

enum LessonText {
    /// 4.56 → «4,56», 4.5 → «4,5», 4 → «4».
    static func grade(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        if rounded == rounded.rounded() { return String(format: "%.0f", rounded) }
        if (rounded * 10).rounded() == rounded * 10 {
            return String(format: "%.1f", rounded).replacingOccurrences(of: ".", with: ",")
        }
        return String(format: "%.2f", rounded).replacingOccurrences(of: ".", with: ",")
    }

    /// «Урок 3 из 7» (или просто «Урок 3», если урок в дне один).
    static func lessonLine(number: Int, total: Int) -> String {
        total > 1 ? "Урок №\(number) из \(total)" : "Урок №\(number)"
    }

    /// Короткое имя предмета для компактного вида Dynamic Island.
    static func shortSubject(_ subject: String) -> String {
        let s = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return "Урок" }
        if s.count <= 9 { return s }
        return String(s.prefix(8)) + "…"
    }
}

// MARK: - Общие элементы

@available(iOS 16.1, *)
struct LessonEmojiBadge: View {
    let emoji: String
    let size: CGFloat

    var body: some View {
        Text(emoji)
            .font(.system(size: size))
            .frame(width: size + 16, height: size + 16)
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

@available(iOS 16.1, *)
struct LessonAverageView: View {
    let avg: Double?

    var body: some View {
        VStack(spacing: 1) {
            HStack(spacing: 2) {
                if avg != nil {
                    Image(systemName: "star.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.yellow)
                }
                Text(avg.map(LessonText.grade) ?? "—")
                    .font(.system(size: 17, weight: .bold))
                    .monospacedDigit()
            }
            Text("ср. балл")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Dynamic Island: урок

@available(iOS 16.1, *)
struct LessonCompactLeading: View {
    let emoji: String
    let subject: String

    var body: some View {
        HStack(spacing: 4) {
            Text(emoji)
                .font(.system(size: 15))
            Text(LessonText.shortSubject(subject))
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
    }
}

@available(iOS 16.1, *)
struct LessonCompactTrailing: View {
    let lessonNumber: Int

    var body: some View {
        Text("№\(lessonNumber)")
            .font(.system(size: 14, weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
    }
}

@available(iOS 16.1, *)
struct LessonMinimalView: View {
    let emoji: String
    let finished: Bool

    var body: some View {
        Text(finished ? "🔔" : emoji)
            .font(.system(size: 15))
    }
}

@available(iOS 16.1, *)
struct LessonTitleView: View {
    let subject: String
    let lessonNumber: Int
    let totalLessons: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(subject.isEmpty ? "Урок" : subject)
                .font(.system(size: 16, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(LessonText.lessonLine(number: lessonNumber, total: totalLessons))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@available(iOS 16.1, *)
struct LessonMetaView: View {
    let state: LessonActivityAttributes.ContentState
    let finished: Bool

    var body: some View {
        HStack(spacing: 10) {
            if !state.teacher.isEmpty {
                Label {
                    Text(state.teacher)
                } icon: {
                    Image(systemName: "person.fill")
                }
                .lineLimit(1)
            }
            Label {
                Text("каб. \(state.room)")
            } icon: {
                Image(systemName: "mappin.and.ellipse")
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            if finished {
                Text("Урок закончился")
                    .lineLimit(1)
            } else {
                Text(state.lessonEnd, style: .timer)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
            }
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.secondary)
    }
}

// MARK: - Dynamic Island: перемена

@available(iOS 16.1, *)
struct BreakEmojiBadge: View {
    let state: LessonActivityAttributes.ContentState

    private var emoji: String {
        if BreakText.isDone(state) { return "🎉" }
        if state.phase == .before { return "🔔" }
        return "🔔"
    }

    private var tint: Color {
        BreakText.isDone(state)
            ? Color(red: 0.16, green: 0.72, blue: 0.48)
            : Color(red: 1.0, green: 0.55, blue: 0.2)
    }

    var body: some View {
        Text(emoji)
            .font(.system(size: 26))
            .frame(width: 44, height: 44)
            .background(
                Circle()
                    .fill(tint.opacity(0.18))
            )
    }
}

@available(iOS 16.1, *)
struct BreakCountdownView: View {
    let state: LessonActivityAttributes.ContentState

    private var tint: Color {
        BreakText.isDone(state)
            ? Color(red: 0.16, green: 0.72, blue: 0.48)
            : Color(red: 1.0, green: 0.48, blue: 0.12)
    }

    var body: some View {
        VStack(spacing: 1) {
            HStack(spacing: 2) {
                Image(systemName: BreakText.isDone(state) ? "sparkles" : "bell.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(tint)
                Text(state.bellAt, style: .timer)
                    .font(.system(size: 16, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(tint)
            }
            Text(BreakText.countdownCaption(state))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}

@available(iOS 16.1, *)
struct BreakCompactLeading: View {
    let state: LessonActivityAttributes.ContentState

    private var emoji: String {
        BreakText.isDone(state) ? "🎉" : "🔔"
    }

    private var label: String {
        if BreakText.isDone(state) { return "Отдых" }
        if state.phase == .before { return "Скоро" }
        return "Перемена"
    }

    var body: some View {
        HStack(spacing: 4) {
            Text(emoji)
                .font(.system(size: 15))
            Text(label)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(Color(red: 1.0, green: 0.5, blue: 0.15))
        .accessibilityElement(children: .combine)
    }
}

@available(iOS 16.1, *)
struct BreakCompactTrailing: View {
    let state: LessonActivityAttributes.ContentState

    var body: some View {
        Text(state.bellAt, style: .timer)
            .font(.system(size: 13, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(Color(red: 1.0, green: 0.5, blue: 0.15))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: 48, alignment: .trailing)
    }
}

@available(iOS 16.1, *)
struct BreakTitleView: View {
    let state: LessonActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(BreakText.title(state))
                .font(.system(size: 16, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(BreakText.subtitle(state))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@available(iOS 16.1, *)
struct BreakMetaView: View {
    let state: LessonActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 6) {
            if state.hasUpcomingLesson {
                Text(state.emoji)
                    .font(.system(size: 14))
                Text(state.subject)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if !state.room.isEmpty {
                    Text("· каб. \(state.room)")
                        .lineLimit(1)
                }
                if !state.teacher.isEmpty {
                    Text("· \(state.teacher)")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            } else {
                Text("🎊 ✨ 🎉")
                    .font(.system(size: 14))
                Text("Свободное время")
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if let avg = state.avg, state.hasUpcomingLesson {
                Text("★ \(LessonText.grade(avg))")
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.secondary)
    }
}

// MARK: - Экран блокировки: урок

@available(iOS 16.1, *)
struct LessonLockScreenView: View {
    let attributes: LessonActivityAttributes
    let state: LessonActivityAttributes.ContentState

    private let accent = Color(red: 0.25, green: 0.43, blue: 0.96)

    var body: some View {
        let finished = LessonClock.finished(state)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Text(state.emoji)
                    .font(.system(size: 30))
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.subject.isEmpty ? "Урок" : state.subject)
                        .font(.system(size: 17, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(LessonText.lessonLine(number: state.lessonNumber, total: attributes.totalLessons))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                LessonAverageView(avg: state.avg)
            }

            if finished {
                Text("Урок закончился")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            } else {
                ProgressView(
                    timerInterval: Date()...max(state.lessonEnd, Date().addingTimeInterval(1)),
                    countsDown: false
                ) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.linear)
                .tint(accent)
            }

            if let nextSubject = state.nextSubject {
                HStack(spacing: 6) {
                    Text("Дальше:")
                        .fontWeight(.semibold)
                    Text("\(state.nextEmoji ?? "🔔") \(nextSubject)")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if let nextRoom = state.nextRoom, !nextRoom.isEmpty {
                        Text("· каб. \(nextRoom)")
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if let nextStart = state.nextStart {
                        Text(nextStart, style: .relative)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                if !state.teacher.isEmpty {
                    Label {
                        Text(state.teacher)
                    } icon: {
                        Image(systemName: "person.fill")
                    }
                }
                Label {
                    Text("каб. \(state.room)")
                } icon: {
                    Image(systemName: "mappin.and.ellipse")
                }
                Spacer(minLength: 0)
                if !finished {
                    Text(state.lessonEnd, style: .timer)
                        .monospacedDigit()
                }
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Экран блокировки: перемена

@available(iOS 16.1, *)
struct BreakLockScreenView: View {
    let state: LessonActivityAttributes.ContentState

    private var done: Bool { BreakText.isDone(state) }

    private var colors: [Color] {
        if done {
            return [
                Color(red: 0.13, green: 0.72, blue: 0.48),
                Color(red: 0.08, green: 0.52, blue: 0.64),
            ]
        }
        return [
            Color(red: 1.0, green: 0.60, blue: 0.16),
            Color(red: 0.96, green: 0.30, blue: 0.42),
        ]
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    Text(done ? "🎉" : "🔔")
                        .font(.system(size: 30))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(BreakText.title(state))
                            .font(.system(size: 18, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text(BreakText.subtitle(state))
                            .font(.system(size: 13, weight: .medium))
                            .opacity(0.92)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(state.bellAt, style: .timer)
                            .font(.system(size: 20, weight: .bold))
                            .monospacedDigit()
                        Text(BreakText.countdownCaption(state))
                            .font(.system(size: 11, weight: .medium))
                            .opacity(0.9)
                    }
                }

                if state.hasUpcomingLesson {
                    HStack(spacing: 8) {
                        Text(state.emoji)
                            .font(.system(size: 20))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Следующий: \(state.subject)")
                                .font(.system(size: 14, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            Text(BreakText.metaLine(state))
                                .font(.system(size: 12, weight: .medium))
                                .opacity(0.9)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        Spacer(minLength: 0)
                        if let avg = state.avg {
                            Text("★ \(LessonText.grade(avg))")
                                .font(.system(size: 13, weight: .bold))
                                .monospacedDigit()
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    Text("✨ 🎊 ✨ Уроки на сегодня всё — впереди свободное время")
                        .font(.system(size: 13, weight: .semibold))
                        .opacity(0.96)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
