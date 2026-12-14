// Recognise.swift: the lyrics of ANY source song (Marko, 14.12.2026: "prepare any song ... I can fix verses and choruses which
// you recognized and organized, and then send to Suno"). Three steps, all on the free key ring (LineHelper.keys, never 5WeT):
//   1. hear: the vocal stem (song.json "vocals") or the song itself, as 16 kHz mono WAV, through whisper-large-v3 with word times
//   2. organise: the heard text into sung lines under [Verse 1] / [Chorus] / [Bridge] / [Outro] tags (gpt-oss-120b)
//   3. time: every organised word matched in order to the heard words; the rest placed between its neighbours
// The old lyrics are kept in versions/ before the new ones are written.
import AVFoundation
import Foundation

enum Recognise {
    struct Heard { let w: String; let start: Double; let end: Double }
    struct Seg { let start: Double; let end: Double; let logprob: Double }

    /// 16 kHz mono 16-bit WAV (about 1.9 MB a minute; the engine takes up to 25 MB)
    static func speechWav(_ src: URL) throws -> URL {
        let inF = try AVAudioFile(forReading: src)
        guard let outFmt = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true),
              let conv = AVAudioConverter(from: inF.processingFormat, to: outFmt),
              let inBuf = AVAudioPCMBuffer(pcmFormat: inF.processingFormat, frameCapacity: 32768) else { throw LineHelper.fail("cannot read the audio") }
        conv.downmix = true
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sunodesk-\(UUID().uuidString).wav")
        let out = try AVAudioFile(forWriting: url, settings: outFmt.settings, commonFormat: .pcmFormatInt16, interleaved: true)
        var eof = false
        while true {
            guard let outBuf = AVAudioPCMBuffer(pcmFormat: outFmt, frameCapacity: 16384) else { break }
            var err: NSError?
            let st = conv.convert(to: outBuf, error: &err) { n, status in
                if eof { status.pointee = .endOfStream; return nil }
                do { try inF.read(into: inBuf, frameCount: min(n, 32768)) } catch { eof = true; status.pointee = .endOfStream; return nil }
                if inBuf.frameLength == 0 { eof = true; status.pointee = .endOfStream; return nil }
                status.pointee = .haveData
                return inBuf
            }
            if outBuf.frameLength > 0 { try out.write(from: outBuf) }
            if st == .endOfStream || st == .error { break }
        }
        return url
    }

    /// one call on the free ring, synchronous (call it off the main thread); a refused key passes to the next
    static func call(_ make: (String) -> URLRequest) throws -> Data {
        let ks = LineHelper.keys()
        guard !ks.isEmpty else { throw LineHelper.fail("no free key found") }
        var last = "every free key refused the call"
        for i in 0..<ks.count {
            let slot = (LineHelper.first + i) % ks.count
            let sem = DispatchSemaphore(value: 0)
            var data: Data?, code = 0
            URLSession.shared.dataTask(with: make(ks[slot])) { d, r, _ in data = d; code = (r as? HTTPURLResponse)?.statusCode ?? 0; sem.signal() }.resume()
            sem.wait()
            if code == 200, let data { LineHelper.first = slot; return data }
            if ![0, 401, 403, 429].contains(code) { last = "the engine answered HTTP \(code)" ; if code != 413 { continue } else { break } }
        }
        throw LineHelper.fail(last)
    }

    static func hear(_ wav: URL, language: String?, offset: Double = 0) throws -> (text: String, words: [Heard], segs: [Seg]) {
        let audio = try Data(contentsOf: wav)
        let data = try call { key in
            let b = "----sunodesk\(UUID().uuidString)"
            var body = Data()
            func field(_ k: String, _ v: String) { body.append("--\(b)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n".data(using: .utf8)!) }
            field("model", "whisper-large-v3"); field("response_format", "verbose_json"); field("temperature", "0")
            field("timestamp_granularities[]", "word"); field("timestamp_granularities[]", "segment")
            if let language { field("language", language) }
            body.append("--\(b)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"song.wav\"\r\nContent-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
            body.append(audio); body.append("\r\n--\(b)--\r\n".data(using: .utf8)!)
            var r = URLRequest(url: URL(string: "https://api.groq.com/openai/v1/audio/transcriptions")!)
            r.httpMethod = "POST"; r.timeoutInterval = 300; r.httpBody = body
            r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            r.setValue("multipart/form-data; boundary=\(b)", forHTTPHeaderField: "Content-Type")
            return r
        }
        let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let words = (j["words"] as? [[String: Any]] ?? []).compactMap { w -> Heard? in
            guard let s = SongAnalysis.num(w["start"]), let e = SongAnalysis.num(w["end"]), e - s >= 0.04 else { return nil }
            return Heard(w: (w["word"] as? String ?? "").trimmingCharacters(in: .whitespaces), start: s + offset, end: e + offset)
        }
        let segs = (j["segments"] as? [[String: Any]] ?? []).compactMap { g -> Seg? in
            guard let s = SongAnalysis.num(g["start"]), let e = SongAnalysis.num(g["end"]), let lp = SongAnalysis.num(g["avg_logprob"]) else { return nil }
            return Seg(start: s + offset, end: e + offset, logprob: lp)
        }
        return (j["text"] as? String ?? "", words, segs)
    }

    /// the speech WAV in pieces of about a minute (the second hearing: a fresh ear on each piece)
    static func pieces(_ wav: URL, seconds: Double = 60) throws -> [(URL, Double)] {
        let f = try AVAudioFile(forReading: wav)
        let sr = f.processingFormat.sampleRate, n = AVAudioFrameCount(seconds * sr)
        var out: [(URL, Double)] = []
        var pos: AVAudioFramePosition = 0
        while pos < f.length {
            f.framePosition = pos
            let len = AVAudioFrameCount(min(Int64(n), f.length - pos))
            guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: len) else { break }
            try f.read(into: b, frameCount: len)
            let u = FileManager.default.temporaryDirectory.appendingPathComponent("sunodesk-piece-\(UUID().uuidString).wav")
            let w = try AVAudioFile(forWriting: u, settings: f.fileFormat.settings, commonFormat: f.processingFormat.commonFormat,
                                    interleaved: f.processingFormat.isInterleaved)
            try w.write(from: b)
            out.append((u, Double(pos) / sr))
            pos += AVAudioFramePosition(len)
        }
        return out
    }

    /// a word is unsure when the two hearings disagree about it, the first hearing did not really hear it, or whisper itself
    /// was unsure of that stretch (avg_logprob); at most 30, the weakest first
    static func flagUnsure(_ lines: inout [LyricLine], first: [Heard], second: [Heard], segs: [Seg]) {
        var cands: [(Int, Int, Double)] = []
        for li in lines.indices where !lines[li].tag {
            for (k, w) in lines[li].words.enumerated() {
                let n = norm(w.w)
                guard n.count >= 3 else { continue }
                let near: ([Heard]) -> Double = { hs in
                    hs.filter { $0.end >= w.start - 1.5 && $0.start <= w.end + 1.5 }.map { similar(n, norm($0.w)) }.max() ?? 0
                }
                let a = near(first), b = second.isEmpty ? 1 : near(second)
                let lp = segs.first { $0.start <= w.start && $0.end >= w.start }?.logprob ?? 0
                var score = min(a, b)
                if lp < -0.9 { score = min(score, 0.8) }
                if score < 0.85 { cands.append((li, k, score)) }
            }
        }
        for (li, k, _) in cands.sorted(by: { $0.2 < $1.2 }).prefix(30) { lines[li].words[k].unsure = true }
    }

    /// 2 to 4 options for every unsure word, from the language model, in one call
    static func alternatives(_ lines: inout [LyricLine]) throws {
        var items: [[String: Any]] = []
        for li in lines.indices { for (k, w) in lines[li].words.enumerated() where w.unsure {
            items.append(["id": "\(li).\(k)", "word": w.w, "line": lines[li].text])
        } }
        guard !items.isEmpty else { return }
        let ask = String(data: (try? JSONSerialization.data(withJSONObject: items)) ?? Data(), encoding: .utf8) ?? "[]"
        let system = "You help a singer check song lyrics heard by speech recognition. For each item (a word in its sung line) give 2 to 4 "
            + "real words in the song's language that sound like it AND fit the line's meaning and syllables; the heard word first. "
            + "Words that sound alike can be a deliberate gradation (Croatian: osjetiti / osvijestiti / osvijetliti). "
            + "Answer only with a JSON object: {\"<id>\": [\"word\", ...], ...}"
        let data = try call { key in
            var r = URLRequest(url: URL(string: "https://api.groq.com/openai/v1/chat/completions")!)
            r.httpMethod = "POST"; r.timeoutInterval = 120
            r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization"); r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: ["model": LineHelper.model, "temperature": 0.3,
                "response_format": ["type": "json_object"],
                "messages": [["role": "system", "content": system], ["role": "user", "content": ask]]])
            return r
        }
        let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let txt = ((j["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])?["content"] as? String ?? "{}"
        let m = (try? JSONSerialization.jsonObject(with: Data(txt.utf8))) as? [String: Any] ?? [:]
        for (id, v) in m {
            let p = id.split(separator: ".").compactMap { Int($0) }
            guard p.count == 2, p[0] < lines.count, p[1] < lines[p[0]].words.count, let alts = v as? [String] else { continue }
            var seen = Set<String>(), out: [String] = []
            for a in [lines[p[0]].words[p[1]].w] + alts where !a.isEmpty && seen.insert(a.lowercased()).inserted { out.append(a) }
            lines[p[0]].words[p[1]].alts = Array(out.prefix(5))
        }
    }

    static func organise(_ text: String) throws -> String {
        let system = "You are a careful lyrics editor. You receive the raw speech-to-text of a sung song. Write the lyrics as sung: "
            + "one sung line per line, grouped into sections with tags on their own line: [Intro], [Verse 1], [Verse 2], [Pre-Chorus], "
            + "[Chorus], [Bridge], [Outro]. A repeated refrain is a [Chorus] each time it comes back. Correct only words that are clearly "
            + "misheard (spelling, word breaks) and keep the singer's language; drop text that is not sung (credits, thanks, channel "
            + "names, talking). Words that sound alike can be a deliberate gradation (in Croatian: osjetiti / osvijestiti / osvijetliti, "
            + "feel / become conscious / light up): when a line is repeated with a small change, keep each repetition exactly as heard, "
            + "never make two lines the same word because they sound alike. Where you are not sure which of two similar words is sung, "
            + "write the one you hear and add ' (?)' at the end of that line for the singer to check by ear. "
            + "Answer with the lyrics only, nothing else."
        let data = try call { key in
            var r = URLRequest(url: URL(string: "https://api.groq.com/openai/v1/chat/completions")!)
            r.httpMethod = "POST"; r.timeoutInterval = 120
            r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization"); r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: ["model": LineHelper.model, "temperature": 0.2,
                "messages": [["role": "system", "content": system], ["role": "user", "content": text]]])
            return r
        }
        let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let out = ((j["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])?["content"] as? String ?? ""
        if out.isEmpty { throw LineHelper.fail("the organiser gave no lyrics") }
        return out
    }

    static func norm(_ s: String) -> String {
        s.lowercased().folding(options: .diacriticInsensitive, locale: nil).filter { $0.isLetter || $0.isNumber }
    }
    static func similar(_ a: String, _ b: String) -> Double {
        let x = Array(a), y = Array(b)
        if x.isEmpty || y.isEmpty { return 0 }
        var d = Array(0...y.count)
        for i in 1...x.count {
            var p = d[0]; d[0] = i
            for j in 1...y.count { let c = d[j]; d[j] = min(d[j] + 1, d[j - 1] + 1, p + (x[i - 1] == y[j - 1] ? 0 : 1)); p = c }
        }
        return 1 - Double(d[y.count]) / Double(max(x.count, y.count))
    }

    /// lyrics text (with [tags]) + heard words -> timed lines (monotonic, each organised word matched forward)
    static func time(_ lyrics: String, _ heard: [Heard]) -> [LyricLine] {
        var lines: [LyricLine] = lyrics.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .map { LyricLine(text: $0, tag: $0.hasPrefix("["), start: nil, end: nil, words: [], original: $0) }
        let h = heard.map { norm($0.w) }
        var ptr = 0
        var flat: [(line: Int, word: String, s: Double?, e: Double?)] = []
        for (li, l) in lines.enumerated() where !l.tag {
            for w in l.text.split(separator: " ").map(String.init) {
                let n = norm(w)
                var hit: Int?
                var best = 0.0
                for k in ptr..<min(h.count, ptr + 14) {
                    let s = similar(n, h[k]); if s > best { best = s; hit = k }; if s == 1 { break }
                }
                if let k = hit, best >= 0.6 { flat.append((li, w, heard[k].start, heard[k].end)); ptr = k + 1 }
                else { flat.append((li, w, nil, nil)) }
            }
        }
        // place the unmatched words between their timed neighbours
        let known = flat.indices.filter { flat[$0].s != nil }
        for i in flat.indices where flat[i].s == nil {
            let prev = known.last { $0 < i }, next = known.first { $0 > i }
            let a = prev.map { flat[$0].e! } ?? (next.map { max(0, flat[$0].s! - 2) } ?? 0)
            let b = next.map { flat[$0].s! } ?? (a + 2)
            let lo = prev ?? -1, hi = next ?? flat.count
            let frac = Double(i - lo) / Double(hi - lo)
            let t = a + (b - a) * frac
            flat[i].s = t; flat[i].e = min(b, t + max(0.15, (b - a) / Double(hi - lo)))
        }
        for li in lines.indices where !lines[li].tag {
            let ws = flat.filter { $0.line == li }
            lines[li].words = ws.map { Word(w: $0.word, start: $0.s!, end: $0.e!) }
            lines[li].start = ws.first?.s; lines[li].end = ws.last?.e
        }
        for li in lines.indices where lines[li].tag {
            lines[li].start = lines[(li + 1)...].first { !$0.tag && $0.start != nil }?.start
        }
        return lines
    }
}
