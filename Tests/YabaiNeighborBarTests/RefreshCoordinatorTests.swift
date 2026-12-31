import XCTest
@testable import YabaiNeighborBar

private actor FetchProbe {
    var calls = 0
    var active = 0
    var maximum = 0
    func fetch() async throws -> Int {
        calls += 1
        active += 1
        maximum = max(maximum, active)
        try await Task.sleep(for: .milliseconds(40))
        active -= 1
        if calls == 1 { throw YabaiClientError.timedOut }
        return calls
    }
    func counts() -> (Int, Int) { (calls, maximum) }
}

@MainActor
final class RefreshCoordinatorTests: XCTestCase {
    func testOverlappingTriggersCoalesceAndRecover() async {
        let probe = FetchProbe()
        let outcomes = expectation(description: "failure then recovery")
        outcomes.expectedFulfillmentCount = 2
        var results: [String] = []
        let coordinator = RefreshCoordinator<Int>(fetch: { try await probe.fetch() }) { result in
            switch result {
            case .success: results.append("success")
            case .failure: results.append("failure")
            }
            outcomes.fulfill()
        }
        for _ in 0..<10_000 { coordinator.refresh() }
        await fulfillment(of: [outcomes], timeout: 3)
        XCTAssertEqual(results, ["failure", "success"])
        let (calls, maximum) = await probe.counts()
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(maximum, 1)
        coordinator.stop()
    }

    func testResourceSampleAndProtection() throws {
        let sample = try XCTUnwrap(ResourceSample())
        XCTAssertGreaterThan(sample.descriptors, 0)
        XCTAssertGreaterThan(sample.footprint, 0)
        XCTAssertGreaterThan(sample.threads, 0)
        var guardrail = LoadGuard()
        for _ in 0..<2 { guardrail.observe(cpu: 6, bytes: 0) }
        XCTAssertFalse(guardrail.reduced)
        guardrail.observe(cpu: 0, bytes: 110 * 1024 * 1024)
        XCTAssertTrue(guardrail.reduced)
        guardrail.observe(cpu: 3, bytes: 0)
        XCTAssertTrue(guardrail.reduced)
        guardrail.observe(cpu: 1, bytes: 0)
        XCTAssertFalse(guardrail.reduced)
        XCTAssertEqual([0, 1, 2, 3, 100].map { RefreshCoordinator<Int>.delay(failures: $0) }, [0, 1, 2, 4, 120])
    }

    func testStopDiscardsInflightResult() async {
        let probe = FetchProbe()
        let unexpected = expectation(description: "no callback after stop")
        unexpected.isInverted = true
        let coordinator = RefreshCoordinator<Int>(fetch: { try await probe.fetch() }) { _ in
            unexpected.fulfill()
        }
        coordinator.refresh()
        coordinator.stop()
        await fulfillment(of: [unexpected], timeout: 0.15)
    }
}
