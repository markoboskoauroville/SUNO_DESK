// Model.swift: the song on the desk (folder, audio, djay's analysis, the timed lyrics), the player, the edits.
//
// A song folder (~/Music/Suno Desk/<title> (<id8>)/) holds:
//   song.json           title, artist, audio (absolute path), vocals, suno_id, style, exclude, model, duration
//   lyrics.json         Suno's own lyrics with times: lines [{text, tag, start, end, words:[{w,start,end}]}] (tools/time_lyrics.py)
//   lyrics.edited.json  Marko's edited lyrics (written by this app on every change, a copy in versions/ on Save)
// djay's analysis is the sidecar next to the AUDIO file: "<audio>.analysis.json" (DJAY_ANALYSIS_PRIVATE docs/SCHEMA.md,
// read with SongAnalysis.swift). Sections are ONLY djay's; when djay's sections were not read the app says so.
import AppKit
import AVFoundation
import Combine
import UniformTypeIdentifiers

struct Word {
    var w: String; var start: Double; var end: Double
    var alts: [String] = []        // what else it may be (Recognise, or by hand); the drop-down under an unsure word
    var unsure = false             // not yet checked by Marko's ear: dotted gold underline
}

struct LyricLine: Identifiable {
    let id = UUID()
    var text: String
    var tag: Bool
    var start: Double?
    var end: Double?
    var words: [Word]
    var original: String          // Suno's text of this line (to count syllables against)
    var edited: Bool { text != original }

    /// new words after an edit: the line keeps its time, the words share it by their length
    mutating func setText(_ t: String) {
        text = t
        guard !tag, let a = start, let b = end, b > a else { words = []; return }
        let parts = t.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        let total = Double(parts.reduce(0) { $0 + max(1, $1.count) })
        var x = a
        words = parts.map { p in
            let d = (b - a) * Double(max(1, p.count)) / max(1, total)
            defer { x += d }
            return Word(w: p, start: x, end: x + d)
        }
    }

    func json() -> [String: Any] {
        var d: [String: Any] = ["text": text, "tag": tag, "original": original,
                                "words": words.map { w -> [String: Any] in
                                    var d: [String: Any] = ["w": w.w, "start": w.start, "end": w.end]
                                    if !w.alts.isEmpty { d["alts"] = w.alts }
                                    if w.unsure { d["unsure"] = true }
                                    return d }]
        d["start"] = start ?? NSNull(); d["end"] = end ?? NSNull()
        return d
    }

    static func from(_ d: [String: Any]) -> LyricLine {
        let text = d["text"] as? String ?? ""
        let words = (d["words"] as? [[String: Any]] ?? []).compactMap { w -> Word? in
            guard let s = SongAnalysis.num(w["start"]), let e = SongAnalysis.num(w["end"]) else { return nil }
            return Word(w: w["w"] as? String ?? "", start: s, end: e, alts: w["alts"] as? [String] ?? [], unsure: w["unsure"] as? Bool ?? false)
        }
        return LyricLine(text: text, tag: d["tag"] as? Bool ?? text.hasPrefix("["), start: SongAnalysis.num(d["start"]),
                         end: SongAnalysis.num(d["end"]), words: words, original: d["original"] as? String ?? text)
    }
}

/// Syllables by vowel groups (Croatian and English): enough to see whether a new line still fits the melody.
enum Syllables {
    static let vowels = Set("aeiouyAEIOUYáéíóúàèìòùäëïöüAEIOU")
    static func count(_ s: String) -> Int {
        var n = 0
        for word in s.lowercased().split(whereSeparator: { !$0.isLetter }) {
            let c = Array(word)
            var inV = false
            for (i, ch) in c.enumerated() {
                let v = vowels.contains(ch)
                if v && !inV { n += 1 }
                // Croatian syllabic r between consonants or at a word edge next to one ("prst", "vrt", "trg", "rđa")
                if ch == "r" {
                    let before = i == 0 || !vowels.contains(c[i - 1]), after = i == c.count - 1 || !vowels.contains(c[i + 1])
                    if before && after && c.count > 1 { n += 1 }
                }
                inV = v
            }
        }
        return n
    }
}

