import Foundation

/// 16-bit mono PCM WAV of a sine tone, for the listen, sent and error earcons.
public func sineWAV(frequency: Double, durationMs: Int, sampleRate: Int = 16000) -> Data {
    let sampleCount = sampleRate * durationMs / 1000
    let dataBytes = sampleCount * 2
    var wav = Data(capacity: 44 + dataBytes)

    func append<T: FixedWidthInteger>(_ value: T) {
        withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) }
    }

    wav.append(contentsOf: Array("RIFF".utf8))
    append(UInt32(36 + dataBytes))
    wav.append(contentsOf: Array("WAVEfmt ".utf8))
    append(UInt32(16))
    append(UInt16(1))
    append(UInt16(1))
    append(UInt32(sampleRate))
    append(UInt32(sampleRate * 2))
    append(UInt16(2))
    append(UInt16(16))
    wav.append(contentsOf: Array("data".utf8))
    append(UInt32(dataBytes))

    for index in 0..<sampleCount {
        let time = Double(index) / Double(sampleRate)
        let sample = sin(2 * Double.pi * frequency * time) * 0.3 * Double(Int16.max)
        append(Int16(sample))
    }
    return wav
}
