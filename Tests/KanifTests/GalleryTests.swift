import Foundation
import Testing
@testable import Kanif

/// A01: a change of format on a gallery's row touches only the images Kanif put in its folder.
@MainActor
struct GalleryTests {
    @Test func toJPEGConvertsOnlyKanifsImages() async throws {
        let scratch = try Scratch()
        try scratch.png("01.png")
        try scratch.png("mine.png") // added by hand
        try scratch.file("notes.txt")
        var made = ["01.png"]

        try await GalleryJob.convert(&made, in: scratch.folder, to: .jpeg)

        #expect(made == ["01.jpg"])
        #expect(scratch.names() == ["01.jpg", "mine.png", "notes.txt"])
    }

    @Test func aCancelledConversionKeepsEveryOriginal() async throws {
        let scratch = try Scratch()
        try scratch.png("01.png")
        try scratch.png("02.png")
        let conversion = Task { @MainActor in
            var made = ["01.png", "02.png"]
            try await GalleryJob.convert(&made, in: scratch.folder, to: .jpeg)
            return made
        }
        conversion.cancel()

        await #expect(throws: CancellationError.self) { try await conversion.value }
        #expect(scratch.names() == ["01.png", "02.png"])
    }

    @Test func madeFollowsEachImageWhenALaterOneFails() async throws {
        let scratch = try Scratch()
        try scratch.png("01.png")
        try scratch.file("02.png", "not an image")
        var made = ["01.png", "02.png"]

        await #expect(throws: (any Error).self) { try await GalleryJob.convert(&made, in: scratch.folder, to: .jpeg) }

        #expect(made == ["01.jpg", "02.png"])
        #expect(scratch.names() == ["01.jpg", "02.png"])
    }

    @Test func backToTheOriginalsDiscardsOnlyKanifsJPEGs() throws {
        let scratch = try Scratch()
        try scratch.png("01.png") // downloaded again
        try scratch.file("01.jpg") // Kanif's JPEG of it
        try scratch.file("mine.jpg") // added by hand
        var discarded: [String] = []

        let made = GalleryJob.backToOriginals(["01.png"], replacing: ["01.jpg"], in: scratch.folder) {
            discarded.append($0.lastPathComponent)
            try? FileManager.default.removeItem(at: $0)
        }

        #expect(made == ["01.png"])
        #expect(discarded == ["01.jpg"])
        #expect(scratch.names() == ["01.png", "mine.jpg"])
    }

    @Test func aGalleryNotDownloadedYetCanStillChangeAndRetry() {
        let job = GalleryJob(link: "https://example.com/p", result: .images(nil))

        #expect(job.canChange)
    }

    @Test func aJPEGWhoseOriginalDidntComeBackStays() throws {
        let scratch = try Scratch()
        try scratch.png("01.png") // downloaded again
        try scratch.file("01.jpg")
        try scratch.file("02.jpg") // its original failed this time
        var discarded: [String] = []

        let made = GalleryJob.backToOriginals(["01.png"], replacing: ["01.jpg", "02.jpg"], in: scratch.folder) {
            discarded.append($0.lastPathComponent)
            try? FileManager.default.removeItem(at: $0)
        }

        #expect(discarded == ["01.jpg"])
        #expect(made == ["01.png", "02.jpg"])
        #expect(scratch.names() == ["01.png", "02.jpg"])
    }

    @Test func aRowFromBeforeTheListOfMadeImagesCantChange() throws {
        let scratch = try Scratch()
        try scratch.png("01.png")
        let old = """
        {"kind":"gallery","id":"\(UUID().uuidString)","title":"Post","link":"https://example.com/p",
         "result":{"images":{}},"folder":{"url":"\(scratch.folder.absoluteString)"},"images":1,"videosLeft":0}
        """
        let job = try #require(GalleryJob(entry: Data(old.utf8)))

        #expect(!job.canChange)
    }
}
