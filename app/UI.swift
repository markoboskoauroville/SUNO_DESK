// UI.swift: one window. Top: the song and the reference search. Middle: the lyrics, karaoke-style (the line being sung
// bright, its sung words lit in the accent); click a line to jump there, double-click to edit it. Bottom: the player with
// djay's waveform and coloured section bands. Side: his Suno. One big button: MAKE SUNO SONG.
// Look: kits/audio-skins (SKIN button, honeycomb), modules/audio-design-language.md.
import AppKit
import SwiftUI

struct MainView: View {
    @ObservedObject var store = SkinStore.shared
    @ObservedObject var desk = Desk.shared
    @State private var showMake = false

    var body: some View {
        let sk = store.skin
        ZStack {
            SkinBackdrop()
            VStack(spacing: 0) {
                TopBar(showMake: $showMake).padding(.top, 26).padding(.horizontal, 14).padding(.bottom, 8)
                HSplitView {
                    VStack(spacing: 10) {
                        LyricsPane().frame(maxWidth: .infinity, maxHeight: .infinity)
                        PlayerPane().frame(height: 210)
                    }
                    .padding(.leading, 14).padding(.trailing, 8).padding(.bottom, 12)
                    .frame(minWidth: 560, maxWidth: .infinity)
                    SunoSide().padding(.trailing, 14).padding(.leading, 6).padding(.bottom, 12)
                        .frame(minWidth: 380, idealWidth: 560, maxWidth: .infinity)
                }
            }
        }
        .id(store.id)
        .foregroundStyle(sk.ink)
        .sheet(isPresented: $showMake) { MakeSheet(close: { showMake = false }) }
    }
}

/// a panel in the skin: gradient fill, hairline, soft glow at the foot
struct Panel<C: View>: View {
    let title: String
    var trailing: AnyView? = nil
    @ViewBuilder var content: C
    var body: some View {
        let sk = SkinStore.shared.skin
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title.uppercased()).font(sk.label(13)).tracking(0.5).foregroundStyle(sk.dim)
                Spacer()
                if let t = trailing { t }
            }
            content
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(sk.panelFill))
        .background(RoundedRectangle(cornerRadius: 10).fill(sk.glow).blur(radius: 18).offset(y: 6))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(sk.line, lineWidth: 1))
    }
}

// ---------------------------------------------------------------------------------------------------- top bar
struct TopBar: View {
    @ObservedObject var desk = Desk.shared
    @Binding var showMake: Bool
    var body: some View {
        let sk = SkinStore.shared.skin
        HStack(spacing: 14) {
            Text("Suno Desk").font(sk.label(20)).foregroundStyle(sk.ink)
            Text("v\(VERSION)").font(sk.value(11)).foregroundStyle(sk.dim)
            Spacer(minLength: 10)
            VStack(spacing: 1) {
                Text(desk.title).font(sk.label(17)).lineLimit(1)
                Text([desk.artist, desk.analysis.map { a in String(format: "%.1f BPM · %@ %@", a.bpm, a.keyName, a.camelot) } ?? ""]
                        .filter { !$0.isEmpty }.joined(separator: "  ·  "))
                    .font(sk.value(11)).foregroundStyle(sk.dim).lineLimit(1)
            }
            .padding(.horizontal, 18).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(sk.well))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(sk.line))
            Spacer(minLength: 10)
            ReferencePicker()
            Button { showMake = true } label: {
                Text("MAKE SUNO SONG").font(sk.label(14)).tracking(1.5).foregroundStyle(sk.ink)
                    .padding(.horizontal, 22).padding(.vertical, 8)
                    .background(Capsule().fill(sk.well))
                    .overlay(Capsule().stroke(sk.accent, lineWidth: 1.5))
                    .shadow(color: sk.accent.opacity(0.45), radius: 8)
            }.buttonStyle(.plain).help("Fill Suno with the reference's style and your edited lyrics; you confirm before anything is made")
            SkinButton()
        }
    }
}

