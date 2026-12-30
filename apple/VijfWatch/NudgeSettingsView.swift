import SwiftUI
import VijfKit

/// Nudges on or off, the words per challenge, the decks challenges use, and the hours the nudges come at (any number, at least one).
struct NudgeSettingsView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let s = model.nudges
        List {
            Section {
                Toggle(isOn: Binding(get: { s.on }, set: { on in
                    var n = s; n.on = on; model.setNudges(n)
                })) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Nudges").font(.system(size: 15, weight: .bold))
                        // What the switch does right now, as on the phone's Settings.
                        Text((s.on ? s.hoursText : "No nudges").uppercased())
                            .font(.system(size: 10, design: .monospaced)).foregroundStyle(VJ.mute)
                    }
                }
                .tint(VJ.ink)   // no red, green or yellow: those mean the answers and "learned"
                .listRowBackground(VJ.card)
            } footer: {
                if s.on && !model.nudgesAllowed {
                    Text("Notifications for vijf are off. Turn them on in the Watch app on your iPhone.")
                        .font(.footnote).foregroundStyle(VJ.danger)
                }
            }
            // Also the size of a challenge started from the deck list, so it shows with nudges off.
            Section("Words per challenge") {
                ForEach(Nudge.Settings.wordChoices, id: \.self) { words in
                    let picked = s.words == words
                    Button {
                        var n = s; n.words = words; model.setNudges(n)
                    } label: {
                        HStack {
                            Text("\(words)").font(.system(size: 15, weight: picked ? .bold : .regular, design: .monospaced))
                            Spacer()
                            if picked { Text("✓").foregroundStyle(VJ.ink) }
                        }
                        .foregroundStyle(picked ? VJ.ink : VJ.mute)
                    }
                    .listRowBackground(VJ.card)
                    .accessibilityAddTraits(picked ? .isSelected : [])
                }
            }
            // Which decks challenges take words from; at least one stays checked.
            if !model.library.decks.isEmpty {
                Section("Decks") {
                    ForEach(model.library.decks) { deck in
                        let picked = s.includes(deck: deck.id)
                        Button {
                            model.setNudges(s.toggling(deck: deck.id, in: model.library))
                        } label: {
                            HStack {
                                Text(deck.name).font(.system(size: 15, weight: picked ? .bold : .regular))
                                    .lineLimit(2)
                                Spacer()
                                if picked { Text("✓").foregroundStyle(VJ.ink) }
                            }
                            .foregroundStyle(picked ? VJ.ink : VJ.mute)
                        }
                        .listRowBackground(VJ.card)
                        .accessibilityAddTraits(picked ? .isSelected : [])
                    }
                }
            }
            if s.on {
                Section("Nudge at") {
                    ForEach(Nudge.Settings.choices, id: \.self) { hour in
                        let picked = s.hours.contains(hour)
                        Button {
                            // Keep at least one hour: turn nudges off to have none.
                            guard !(picked && s.hours.count == 1) else { return }
                            var n = s
                            n.hours = Nudge.Settings(hours: picked ? s.hours.filter { $0 != hour } : s.hours + [hour]).hours
                            model.setNudges(n)
                        } label: {
                            HStack {
                                Text("\(hour):00").font(.system(size: 15, weight: picked ? .bold : .regular, design: .monospaced))
                                Spacer()
                                if picked { Text("✓").foregroundStyle(VJ.ink) }
                            }
                            .foregroundStyle(picked ? VJ.ink : VJ.mute)
                        }
                        .listRowBackground(VJ.card)
                        .accessibilityAddTraits(picked ? .isSelected : [])
                    }
                }
            }
        }
        .navigationTitle("Nudges")
    }
}