struct LibrarySong: Identifiable, Hashable {
    var id: String              // Suno clip id, or the folder path for a local song
    var title: String
    var style: String
    var exclude: String
    var lyrics: String
    var model: String
    var duration: Double
    var folder: URL?
    var fromSuno: Bool
}

final class Player: ObservableObject {
    @Published var time: Double = 0
    @Published var duration: Double = 0
    @Published var playing = false
    @Published var volume: Float = 0.9 { didSet { av?.volume = volume } }
    /// the in/out region played round and round (Desk.loop)
    var loopRange: ClosedRange<Double>?
    private var av: AVAudioPlayer?
    private var timer: Timer?

    func load(_ url: URL) {
        stop()
        av = try? AVAudioPlayer(contentsOf: url)
        av?.prepareToPlay(); av?.volume = volume
        duration = av?.duration ?? 0; time = 0
    }
    func toggle() { playing ? pause() : play() }
    func play() {
        guard let av else { return }
        if let r = loopRange, av.currentTime >= r.upperBound || av.currentTime < r.lowerBound { av.currentTime = r.lowerBound }
        av.play(); playing = true
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            guard let self, let av = self.av else { return }
            if let r = self.loopRange, av.currentTime >= r.upperBound || av.currentTime < r.lowerBound - 0.5 { av.currentTime = r.lowerBound }
            self.time = av.currentTime
            if !av.isPlaying { self.playing = false; self.timer?.invalidate() }
        }
        RunLoop.main.add(timer!, forMode: .common)
    }
    func pause() { av?.pause(); playing = false; timer?.invalidate(); time = av?.currentTime ?? time }
    func stop() { av?.stop(); playing = false; timer?.invalidate() }
    func seek(_ t: Double) {
        guard let av else { return }
        av.currentTime = max(0, min(t, duration - 0.05)); time = av.currentTime
    }
}

final class Desk: ObservableObject {
    static let shared = Desk()
    let player = Player()
    @Published var folder: URL?
    @Published var song: [String: Any] = [:]
    @Published var analysis: SongAnalysis?
    @Published var lines: [LyricLine] = []
    @Published var peaks: [Float] = []                 // 0...1, `peaksPerSecond` per second
    @Published var bands: [(Float, Float, Float)] = [] // low / mid / high 0...1 (djay sidecar only)
    var peaksPerSecond: Double = 100
    @Published var status = ""
    @Published var library: [LibrarySong] = []
    @Published var reference: LibrarySong?
    @Published var dirty = false
    @Published var inPoint: Double?
    @Published var outPoint: Double?
    @Published var loop = false { didSet { syncLoop() } }
    @Published var zoom: Double = 1            // 1 = the whole song in the window
    @Published var viewStart: Double = 0       // seconds at the left edge when zoomed
    @Published var busy = ""                   // a long step under way (recognising, sending)
    @Published var fromSuno: [URL] = []
    @Published var diskChanged = false         // a watched file changed outside the app (Refresh.swift)
    var diskSeen: [String: Date] = [:]
    var folderWatch: DispatchSourceFileSystemObject?
    var diskTimer: Timer?        // song folders made by Send to Suno in this session
    private var bag: Set<AnyCancellable> = []

    static let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music/Suno Desk")

