import XCTest
@testable import iStatsCore

final class ConnectionFitnessTests: XCTestCase {

    private func fitness(
        _ latency: Double? = 14, loss: Double? = 0, jitter: Double? = 2, fastest: Double? = nil, isOffline: Bool = false
    ) -> ConnectionFitness {
        ConnectionFitness(isOffline: isOffline, latencyMs: latency, lossPercent: loss, jitterMs: jitter, fastestDownload: fastest)
    }

    func testLimits() {
        XCTAssertEqual(fitness().videoCalls, .good)
        XCTAssertEqual(fitness().onlineGames, .good)
        XCTAssertEqual(fitness(149.9).videoCalls, .good)
        XCTAssertEqual(fitness(150).videoCalls, .notGood(.delay(ms: 150)))
        XCTAssertEqual(fitness(49.9).onlineGames, .good)
        XCTAssertEqual(fitness(50).onlineGames, .notGood(.delay(ms: 50)))
        XCTAssertEqual(fitness(loss: 1).videoCalls, .good)
        XCTAssertEqual(fitness(loss: 1).onlineGames, .notGood(.loss(percent: 1)))
        XCTAssertEqual(fitness(loss: 2).videoCalls, .notGood(.loss(percent: 2)))
        XCTAssertEqual(fitness(jitter: 30).videoCalls, .notGood(.unevenDelay(ms: 30)))
        XCTAssertEqual(fitness(jitter: 30).onlineGames, .good)
    }

    func testVideoNeedsASpeedThatWasSeen() {
        XCTAssertEqual(fitness(fastest: nil).video4K, .notSeenYet)
        XCTAssertEqual(fitness(fastest: 3_124_999).video4K, .notSeenYet)
        XCTAssertEqual(fitness(fastest: 3_125_000).video4K, .good, "25 Mbit/s")
        XCTAssertEqual(fitness(fastest: .nan).video4K, .notSeenYet)
    }

    func testWhatIsNotMeasuredIsUnknown() {
        XCTAssertEqual(fitness(nil).videoCalls, .unknown)
        XCTAssertEqual(fitness(nil).onlineGames, .unknown)
        XCTAssertEqual(fitness(loss: nil).onlineGames, .unknown)
        XCTAssertEqual(fitness(jitter: nil).videoCalls, .unknown)
        XCTAssertEqual(fitness(.nan).videoCalls, .unknown)
        XCTAssertEqual(fitness(-1).videoCalls, .unknown)
        XCTAssertEqual(fitness(nil, loss: 12).videoCalls, .notGood(.loss(percent: 12)), "One failed limit is enough")
    }

    func testOffline() {
        let offline = fitness(fastest: 1e9, isOffline: true)
        XCTAssertEqual([offline.videoCalls, offline.onlineGames, offline.video4K], Array(repeating: .notGood(.offline), count: 3))
    }

    func testFromTheConnectionHealth() {
        func health(_ status: NetworkConnectionStatus = .connected, latency: Double? = 14, loss: Double = 0, isProbing: Bool = false) -> ConnectionFitness {
            ConnectionFitness(health: NetworkConnectionHealth(
                status: status, reason: "", isPathSatisfied: true, latencyMs: latency, packetLossPercent: loss, jitterMs: 2, isProbing: isProbing
            ), fastestDownload: nil)
        }
        XCTAssertEqual(health().videoCalls, .good)
        XCTAssertEqual(health(.disconnected).videoCalls, .notGood(.offline))
        XCTAssertEqual(health(isProbing: true).videoCalls, .unknown)
        XCTAssertEqual(health(latency: nil).videoCalls, .unknown, "A firewall blocks the check")
        XCTAssertEqual(health(latency: nil, loss: 12.5).videoCalls, .notGood(.loss(percent: 12.5)))
        XCTAssertEqual(ConnectionFitness(health: nil, fastestDownload: nil).videoCalls, .unknown)
    }
}