/// the search box over his Suno songs: picks the REFERENCE (whose style the new song takes)
struct ReferencePicker: View {
    @ObservedObject var desk = Desk.shared
    @ObservedObject var suno = SunoModel.shared
    @State private var q = ""
    @State private var open = false
    var hits: [LibrarySong] {
        let t = q.lowercased().trimmingCharacters(in: .whitespaces)
        let all = desk.library
        return t.isEmpty ? Array(all.prefix(60)) : all.filter { $0.title.lowercased().contains(t) || $0.style.lowercased().contains(t) }.prefix(60).map { $0 }
    }
    var body: some View {
        let sk = SkinStore.shared.skin
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(sk.dim)
            TextField("Reference: search your Suno songs", text: $q, onCommit: { open = true })
                .textFieldStyle(.plain).frame(width: 230)
                .onChange(of: q) { _ in open = !q.isEmpty }
            if let r = desk.reference {
                Text(r.title).font(sk.value(11)).foregroundStyle(sk.accent).lineLimit(1).frame(maxWidth: 150)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7).fill(sk.well))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(sk.line))
        .onTapGesture { open = true }
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("\(desk.library.count) songs").font(sk.value(11)).foregroundStyle(sk.dim)
                    Spacer()
                    Button(suno.busy.isEmpty ? "Read my songs from Suno" : suno.busy) { suno.readLibrary() }
                        .disabled(!suno.busy.isEmpty)
                }.padding(8)
                Divider()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(hits) { s in
                            Button {
                                desk.reference = s; open = false; q = ""
                                if let f = s.folder, f != desk.folder { desk.open(folder: f) }
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(s.title.isEmpty ? "(untitled)" : s.title).font(sk.label(13)).foregroundStyle(sk.ink)
                                        if s.folder != nil { Text("on the desk").font(sk.value(9)).foregroundStyle(sk.accent) }
                                        Spacer()
                                        Text(s.model).font(sk.value(10)).foregroundStyle(sk.dim)
                                    }
                                    Text(s.style).font(.system(size: 10)).foregroundStyle(sk.dim).lineLimit(1)
                                }.padding(.horizontal, 10).padding(.vertical, 5).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                        if hits.isEmpty {
                            Text(desk.library.isEmpty ? "No songs yet: sign in to Suno in the pane, then Read my songs." : "Nothing matches.")
                                .font(.system(size: 12)).foregroundStyle(sk.dim).padding(12)
                        }
                    }
                }.frame(width: 460, height: 380)
            }
            .background(sk.panelBottom)
        }
    }
}

// ---------------------------------------------------------------------------------------------------- lyrics
struct LyricsPane: View {
    @ObservedObject var desk = Desk.shared
    @ObservedObject var player = Desk.shared.player
    @State private var editing: UUID?
    @State private var follow = true

    var body: some View {
        let sk = SkinStore.shared.skin
        let cur = desk.currentLine(at: player.time)
        Panel(title: "Lyrics", trailing: AnyView(HStack(spacing: 12) {
            if desk.editedCount > 0 { Text("\(desk.editedCount) lines changed").font(sk.value(11)).foregroundStyle(sk.accent) }
            Toggle("Follow", isOn: $follow).toggleStyle(.checkbox).font(sk.value(11))
            Button("Save") { desk.saveLyrics() }
        })) {
            if desk.lines.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Text("No lyrics for this song yet.").font(sk.label(16)).foregroundStyle(sk.dim)
                    Text("Time them with tools/time_lyrics.py (Suno's own lyrics + word times from the vocal stem).").font(.system(size: 12)).foregroundStyle(sk.dim)
                    Spacer()
                }.frame(maxWidth: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            Color.clear.frame(height: 40)
                            ForEach(desk.lines) { l in
                                LineRow(line: l, current: cur.map { desk.lines[$0].id == l.id } ?? false,
                                        past: (l.end ?? 0) < player.time && !(cur.map { desk.lines[$0].id == l.id } ?? false),
                                        time: player.time, editing: $editing)
                                    .id(l.id)
                            }
                            Color.clear.frame(height: 160)
                        }.padding(.horizontal, 14)
                    }
                    .onChange(of: cur) { c in
                        guard follow, editing == nil, let c, c < desk.lines.count else { return }
                        withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(desk.lines[c].id, anchor: UnitPoint(x: 0, y: 0.38)) }
                    }
                }
            }
        }
    }
}

struct LineRow: View {
    let line: LyricLine
    let current: Bool
    let past: Bool
    let time: Double
    @Binding var editing: UUID?
    @State private var draft = ""
    @State private var suggest = false
    @FocusState private var focused: Bool

