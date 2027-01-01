import SwiftUI
import iStatsCore

/// Version and updates, what stays private, and help.
struct AboutPage: View {
    @ObservedObject var store: PreferencesStore
    let coordinator: MetricsCoordinator
    let navigation: SettingsNavigationModel
    let actions: SettingsActions
    @ObservedObject var updates: UpdateManager = .shared
    var version = UpdateManager.bundleAppVersion()

    @State private var didCopy = false
    @State private var shownNotes: ShownNotes?

    private struct ShownNotes: Identifiable {
        let update: AvailableUpdate
        var id: String { update.tagName }
    }

    var body: some View {
        SettingsPage(navigation: navigation) {
            UpdateCard(content: UpdateCardContent(updates.state, version: version, lastCheck: store.lastUpdateCheckDate), act: act)
                .background { OptionLight(options: [.checkForUpdates], radius: Cutaway.Radius.settingsHero) }
                .padding(EdgeInsets(top: -12, leading: -16, bottom: 0, trailing: -16))
            GroupTitle("What stays private")
            SettingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    paragraph("Readings stay in memory while iStats runs. They are never saved or sent anywhere. Only your settings are saved.")
                    paragraph("""
                        iStats goes online for two things: asking GitHub for updates, which you can turn off in The basics, and opening an \
                        empty connection to 1.1.1.1 or 8.8.8.8 to check that you are online and how fast the answer comes.
                        """)
                }
                .padding(.vertical, 19)
                .background { OptionLight(options: [.privacy]) }
            }
            GroupTitle("Need a hand?")
            SettingsCard {
                SentenceRow(
                    "Copy diagnostics", note: "Your Mac model, macOS version and sensors. Never your readings.", option: .diagnostics,
                    button: didCopy ? "Copied" : "Copy", spoken: didCopy ? "Copied" : "Copy diagnostics", action: copyDiagnostics)
                SentenceRow("Show the welcome tour again", option: .welcome, button: "Show", spoken: "Show the welcome tour", action: actions.showWelcome)
                SentenceRow("Report a problem", option: .reportProblem, button: "Open issues", spoken: "Open issues on GitHub") {
                    actions.open(AboutSettingsPage.issuesURL)
                }
                SentenceRow("Source on GitHub", option: .sourceCode, button: "Open", spoken: "Open the source on GitHub") {
                    actions.open(AboutSettingsPage.repositoryURL)
                }
            }
            Text("Inspired by iStat Menus from Bjango. Built with Apple frameworks only.")
                .cutaway(Cutaway.Typography.body).foregroundStyle(settingsColors.secondTextOnLight)
                .fixedSize(horizontal: false, vertical: true)
                .background { OptionLight(options: [.acknowledgements]) }
                .padding(EdgeInsets(top: 18, leading: 4, bottom: 6, trailing: 4))
        }
        .sheet(item: $shownNotes) { ReleaseNotes(update: $0.update, open: actions.open) }
    }

    private func paragraph(_ text: String) -> some View {
        Text(text).cutaway(Cutaway.Typography.paragraph).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
    }

    private func act(_ action: UpdateCardContent.Action) {
        switch action {
        case .check: Task { await updates.checkForUpdates(isAutomatic: false) }
        case .download(let update): Task { await updates.downloadAndStage(update) }
        case .showNotes(let update): shownNotes = ShownNotes(update: update)
        case .skip(let update): updates.skipVersion(update.version)
        case .install: Task { await updates.installStagedUpdate() }
        case .showInFinder(let url): actions.showInFinder(url)
        }
    }

    /// Reads the Mac model off the main thread, then copies the report.
    private func copyDiagnostics() {
        let availability = coordinator.categoryAvailability
        Task {
            let text = await Task.detached(priority: .utility) { DiagnosticsReport.current(availability: availability).render() }.value
            actions.copy(text)
            didCopy = true
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            didCopy = false
        }
    }
}

// MARK: - Updates

/// The words and buttons of the card for every state of an update.
struct UpdateCardContent: Equatable {
    enum Action: Equatable {
        case check, install
        case download(AvailableUpdate), showNotes(AvailableUpdate), skip(AvailableUpdate)
        case showInFinder(URL)
    }

    struct Button: Equatable, Identifiable {
        let title: String
        let action: Action
        var id: String { title }
    }

    enum Progress: Equatable {
        case waiting
        /// From 0 to 1.
        case share(Double)
    }

    let title: String
    let text: String
    /// The first is the one to press.
    var buttons: [Button] = []
    var progress: Progress?

