import CoreMedia
import CoreVideo
import Flutter
import VideoToolbox

/// Decodes H.264, one whole picture at a time.
final class H264Decoder {
  struct Failure: Error { let status: OSStatus }

  private var session: VTDecompressionSession?
  private var format: CMVideoFormatDescription?
  private var sps = Data()
  private var pps = Data()

  deinit { reset() }

  func reset() {
    if let session { VTDecompressionSessionInvalidate(session) }
    session = nil
    format = nil
  }

  /// Nil when the data holds no picture. After a failure a picture with its own headers is needed to go on.
  func decode(_ data: Data) throws -> CVPixelBuffer? {
    var slices = Data()
    var newSps = sps
    var newPps = pps
    for unit in H264Decoder.units(of: [UInt8](data)) {
      switch unit[0] & 31 {
      case 7: newSps = Data(unit)
      case 8: newPps = Data(unit)
      case 1, 5:
        withUnsafeBytes(of: UInt32(unit.count).bigEndian) { slices.append(contentsOf: $0) }
        slices.append(contentsOf: unit)
      default: break
      }
    }
    if newSps != sps || newPps != pps {
      reset()
      sps = newSps
      pps = newPps
    }
    if slices.isEmpty { return nil }
    do {
      return try picture(slices, with: ready())
    } catch {
      // The system also takes the session away from an app in the background.
      reset()
      sps = Data()
      pps = Data()
      throw error
    }
  }

  private func ready() throws -> VTDecompressionSession {
    if let session { return session }
    guard !sps.isEmpty, !pps.isEmpty else { throw Failure(status: kCMFormatDescriptionError_InvalidParameter) }
    try sps.withUnsafeBytes { (s: UnsafeRawBufferPointer) in
      try pps.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
        let sets = [s.bindMemory(to: UInt8.self).baseAddress!, p.bindMemory(to: UInt8.self).baseAddress!]
        try check(
          CMVideoFormatDescriptionCreateFromH264ParameterSets(
            allocator: nil, parameterSetCount: 2, parameterSetPointers: sets,
            parameterSetSizes: [s.count, p.count], nalUnitHeaderLength: 4, formatDescriptionOut: &format))
      }
    }
    let wanted: [CFString: Any] = [
      kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
      kCVPixelBufferMetalCompatibilityKey: true,
      kCVPixelBufferIOSurfacePropertiesKey: [CFString: Any](),
    ]
    var made: VTDecompressionSession?
    try check(
      VTDecompressionSessionCreate(
        allocator: nil, formatDescription: format!, decoderSpecification: nil,
        imageBufferAttributes: wanted as CFDictionary, outputCallback: nil, decompressionSessionOut: &made))
    VTSessionSetProperty(made!, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue)
    session = made
    return made!
  }

  private func picture(_ slices: Data, with session: VTDecompressionSession) throws -> CVPixelBuffer? {
    var block: CMBlockBuffer?
    try check(
      CMBlockBufferCreateWithMemoryBlock(
        allocator: nil, memoryBlock: nil, blockLength: slices.count, blockAllocator: nil,
        customBlockSource: nil, offsetToData: 0, dataLength: slices.count,
        flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block))
    try slices.withUnsafeBytes {
      try check(
        CMBlockBufferReplaceDataBytes(
          with: $0.baseAddress!, blockBuffer: block!, offsetIntoDestination: 0, dataLength: slices.count))
    }
    var sample: CMSampleBuffer?
    var size = slices.count
    try check(
      CMSampleBufferCreateReady(
        allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1,
        sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1, sampleSizeArray: &size,
        sampleBufferOut: &sample))
    var out: CVPixelBuffer?
    var status = noErr
    // Without the asynchronous flag the handler has run by the time this returns.
    try check(
      VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample!, flags: [], infoFlagsOut: nil) {
        result, _, image, _, _ in
        status = result
        out = image
      })
    try check(status)
    return out
  }

  private func check(_ status: OSStatus) throws {
    if status != noErr { throw Failure(status: status) }
  }

  /// The units between the start codes, without them.
  static func units(of bytes: [UInt8]) -> [[UInt8]] {
    var out: [[UInt8]] = []
    var start: Int?
    func close(at end: Int) {
      guard let from = start else { return }
      var last = end
      while last > from, bytes[last - 1] == 0 { last -= 1 }  // padding, or the zero of a longer start code
      if last > from { out.append(Array(bytes[from..<last])) }
    }
    var at = 0
    while at + 2 < bytes.count {
      if bytes[at] == 0, bytes[at + 1] == 0, bytes[at + 2] == 1 {
        close(at: at)
        start = at + 3
        at += 3
      } else {
        at += 1
      }
    }
    close(at: bytes.count)
    return out
  }
}

/// The TV's video as a Flutter texture. The other half is lib/video.dart.
final class TvVideo: NSObject, FlutterPlugin, FlutterTexture {
  private let textures: FlutterTextureRegistry
  private let decoder = H264Decoder()
  private let work = DispatchQueue(label: "quanlytv.video", qos: .userInteractive)
  private let lock = NSLock()
  private var latest: CVPixelBuffer?
  private var texture: Int64?

  init(textures: FlutterTextureRegistry) {
    self.textures = textures
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "quanlytv/video", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(TvVideo(textures: registrar.textures()), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "open":
      let id = texture ?? textures.register(self)
      texture = id
      result(id)
    case "show":
      guard let data = (call.arguments as? FlutterStandardTypedData)?.data else {
        return result(FlutterError(code: "argument", message: nil, details: nil))
      }
      work.async { [self] in
        var failure: FlutterError?
        do {
          if let picture = try decoder.decode(data) {
            lock.lock()
            latest = picture
            lock.unlock()
          }
        } catch {
          failure = FlutterError(code: "decode", message: "\(error)", details: nil)
        }
        DispatchQueue.main.async { [self] in
          if failure == nil, let texture { textures.textureFrameAvailable(texture) }
          result(failure)
        }
      }
    case "close":
      if let texture { textures.unregisterTexture(texture) }
      texture = nil
      work.async { [self] in decoder.reset() }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    lock.lock()
    defer { lock.unlock() }
    return latest.map(Unmanaged.passRetained)
  }
}
