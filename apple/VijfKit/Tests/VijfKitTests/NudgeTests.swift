// SPEC.md → Apple Watch → Nudges
import Foundation
import Testing
@testable import VijfKit

@Suite struct NudgeTests {
    let cal = Calendar.current

    /// Today (or `day` days from today) at `hour`:00.
    func at(_ hour: Int, day: Int = 0) -> Date {
        cal.date(bySettingHour: hour, minute: 0, second: 0,
                 of: cal.date(byAdding: .day, value: day, to: Date())!)!
    }

    func card(_ id: Int, box: Int = 1, seen: Int64? = nil, known: Bool = false) -> Card {
        Card(id: id, deckId: 1, native: "n\(id)", dutch: "d\(id)", box: box, createdAt: Int64(id),
             reviewedAt: known ? seen : nil, seenAt: seen)
    }

    @Test func threeTimesADayByDefaultAndOn() {
        let s = Nudge.Settings.standard
        #expect(s.on && s.hours == [9, 13, 19])
        #expect(s.hoursText == "9:00, 13:00 and 19:00")
        #expect(Nudge.Settings(hours: [13]).hoursText == "13:00")
        #expect(Nudge.Settings(hours: [19, 9, 9, 30]).hours == [9, 19])
    }

    @Test func theSettingSurvivesBadOrMissingData() {
        #expect(Nudge.Settings.decode(nil) == .standard)
        #expect(Nudge.Settings.decode(Data("nonsense".utf8)) == .standard)
        #expect(Nudge.Settings.decode(Data(#"{"on":false}"#.utf8)) == Nudge.Settings(on: false))
        let s = Nudge.Settings(on: false, hours: [8, 20])
        #expect(Nudge.Settings.decode(s.encoded()) == s)
    }

    @Test func eachNudgeTodayShowsADifferentDueWord() {
        let lib = Library(cards: [card(1), card(2), card(3), card(4)], nextId: 5)
        let p = Nudge.plan(lib, settings: .standard, now: at(8), days: 1)
        #expect(p.map(\.at) == [at(9), at(13), at(19)])
        #expect(p.map(\.cardId) == [1, 2, 3])
    }

    @Test func nudgesAlreadyPastAreLeftOut() {
        let lib = Library(cards: [card(1), card(2), card(3)], nextId: 4)
        let p = Nudge.plan(lib, settings: .standard, now: at(14), days: 1)
        #expect(p.map(\.at) == [at(19)])
        #expect(p.map(\.cardId) == [1])   // the first word still due, not the third
    }

    @Test func fewerWordsThanNudgesSkipsTheRest() {
        let lib = Library(cards: [card(1)], nextId: 2)
        #expect(Nudge.plan(lib, settings: .standard, now: at(8), days: 1).map(\.at) == [at(9)])
    }

    @Test func nothingDueNoNudge() {
        // Answered "I know it" today in box 2: due again in 2 days.
        let lib = Library(cards: [card(1, box: 2, seen: noon(), known: true)], nextId: 2)
        let p = Nudge.plan(lib, settings: .standard, now: at(8), days: 3)
        #expect(p.map(\.at) == [at(9, day: 2)])
        #expect(Nudge.plan(Library(), settings: .standard, now: at(8)).isEmpty)
    }

    @Test func offMeansNoNudges() {
        let lib = Library(cards: [card(1)], nextId: 2)
        #expect(Nudge.plan(lib, settings: Nudge.Settings(on: false), now: at(8)).isEmpty)
    }

    @Test func plannedAWeekAhead() {
        let lib = Library(cards: [card(1), card(2), card(3)], nextId: 4)
        let p = Nudge.plan(lib, settings: .standard, now: at(8))
        #expect(p.count == 3 * Nudge.daysAhead)
        #expect(p.last?.at == at(19, day: Nudge.daysAhead - 1))
    }

    @Test func lowestBoxFirstThenDueLongest() {
        let lib = Library(cards: [card(1, box: 3, seen: noon(-10), known: true),
                                  card(2, box: 1, seen: noon(-1)),
                                  card(3, box: 1, seen: noon(-5))], nextId: 4)
        #expect(Nudge.due(in: lib, dayStart: midnight()).map(\.id) == [3, 2, 1])
    }

    @Test func upToThreeWordsOneAfterAnother() {
        var lib = Library(cards: [card(1), card(2), card(3), card(4)], nextId: 5)
        let now = at(9)
        lib.answer(1, known: true, now: Int64(now.timeIntervalSince1970 * 1000))
        #expect(Nudge.next(after: 1, in: lib, now: now)?.id == 2)
        lib.answer(2, known: false, now: Int64(now.timeIntervalSince1970 * 1000))
        #expect(Nudge.next(after: 2, in: lib, now: now)?.id == 3)   // "Not yet" isn't due again today
        #expect(Nudge.next(after: 3, in: lib, now: now) == nil)
        #expect(Nudge.next(after: 1, in: Library(), now: now) == nil)
    }
}
