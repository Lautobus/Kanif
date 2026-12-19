import Foundation
import Testing
@testable import Kanif

/// A02: a download that stops halfway removes its own pieces, never a file that was there before it.
struct LeftoversTests {
    @Test func aStoppedDownloadKeepsTheSubtitlesOfAnEarlierOne() throws {
        let scratch = try Scratch()
        try scratch.file("Talk [abc].fr.srt") // from an earlier download of the same video
        try scratch.file("Talk [abc].f137.mp4.part") // an earlier piece: not this download's
        var leftovers = Leftovers()

        leftovers.writing(scratch.url("Talk [abc].mp4").path)
        try scratch.file("Talk [abc].f137.mp4")
        try scratch.file("Talk [abc].f251.webm.part")
        try scratch.file("Talk [abc].mp4.ytdl")
        leftovers.remove()

        #expect(scratch.names() == ["Talk [abc].f137.mp4.part", "Talk [abc].fr.srt"])
    }

    @Test func theFileItselfStays() throws {
        let scratch = try Scratch()
        var leftovers = Leftovers()

        leftovers.writing(scratch.url("Talk [abc].mp4").path)
        try scratch.file("Talk [abc].mp4")
        leftovers.remove()

        #expect(scratch.names() == ["Talk [abc].mp4"])
    }
}

/// A04: an image pasted in Convert is Kanif's copy, kept only while a row uses it.
@MainActor
struct PastedTests {
    @Test func aPastedCopyGoesWithItsRow() throws {
        let scratch = try Scratch()
        let pasted = try scratch.png("Pasted Image.png")
        let job = ConvertJob(source: pasted, tab: .image, result: .image(.jpeg, side: 0), folder: scratch.folder, ownsSource: true)

        job.forget()

        #expect(!scratch.exists("Pasted Image.png"))
    }

    @Test func aFileOfTheMacStaysWhenItsRowGoes() throws {
        let scratch = try Scratch()
        let file = try scratch.png("Holiday.png")
        let job = ConvertJob(source: file, tab: .image, result: .image(.jpeg, side: 0), folder: scratch.folder)

        job.forget()

        #expect(scratch.exists("Holiday.png"))
    }

    @Test func pastedCopiesNoRowUsesAreRemoved() throws {
        let scratch = try Scratch()
        let used = try scratch.png("Pasted Image 1.png")
        try scratch.png("Pasted Image 2.png") // left by a crash or an earlier version

        ConvertMedia.removeUnusedPasted(in: scratch.folder, keeping: [used])

        #expect(scratch.names() == ["Pasted Image 1.png"])
    }
}
