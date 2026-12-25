// Looks through the films of the finger tests (they run in the dark look) for
// moments when the whole screen is white: a flash in a dark room hurts.
//   swift scripts/film-check.swift <folder of exported attachments>
import AVFoundation
import Foundation

let folder = URL(fileURLWithPath: CommandLine.arguments[1])

/// File name → the test it was filmed in (manifest.json of `xcresulttool export attachments`).
func names() -> [String: String] {
    guard let data = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")),
          let tests = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [:] }
    var out: [String: String] = [:]
    for test in tests {
        for a in test["attachments"] as? [[String: Any]] ?? [] {
            if let file = a["exportedFileName"] as? String { out[file] = test["testIdentifier"] as? String }
        }
    }
    return out
}

/// The mean brightness of a frame, 0…255, from every fourth pixel of a small copy.
func brightness(_ image: CVPixelBuffer) -> Double {
    CVPixelBufferLockBaseAddress(image, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(image)?.assumingMemoryBound(to: UInt8.self) else { return 0 }
    let (w, h, row) = (CVPixelBufferGetWidth(image), CVPixelBufferGetHeight(image), CVPixelBufferGetBytesPerRow(image))
    var sum = 0, n = 0
    for y in stride(from: 0, to: h, by: 2) {
        for x in stride(from: 0, to: w, by: 2) {
            let p = y * row + x * 4
            sum += (Int(base[p]) + Int(base[p + 1]) * 6 + Int(base[p + 2]) * 3) / 10
            n += 1
        }
    }
    return Double(sum) / Double(max(1, n))
}

/// Prints every white moment. 0: there was none.
func look() async -> Int32 {
    let known = names()
    var films = 0, flashes = 0
    for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where file.pathExtension == "mp4" {
        let asset = AVURLAsset(url: file)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first, let reader = try? AVAssetReader(asset: asset) else { continue }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 128, kCVPixelBufferHeightKey as String: 256])
        reader.add(output)
        guard reader.startReading() else { continue }
        films += 1
        // (a film has a frame only where something changed)
        var white: [(from: Double, to: Double)] = []
        var since: Double?, last = 0.0
        while let sample = output.copyNextSampleBuffer() {
            guard let image = CMSampleBufferGetImageBuffer(sample) else { continue }
            last = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            if brightness(image) > 200 {
                since = since ?? last
            } else if let from = since {
                white.append((from, last))
                since = nil
            }
        }
        if let from = since { white.append((from, last)) }
        for w in white {
            print(String(format: "white for %.2f s at %.1f s: %@", w.to - w.from, w.from, known[file.lastPathComponent] ?? file.lastPathComponent))
        }
        flashes += white.count
    }
    print("\(films) films, \(flashes) white moments")
    return films > 0 && flashes == 0 ? 0 : 1
}

exit(await look())
