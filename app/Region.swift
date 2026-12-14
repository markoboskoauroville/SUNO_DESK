// Region.swift: in and out points (Marko, 14.12.2026: "I need to have in and out points marking, also zooming to the waveform
// ... so we are not sending the whole song, if I don't want to, to Suno. I can crop it."). I / O at the playhead, Alt-X clears,
// a loop over the region, and the region cut to a WAV on zero crossings with 10 ms fades plus the lyric lines inside it.
import AVFoundation
import Foundation

extension Desk {
    var hasRegion: Bool { inPoint != nil || outPoint != nil }
    var regionIn: Double { inPoint ?? 0 }
    var regionOut: Double { outPoint ?? player.duration }
    var regionLength: Double { max(0, regionOut - regionIn) }

    func markIn() { inPoint = min(player.time, outPoint.map { $0 - 0.1 } ?? .infinity); syncLoop() }
    func markOut() { outPoint = max(player.time, inPoint.map { $0 + 0.1 } ?? 0); syncLoop() }
    func clearRegion() { inPoint = nil; outPoint = nil; loop = false; syncLoop() }
    func syncLoop() { player.loopRange = (loop && hasRegion && regionOut > regionIn) ? regionIn...regionOut : nil }

    /// the lyric lines inside the region (a tag comes along when its first sung line is inside)
    func regionLines() -> [LyricLine] {
        guard hasRegion else { return lines }
        var out: [LyricLine] = []
        var pendingTag: LyricLine?
        for l in lines {
            if l.tag { pendingTag = l; continue }
            guard let s = l.start else { continue }
            let e = l.end ?? s
            let mid = (s + e) / 2
            if mid >= regionIn && mid <= regionOut {
                if let t = pendingTag { out.append(t); pendingTag = nil }
                out.append(l)
            }
        }
        return out
    }
    var regionLyricsText: String {
        regionLines().map { $0.text.replacingOccurrences(of: " (?)", with: "") }.joined(separator: "\n").replacingOccurrences(of: "\n[", with: "\n\n[")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// the region of the source as a WAV in the song folder: cut on the nearest zero crossing (within 10 ms), 10 ms fades
    func exportRegion() throws -> URL {
        guard let src = audioURL, let f = folder else { throw LineHelper.fail("no audio on the desk") }
        let file = try AVAudioFile(forReading: src)
        let sr = file.processingFormat.sampleRate
        let pf = file.processingFormat
        var a = AVAudioFramePosition(regionIn * sr), b = AVAudioFramePosition(regionOut * sr)
        b = min(b, file.length); a = max(0, min(a, b - 1))
        let n = AVAudioFrameCount(b - a)
        file.framePosition = a
        guard let buf = AVAudioPCMBuffer(pcmFormat: pf, frameCapacity: n) else { throw LineHelper.fail("the region is too long") }
        try file.read(into: buf, frameCount: n)
        guard let ch = buf.floatChannelData else { throw LineHelper.fail("unsupported audio format") }
        let chans = Int(pf.channelCount), len = Int(buf.frameLength), win = Int(sr * 0.01)
        func crossing(near i: Int, forward: Bool) -> Int {
            let lo = max(0, i - win), hi = min(len - 2, i + win)
            guard lo < hi else { return i }
            var best = i, bestD = Int.max
            for k in lo...hi where (ch[0][k] <= 0 && ch[0][k + 1] > 0) || (ch[0][k] >= 0 && ch[0][k + 1] < 0) {
                if abs(k - i) < bestD { bestD = abs(k - i); best = k }
            }
            return best
        }
        let start = crossing(near: 0, forward: true), end = max(start + 1, crossing(near: len - 1, forward: false))
        let outLen = end - start
        guard let out = AVAudioPCMBuffer(pcmFormat: pf, frameCapacity: AVAudioFrameCount(outLen)), let oc = out.floatChannelData else {
            throw LineHelper.fail("cannot cut the region")
        }
        out.frameLength = AVAudioFrameCount(outLen)
        let fade = min(win, outLen / 2)
        for c in 0..<chans {
            for k in 0..<outLen {
                var g: Float = 1
                if k < fade { g = Float(k) / Float(fade) }
                if k >= outLen - fade { g = min(g, Float(outLen - 1 - k) / Float(fade)) }
                oc[c][k] = ch[c][start + k] * g
            }
        }
        let name = String(format: "region %@-%@.wav", fmt(regionIn).replacingOccurrences(of: ":", with: "."), fmt(regionOut).replacingOccurrences(of: ":", with: "."))
        let url = f.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: url)
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sr, AVNumberOfChannelsKey: chans,
                                       AVLinearPCMBitDepthKey: 24, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
                                       AVLinearPCMIsNonInterleaved: false]
        let w = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try w.write(from: out)
        return url
    }
}