    init(_ state: UpdateState, version: AppVersion, lastCheck: Date?, now: Date = Date()) {
        let number = version.withoutBuild.description
        let have = "You have \(number)" + (version.build.map { " (build \($0))" } ?? "") + "."
        func checked(_ date: Date?) -> String { date.map { " Checked \(Self.day($0, now: now)) at \($0.formatted(date: .omitted, time: .shortened))." } ?? "" }
        switch state {
        case .idle:
            title = "iStats \(number)"
            text = (version.build.map { "Build \($0)." } ?? "A system monitor for your menu bar.") + checked(lastCheck)
            buttons = [.init(title: "Check for updates", action: .check)]
        case .checking:
            title = "iStats \(number)"
            text = "Checking for updates…"
            progress = .waiting
        case .upToDate(let date):
            title = "iStats is up to date"
            text = have + checked(date)
            buttons = [.init(title: "Check again", action: .check)]
        case .available(let update):
            title = "Version \(update.version.withoutBuild.description) is ready"
            let released = update.publishedAt.flatMap { try? Date($0, strategy: .iso8601) }
                .map { " Released \($0.formatted(date: .abbreviated, time: .omitted))." } ?? ""
            text = have + checked(lastCheck) + released
            buttons = [
                .init(title: "Download update", action: .download(update)), .init(title: "What’s new", action: .showNotes(update)),
                .init(title: "Skip this one", action: .skip(update)),
            ]
        case .downloading(let share):
            title = "Downloading the update"
            text = "\(Int((share * 100).rounded()))% is here."
            progress = .share(min(1, max(0, share)))
        case .verifying:
            title = "Checking the download"
            text = "Verifying archive and signature…"
            progress = .waiting
        case .readyToInstall(let update, _):
            title = "Version \(update.version.withoutBuild.description) is downloaded"
            text = "iStats quits for a moment and opens again by itself."
            buttons = [.init(title: "Install and reopen", action: .install)]
        case .needsManualInstall(let url):
            title = "Install this one by hand"
            text = "iStats cannot replace itself where it is now. Quit it, then drag the updated app to Applications."
            buttons = [.init(title: "Show in Finder", action: .showInFinder(url))]
        case .failed(let message):
            title = "The update did not work"
            text = message
            buttons = [.init(title: "Try again", action: .check)]
        }
    }

    static func day(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "yesterday" }
        return "on \(date.formatted(date: .abbreviated, time: .omitted))"
    }
}

struct UpdateCard: View {
    let content: UpdateCardContent
    let act: (UpdateCardContent.Action) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageTitle(content.title)
            Text(content.text).cutaway(Cutaway.Typography.settingsSearch).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 20, alignment: .leading)
                .padding(.top, 8)
            HStack(spacing: 8) {
                ForEach(Array(content.buttons.enumerated()), id: \.element.id) { index, button in
                    SettingsButton(button.title, look: index == 0 ? .onUpdateCard : .secondOnUpdateCard) { act(button.action) }
                }
                if let progress = content.progress { bar(progress) }
            }
            .frame(height: Cutaway.SettingsSize.button)
            .padding(.top, 18)
        }
        .foregroundStyle(Color(PaletteContrast.white))
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SlantedFill(colors: CutawayPalette.updateCard, degrees: 120, radius: Cutaway.Radius.settingsHero))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func bar(_ progress: UpdateCardContent.Progress) -> some View {
        switch progress {
        case .waiting:
            // Always light: the card has the same colours in both modes.
            ProgressView().controlSize(.small).environment(\.colorScheme, .dark).accessibilityLabel(content.text)
        case .share(let share):
            Capsule().fill(Color(CutawayPalette.updateTrack)).frame(width: 280, height: 8)
                .overlay(alignment: .leading) { Capsule().fill(Color(PaletteContrast.white)).frame(width: max(8, 280 * share), height: 8) }
                .accessibilityElement()
                .accessibilityLabel("Download")
                .accessibilityValue("\(Int((share * 100).rounded())) percent")
        }
    }
}

private struct ReleaseNotes: View {
    let update: AvailableUpdate
    let open: (URL) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(update.releaseName).cutaway(Cutaway.Typography.sentence).accessibilityAddTraits(.isHeader)
                Text("Version \(update.version.withoutBuild.description)").cutaway(Cutaway.Typography.body).foregroundStyle(settingsColors.secondTextOnCard)
            }
            ScrollView {
                Text(update.releaseNotes.isEmpty ? "There are no notes for this version." : update.releaseNotes)
                    .cutaway(Cutaway.Typography.body).lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            HStack {
                SettingsButton("View on GitHub") { open(update.releaseURL) }
                Spacer()
                SettingsButton("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .foregroundStyle(settingsColors.text)
        .padding(22)
        .frame(width: 480, height: 360)
        .background(settingsColors.solidCard)
    }
}