    var body: some View {
        let sk = SkinStore.shared.skin
        let desk = Desk.shared
        if line.tag {
            Text(tagName(line.text).uppercased())
                .font(sk.label(12)).tracking(0.5).foregroundStyle(sk.accent.opacity(0.75))
                .padding(.top, 14).padding(.bottom, 2)
                .help(line.text)
                .onTapGesture { if let s = line.start { desk.player.seek(s) } }
        } else if editing == line.id {
            VStack(alignment: .leading, spacing: 2) {
                TextField("", text: $draft, onCommit: { commit(); editing = nil })
                    .textFieldStyle(.plain).font(sk.label(22)).foregroundStyle(sk.ink)
                    .focused($focused)
                    .padding(.vertical, 4).padding(.horizontal, 6)
                    .background(RoundedRectangle(cornerRadius: 5).fill(sk.well))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(sk.accent, lineWidth: 1))
                    .onAppear { draft = line.text; focused = true }
                    .onExitCommand { editing = nil }
                syllables(draft)
            }.padding(.vertical, 3)
        } else {
            VStack(alignment: .leading, spacing: 1) {
                karaoke(sk)
                    .font(current ? sk.label(26) : sk.label(21))
                    .animation(.easeOut(duration: 0.15), value: current)
                if line.edited { syllables(line.text) }
            }
            .padding(.vertical, current ? 5 : 3).padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 6).fill(current ? sk.accent.opacity(0.10) : .clear))
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { editing = line.id }
            .onTapGesture { if let s = line.start { desk.player.seek(max(0, s - 0.1)) } }
            .contextMenu {
                Button("Edit Line") { editing = line.id }
                Button("Suggest Other Lines…") { suggest = true }
                Button("Play From Here") { if let s = line.start { desk.player.seek(max(0, s - 0.1)); desk.player.play() } }
                Button("Insert Line After") { desk.insertLine(after: line.id) }
                if line.edited { Button("Back to Suno's Words") { desk.revertLine(line.id) } }
                Divider()
                Button("Delete Line") { desk.deleteLine(line.id) }
            }
            .help(line.start.map { "\(fmt($0)) · click: jump · double-click: edit · right-click: suggest" } ?? "double-click: edit")
            .popover(isPresented: $suggest, arrowEdge: .trailing) { SuggestView(line: line, close: { suggest = false }) }
        }
    }

    func commit() { Desk.shared.edit(line.id, draft.trimmingCharacters(in: .whitespaces)) }

    /// the sung words lit in the accent, the word being sung bright white, the rest of the current line in ink
    func karaoke(_ sk: Skin) -> Text {
        guard current, !line.words.isEmpty else {
            return Text(line.text.isEmpty ? " " : line.text).foregroundColor(past ? sk.dim.opacity(0.75) : (current ? sk.ink : sk.dim))
        }
        var t = Text("")
        for (i, w) in line.words.enumerated() {
            let c: Color = w.end <= time ? sk.accent : (w.start <= time ? .white : sk.ink)
            t = t + Text((i > 0 ? " " : "") + w.w).foregroundColor(c)
        }
        return t
    }

    @ViewBuilder func syllables(_ s: String) -> some View {
        let sk = SkinStore.shared.skin
        let n = Syllables.count(s), o = Syllables.count(line.original)
        HStack(spacing: 8) {
            Text("\(n) syllables").foregroundStyle(n == o ? sk.dim : sk.hot)
            Text("· \(o) in Suno's line").foregroundStyle(sk.dim)
            if !line.original.isEmpty && s != line.original { Text("was: \(line.original)").foregroundStyle(sk.dim.opacity(0.7)).lineLimit(1) }
        }.font(sk.value(11)).padding(.leading, 6)
    }

    func tagName(_ t: String) -> String {
        let s = t.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
        return s.split(separator: ":", maxSplits: 1).first.map(String.init) ?? s
    }
}

func fmt(_ t: Double) -> String {
    let s = max(0, Int(t.rounded(.down)))
    return String(format: "%d:%02d", s / 60, s % 60)
}

