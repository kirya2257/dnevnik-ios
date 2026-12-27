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

/// Live Activity «Текущий урок».
///
/// - Компактный вид в Dynamic Island: эмодзи + предмет + номер урока в дне (`№N`).
/// - Развёрнутый вид (долгое нажатие): слева эмодзи, посередине название предмета,
///   номер урока из общего числа уроков, учитель и кабинет, справа — средневзвешенный
///   балл по предмету; внизу — учитель, кабинет и обратный отсчёт до конца урока.
/// - Экран блокировки: та же карточка с полосой прогресса урока.
/// - Нажатие в любом месте открывает приложение на главной странице (`dnevnik://home`).
@available(iOS 16.1, *)
struct LessonLiveActivity: Widget {
    private let deepLink = URL(string: "dnevnik://home")
    private let accent = Color(red: 0.25, green: 0.43, blue: 0.96)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LessonActivityAttributes.self) { context in
            LessonLockScreenView(attributes: context.attributes, state: context.state)
                .widgetURL(deepLink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    LessonEmojiBadge(emoji: context.state.emoji, size: 28)
                        .padding(.leading, 2)
                        .padding(.trailing, 8)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    LessonAverageView(avg: context.state.avg)
                        .padding(.trailing, 2)
                }
                DynamicIslandExpandedRegion(.center) {
                    LessonTitleView(
                        subject: context.state.subject,
                        lessonNumber: context.state.lessonNumber,
                        totalLessons: context.attributes.totalLessons
                    )
                }
                DynamicIslandExpandedRegion(.bottom) {
                    LessonMetaView(state: context.state, finished: LessonClock.finished(context.state))
                        .padding(.top, 4)
                }
            } compactLeading: {
                LessonCompactLeading(emoji: context.state.emoji, subject: context.state.subject)
            } compactTrailing: {
                LessonCompactTrailing(lessonNumber: context.state.lessonNumber)
            } minimal: {
                LessonMinimalView(emoji: context.state.emoji, finished: LessonClock.finished(context.state))
            }
            .widgetURL(deepLink)
            .keylineTint(accent)
        }
    }
}

// MARK: - Время урока

enum LessonClock {
    /// Урок закончился (активность закрывается в этот же момент; виджет лишь
    /// подстраховывает случай, когда система ещё не успела её убрать).
    static func finished(_ state: LessonActivityAttributes.ContentState, now: Date = Date()) -> Bool {
        state.lessonEnd <= now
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

// MARK: - Dynamic Island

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

// MARK: - Экран блокировки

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
