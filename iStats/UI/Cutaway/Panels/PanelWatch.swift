import Combine
import SwiftUI
import iStatsCore

/// Tells a feed once about each set of readings, when all of them are stored. Heat, fan speed and the apps are read
/// apart from each other, and a panel that shows two of them must not draw twice.
///
/// While nobody can see the panel it is quiet, and it catches up at once afterwards.
@MainActor
final class PanelWatch {
    /// The work of the feed.
    var update: () -> Void = {}
    private var subscription: AnyCancellable?
    private var isScheduled = false
    private var isSeen = true

    /// - Parameter changes: Announced before they are stored, as `@Published` does.
    init(_ changes: [AnyPublisher<Void, Never>]) {
        subscription = Publishers.MergeMany(changes).sink { [weak self] in
            MainActor.assumeIsolated { self?.schedule() }
        }
    }

    func setSeen(_ seen: Bool) {
        guard seen != isSeen else { return }
        isSeen = seen
        if seen { update() }
    }

    private func schedule() {
        guard isSeen, !isScheduled else { return }
        isScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isScheduled = false
                if self.isSeen { self.update() }
            }
        }
    }
}

extension MetricsCoordinator {
    /// What a feed may follow. The first value is there already, so it is no change.
    var thermalChanges: AnyPublisher<Void, Never> { $latestThermal.dropFirst().map { _ in }.eraseToAnyPublisher() }
    var fanChanges: AnyPublisher<Void, Never> { $latestFan.dropFirst().map { _ in }.eraseToAnyPublisher() }
    var networkChanges: AnyPublisher<Void, Never> { $latestNetwork.dropFirst().map { _ in }.eraseToAnyPublisher() }
    var diskChanges: AnyPublisher<Void, Never> { $latestDisk.dropFirst().map { _ in }.eraseToAnyPublisher() }
    var appChanges: AnyPublisher<Void, Never> { $latestProcesses.dropFirst().map { _ in }.eraseToAnyPublisher() }
}

extension PreferencesStore {
    var changes: AnyPublisher<Void, Never> { objectWillChange.map { _ in }.eraseToAnyPublisher() }
}

/// A line of a card: a name on the left and its value on the right (`row` in `part0.js`).
struct ReadingRow<Value: View>: View {
    let destination: PanelDestination
    let name: String
    var term: MetricTerm?
    /// A long value gives way instead of the name.
    var keepsName = false
    @ViewBuilder let value: Value

    var body: some View {
        let colors = Cutaway.colors(for: destination)
        HStack(spacing: 5) {
            Text(name).cutaway(Cutaway.Typography.body).foregroundStyle(colors.secondTextOnCard).truncationMode(.middle)
                .fixedSize(horizontal: keepsName, vertical: false)
            if let term { ExplainButton(term: term, color: colors.text) }
            Spacer(minLength: 8)
            value
        }
        .lineLimit(1)
        .frame(height: 28)
    }
}

extension ReadingRow where Value == ReadingValue {
    init(destination: PanelDestination, name: String, term: MetricTerm? = nil, value: String) {
        self.init(destination: destination, name: name, term: term) { ReadingValue(destination: destination, text: value) }
    }
}

struct ReadingValue: View {
    let destination: PanelDestination
    let text: String

    var body: some View {
        Text(text).cutaway(Cutaway.Typography.bodyNumber).foregroundStyle(Cutaway.colors(for: destination).text).layoutPriority(1)
    }
}
