import Foundation
import Testing
@testable import Kanif

/// A11: a conversion cancelled while it works ends cancelled, and leaves nothing behind.
struct CancelTests {
    @Test func aCancelledImageConversionThrowsAndLeavesNoFile() async throws {
        let scratch = try Scratch()
        let source = try scratch.png("picture.png")
        let output = try Files.reserve("picture", "jpg", in: scratch.folder)

        let conversion = Task {
            try await MediaEncoding.make(.image(.jpeg, side: 0), from: source, to: output) { _ in }
        }
        conversion.cancel()
        let result = await conversion.result

        #expect(throws: CancellationError.self) { try result.get() }
        #expect(!scratch.exists("picture.jpg"))
        #expect(scratch.exists("picture.png"))
    }
}