// ---------------------------------------------------------------------------------------------------- player
struct PlayerPane: View {
    @ObservedObject var desk = Desk.shared
    @ObservedObject var player = Desk.shared.player
    var body: some View {
        let sk = SkinStore.shared.skin
        Panel(title: "Player", trailing: AnyView(Text(desk.sectionsNote).font(sk.value(11)).foregroundStyle(desk.sections.isEmpty ? sk.hot : sk.dim))) {
            WaveformView().frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 14) {
                RoundButton(symbol: "backward.end.fill", size: 30) { desk.jumpLine(-1) }.help("Previous line (↑)")
                RoundButton(symbol: player.playing ? "pause.fill" : "play.fill", size: 40, lit: player.playing) { player.toggle() }
                    .help("Play / pause (Space)")
                RoundButton(symbol: "forward.end.fill", size: 30) { desk.jumpLine(1) }.help("Next line (↓)")
                Text("\(fmt(player.time))  /  \(fmt(player.duration))").font(sk.value(16)).foregroundStyle(sk.accent).monospacedDigit()
                Spacer()
                if !desk.status.isEmpty { Text(desk.status).font(sk.value(11)).foregroundStyle(sk.dim).lineLimit(1) }
                Spacer()
                Image(systemName: "speaker.wave.2.fill").foregroundStyle(sk.dim)
                Slider(value: Binding(get: { Double(player.volume) }, set: { player.volume = Float($0) }), in: 0...1)
                    .frame(width: 120).tint(sk.accent)
                Text("\(Int(player.volume * 100))").font(sk.value(12)).foregroundStyle(sk.accent).frame(width: 30)
            }
        }
    }
}

struct RoundButton: View {
    let symbol: String
    var size: CGFloat = 36
    var lit = false
    let action: () -> Void
    var body: some View {
        let sk = SkinStore.shared.skin
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.38, weight: .bold))
                .foregroundStyle(lit ? sk.accent : sk.ink)
                .frame(width: size, height: size)
                .background(Circle().fill(sk.capFill))
                .overlay(Circle().stroke(lit ? sk.accent : sk.line, lineWidth: lit ? 1.5 : 1))
                .shadow(color: .black.opacity(0.5), radius: 3, y: 2)
        }.buttonStyle(.plain)
    }
}

/// djay's waveform (min/max and the three bands from the sidecar, or our own peaks), djay's sections as coloured bands with
/// their names, Suno's section tags as a grey lane, the lyric lines as ticks, the played part bright, a time scale.
struct WaveformView: View {
    @ObservedObject var desk = Desk.shared
    @ObservedObject var player = Desk.shared.player

    static let sectionColors: [String: Color] = [
        "intro": Color(red: 0.40, green: 0.55, blue: 0.62), "verse": Color(red: 0.36, green: 0.62, blue: 0.45),
        "pre-chorus": Color(red: 0.72, green: 0.62, blue: 0.30), "chorus": Color(red: 0.97, green: 0.24, blue: 0.41),
        "post-chorus": Color(red: 0.85, green: 0.40, blue: 0.50), "bridge": Color(red: 0.62, green: 0.42, blue: 0.80),
        "instrumental": Color(red: 0.86, green: 0.55, blue: 0.30), "break": Color(red: 0.45, green: 0.45, blue: 0.50),
        "breakdown": Color(red: 0.45, green: 0.45, blue: 0.50), "buildup": Color(red: 0.90, green: 0.70, blue: 0.35),
        "drop": Color(red: 1.0, green: 0.35, blue: 0.30), "outro": Color(red: 0.40, green: 0.50, blue: 0.70),
        "groove": Color(red: 0.50, green: 0.65, blue: 0.55), "trim": Color(red: 0.3, green: 0.3, blue: 0.32)]
    static func color(_ name: String) -> Color {
        let k = name.lowercased().trimmingCharacters(in: .whitespaces)
        return sectionColors[k] ?? sectionColors.first { k.hasPrefix($0.key) }?.value ?? Color(white: 0.55)
    }

