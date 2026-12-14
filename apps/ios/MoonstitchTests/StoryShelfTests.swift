import XCTest
@testable import Moonstitch

final class StoryShelfTests: XCTestCase {
    private var root: URL!
    private var shelf: StoryShelf!

    override func setUp() {
        root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        shelf = StoryShelf(root: root)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
    }

    private func story(_ id: String, createdAt: String, picture: String?) -> StoryDTO {
        StoryDTO(id: id, title: "\(id) title", theme: "space", mood: "calm", lengthMinutes: 5, createdAt: createdAt,
                 pages: [StoryPageDTO(index: 0, text: "Once.", imageStatus: picture == nil ? "NONE" : "READY", imageUrl: picture)])
    }

    func testKeepsStoriesAndPicturesForOfflineReading() async {
        let older = story("a", createdAt: "2026-12-01T20:00:00.000Z", picture: "/v1/images/a")
        let newer = story("b", createdAt: "2026-12-02T20:00:00.000Z", picture: nil)
        await shelf.keep(older) { _ in Data([1, 2, 3]) }
        await shelf.keep(newer) { _ in XCTFail("no picture to fetch"); return Data() }

        let summaries = await shelf.summaries()
        XCTAssertEqual(summaries.map(\.id), ["b", "a"])
        XCTAssertEqual(summaries.last?.coverUrl, "/v1/images/a")
        let picture = await shelf.image(path: "/v1/images/a")
        XCTAssertEqual(picture, Data([1, 2, 3]))
        let reopened = await shelf.story(id: "a")
        XCTAssertEqual(reopened, older)
    }

    func testDropsStoriesTheServerNoLongerListsWithTheirPictures() async {
        await shelf.keep(story("a", createdAt: "2026-12-01T20:00:00.000Z", picture: "/v1/images/a")) { _ in Data([9]) }
        await shelf.keep(story("b", createdAt: "2026-12-02T20:00:00.000Z", picture: nil)) { _ in Data() }

        await shelf.keepOnly(ids: ["b"])

        let ids = await shelf.summaries().map(\.id)
        XCTAssertEqual(ids, ["b"])
        let picture = await shelf.image(path: "/v1/images/a")
        XCTAssertNil(picture)
    }

    func testRetriesAPictureThatFailedToDownload() async {
        let kept = story("a", createdAt: "2026-12-01T20:00:00.000Z", picture: "/v1/images/a")
        await shelf.keep(kept) { _ in throw URLError(.notConnectedToInternet) }
        let missing = await shelf.image(path: "/v1/images/a")
        XCTAssertNil(missing)

        await shelf.keep(kept) { _ in Data([7]) }
        let picture = await shelf.image(path: "/v1/images/a")
        XCTAssertEqual(picture, Data([7]))
    }
}
