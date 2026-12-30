# Development

How vijf is built, tested and shipped, and why it's set up this way.
What the app *does* is in [SPEC.md](SPEC.md); planned work is in GitHub Issues.

## Workflow

1. **Issue.** Describe the feature or bug in a GitHub issue, with acceptance criteria.
2. **Branch.** Work on a branch, never directly on `main`, because every push to `main` can go live.
3. **Build and test locally** (commands below). Update `SPEC.md` and the tests in the same change
   whenever behaviour changes.
4. **Pull request** into `main`, with `Closes #N` in its description. One PR at a time: no PRs
   stacked on other unmerged branches (they merge into that branch, not `main`). CI runs the tests for the app the change
   touches; nothing deploys from a pull request.
5. **Merge to `main`.** CI runs the tests again and, for the web app, deploys if they pass. Phones
   get the update the next time the app is opened online.

## Layout

```
web/       the PWA and its Playwright tests (its own package.json)
apple/     the iOS and watchOS apps
design/    tokens.json, shared by every app
```

## Web commands

Run these from `web/`. One-time setup (needs Node.js LTS from nodejs.org):

```bash
npm install
npx playwright install chromium webkit
```

Run the app locally at http://localhost:8000 (from the repo root):

```bash
python3 -m http.server 8000 --directory web
```

Run all tests (they start their own server on port 4173):

```bash
npm test
```

Run one file, one test by name, or one browser:

```bash
npx playwright test tests/decks.spec.js
npx playwright test -g "undo restores the deck"
npx playwright test --project=iphone-safari
```

Open the HTML report after a failed run with `npm run test:report`. In CI, the report is
attached to the failed run as the `playwright-report` artifact.

## Apple commands

Needs Xcode (Mac App Store). From `apple/`:

```bash
(cd VijfKit && swift test)
xcodebuild test -project Vijf.xcodeproj -scheme Vijf -destination 'platform=iOS Simulator,name=iPhone 17'
```

Or open `apple/Vijf.xcodeproj` in Xcode and press ⌘R (run) or ⌘U (test). The **VijfWatch**
scheme runs the watch app on a watch simulator; running **Vijf** on a phone or simulator with a
paired watch installs both. To install on your own
iPhone: select the Vijf target → Signing & Capabilities → Team = your Apple ID, then run with the
phone connected. With a free Apple ID the install expires after 7 days.

After changing a colour in `design/tokens.json`, run `python3 apple/scripts/generate_tokens.py`
from the repo root; the web app's CSS needs the same change (both are checked by tests).

## CI and deploying

Each app has its own workflow. A push to `main` starts it only when that app's folder or
`design/` changes. A pull request always starts both workflows: a quick **changes** job looks at the
PR's files, and the tests are skipped when that app isn't touched (a skipped job counts as passing).

- **`.github/workflows/web.yml`**: **web-tests** runs on pull requests that touch `web/` or
  `design/` and on pushes to `main` (15-minute limit). **deploy** runs only for pushes to `main`,
  after **web-tests** passes. It copies
  `web/index.html`, `web/manifest.webmanifest`, `web/sw.js` and `web/icons/` to a folder, stamps
  the service worker's `CACHE` with the commit ID, and publishes that folder to GitHub Pages.

- **`.github/workflows/apple.yml`**: **apple-tests**, on a macOS runner with the latest stable Xcode, runs the
  `VijfKit` tests, then builds the iPhone app and runs its tests on a simulator (30-minute limit).
  It doesn't deploy; installing on devices is done from Xcode (TestFlight is a later decision).

**Order of runs.** Each workflow runs one at a time per branch. On `main` a running workflow is
never cancelled: the next one waits. GitHub keeps at most one waiting run per group (a newer
one replaces it), so when several merges land together the in-between ones are skipped and the
newest commit always deploys last. Deploys share one group across the repo, so they never
overlap. On pull requests, pushing a new commit cancels the older run.

