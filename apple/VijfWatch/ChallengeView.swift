import SwiftUI
import VijfKit

/// The challenge (SPEC.md → Apple Watch → the challenge): a few due words from every deck, with the
/// study card and Not yet / I know it; the counter top-right. At the end, how it went, "Today:
/// 10 / 15", **5 more** (or as many as are left) while words are due, and **Done**.
struct ChallengeView: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var flipped = false

    var body: some View {
        if let c = model.challenge, let id = c.currentCardId, let card = model.library.card(id) {
            VStack(spacing: 6) {
                WatchCardFace(card: card, flipped: flipped, backFooter: "Did you know it?")
                    .layoutPriority(1)
                    .onTapGesture { flipped.toggle() }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Flips the card")
                HStack(spacing: 6) {
                    answer("Not yet", fill: VJ.danger, text: VJ.onDanger, known: false)
                    answer("I know it", fill: VJ.success, text: VJ.onSuccess, known: true)
                }
                .frame(height: 44)
            }
            .navigationTitle("Challenge")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Text("\(c.position) / \(c.total)")
                        .font(.system(size: 13, design: .monospaced)).monospacedDigit()
                        .foregroundStyle(VJ.ink)
                        .accessibilityLabel("Word \(c.position) of \(c.total)")
                }
            }
        } else {
            let more = min(Nudge.due(in: model.library, dayStart: Day.start()).count, model.nudges.words)
            ScrollView {
                VStack(spacing: 8) {
                    Text(model.challenge == nil ? "Nothing due." : "Challenge done.")
                        .font(.system(size: 17, weight: .heavy))
                    if let c = model.challenge { Text(c.summary).font(.footnote).foregroundStyle(VJ.mute) }
                    Text(model.todayText.uppercased())
                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(VJ.mute)
                    if more > 0 {
                        Button("\(more) more") { flipped = false; model.startChallenge() }
                    }
                    Button("Done") { dismiss() }
                }
            }
            .navigationTitle("Challenge")
        }
    }

    private func answer(_ title: String, fill: Color, text: Color, known: Bool) -> some View {
        Button {
            model.answerChallenge(known: known)
            flipped = false
        } label: {
            Text(title).font(.system(size: 14, weight: .bold))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(text)
                .background(fill, ignoresSafeAreaEdges: [])
        }
        .buttonStyle(.plain)
    }
}

/// The deck list's first row: start a challenge, or carry on with an unfinished one.
struct ChallengeRow: View {
    @Environment(WatchModel.self) private var model
    @Binding var path: [WatchRoute]

    var body: some View {
        let due = Nudge.due(in: model.library, dayStart: Day.start()).count
        let open = model.challenge.flatMap { $0.isDone ? nil : $0 }
        let line = open.map { "Continue · \($0.position) / \($0.total)" }
            ?? (due == 0 ? "Done for today · " : "\(min(due, model.nudges.words)) words · ") + model.todayText
        Button {
            model.openChallenge(fresh: false)
            path.append(.challenge)
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text("Challenge").font(.system(size: 15, weight: .bold))
                    .foregroundStyle(open == nil && due == 0 ? VJ.mute : VJ.ink)
                Text(line.uppercased()).font(.system(size: 10, design: .monospaced)).foregroundStyle(VJ.mute)
            }
        }
        .disabled(open == nil && due == 0)
        .listRowBackground(VJ.card)
        .accessibilityLabel("Challenge, \(line)")
    }
}
