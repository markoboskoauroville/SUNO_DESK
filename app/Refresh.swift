// Refresh.swift: lyrics and song changed on disk come back without a restart (Marko, 14.12.2026: "give me refresh button in desk
// so I don't need to restart"). REFRESH (and Cmd+R) reloads song.json and the newer of lyrics.edited.json / lyrics.json, keeping the
// play position and the in/out points; unsaved edits are never overwritten without his yes. A watcher on the song folder lights a
// "Lyrics changed on disk" bar when a file changes outside the app; it never reloads by itself.
import AppKit
import Foundation

extension Desk {
    static let watched = ["lyrics.json", "lyrics.edited.json", "song.json"]

    func mtime(_ name: String) -> Date? {
        guard let f = folder else { return nil }
        return (try? FileManager.default.attributesOfItem(atPath: f.appendingPathComponent(name).path))?[.modificationDate] as? Date
    }
    /// what the desk knows of its own files (after loading or writing them); anything newer came from outside
    func noteDiskState() { diskSeen = Dictionary(uniqueKeysWithValues: Self.watched.map { ($0, mtime($0) ?? .distantPast) }) }
    var changedOnDisk: Bool { Self.watched.contains { (mtime($0) ?? .distantPast) > (diskSeen[$0] ?? .distantPast).addingTimeInterval(0.5) } }

    /// the lyrics file to show: the edited one, unless lyrics.json was written after it
    func lyricsFile() -> URL? {
        guard let f = folder else { return nil }
        let e = f.appendingPathComponent("lyrics.edited.json"), o = f.appendingPathComponent("lyrics.json")
        guard FileManager.default.fileExists(atPath: e.path) else { return o }
        guard let me = mtime("lyrics.edited.json"), let mo = mtime("lyrics.json") else { return e }
        return mo > me ? o : e
    }

    /// the menu, the button and the bar: asks first when there are unsaved edits
    func refreshAsking() {
        if dirty {
            let a = NSAlert(); a.messageText = "Discard your unsaved edits and reload from disk?"
            a.informativeText = "The desk has lines you changed and did not save. Reloading shows the files on disk instead."
            a.addButton(withTitle: "Discard and Reload"); a.addButton(withTitle: "Cancel")
            guard a.runModal() == .alertFirstButtonReturn else { return }
        }
        refresh()
    }

    func refresh() {
        guard let f = folder else { return }
        let t = player.time, wasPlaying = player.playing, i = inPoint, o = outPoint, lp = loop, z = zoom, vs = viewStart
        let oldAudio = audioURL
        song = Self.readJSON(f.appendingPathComponent("song.json")) ?? song
        if let lf = lyricsFile() {
            lines = (Self.readJSON(lf)?["lines"] as? [[String: Any]] ?? []).map(LyricLine.from)
            // lyrics.json newer than the edited file: the edited file is out of date, so it steps aside (kept in versions/)
            if lf.lastPathComponent == "lyrics.json" {
                let e = f.appendingPathComponent("lyrics.edited.json")
                if FileManager.default.fileExists(atPath: e.path) {
                    let v = f.appendingPathComponent("versions"); try? FileManager.default.createDirectory(at: v, withIntermediateDirectories: true)
                    let stamp = DateFormatter(); stamp.dateFormat = "yyyy-MM-dd HH.mm.ss"
                    try? FileManager.default.moveItem(at: e, to: v.appendingPathComponent("lyrics.edited before refresh \(stamp.string(from: Date())).json"))
                }
            }
        }
        dirty = false
        if audioURL != oldAudio, let a = audioURL {
            player.load(a); analysis = SongAnalysis(song: a.path); peaks = []; reloadWave()
            inPoint = nil; outPoint = nil; loop = false; zoom = 1; viewStart = 0
        } else {
            player.seek(t); if wasPlaying { player.play() }
            inPoint = i; outPoint = o; loop = lp; zoom = z; viewStart = vs
        }
        noteDiskState(); diskChanged = false
        status = "Reloaded from disk: \(lines.filter { !$0.tag }.count) lines"
    }

    /// one watcher on the open song folder; any write there is checked against what the desk knows
    func watchFolder() {
        folderWatch?.cancel(); folderWatch = nil
        guard let f = folder else { return }
        let fd = Darwin.open(f.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete, .extend, .attrib], queue: .main)
        src.setEventHandler { [weak self] in self?.checkDisk() }
        src.setCancelHandler { Darwin.close(fd) }
        src.resume()
        folderWatch = src
        // an editor that rewrites a file in place does not always touch the folder: a slow look as well
        diskTimer?.invalidate()
        diskTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.checkDisk() }
    }
    func checkDisk() { if !diskChanged && changedOnDisk { diskChanged = true } }
}
