import CoreVideo
import Flutter
import Foundation
import Testing

@testable import Runner

struct RunnerTests {
  /// Two red pictures, then two blue ones, 160x96. Only the first carries the headers.
  static let clip = Data(
    base64Encoded: """
      AAAAAWdCwArZAo2wEQAAAwABAAADABQPEiZIAAAAAWjLg8sgAAABZYiEDvEYoAAmdxwABGVjgACnhJycnJycnJycnX\
      XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXgAAAAAUGaOBvg9gAAAAFBmlQHfG4oAAsKxwABTwjg\
      ACFXifE+J8T4nxPifE+J8/n8/n8/n8/n8/n8/n8/n8/n8/n8/n8/n8/n8/n8/n8/n8/n8/n8/n8/n8/n8/n8/n8/n8\
      /n8/n8AAAAAUGaYDfB7A==
      """)!

  static var pictures: [Data] {
    let start = Data([0, 0, 0, 1])
    let units = H264Decoder.units(of: [UInt8](clip)).map { start + Data($0) }
    return [units[0] + units[1] + units[2]] + units[3...]
  }

  /// Blue, green and red in the middle of the picture.
  static func middle(_ picture: CVPixelBuffer) -> (Int, Int, Int) {
    CVPixelBufferLockBaseAddress(picture, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
    let row = CVPixelBufferGetBytesPerRow(picture)
    let base = CVPixelBufferGetBaseAddress(picture)!.assumingMemoryBound(to: UInt8.self)
    let at = CVPixelBufferGetHeight(picture) / 2 * row + CVPixelBufferGetWidth(picture) / 2 * 4
    return (Int(base[at]), Int(base[at + 1]), Int(base[at + 2]))
  }

  @Test func everyPictureComesOutAtOnce() throws {
    let decoder = H264Decoder()
    #expect(Self.pictures.count == 4)
    for (index, data) in Self.pictures.enumerated() {
      let picture = try #require(try decoder.decode(data))
      #expect(CVPixelBufferGetWidth(picture) == 160 && CVPixelBufferGetHeight(picture) == 96)
      let (blue, _, red) = Self.middle(picture)
      #expect(index < 2 ? red > 200 && blue < 60 : blue > 200 && red < 60, "picture \(index): \(red) \(blue)")
    }
  }

  @Test func aNewStreamWorksAfterAFailure() throws {
    let decoder = H264Decoder()
    #expect(throws: (any Error).self) { try decoder.decode(Self.pictures[1]) }
    #expect(try decoder.decode(Self.pictures[0]) != nil)
    #expect(try decoder.decode(Data([0, 0, 0, 1, 9, 16])) == nil)
    #expect(try decoder.decode(Self.pictures[1]) != nil)
  }

  final class Textures: NSObject, FlutterTextureRegistry {
    var shown = 0
    var removed = 0
    func register(_ texture: FlutterTexture) -> Int64 { 5 }
    func textureFrameAvailable(_ textureId: Int64) { shown += 1 }
    func unregisterTexture(_ textureId: Int64) { removed += 1 }
  }

  @MainActor @Test func theTextureHoldsTheLatestPicture() async throws {
    let textures = Textures()
    let video = TvVideo(textures: textures)
    @MainActor func call(_ method: String, _ data: Data? = nil) async -> Any? {
      await withCheckedContinuation { done in
        let argument = data.map { FlutterStandardTypedData(bytes: $0) }
        video.handle(FlutterMethodCall(methodName: method, arguments: argument)) { done.resume(returning: $0) }
      }
    }
    #expect(await call("open") as? Int64 == 5)
    #expect(video.copyPixelBuffer() == nil)
    #expect(await call("show", Self.pictures[1]) is FlutterError)
    for data in Self.pictures { #expect(await call("show", data) == nil) }
    #expect(textures.shown == 4)
    let (blue, _, red) = Self.middle(try #require(video.copyPixelBuffer()).takeRetainedValue())
    #expect(blue > 200 && red < 60)
    _ = await call("close")
    #expect(textures.removed == 1)
  }
}
