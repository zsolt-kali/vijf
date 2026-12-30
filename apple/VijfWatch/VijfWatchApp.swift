import SwiftUI
import UserNotifications
import VijfKit

@main
struct VijfWatchApp: App {
    @State private var model: WatchModel
    @Environment(\.scenePhase) private var phase
    /// Set up before launch finishes, so an answer to a nudge reaches the app even when it
    /// wasn't running.
    private let nudgeDelegate = NudgeDelegate()

    init() {
        let model = WatchModel()
        _model = State(initialValue: model)
        nudgeDelegate.model = model
        UNUserNotificationCenter.current().delegate = nudgeDelegate
        Nudges.registerCategory()
    }

    var body: some Scene {
        WindowGroup {
            WatchRoot()
                .environment(model)
        }
        .onChange(of: phase) {
            if phase == .active { model.becameActive() }
        }
    }
}

enum WatchRoute: Hashable {
    case deck(Int)
    case study
    case browse
    case nudges
    case challenge
}

/// Deck → boxes → study, as on the phone. With exactly one deck it opens straight into it.
struct WatchRoot: View {
    @Environment(WatchModel.self) private var model
    @State private var path: [WatchRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            DeckListView(path: $path)
                .navigationDestination(for: WatchRoute.self) { route in
                    switch route {
                    case .deck(let id): DeckBoxesView(deckId: id, path: $path)
                    case .study: WatchStudyView()
                    case .browse: WatchBrowseView()
                    case .nudges: NudgeSettingsView()
                    case .challenge: ChallengeView()
                    }
                }
        }
        .onAppear(perform: openOnlyDeck)
        .onChange(of: model.library.decks.map(\.id)) { openOnlyDeck() }
        .onChange(of: model.showChallenge) { showChallenge() }
        .onAppear(perform: showChallenge)
    }

    /// A tapped nudge: the challenge, over the deck list.
    private func showChallenge() {
        guard model.showChallenge else { return }
        model.showChallenge = false
        path = [.challenge]
    }

    private func openOnlyDeck() {
        let decks = model.library.decks
        if path.isEmpty, decks.count == 1 { path = [.deck(decks[0].id)] }
        // A deck deleted on the phone: go back to the list.
        if case .deck(let id)? = path.first, model.library.deck(id) == nil { path = [] }
    }
}

/// Every deck, with how many cards are left today and how many are learned (box 5).
struct DeckListView: View {
    @Environment(WatchModel.self) private var model
    @Binding var path: [WatchRoute]

    var body: some View {
        let library = model.library
        Group {
            if library.decks.isEmpty {
                Text("Open vijf on your iPhone to send your decks to the watch.")
                    .font(.footnote).foregroundStyle(VJ.mute).multilineTextAlignment(.center).padding()
            } else {
                List {
                    ChallengeRow(path: $path)
                    Section {
                        ForEach(library.decks) { deck in
                            DeckRow(deck: deck, path: $path)
                        }
                    }
                    Section {
                        Button { path.append(.nudges) } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Nudges").font(.system(size: 15, weight: .bold)).foregroundStyle(VJ.ink)
                                Text((model.nudges.on ? model.nudges.hoursText : "Off").uppercased())
                                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(VJ.mute)
                            }
                        }
                        .listRowBackground(VJ.card)
                    } footer: {
                        // The same commit as the iPhone's Backup screen shows, since both are built together.
                        Text(AppVersion.text()).font(.system(size: 10, design: .monospaced)).foregroundStyle(VJ.mute)
                    }
                }
            }
        }
        .navigationTitle("Decks")
    }
}

/// One deck on the watch: name, what's left today, and learned out of total.
private struct DeckRow: View {
    @Environment(WatchModel.self) private var model
    let deck: Deck
    @Binding var path: [WatchRoute]

    var body: some View {
        let library = model.library
        let total = library.cards(inDeck: deck.id).count
        Button { path.append(.deck(deck.id)) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(deck.name).font(.system(size: 15, weight: .bold))
                        .foregroundStyle(total == 0 ? VJ.mute : VJ.ink)
                    Text(library.todayNote(inDeck: deck.id, dayStart: Day.start()).uppercased())
                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(VJ.mute)
                }
                Spacer()
                (Text("\(library.learnedCount(inDeck: deck.id))").foregroundColor(total == 0 ? VJ.mute : VJ.ink)
                 + Text("/\(total)").font(.system(size: 11, design: .monospaced)).foregroundColor(VJ.mute))
                    .font(.system(size: 17, weight: .bold, design: .monospaced))
            }
        }
        .listRowBackground(VJ.card)
        .accessibilityLabel("\(deck.name), \(library.todayNote(inDeck: deck.id, dayStart: Day.start())), \(library.learnedCount(inDeck: deck.id)) of \(total) learned")
    }
}

/// One deck's five boxes. Empty boxes and boxes with nothing due are greyed out and can't be opened.
struct DeckBoxesView: View {
    @Environment(WatchModel.self) private var model
    let deckId: Int
    @Binding var path: [WatchRoute]
    static let names = ["New", "Shaky", "Getting there", "Nearly", "Learned"]

    var body: some View {
        let today = Day.start()
        List {
            ForEach(1...5, id: \.self) { box in
                let count = model.library.cards(inDeck: deckId, box: box).count
                let due = model.library.dueCards(inDeck: deckId, box: box, dayStart: today).count
                let note: String? = count == 0 || due == count ? nil
                    : due == 0 ? model.library.nextNote(inDeck: deckId, box: box, dayStart: today) : "\(due) left today"
                Button {
                    model.startStudy(deck: deckId, box: box)
                    path.append(.study)
                } label: {
                    HStack(spacing: 8) {
                        Text("\(box)")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .frame(width: 22, height: 22)
                            .foregroundStyle(due == 0 ? VJ.mute : (box == 5 ? VJ.onSignal : VJ.paper))
                            .background(due == 0 ? VJ.card : (box == 5 ? VJ.signal : VJ.ink))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(Self.names[box - 1]).font(.system(size: 15, weight: .bold))
                                .foregroundStyle(due == 0 ? VJ.mute : VJ.ink)
                            if let note {
                                Text(note.uppercased()).font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(VJ.mute)
                            }
                        }
                        Spacer()
                        Text("\(count)").font(.system(size: 17, weight: .bold, design: .monospaced))
                            .foregroundStyle(due == 0 ? VJ.mute : VJ.ink)
                    }
                }
                .disabled(due == 0)
                .listRowBackground(VJ.card)
                .accessibilityLabel("Box \(box), \(Self.names[box - 1]), \(count) cards" + (note.map { ", \($0)" } ?? ""))
            }
            // Every card, box 1 first, without answering.
            if !model.library.cards(inDeck: deckId).isEmpty {
                Button {
                    model.startBrowse(deck: deckId)
                    path.append(.browse)
                } label: {
                    Text("Browse cards").font(.system(size: 15, weight: .bold)).foregroundStyle(VJ.ink)
                        .frame(maxWidth: .infinity)
                }
                .listRowBackground(VJ.card)
            }
        }
        .navigationTitle(model.library.deck(deckId)?.name ?? "")
    }
}