    var body: some View {
        let sk = SkinStore.shared.skin
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let dur = max(player.duration, 1)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6).fill(sk.well)
                Canvas { ctx, size in
                    let laneTop: CGFloat = 18, laneBottom: CGFloat = 30
                    let waveH = size.height - laneTop - laneBottom
                    let mid = laneTop + waveH / 2
                    // djay's sections: coloured bands behind the wave, names on top
                    for s in desk.sections {
                        let x0 = CGFloat(s.start / dur) * size.width, x1 = CGFloat(s.end / dur) * size.width
                        let c = Self.color(s.name)
                        ctx.fill(Path(CGRect(x: x0, y: laneTop, width: max(1, x1 - x0), height: waveH)), with: .color(c.opacity(0.13)))
                        ctx.fill(Path(CGRect(x: x0, y: 0, width: max(1, x1 - x0 - 1), height: 15)), with: .color(c.opacity(0.55)))
                        ctx.fill(Path(CGRect(x: x0, y: laneTop, width: 1, height: waveH)), with: .color(c.opacity(0.7)))
                        if x1 - x0 > 14 {
                            let band = CGRect(x: x0, y: 0, width: max(1, x1 - x0 - 3), height: 15)
                            let full = s.name.uppercased()
                            let label = (x1 - x0) > CGFloat(full.count) * 7 + 8 ? full : String(full.prefix(max(1, Int((x1 - x0 - 6) / 7))))
                            ctx.drawLayer { c in
                                c.clip(to: Path(band))
                                c.draw(Text(label).font(.system(size: 9.5, weight: .bold, design: .rounded)).foregroundColor(.white),
                                       at: CGPoint(x: x0 + 4, y: 7.5), anchor: .leading)
                            }
                        }
                    }
                    // the wave
                    let peaks = desk.peaks
                    if !peaks.isEmpty {
                        let cols = Int(size.width)
                        let playedX = CGFloat(player.time / dur) * size.width
                        var playedPath = Path(), restPath = Path()
                        for x in 0..<cols {
                            let t0 = Double(x) / Double(cols) * dur, t1 = Double(x + 1) / Double(cols) * dur
                            let i0 = max(0, min(peaks.count - 1, Int(t0 * desk.peaksPerSecond)))
                            let i1 = max(i0 + 1, min(peaks.count, Int(t1 * desk.peaksPerSecond)))
                            var m: Float = 0
                            for i in i0..<i1 { m = max(m, peaks[i]) }
                            let a = CGFloat(m) * waveH / 2 * 0.96
                            let r = CGRect(x: CGFloat(x), y: mid - a, width: 0.9, height: max(1, a * 2))
                            if CGFloat(x) <= playedX { playedPath.addRect(r) } else { restPath.addRect(r) }
                        }
                        ctx.fill(restPath, with: .color(sk.accent.opacity(0.38)))
                        ctx.fill(playedPath, with: .color(sk.accent))
                    }
                    // the lyric lines: thin ticks at their start under the wave
                    for l in desk.lines where !l.tag {
                        guard let s = l.start else { continue }
                        let x = CGFloat(s / dur) * size.width
                        ctx.fill(Path(CGRect(x: x, y: laneTop + waveH - 6, width: 1, height: 6)), with: .color(sk.ink.opacity(0.35)))
                    }
                    // Suno's section tags (from the lyrics), grey lane
                    let tags = desk.tagLane
                    for (i, t) in tags.enumerated() {
                        let x0 = CGFloat(t.start / dur) * size.width
                        let x1 = i + 1 < tags.count ? CGFloat(tags[i + 1].start / dur) * size.width : size.width
                        ctx.fill(Path(CGRect(x: x0, y: size.height - laneBottom + 2, width: max(1, x1 - x0 - 1), height: 12)),
                                 with: .color(Color.white.opacity(0.07)))
                        if x1 - x0 > 20 {
                            let lane = CGRect(x: x0, y: size.height - laneBottom + 2, width: max(1, x1 - x0 - 3), height: 12)
                            ctx.drawLayer { c in
                                c.clip(to: Path(lane))
                                c.draw(Text(t.name).font(.system(size: 9, weight: .medium)).foregroundColor(sk.dim),
                                       at: CGPoint(x: x0 + 3, y: size.height - laneBottom + 8), anchor: .leading)
                            }
                        }
                    }
                    // time scale
                    let step: Double = dur > 240 ? 30 : 15
                    var t = 0.0
                    while t <= dur {
                        let x = CGFloat(t / dur) * size.width
                        ctx.fill(Path(CGRect(x: x, y: size.height - 14, width: 1, height: 4)), with: .color(sk.dim.opacity(0.6)))
                        ctx.draw(Text(fmt(t)).font(.system(size: 8.5, design: .monospaced)).foregroundColor(sk.dim.opacity(0.8)),
                                 at: CGPoint(x: x + 2, y: size.height - 5), anchor: .leading)
                        t += step
                    }
                    // the position
                    let px = CGFloat(player.time / dur) * size.width
                    ctx.fill(Path(CGRect(x: px - 0.75, y: 0, width: 1.5, height: size.height - 14)), with: .color(sk.accent))
                    ctx.fill(Path(ellipseIn: CGRect(x: px - 4, y: laneTop - 4, width: 8, height: 8)), with: .color(sk.accent))
                }
                if desk.peaks.isEmpty {
                    Text("reading the waveform…").font(.system(size: 11)).foregroundStyle(sk.dim).frame(width: w, height: h)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                player.seek(Double(max(0, min(1, v.location.x / w))) * dur)
            })
        }
    }
}

