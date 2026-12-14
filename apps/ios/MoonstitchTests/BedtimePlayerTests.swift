import MediaPlayer
import XCTest
@testable import Moonstitch

final class BedtimePlayerTests: XCTestCase {
    func testLockScreenShowsTheStoryAndPage() {
        let info = NowPlaying.info(title: "Maya and the Moon", page: 2, pageCount: 8, isPlaying: true)
        XCTAssertEqual(info[MPMediaItemPropertyTitle] as? String, "Maya and the Moon")
        XCTAssertEqual(info[MPMediaItemPropertyArtist] as? String, "Page 3 of 8")
        XCTAssertEqual(info[MPNowPlayingInfoPropertyPlaybackRate] as? Double, 1.0)

        let paused = NowPlaying.info(title: "Maya and the Moon", page: 0, pageCount: 8, isPlaying: false)
        XCTAssertEqual(paused[MPNowPlayingInfoPropertyPlaybackRate] as? Double, 0.0)
    }

    func testSleepTimerDurations() {
        XCTAssertNil(SleepTimer.off.duration)
        XCTAssertEqual(SleepTimer.twentyMinutes.duration, .seconds(1200))
        XCTAssertEqual(SleepTimer.allCases.map(\.label), ["Off", "10 Min", "20 Min", "30 Min"])
    }
}