Repo settings this relies on: **Settings → Pages → Source = GitHub Actions**, and branch
protection on `main` (Settings → Branches) requiring the checks **web-tests** and **apple-tests**,
with no bypass for admins, so a pull request can't be merged until both pass.

Live site: https://zsolt-kali.github.io/vijf/

## Decisions

Newest last. When a decision changes, add a new entry instead of rewriting the old one.

### 1. One HTML file, no build step, no runtime dependencies
The whole app is `index.html` with inline CSS and plain JavaScript. It can be edited anywhere,
including on github.com from a phone, and nothing has to be compiled or kept up to date.
*Trade-off:* code can't be split into modules, which also rules out unit tests (see 9).

### 2. Data stays on the device
Progress is saved in `localStorage`, with no server or accounts. It's private and free, and it
works offline. *Trade-off:* no sync between devices; the back-up text is how data is moved.

### 3. Hosting on GitHub Pages
It's free for a public repo and includes HTTPS, which installable web apps and service workers
require. *Considered:* Cloudflare Pages and Netlify, which are equally good. GitHub was chosen to
keep the code and hosting in one place.

### 4. Deploy through GitHub Actions, not "Deploy from a branch"
Publishing from a workflow lets the deploy run tests first, stamp the cache version, and publish
only the app files (not tests, docs or `node_modules`).

