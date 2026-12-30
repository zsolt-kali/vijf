import Foundation

/// Nudges (SPEC.md → Apple Watch → Nudges and the challenge): a few times a day the watch says
/// "5 words for you"; tapping the notification opens a challenge (`Challenge`). These are the
/// rules: the setting, and which nudges there are. Scheduling the notifications is the watch app's job.
public enum Nudge {
    /// On or off, the hours of the day the nudges come at, the words per challenge, and the decks
    /// left out of challenges. Saved on the watch.
    public struct Settings: Codable, Equatable, Sendable {
        public var on: Bool
        /// Hours of the day (0–23), in order, no repeats.
        public var hours: [Int]
        /// Words per challenge: one of `wordChoices`.
        public var words: Int
        /// The decks challenges leave out, by id, sorted. Kept as the ones left out so a new deck
        /// from the phone is in challenges straight away.
        public var skippedDecks: [Int]

        public init(on: Bool = true, hours: [Int] = [9, 13, 19], words: Int = 5, skippedDecks: [Int] = []) {
            self.on = on
            self.hours = Settings.clean(hours)
            self.words = Settings.wordChoices.contains(words) ? words : 5
            self.skippedDecks = Array(Set(skippedDecks)).sorted()
        }

        /// Whether challenges include this deck.
        public func includes(deck id: Int) -> Bool { !skippedDecks.contains(id) }

        /// The setting with a deck switched in or out. The last deck in `library` still included
        /// stays in: challenges always have at least one deck.
        public func toggling(deck id: Int, in library: Library) -> Settings {
            var s = self
            if includes(deck: id) {
                guard library.decks.contains(where: { $0.id != id && includes(deck: $0.id) }) else { return self }
                s.skippedDecks = (skippedDecks + [id]).sorted()
            } else {
                s.skippedDecks.removeAll { $0 == id }
            }
            return s
        }

        public static let standard = Settings()
        /// The hours a nudge can be set to: waking hours.
        public static let choices = Array(6...22)
        public static let wordChoices = [5, 10, 15]

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let h = Settings.clean((try? c.decode([Int].self, forKey: .hours)) ?? [])
            self.init(on: (try? c.decode(Bool.self, forKey: .on)) ?? true,
                      hours: h.isEmpty ? Settings.standard.hours : h,
                      words: (try? c.decode(Int.self, forKey: .words)) ?? 5,
                      skippedDecks: (try? c.decode([Int].self, forKey: .skippedDecks)) ?? [])
        }

        static func clean(_ hours: [Int]) -> [Int] { Array(Set(hours.filter { (0...23).contains($0) })).sorted() }

        /// "9:00, 13:00 and 19:00", for the setting's line.
        public var hoursText: String {
            let t = hours.map { "\($0):00" }
            guard t.count > 1 else { return t.first ?? "" }
            return t.dropLast().joined(separator: ", ") + " and " + t.last!
        }

        /// The day's goal: a challenge per nudge. Nil when nudges are off.
        public var dailyGoal: Int? { on ? hours.count * words : nil }

        /// Decoded from the saved bytes; the standard setting when there are none or they don't read.
        public static func decode(_ data: Data?) -> Settings {
            data.flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? .standard
        }
        public func encoded() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }
    }

    /// How far ahead nudges are planned. They are planned again whenever the library changes,
    /// so this only matters while the watch app doesn't run.
    public static let daysAhead = 7
    /// After a finished challenge, nudges are quiet this long.
    public static let quietAfterChallenge: TimeInterval = 2 * 3600

    /// One planned nudge: when, how many words its challenge will have, and the first one (the teaser).
    public struct Planned: Equatable, Sendable {
        public let at: Date
        public let words: Int
        public let firstCardId: Int
    }

    /// The cards due on the day starting at `dayStart`, in every deck but `skipping`, in the order
    /// challenges show them: the lowest box first, then the card due longest, then the oldest.
    public static func due(in library: Library, dayStart: Int64, skipping: [Int] = [], calendar: Calendar = .current) -> [Card] {
        library.cards
            .filter { !skipping.contains($0.deckId) && $0.isDue(dayStart: dayStart, calendar: calendar) }
            .sorted {
                let a = ($0.box, $0.dueDay(calendar: calendar) ?? .min, $0.createdAt, $0.id)
                let b = ($1.box, $1.dueDay(calendar: calendar) ?? .min, $1.createdAt, $1.id)
                return a < b
            }
    }

    /// The nudges from `now` on, for `days` days: one per hour of the setting, each for the next
    /// `words` words due that day, as if the nudges before it were done. A nudge with no word left
    /// for it is skipped, so on a day with nothing due there is none; so is one before
    /// `quietUntil` (just after a finished challenge). Nothing when the setting is off.
    public static func plan(_ library: Library, settings: Settings, now: Date = Date(), quietUntil: Date? = nil,
                            days: Int = daysAhead, calendar: Calendar = .current) -> [Planned] {
        guard settings.on else { return [] }
        let today = calendar.startOfDay(for: now)
        var planned: [Planned] = []
        for d in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: d, to: today) else { continue }
            let cards = due(in: library, dayStart: Day.start(of: day, calendar: calendar),
                            skipping: settings.skippedDecks, calendar: calendar)
            var next = 0
            for hour in settings.hours {
                guard let at = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day), at > now,
                      at >= (quietUntil ?? .distantPast) else { continue }
                guard next < cards.count else { break }
                let words = min(settings.words, cards.count - next)
                planned.append(Planned(at: at, words: words, firstCardId: cards[next].id))
                next += words
            }
        }
        return planned
    }

    /// The notification's title: "5 words for you", "1 word for you".
    public static func title(words: Int) -> String { words == 1 ? "1 word for you" : "\(words) words for you" }
}

/// A challenge (SPEC.md → Apple Watch → the challenge): a few due words from every deck, lowest
/// box first, answered one after the other. No rounds: a missed word doesn't come back in the
/// same challenge. The answers themselves go through `Library.answer`, as in a study session.
public struct Challenge: Equatable, Sendable {
    public let cardIds: [Int]
    public private(set) var answered = 0
    public private(set) var known = 0

    /// The first `size` words due today, from every deck but `skipping`; nil when nothing is due.
    public init?(library: Library, size: Int, skipping: [Int] = [], now: Date = Date(), calendar: Calendar = .current) {
        let ids = Nudge.due(in: library, dayStart: Day.start(of: now, calendar: calendar), skipping: skipping, calendar: calendar)
            .prefix(size).map(\.id)
        guard !ids.isEmpty else { return nil }
        cardIds = ids
    }

    public var total: Int { cardIds.count }
    public var isDone: Bool { answered >= total }
    public var currentCardId: Int? { isDone ? nil : cardIds[answered] }
    /// The counter: "2 / 5" shows position 2.
    public var position: Int { min(answered + 1, total) }

    public mutating func answer(known k: Bool) {
        guard !isDone else { return }
        answered += 1
        if k { known += 1 }
    }

    /// The end screen: "4 of 5 known."
    public var summary: String { "\(known) of \(total) known." }

    /// The words answered today, in a challenge or not: the cards last seen today.
    public static func answeredToday(in library: Library, now: Date = Date(), calendar: Calendar = .current) -> Int {
        let start = Day.start(of: now, calendar: calendar)
        return library.cards.filter { ($0.seenAt ?? .min) >= start }.count
    }

    /// "Today: 10 / 15", or "Today: 10" without a goal.
    public static func todayText(answered: Int, goal: Int?) -> String {
        goal.map { "Today: \(answered) / \($0)" } ?? "Today: \(answered)"
    }
}
