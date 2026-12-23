import Foundation
import Testing

@testable import Ormont

struct WordingTests {
  @Test(
    arguments: [
      SyncError.unreachable, SyncError.unauthorized, SyncError.emailTaken, KeychainError(status: -34018),
      CryptoError.tampered,
    ] as [any LocalizedError]
  )
  func errorsReadAsSentences(error: any LocalizedError) {
    let text = (error as any Error).localizedDescription

    #expect(text.hasSuffix("."))
    #expect(!text.contains("error "))
  }
}
