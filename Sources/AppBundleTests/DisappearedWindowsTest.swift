@testable import AppBundle
import Testing

struct DisappearedWindowsTest {
    @Test func testNothingDisappeared() {
        var state = DisappearedWindows()
        assertFalse(state.update(known: [1, 2], onScreen: [1, 2, 100]))
        assertFalse(state.update(known: [1, 2], onScreen: [1, 2]))
    }

    @Test func testStopWhenWindowIsGarbageCollected() {
        var state = DisappearedWindows()
        _ = state.update(known: [1, 2], onScreen: [1, 2])
        assertTrue(state.update(known: [1, 2], onScreen: [1]))
        for _ in 0 ..< 10 { assertFalse(state.update(known: [1], onScreen: [1])) }
    }

    @Test func testRetryLimitedNumberOfTimes() {
        var state = DisappearedWindows()
        _ = state.update(known: [1, 2], onScreen: [1, 2])
        let updates = (0 ..< 20).map { _ in state.update(known: [1, 2], onScreen: [1]) }
        assertEquals(updates.indices.filter { updates[$0] }, [0, 1, 3, 7])
    }

    @Test func testWindowIsBackOnScreen() {
        var state = DisappearedWindows()
        _ = state.update(known: [1], onScreen: [1])
        assertTrue(state.update(known: [1], onScreen: []))
        assertFalse(state.update(known: [1], onScreen: [1]))
        assertTrue(state.update(known: [1], onScreen: []))
    }

    @Test func testIgnoreWindowsThatWereNeverOnScreen() {
        var state = DisappearedWindows()
        for _ in 0 ..< 10 { assertFalse(state.update(known: [1], onScreen: [])) }
    }
}
