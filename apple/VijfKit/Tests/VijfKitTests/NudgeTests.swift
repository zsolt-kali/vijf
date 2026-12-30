// SPEC.md → Apple Watch → Nudges and the challenge
import Foundation
import Testing
@testable import VijfKit

/// Today (or `day` days from today) at `hour`:00.
private func at(_ hour: Int, day: Int = 0) -> Date {
    let cal = Calendar.current
    return cal.date(bySettingHour: hour, minute: 0, second: 0, of: cal.date(byAdding: .day, value: day, to: Date())!)!
}

private func card(_ id: Int, box: Int = 1, seen: Int64? = nil, known: Bool = false) -> Card {
    Card(id: id, deckId: 1, native: "n\(id)", dutch: "d\(id)", box: box, createdAt: Int64(id),
         reviewedAt: known ? seen : nil, seenAt: seen)
}

private func lib(_ n: Int) -> Library { Library(cards: (1...n).map { card($0) }, nextId: n + 1) }

@Suite struct NudgeTests {
    @Test func threeTimesADayFiveWordsByDefaultAndOn() {
        let s = Nudge.Settings.standard
        #expect(s.on && s.hours == [9, 13, 19] && s.words == 5)
        #expect(s.hoursText == "9:00, 13:00 and 19:00")
        #expect(s.dailyGoal == 15)
        #expect(Nudge.Settings(on: false).dailyGoal == nil)
        #expect(Nudge.Settings(hours: [13]).hoursText == "13:00")
        #expect(Nudge.Settings(hours: [19, 9, 9, 30]).hours == [9, 19])
        #expect(Nudge.Settings(words: 7).words == 5)
        #expect(Nudge.Settings(words: 10).dailyGoal == 30)
    }

    @Test func theSettingSurvivesBadOrMissingData() {
        #expect(Nudge.Settings.decode(nil) == .standard)
        #expect(Nudge.Settings.decode(Data("nonsense".utf8)) == .standard)
        #expect(Nudge.Settings.decode(Data(#"{"on":false}"#.utf8)) == Nudge.Settings(on: false))
        // Saved by the version before challenges: no word count yet.
        #expect(Nudge.Settings.decode(Data(#"{"on":true,"hours":[8,20]}"#.utf8)) == Nudge.Settings(hours: [8, 20]))
        let s = Nudge.Settings(on: false, hours: [8, 20], words: 15)
        #expect(Nudge.Settings.decode(s.encoded()) == s)
    }

    @Test func eachNudgeIsForTheNextWordsDueThatDay() {
        let p = Nudge.plan(lib(12), settings: .standard, now: at(8), days: 1)
        #expect(p.map(\.at) == [at(9), at(13), at(19)])
        #expect(p.map(\.words) == [5, 5, 2])
        #expect(p.map(\.firstCardId) == [1, 6, 11])
        #expect(Nudge.title(words: 5) == "5 words for you" && Nudge.title(words: 1) == "1 word for you")
    }

    @Test func fewerWordsFewerNudges() {
        #expect(Nudge.plan(lib(3), settings: .standard, now: at(8), days: 1).map(\.words) == [3])
        #expect(Nudge.plan(lib(6), settings: Nudge.Settings(words: 10), now: at(8), days: 1).map(\.words) == [6])
    }

    @Test func nudgesAlreadyPastAreLeftOut() {
        let p = Nudge.plan(lib(12), settings: .standard, now: at(14), days: 1)
        #expect(p.map(\.at) == [at(19)])
        #expect(p.map(\.firstCardId) == [1])   // the first words still due
    }

    @Test func quietForTwoHoursAfterAChallenge() {
        let p = Nudge.plan(lib(12), settings: .standard, now: at(12), quietUntil: at(14), days: 1)
        #expect(p.map(\.at) == [at(19)])
    }

    @Test func nothingDueNoNudge() {
        // Answered "I know it" today in box 2: due again in 2 days.
        let l = Library(cards: [card(1, box: 2, seen: noon(), known: true)], nextId: 2)
        #expect(Nudge.plan(l, settings: .standard, now: at(8), days: 3).map(\.at) == [at(9, day: 2)])
        #expect(Nudge.plan(Library(), settings: .standard, now: at(8)).isEmpty)
    }

    @Test func offMeansNoNudges() {
        #expect(Nudge.plan(lib(3), settings: Nudge.Settings(on: false), now: at(8)).isEmpty)
    }

    @Test func plannedAWeekAhead() {
        let p = Nudge.plan(lib(15), settings: .standard, now: at(8))
        #expect(p.count == 3 * Nudge.daysAhead)
        #expect(p.last?.at == at(19, day: Nudge.daysAhead - 1))
    }

