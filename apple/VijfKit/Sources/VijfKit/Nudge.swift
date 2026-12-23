import Foundation

/// Nudges (SPEC.md → Apple Watch → Nudges): a few times a day the watch shows one due word as a
/// notification, to answer right there. These are the rules: the setting, which word each nudge
/// shows, and which word comes next. Scheduling the notifications is the watch app's job.
public enum Nudge {
    /// On or off, and the hours of the day the nudges come at. Saved on the watch.
    public struct Settings: Codable, Equatable, Sendable {
        public var on: Bool
        /// Hours of the day (0–23), in order, no repeats.
        public var hours: [Int]

        public init(on: Bool = true, hours: [Int] = Settings.standard.hours) {
            self.on = on
            self.hours = Settings.clean(hours)
        }

        public static let standard = Settings(on: true, hours: [9, 13, 19])
        /// The hours a nudge can be set to: waking hours.
        public static let choices = Array(6...22)

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            on = (try? c.decode(Bool.self, forKey: .on)) ?? true
            let h = Settings.clean((try? c.decode([Int].self, forKey: .hours)) ?? [])
            hours = h.isEmpty ? Settings.standard.hours : h
        }

        static func clean(_ hours: [Int]) -> [Int] { Array(Set(hours.filter { (0...23).contains($0) })).sorted() }

        /// "9:00, 13:00 and 19:00", for the setting's line.
        public var hoursText: String {
            let t = hours.map { "\($0):00" }
            guard t.count > 1 else { return t.first ?? "" }
            return t.dropLast().joined(separator: ", ") + " and " + t.last!
        }

        /// Decoded from the saved bytes; the standard setting when there are none or they don't read.
        public static func decode(_ data: Data?) -> Settings {
            data.flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? .standard
        }
        public func encoded() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }
    }

    /// Words answered one after another from a single nudge, at most.
    public static let wordsPerNudge = 3
    /// How far ahead nudges are planned. They are planned again whenever the library changes,
    /// so this only matters while the watch app doesn't run.
    public static let daysAhead = 7

    /// One planned nudge: when, and the word it shows.
    public struct Planned: Equatable, Sendable {
        public let at: Date
        public let cardId: Int
    }

    /// The cards due on the day starting at `dayStart`, in every deck, in the order nudges show
    /// them: the lowest box first, then the card due longest, then the oldest.
    public static func due(in library: Library, dayStart: Int64, calendar: Calendar = .current) -> [Card] {
        library.cards
            .filter { $0.isDue(dayStart: dayStart, calendar: calendar) }
            .sorted {
                let a = ($0.box, $0.dueDay(calendar: calendar) ?? .min, $0.createdAt, $0.id)
                let b = ($1.box, $1.dueDay(calendar: calendar) ?? .min, $1.createdAt, $1.id)
                return a < b
            }
    }

    /// The nudges from `now` on, for `days` days: one per hour of the setting, each showing a
    /// different word due that day. A nudge with no word left for it is skipped, so on a day with
    /// nothing due there is none. Nothing when the setting is off.
    public static func plan(_ library: Library, settings: Settings, now: Date = Date(), days: Int = daysAhead,
                            calendar: Calendar = .current) -> [Planned] {
        guard settings.on else { return [] }
        let today = calendar.startOfDay(for: now)
        var planned: [Planned] = []
        for d in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: d, to: today) else { continue }
            let cards = due(in: library, dayStart: Day.start(of: day, calendar: calendar), calendar: calendar)
            var next = 0
            for hour in settings.hours {
                guard let at = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day), at > now else { continue }
                guard next < cards.count else { break }
                planned.append(Planned(at: at, cardId: cards[next].id))
                next += 1
            }
        }
        return planned
    }

    /// The word to show after answering one from a nudge, or nil when the nudge is over: the
    /// first card still due today, after `step` words (1 for the first) of `wordsPerNudge`.
    public static func next(after step: Int, in library: Library, now: Date = Date(), calendar: Calendar = .current) -> Card? {
        guard step < wordsPerNudge else { return nil }
        return due(in: library, dayStart: Day.start(of: now, calendar: calendar), calendar: calendar).first
    }
}