### 5. Cache version stamped automatically with the commit ID
The service worker only updates phones when `sw.js` changes. A manual `CACHE` bump on every
release was easy to forget, and then phones stayed on the old version. The deploy now writes
`vijf-<commit>` into `sw.js`, and the repo copy stays `vijf-dev`.
*Rejected:* a git pre-commit hook (doesn't run for edits on github.com), and relying on
reminders in `CLAUDE.md` (not a guarantee).

### 6. Service worker: network-first for pages, cache-first for everything else
Pages come from the network when online, so updates appear on the next open, and fall back to
the cache offline. Icons and the manifest rarely change, so they're served from the cache.
*Trade-off:* on a very slow connection the first screen waits for the network.

### 7. Never change the storage key; migrate instead
Changing the saved data's key or shape would lose everyone's progress and break old back-ups.
Loaded data and restored back-ups both pass through `migrate()`, which upgrades old shapes.
The migration tests protect this.

### 8. "Decks" (stapels), not "boxes", for topic groups
"Box" already means one of the five Leitner boxes, so topic groups got a different name.

### 9. Deleting a deck: swipe, then undo instead of a confirm dialog
Swipe-to-delete is familiar from phone apps. A 5-second undo protects against mistakes without
asking "are you sure?" every time.

### 10. End-to-end tests with Playwright
Tests open the real app in a browser and use it like a person. That fits decision 1: there's no
separate logic layer to unit-test. Tests run in **Chromium as a Pixel 7** and **WebKit as an
iPhone 15**, the two engines people install the app with. There's one test file per
`SPEC.md` section, so a spec change points to the test that changes with it.
*Rejected:* unit tests (would need the app split into modules), and testing only in Chromium
(iPhone Safari is a main target and behaves differently).

### 11. Tests gate the deploy
Tests run on every push and pull request; `main` only deploys when they pass. A change that
breaks existing behaviour can't reach the live app.

### 12. Edit cards from the study screen; no all-cards list, no "delete everything"
Cards are fixed where they're met: a cog on the study card opens an edit form with delete.
The all-cards list was removed to keep the app small and focused on studying, and back-up
moved to its own button on the deck list. "Delete everything" was dropped as too risky for what
it offered. Restoring a back-up still replaces all data.
*Trade-off:* to fix a word you have to study its box until it comes up; there's no search.

### 13. English-only interface
The interface was Dutch with English subtitles, which doubled every label and made the screens
busy. It is now English only, short and plain; only the words being learned are Dutch. A single
language also keeps the upcoming iOS and watch apps simpler.

### 14. One design system for every app
The look is defined once, in the vijf design system on claude.ai (tokens, components and
guidelines, plus screen mockups for phone, web and watch), and copied into `design/tokens.json`.
The PWA's CSS variables mirror that file, a test fails if they drift, and the iOS and watch
apps will build from the same tokens. Dark mode follows the device. The system font stays,
because on Apple devices it is SF Pro, which keeps web and native identical.

### 15. Study sessions run in rounds
The first version of the position counter grew its total on every "Not yet" (3 / 12 → 4 / 13),
which read like the box had gained cards. Now a session runs in rounds: every answer moves the
position forward, the total of a round never changes, and the "Not yet" cards come back as the
next, shorter round with its own total (1 / 3).

### 16. One repo, a folder per app, a workflow per app
The web app moved to `web/` so the iOS and watch apps can live beside it in `apple/`, sharing
`SPEC.md`, `design/tokens.json` and the issue list. Each app has its own workflow, triggered only
by its own folder (or `design/`), so an iOS change never redeploys the web app and a web fix never
waits for a macOS build. Tests run once per pull request instead of once per push and once per
pull request, and every job has a time limit so a hung download fails in minutes.
*Considered:* a separate repo for the native apps; rejected because the spec, tokens and backup
format must stay in step across all three apps.

### 17. Native iPhone app: SwiftUI, a shared rules package, the backup JSON as storage
The iPhone app is SwiftUI (iOS 18+). Every rule lives in the `VijfKit` Swift package, which the
watch app will reuse and which is tested with plain `swift test`. The app saves the same JSON as
the web app's backup, so data moves between the two by copy and paste, and `Backup.decode`
mirrors the web app's `migrate()`. The Xcode project is hand-written with folder-synchronized
groups, so it stays small and needs no generator. Colours are generated from
`design/tokens.json`. Signing starts with a free Apple ID (installs expire after 7 days); the paid
developer program, for TestFlight, is a later decision.
*Considered:* SwiftData (a second storage format to keep in step with the backup JSON), and
XcodeGen or Tuist (another tool to install for one small project).

### 18. Apple Watch: study only, synced directly with the phone
The watch app only studies; managing cards stays on the phone. They sync over WatchConnectivity
with no server, so decision 2 (data stays on your devices) still holds. The phone sends its whole
library (small, and always the current state); the watch sends back only its "I know it" answers,
each with the card's new box. Because cards never move down, every merge is "keep the higher
box", which needs no conflict handling and is safe to repeat, so the watch can simply re-send
anything the phone might have missed.
*Considered:* iCloud/CloudKit sync (needs the paid developer program, and its timing is out of
our control), and syncing every answer including "Not yet" (they don't change the card).

### 19. Search all cards; New deck and Backup in a "⋯" menu
Fixing a word meant studying its box until it came up (decision 12). The deck list now has a
search field that finds cards in every deck and opens them in the existing edit form, so there
is still no all-cards list. To keep the deck list clean, New deck and Backup moved into a "⋯"
menu and the deck count was dropped from the header. Search stays on the page because it's used
often; the rarer actions take two taps. With no decks yet, the name field stays on the page so a
new user has an obvious first step.
*Considered:* one "Tools" button for all three (search would cost two taps every time), and a
hamburger (☰), which usually means navigation and isn't an iOS pattern; "⋯" means "more actions
here" on both platforms. The watch stays study-only, without search.

### 20. Hearing a word: the device's own voice, on tap
The Dutch side of the card can read the word aloud. It uses the speech built into the browser
(`speechSynthesis`) and iOS (`AVSpeechSynthesizer`), so there are no audio files, no service and
no new dependency, and it works offline where the device has a Dutch voice. It plays only when
tapped, never on flip, so studying in public stays quiet.
*Considered:* recorded audio or an online text-to-speech service (files to manage, or a network
and a server, against decision 2), and reading the word automatically on flip.

### 21. Watch sync: always try, and show the result
On 2026-10-11 the phone silently stopped sending its library to the watch while the watch's
answers still reached the phone. The phone skipped sending whenever WatchConnectivity said the
watch app wasn't installed, and ignored errors. Now it always tries (when paired), sends at launch,
after every change and whenever it comes to the front, stamps every send with its time so it's
delivered even when unchanged, and shows the last result on the Backup screen. The sync starts
with the app instead of its first screen, so background launches receive the watch's answers.

### 22. Each card comes up once a day
A big box couldn't be finished in one go, and reopening it started over with cards already seen
that day; a card moved up could also come straight back in its next box. Now every answer sets
`seenAt`, and a new session only shows cards not answered since local midnight (box 5 excepted).
A missing `seenAt` means due, so old data and backups need no migration. The watch now sends
"Not yet" answers too, and both sides keep the later `seenAt`. Longer gaps per box (classic
Leitner: 1, 2, 4… days) and a "study anyway" option can come later without changing the data.

### 23. Spaced repetition: a gap per box
With every card coming up daily, big decks meant repeating words already known. Now each box has
the classic Leitner gap (1, 2, 4, 8, 16 days) after "I know it". "Not yet" moves a card down one
box (the softer Leitner variant; classic sends it to box 1) and brings it back the next day, so a
missed word doesn't wait 8 days, and one lucky answer doesn't undo the miss. Above box 1 a missed
card leaves the session, since a retry a minute later would just move it back up; box 1 keeps its
rounds. Box 5 became a real check like the others (no more read-only "Next"). No new field: the last answer was
"I know it" when `reviewedAt` is on the same day as `seenAt` (same day, not same instant, because
the web app set the two a moment apart). Because a card can now move down, Watch sync changed
from "keep the higher box" to "the latest answer wins", with a `known` flag on each review.

### 24. The version on screen, stamped from git
Checking whether the Watch had a new build took a terminal, and the build number was always 1, so
it couldn't tell. Now every app shows "Version <commit> · <date>": the web app on the Backup screen
(the deploy workflow stamps `VERSION`, like `CACHE`), the iPhone app on its Backup screen and the
watch app below its deck list. On Apple, a build phase writes the commit into the built Info.plist
and sets the build number to the commit count on every build, Xcode ⌘R included, so nobody has to
remember to bump it and phone, watch and complication always match. A build with uncommitted
changes shows "+". The web version can lag the Apple one, since the web only redeploys when
`web/` or `design/` changes.

### 25. Browse cards, not a practice mode
The first idea was a practice mode switched by tapping the wordmark. A mode changes how the whole
app behaves until you remember to switch back, and a tappable logo is easy to miss or hit by
accident. Instead, browsing is a screen started from a deck (Browse cards, next to Add words) that
ends when you leave it. It never writes to a card, and an ink band marks it so it can't be
mistaken for studying. Design: https://claude.ai/artifact/XREzmnwRhQzMScbxZoiMB5

### 26. The "Not yet" setting lives on the device, and the watch follows the phone
"Send it back to box 1" (classic Leitner) is a choice next to the default "one box down". It's
saved on the device, not in the cards or backups, like the voice: on the web per browser, on Apple
on the iPhone. The watch must never answer differently from the phone, so the phone sends the
setting with every library (application context) and the watch keeps the last one it got. The
watch has no setting of its own.

### 27. Reading words aloud removed
The speaker on the card (decision 20) and the web's voice and speed settings were not used, so they
were removed on every platform rather than kept as untested weight. The web app clears the
`vijf-voice` entry an older version saved. The Settings screen keeps the "Not yet" choice.

### 28. Days in a row: done means nothing is due, and the dates live in the data
A reason to come back each day: a streak and a Done for today screen. A day counts when nothing
is due in any deck, so it rewards finishing the work (not opening the app), and a day with
nothing due counts by itself. One missed day per calendar week is let off, because a streak that
resets on one slip tends to make people give up. The dates are a new `doneDays` field in the
saved data and backups (not a per-device setting like the voice was), so a streak survives a
restore. The watch records days too and sends them with its answers; both sides keep the union.
Design: https://claude.ai/artifact/SnG6u65yPnCMeMAgwUGU66

### 29. A pull request can't be merged until its tests pass
GitHub let a pull request be merged while its tests were still running, or after they failed. `main`
is now protected and requires the checks **web-tests** and **apple-tests**, with no bypass for the
repo admin. Required checks must always report, so pull requests now start both workflows, and a
small **changes** job skips the tests of an app the PR doesn't touch; GitHub counts a skipped job as
passing. Pushes to `main` keep their folder filters, so deploying is unchanged. The test jobs got
different names because GitHub matches required checks by job name, and both were called `test`.
*Considered:* one combined workflow with a single gate job (against keeping one workflow per app),
and a third-party paths-filter action (a plain `git diff` does the same).

### 29. Example sentences: hidden behind a bubble, and `|` only on lines with `=`
A card can carry an example sentence in each language (`nativeExample`, `dutchExample`). It stays
hidden until the speech bubble is tapped, so it never hints at the answer, and it stays open
through a flip so both languages can be compared. In imports, `|` already separated the two
languages, so it only means "sentence" on a line that also has `=`; every existing word list
imports as before. The Watch shows no sentences: its screen is too small. Description:
https://claude.ai/artifact/SjU2TULq2FQ4NLnPb8GDDc · Design: https://claude.ai/artifact/2XabK76V3KRTW73kJAgq4z

### 30. Example sentences: a setting, on by default, no button on the card
Decision 29 hid sentences behind a speech bubble on each card. In use, the bubble took space on
every card and was tapped on every card, so it became a setting remembered across cards (#66) and
then, with the bubble no longer needed, a plain Settings switch, on by default (#68). Sentences now
show under the word whenever a card has one. Web keeps `vijf-examples` but stores only "off"
(`'0'`), and an older `'1'` still reads as on.
*Considered:* keeping the bubble as a per-card override (against: two controls for one thing).

### 31. Nudges: answer from a Watch notification, scheduled on the watch
Opening the app was the hardest part of studying, so the Watch now brings a due word to you three
times a day (#70), to answer with **Not yet** / **I know it** right in the notification, with the
Dutch below the fold of the long look. They are local notifications, planned a week ahead by the
watch and planned again on every change, so there is no server, and each one shows a word that is
due. The rules (which word, which hours, the next word) are VijfKit's `Nudge`; the watch app only
schedules them. The setting lives on the watch, because that is where the nudges show.
*Considered:* a plain "5 words due" reminder (against: you'd still have to open the app); browser
notifications for the web app (against: without a push server they need the vijf tab open, and
Safari shows no buttons in them).

### 32. Nudges open a challenge instead of one answer in the notification
One word per nudge (#70) was too little to feel like learning (#72). A nudge now says "5 words for
you" and opens a challenge in the app: a few due words from every deck, weakest first, with the
usual card and answers, "4 of 5 known." and "Today: 10 / 15" at the end, and **5 more** for more.
Answering in the notification went: one way to answer, not two. The challenge has no rounds (a
miss is due tomorrow anyway), so it stays about a minute. "Today" counts every word answered
today, so studying a deck counts too, and the goal is simply nudges × words, with no second streak.
*Considered:* keeping answers in the notification (against: two ways to do one thing), a separate
challenge streak (against: Days in a row already says whether the day is done).

### 33. Challenge decks are kept as the ones left out
Challenges can skip decks (#74), chosen on the Watch's Nudges screen with a checkmark per deck.
The setting stores the decks left out, not the ones in, so a deck made on the phone later is in
challenges without a visit to the setting, and a deleted deck needs no clean-up. At least one deck
stays in, so a challenge always has somewhere to take words from.
*Considered:* an "In challenges" switch on each deck's boxes screen (against: one list shows them
all at a glance).