    @Test func lowestBoxFirstThenDueLongest() {
        let l = Library(cards: [card(1, box: 3, seen: noon(-10), known: true),
                                card(2, box: 1, seen: noon(-1)),
                                card(3, box: 1, seen: noon(-5))], nextId: 4)
        #expect(Nudge.due(in: l, dayStart: midnight()).map(\.id) == [3, 2, 1])
    }
}

@Suite struct ChallengeTests {
    @Test func fiveDueWordsOneAfterTheOther() throws {
        var c = try #require(Challenge(library: lib(8), size: 5))
        #expect(c.cardIds == [1, 2, 3, 4, 5])
        #expect(c.currentCardId == 1 && c.position == 1 && c.total == 5)
        c.answer(known: true)
        c.answer(known: false)   // a miss doesn't come back in the same challenge
        #expect(c.currentCardId == 3 && c.position == 3)
        c.answer(known: true); c.answer(known: true); c.answer(known: true)
        #expect(c.isDone && c.currentCardId == nil && c.position == 5)
        #expect(c.summary == "4 of 5 known.")
        c.answer(known: true)
        #expect(c.known == 4)
    }

    @Test func fewerDueFewerWordsNoneDueNoChallenge() throws {
        #expect(try #require(Challenge(library: lib(2), size: 5)).total == 2)
        #expect(Challenge(library: Library(), size: 5) == nil)
        let done = Library(cards: [card(1, box: 2, seen: noon(), known: true)], nextId: 2)
        #expect(Challenge(library: done, size: 5) == nil)
    }

    @Test func fiveMoreTakesTheNextDueWords() throws {
        var l = lib(8)
        let c = try #require(Challenge(library: l, size: 5))
        for id in c.cardIds { l.answer(id, known: true, now: noon()) }
        #expect(try #require(Challenge(library: l, size: 5, now: Date(millis: noon()))).cardIds == [6, 7, 8])
    }

    @Test func todayCountsEveryWordAnsweredToday() {
        var l = lib(4)
        l.answer(1, known: true, now: noon())
        l.answer(2, known: false, now: noon())
        l.answer(3, known: true, now: noon(-1))
        #expect(Challenge.answeredToday(in: l, now: Date(millis: noon())) == 2)
        #expect(Challenge.todayText(answered: 10, goal: 15) == "Today: 10 / 15")
        #expect(Challenge.todayText(answered: 3, goal: nil) == "Today: 3")
    }
}

@Suite struct ChallengeDeckTests {
    /// Cards 1–4 in deck 1, 5–8 in deck 2, all due.
    let two = Library(cards: (1...8).map { Card(id: $0, deckId: $0 <= 4 ? 1 : 2, native: "n\($0)", dutch: "d\($0)",
                                                createdAt: Int64($0)) },
                      nextId: 9, decks: [Deck(id: 1, name: "Home", createdAt: 0), Deck(id: 2, name: "Work", createdAt: 1)],
                      nextDeckId: 3)

    @Test func everyDeckIsInByDefaultAndANewDeckJoins() {
        let s = Nudge.Settings.standard
        #expect(s.skippedDecks.isEmpty && s.includes(deck: 1) && s.includes(deck: 99))
        // Saved by the version before deck choice.
        #expect(Nudge.Settings.decode(Data(#"{"on":true,"hours":[9],"words":10}"#.utf8)).skippedDecks.isEmpty)
        let out = Nudge.Settings(skippedDecks: [2, 2])
        #expect(out.skippedDecks == [2])
        #expect(Nudge.Settings.decode(out.encoded()) == out)
    }

    @Test func challengesAndNudgesUseOnlyTheDecksLeftIn() throws {
        let s = Nudge.Settings(skippedDecks: [1])
        #expect(try #require(Challenge(library: two, size: 5, skipping: s.skippedDecks)).cardIds == [5, 6, 7, 8])
        #expect(Challenge(library: two, size: 5, skipping: [1, 2]) == nil)
        let cal = Calendar.current
        let eight = cal.date(bySettingHour: 8, minute: 0, second: 0, of: Date())!
        let p = Nudge.plan(two, settings: s, now: eight, days: 1)
        #expect(p.map(\.words) == [4] && p.first?.firstCardId == 5)
    }

    @Test func switchingADeckKeepsAtLeastOne() {
        var s = Nudge.Settings.standard
        s = s.toggling(deck: 1, in: two)
        #expect(s.skippedDecks == [1])
        #expect(s.toggling(deck: 2, in: two) == s)   // the last one stays in
        s = s.toggling(deck: 1, in: two)
        #expect(s.skippedDecks.isEmpty)
    }
}