    init() { player.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag) }

    var title: String { song["title"] as? String ?? folder?.lastPathComponent ?? "No song" }
    var artist: String { song["artist"] as? String ?? "" }
    var audioURL: URL? { (song["audio"] as? String).map { URL(fileURLWithPath: $0) } }

    // ------------------------------------------------------------------ opening
    func openStartSong() {
        try? FileManager.default.createDirectory(at: Desk.home, withIntermediateDirectories: true)
        reloadLibrary()
        let last = UserDefaults.standard.string(forKey: "lastFolder").map { URL(fileURLWithPath: $0) }
        if let f = last, FileManager.default.fileExists(atPath: f.appendingPathComponent("song.json").path) { open(folder: f); return }
        if let f = library.first(where: { $0.folder != nil })?.folder { open(folder: f) }
        else { status = "No song yet: File > Open Song Folder or Open Audio File" }
    }

    func chooseFolder() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.directoryURL = Desk.home
        if p.runModal() == .OK, let u = p.url { open(folder: u) }
    }

    /// any audio file: a song folder is made for it (song.json); lyrics stay empty until timed (tools/time_lyrics.py)
    func chooseAudio() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.audio]; p.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music")
        guard p.runModal() == .OK, let u = p.url else { return }
        let f = Desk.home.appendingPathComponent(u.deletingPathExtension().lastPathComponent)
        try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        let sj = f.appendingPathComponent("song.json")
        if !FileManager.default.fileExists(atPath: sj.path) {
            let d: [String: Any] = ["title": u.deletingPathExtension().lastPathComponent, "audio": u.path]
            try? JSONSerialization.data(withJSONObject: d, options: [.prettyPrinted]).write(to: sj)
        }
        open(folder: f)
    }

    func open(folder f: URL) {
        saveLyrics(quiet: true)
        folder = f
        UserDefaults.standard.set(f.path, forKey: "lastFolder")
        song = Self.readJSON(f.appendingPathComponent("song.json")) ?? [:]
        lines = (lyricsFile().flatMap { Self.readJSON($0) }?["lines"] as? [[String: Any]] ?? []).map(LyricLine.from)
        dirty = false
        noteDiskState(); diskChanged = false; watchFolder()
        inPoint = nil; outPoint = nil; loop = false; zoom = 1; viewStart = 0
        peaks = []; bands = []
        analysis = nil
        if let a = audioURL {
            player.load(a)
            analysis = SongAnalysis(song: a.path)
            loadWave(a)
        }
        if let id = song["suno_id"] as? String, !id.isEmpty {
            reference = LibrarySong(id: id, title: title, style: song["style"] as? String ?? "", exclude: song["exclude"] as? String ?? "",
                                    lyrics: "", model: song["model"] as? String ?? "", duration: player.duration, folder: f, fromSuno: true)
        }
        status = audioURL == nil ? "song.json has no audio path" : ""
    }

    var sections: [SongAnalysis.Section] { analysis?.sections ?? [] }
    var sectionsNote: String {
        if analysis == nil { return "djay's analysis not made yet (djayan analyze --send --djay-sections)" }
        return sections.isEmpty ? "djay sections not read yet" : "sections: djay Pro"
    }
    /// Suno's own section tags with their times (from the lyrics): a second, grey lane under djay's sections
    var tagLane: [(name: String, start: Double)] {
        lines.filter { $0.tag }.compactMap { l in
            guard let s = l.start else { return nil }
            let name = l.text.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).split(separator: ":").first.map(String.init) ?? l.text
            return (name: name, start: s)
        }
    }

    // ------------------------------------------------------------------ waveform
    // ------------------------------------------------------------------ unsure words (Marko, 14.12.2026: "if it's unsure, give
    // different options ... in unsure word, I should have drop-down menu to choose from options which are possible")
    var unsureCount: Int { lines.reduce(0) { $0 + $1.words.filter { $0.unsure }.count } }
    /// the word becomes the one he picked; the line keeps its timing, the mark goes
    func pickWord(_ id: UUID, _ k: Int, _ word: String) {
        guard let i = lines.firstIndex(where: { $0.id == id }), k < lines[i].words.count else { return }
        let w = word.trimmingCharacters(in: .whitespaces)
        guard !w.isEmpty else { return }
        lines[i].words[k].w = w
        lines[i].words[k].unsure = false
        if !lines[i].words[k].alts.contains(w) { lines[i].words[k].alts.append(w) }
        lines[i].text = lines[i].words.map { $0.w }.joined(separator: " ")
        dirty = true; autosave()
    }
    /// the next unsure word after the playhead (round to the start): the player goes there, the lyrics follow
    func nextUnsure() {
        let all = lines.flatMap { l in l.words.filter { $0.unsure }.map { $0.start } }.sorted()
        guard let t = all.first(where: { $0 > player.time + 0.6 }) ?? all.first else { status = "No unsure words left"; return }
        player.seek(max(0, t - 0.5))
    }

    func reloadWave() { if let a = audioURL { loadWave(a) } }
    private func loadWave(_ url: URL) {
        if let a = analysis {
            let mn = a.waveform("min"), mx = a.waveform("max")
            if !mx.isEmpty, mn.count == mx.count {
                let pps = SongAnalysis.num((a.raw["waveform"] as? [String: Any])?["points_per_second"]) ?? 99.77
                peaksPerSecond = pps
                peaks = Self.normalised(zip(mn, mx).map { (lo, hi) in Float(max(abs(Double(hi) - 127.5), abs(Double(lo) - 127.5)) / 127.5) })
                let lo = a.waveform("low"), mi = a.waveform("mid"), hi = a.waveform("high")
                if lo.count == mx.count, mi.count == mx.count, hi.count == mx.count {
                    bands = (0..<mx.count).map { (Float(lo[$0]) / 255, Float(mi[$0]) / 255, Float(hi[$0]) / 255) }
                }
                return
            }
        }
        // no sidecar yet: our own peaks from the file (100 per second)
        DispatchQueue.global(qos: .userInitiated).async {
            guard let file = try? AVAudioFile(forReading: url) else { return }
            let sr = file.processingFormat.sampleRate
            let hop = AVAudioFrameCount(sr / 100)
            guard let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: hop * 200) else { return }
            var out: [Float] = []
            out.reserveCapacity(Int(Double(file.length) / Double(hop)) + 1)
            while (try? file.read(into: buf)) != nil, buf.frameLength > 0 {
                let n = Int(buf.frameLength), ch = Int(buf.format.channelCount)
                guard let data = buf.floatChannelData else { break }
                var i = 0
                while i < n {
                    let e = min(n, i + Int(hop)); var m: Float = 0
                    for c in 0..<ch { let p = data[c]; for j in i..<e { m = max(m, abs(p[j])) } }
                    out.append(min(1, m)); i = e
                }
            }
            DispatchQueue.main.async { if self.audioURL == url { self.peaksPerSecond = 100; self.peaks = Self.normalised(out) } }
        }
    }

    /// a quiet recording fills the height too: scaled so its loudest 0.5 % touch the edge
    static func normalised(_ p: [Float]) -> [Float] {
        guard p.count > 10 else { return p }
        let ref = p.sorted()[Int(Double(p.count) * 0.995)]
        guard ref > 0.001 else { return p }
        return p.map { min(1, $0 / ref) }
    }

    // ------------------------------------------------------------------ karaoke
    /// the line being sung: the last sung line that has started (a tag line never)
    func currentLine(at t: Double) -> Int? {
        var best: Int?
        for (i, l) in lines.enumerated() where !l.tag {
            guard let s = l.start else { continue }
            if s <= t + 0.05 { best = i } else { break }
        }
        if let b = best, let e = lines[b].end, t > e + 4 { return nil }   // a long gap: nothing lit
        return best
    }
    func jumpLine(_ step: Int) {
        let sung = lines.indices.filter { !lines[$0].tag && lines[$0].start != nil }
        guard !sung.isEmpty else { return }
        let cur = currentLine(at: player.time) ?? (step > 0 ? -1 : sung.last! + 1)
        let next: Int? = step > 0 ? sung.first(where: { $0 > cur }) : sung.last(where: { $0 < cur })
        if let n = next, let s = lines[n].start { player.seek(max(0, s - 0.15)) }
    }

    // ------------------------------------------------------------------ editing (every line can be changed, added, deleted)
    func edit(_ id: UUID, _ text: String) {
        guard let i = lines.firstIndex(where: { $0.id == id }) else { return }
        var t = text
        if lines[i].tag {
            let name = t.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
            guard !name.isEmpty else { return }
            t = "[\(name)]"
        }
        guard lines[i].text != t else { return }
        lines[i].setText(t); dirty = true; autosave()
    }
    /// a line (or a section tag) one place up or down: a sung line crosses into the next section this way
    func moveLine(_ id: UUID, _ step: Int) {
        guard let i = lines.firstIndex(where: { $0.id == id }) else { return }
        let j = i + step
        guard j >= 0, j < lines.count else { return }
        lines.swapAt(i, j); retimeTags(); dirty = true; autosave()
    }
    /// a new section starts at this line
    func insertSection(before id: UUID, name: String = "Verse") {
        guard let i = lines.firstIndex(where: { $0.id == id }) else { return }
        lines.insert(LyricLine(text: "[\(name)]", tag: true, start: lines[i].start, end: nil, words: [], original: ""), at: i)
        retimeTags(); dirty = true; autosave()
    }
    func retimeTags() {
        for k in lines.indices where lines[k].tag { lines[k].start = lines[(k + 1)...].first { !$0.tag && $0.start != nil }?.start }
    }

    /// hear the source, organise it into sections, time it (Recognise.swift); the old lyrics go to versions/ first
    func recognise() {
        guard let f = folder, let a = audioURL else { return }
        let vox = (song["vocals"] as? String).map { URL(fileURLWithPath: $0) }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? a
        saveLyrics()
        busy = "Listening to the song…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let wav = try Recognise.speechWav(vox)
                defer { try? FileManager.default.removeItem(at: wav) }
                let heard = try Recognise.hear(wav, language: nil)
                DispatchQueue.main.async { self.busy = "Listening again, piece by piece…" }
                var second: [Recognise.Heard] = []
                for (u, off) in (try? Recognise.pieces(wav)) ?? [] {
                    if let h = try? Recognise.hear(u, language: nil, offset: off) { second += h.words }
                    try? FileManager.default.removeItem(at: u)
                }
                DispatchQueue.main.async { self.busy = "Organising verses and choruses…" }
                let text = try Recognise.organise(heard.text)
                var timed = Recognise.time(text, heard.words)
                Recognise.flagUnsure(&timed, first: heard.words, second: second, segs: heard.segs)
                DispatchQueue.main.async { self.busy = "Finding the options for unsure words…" }
                try? Recognise.alternatives(&timed)
                DispatchQueue.main.async {
                    self.lines = timed; self.dirty = true
                    let d: [String: Any] = ["source": "recognised in \(APP_NAME) v\(VERSION)", "timing": "free ring whisper-large-v3 word times",
                                            "made": ISO8601DateFormatter().string(from: Date()), "lines": timed.map { $0.json() }]
                    if let data = try? JSONSerialization.data(withJSONObject: d, options: [.prettyPrinted]) {
                        try? data.write(to: f.appendingPathComponent("lyrics.json"))
                    }
                    try? FileManager.default.removeItem(at: f.appendingPathComponent("lyrics.edited.json"))
                    self.noteDiskState()
                    self.dirty = false
                    self.busy = ""; self.status = "Lyrics recognised: \(timed.filter { !$0.tag }.count) lines in \(timed.filter { $0.tag }.count) sections, \(self.unsureCount) unsure words"
                }
            } catch {
                DispatchQueue.main.async { self.busy = ""; self.status = "Recognising failed: \(error.localizedDescription)" }
            }
        }
    }
    func insertLine(after id: UUID) {
        guard let i = lines.firstIndex(where: { $0.id == id }) else { return }
        let s = lines[i].end
        let next = lines[(i + 1)...].first { $0.start != nil }?.start
        lines.insert(LyricLine(text: "", tag: false, start: s, end: next ?? s.map { $0 + 3 }, words: [], original: ""), at: i + 1)
        dirty = true; autosave()
    }
    func deleteLine(_ id: UUID) { lines.removeAll { $0.id == id }; dirty = true; autosave() }
    func revertLine(_ id: UUID) {
        guard let i = lines.firstIndex(where: { $0.id == id }) else { return }
        lines[i].setText(lines[i].original); dirty = true; autosave()
    }
    var editedCount: Int { lines.filter { $0.edited }.count }

    var lyricsText: String {
        lines.map { $0.text }.joined(separator: "\n")
            .replacingOccurrences(of: "\n[", with: "\n\n[")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var saveWork: DispatchWorkItem?
    private func autosave() {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.saveLyrics(quiet: true) }
        saveWork = w; DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: w)
    }

    func saveLyrics(quiet: Bool = false) {
        guard let f = folder, dirty || !quiet else { return }
        let d: [String: Any] = ["edited_by": "Marko in \(APP_NAME) v\(VERSION)", "saved": ISO8601DateFormatter().string(from: Date()),
                                "lines": lines.map { $0.json() }]
        guard let data = try? JSONSerialization.data(withJSONObject: d, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? data.write(to: f.appendingPathComponent("lyrics.edited.json"))
        noteDiskState()
        if !quiet {
            let v = f.appendingPathComponent("versions"); try? FileManager.default.createDirectory(at: v, withIntermediateDirectories: true)
            let stamp = DateFormatter(); stamp.dateFormat = "yyyy-MM-dd HH.mm.ss"
            try? data.write(to: v.appendingPathComponent("lyrics \(stamp.string(from: Date())).json"))
            status = "Saved (\(editedCount) lines changed)"
        }
        dirty = false
    }

    func revertLyrics() {
        guard let f = folder else { return }
        let a = NSAlert(); a.messageText = "Go back to Suno's lyrics?"
        a.informativeText = "Your edited lines are kept in versions/ when you saved them; the desk shows Suno's own text again."
        a.addButton(withTitle: "Revert"); a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        saveLyrics()
        try? FileManager.default.removeItem(at: f.appendingPathComponent("lyrics.edited.json"))
        let orig = Self.readJSON(f.appendingPathComponent("lyrics.json"))
        lines = (orig?["lines"] as? [[String: Any]] ?? []).map(LyricLine.from); dirty = false
    }

    // ------------------------------------------------------------------ the library (the search box)
    func reloadLibrary() {
        var out: [LibrarySong] = []
        let fm = FileManager.default
        for f in (try? fm.contentsOfDirectory(at: Desk.home, includingPropertiesForKeys: nil)) ?? [] {
            guard let s = Self.readJSON(f.appendingPathComponent("song.json")) else { continue }
            out.append(LibrarySong(id: s["suno_id"] as? String ?? f.path, title: s["title"] as? String ?? f.lastPathComponent,
                                   style: s["style"] as? String ?? "", exclude: s["exclude"] as? String ?? "", lyrics: "",
                                   model: s["model"] as? String ?? "", duration: SongAnalysis.num(s["duration"]) ?? 0, folder: f,
                                   fromSuno: (s["suno_id"] as? String) != nil))
        }
        if let lib = Self.readJSON(Desk.home.appendingPathComponent("library.json")), let clips = lib["clips"] as? [[String: Any]] {
            for c in clips {
                let id = c["id"] as? String ?? ""
                if out.contains(where: { $0.id == id }) { continue }
                out.append(LibrarySong(id: id, title: c["title"] as? String ?? "", style: c["style"] as? String ?? c["tags"] as? String ?? "",
                                       exclude: c["exclude"] as? String ?? "", lyrics: c["lyrics"] as? String ?? "",
                                       model: c["model"] as? String ?? "", duration: SongAnalysis.num(c["duration"]) ?? 0, folder: nil, fromSuno: true))
            }
        }
        library = out
    }

    /// clips read from Suno's own feed in the Suno pane (signed in): kept in ~/Music/Suno Desk/library.json
    func storeLibrary(_ clips: [[String: Any]]) {
        let d: [String: Any] = ["read": ISO8601DateFormatter().string(from: Date()), "clips": clips]
        if let data = try? JSONSerialization.data(withJSONObject: d, options: [.prettyPrinted]) {
            try? data.write(to: Desk.home.appendingPathComponent("library.json"))
        }
        reloadLibrary()
    }

    static func readJSON(_ u: URL) -> [String: Any]? {
        guard let d = FileManager.default.contents(atPath: u.path) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }
}