// ---------------------------------------------------------------------------------------------------- Suno side
struct SunoSide: View {
    @ObservedObject var suno = SunoModel.shared
    var body: some View {
        let sk = SkinStore.shared.skin
        Panel(title: "Suno", trailing: AnyView(HStack(spacing: 8) {
            if !suno.busy.isEmpty { ProgressView().controlSize(.small); Text(suno.busy).font(sk.value(10)).foregroundStyle(sk.dim) }
            Button { suno.pane.back() } label: { Image(systemName: "chevron.left") }.buttonStyle(.borderless)
            Button { suno.pane.reload() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless)
            Button("Create") { suno.pane.load(URL(string: "https://suno.com/create")!) }.buttonStyle(.borderless)
            Button("My songs") { suno.pane.load(URL(string: "https://suno.com/me")!) }.buttonStyle(.borderless)
        })) {
            HStack {
                Text(suno.url).font(.system(size: 10, design: .monospaced)).foregroundStyle(sk.dim).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(Engine.name).font(sk.value(10)).foregroundStyle(Engine.chromium ? sk.accent : sk.hot)
                    .help(Engine.chromium ? "The embedded open-source Chromium (CEF)" : "WebKit fallback: Chromium did not start (is another copy open on its profile?)")
            }
            WebPaneView(pane: suno.pane)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(sk.line))
        }
    }
}

// ---------------------------------------------------------------------------------------------------- the confirmation
struct MakeSheet: View {
    @ObservedObject var desk = Desk.shared
    let close: () -> Void
    enum Mode: String { case keep, newSong }
    @State private var mode: Mode = .keep
    @State private var title = ""
    @State private var result = ""
    @State private var filled = false

    var body: some View {
        let sk = SkinStore.shared.skin
        let ref = desk.reference
        VStack(alignment: .leading, spacing: 14) {
            Text("Make Suno Song").font(sk.label(22))
            if let r = ref {
                Text("Reference: \(r.title)  ·  \(r.model)").font(sk.value(12)).foregroundStyle(sk.accent)
                Text(r.style).font(.system(size: 11)).foregroundStyle(sk.dim).lineLimit(3)
            } else {
                Text("No reference chosen: pick one in the search box at the top.").foregroundStyle(sk.hot)
            }
            Picker("", selection: $mode) {
                Text("Keep the music: Suno's Edit Lyrics on the reference (same melody, voice and arrangement, new words)").tag(Mode.keep)
                Text("New song, same style: the reference's style and exclude, your words, a new melody").tag(Mode.newSong)
            }.pickerStyle(.radioGroup).labelsHidden()
            HStack { Text("Title"); TextField("", text: $title).textFieldStyle(.roundedBorder) }
            Text("\(desk.editedCount) lines changed  ·  \(desk.lines.filter { !$0.tag }.count) sung lines").font(sk.value(12)).foregroundStyle(sk.dim)
            Text(mode == .keep
                 ? "The desk opens the reference song in the Suno pane and puts your lyrics on the clipboard. In Suno press Edit Lyrics, paste, and Suno shows its own cost before you confirm there."
                 : "The desk fills Suno's Create form (style, exclude, title, your lyrics). It never presses Create: Suno shows the credits on its button, and you press Create yourself in the pane.")
                .font(.system(size: 12)).foregroundStyle(sk.dim).fixedSize(horizontal: false, vertical: true)
            if !result.isEmpty { Text(result).font(.system(size: 11, design: .monospaced)).foregroundStyle(sk.accent).lineLimit(5) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button(filled ? "Done" : (mode == .keep ? "Open in Suno" : "Fill Suno")) { filled ? close() : go() }
                    .keyboardShortcut(.defaultAction).disabled(ref == nil)
            }
        }
        .padding(22).frame(width: 600)
        .onAppear {
            title = "\(ref?.title ?? desk.title) (new words)"
            mode = (ref?.fromSuno ?? false) ? .keep : .newSong
        }
    }

    func go() {
        guard let r = desk.reference else { return }
        desk.saveLyrics(quiet: true)
        let words = desk.lyricsText
        let suno = SunoModel.shared
        if mode == .keep {
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(words, forType: .string)
            if r.fromSuno, !r.id.hasPrefix("/") { suno.pane.load(URL(string: "https://suno.com/song/\(r.id)")!) }
            result = "Lyrics on the clipboard (\(words.count) characters). In the pane: Edit Lyrics, paste, confirm in Suno."
            filled = true
        } else {
            suno.fill(lyrics: words, style: r.style, exclude: r.exclude, title: title) { s in
                result = s; filled = !s.contains("\"error\"")
            }
        }
    }
}
