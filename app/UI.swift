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
        .sheet(isPresented: $showMake) { SendSheet(close: { showMake = false }) }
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
            if !desk.fromSuno.isEmpty {
                Menu("New from Suno (\(desk.fromSuno.count))") {
                    ForEach(desk.fromSuno, id: \.self) { f in Button(f.lastPathComponent) { desk.open(folder: f) } }
                }.menuStyle(.borderlessButton).fixedSize().foregroundStyle(sk.accent)
            }
            Spacer(minLength: 10)
            Button { showMake = true } label: {
                Text("SEND TO SUNO").font(sk.label(14)).tracking(1.5).foregroundStyle(sk.ink)
                    .padding(.horizontal, 22).padding(.vertical, 8)
                    .background(Capsule().fill(sk.well))
                    .overlay(Capsule().stroke(sk.accent, lineWidth: 1.5))
                    .shadow(color: sk.accent.opacity(0.45), radius: 8)
            }.buttonStyle(.plain).disabled(desk.lines.isEmpty || !desk.busy.isEmpty)
             .help("Choose the reference song or a style; your lyrics (only the in/out region when one is marked) become a new Suno song")
            SkinButton()
        }
    }
}

// ---------------------------------------------------------------------------------------------------- Send to Suno
/// Marko, 14.12.2026: "There should be a button Send to Suno, and then the search field opens and it asks me: choose the
/// reference song or style. And then I choose and it's created magically in that style." His pick is his go for ONE song.
struct SendSheet: View {
    @ObservedObject var desk = Desk.shared
    @ObservedObject var suno = SunoModel.shared
    let close: () -> Void
    @State private var q = ""
    @State private var title = ""
    @State private var balance: String?
    @State private var captcha = false
    @State private var progress = ""
    @State private var result = ""
    @State private var sent = false
    static let price = 10      // credits for one Create (two songs), Suno's price on 14.12.2026

    var hits: [LibrarySong] {
        let t = q.lowercased().trimmingCharacters(in: .whitespaces)
        let all = desk.library.filter { !$0.style.isEmpty }
        return t.isEmpty ? Array(all.prefix(80)) : all.filter { $0.title.lowercased().contains(t) || $0.style.lowercased().contains(t) }.prefix(80).map { $0 }
    }

    var body: some View {
        let sk = SkinStore.shared.skin
        let lyr = desk.regionLyricsText
        VStack(alignment: .leading, spacing: 10) {
            Text("Choose the reference song or style").font(sk.label(20))
            HStack(spacing: 14) {
                Text(desk.hasRegion ? "Sending \(fmt(desk.regionLength)) of \(fmt(desk.player.duration))" : "Sending the whole song, \(fmt(desk.player.duration))")
                    .foregroundStyle(sk.accent)
                Text("\(lyr.split(separator: "\n").filter { !$0.hasPrefix("[") && !$0.isEmpty }.count) sung lines").foregroundStyle(sk.dim)
                Spacer()
                Text("Cost: \(Self.price) credits (one Create, two songs)").foregroundStyle(sk.ink)
                Text(balance.map { "· you have \($0)" } ?? "· reading your balance…").foregroundStyle(sk.dim)
            }.font(sk.value(12))
            if captcha { Text("Suno shows a check in the pane: answer it there first.").font(sk.value(12)).foregroundStyle(sk.hot) }
            HStack { Text("Title"); TextField("", text: $title).textFieldStyle(.roundedBorder) }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(sk.dim)
                TextField("Search your Suno songs by title or style, or type a style", text: $q).textFieldStyle(.plain)
                Text("\(desk.library.count) songs").font(sk.value(10)).foregroundStyle(sk.dim)
                Button(suno.busy.isEmpty ? "Read again" : suno.busy) { suno.readLibrary() }.disabled(!suno.busy.isEmpty)
            }
            .padding(8).background(RoundedRectangle(cornerRadius: 7).fill(sk.well)).overlay(RoundedRectangle(cornerRadius: 7).stroke(sk.line))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !q.trimmingCharacters(in: .whitespaces).isEmpty {
                        pickRow(sk, head: "Use this style: \(q)", sub: "typed by you, no reference song", style: q, exclude: "")
                    }
                    ForEach(hits) { s in
                        pickRow(sk, head: (s.title.isEmpty ? "(untitled)" : s.title) + "  ·  " + s.model, sub: s.style, style: s.style, exclude: s.exclude)
                    }
                    if hits.isEmpty && q.isEmpty {
                        Text("No songs yet: sign in to Suno in the pane, then Read again.").font(.system(size: 12)).foregroundStyle(sk.dim).padding(12)
                    }
                }
            }.frame(height: 300)
            .disabled(sent || captcha)
            if !progress.isEmpty { HStack { if result.isEmpty { ProgressView().controlSize(.small) }; Text(progress).font(sk.value(12)) } }
            if !result.isEmpty { Text(result).font(sk.value(12)).foregroundStyle(sk.accent).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Text("A click on a song or style makes ONE song in Suno (Create is pressed once, never repeated).")
                    .font(.system(size: 11)).foregroundStyle(sk.dim)
                Spacer()
                Button(sent && result.isEmpty ? "Hide (Suno keeps working)" : "Close") { close() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(22).frame(width: 680)
        .onAppear {
            title = desk.title
            if desk.library.isEmpty { suno.readLibrary() }
            suno.readCredits { d in balance = d["balance"] as? String; captcha = d["captcha"] as? Bool ?? false }
        }
    }

    func pickRow(_ sk: Skin, head: String, sub: String, style: String, exclude: String) -> some View {
        Button { go(style: style, exclude: exclude) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(head).font(sk.label(13)).foregroundStyle(sk.ink).lineLimit(1)
                Text(sub).font(.system(size: 10)).foregroundStyle(sk.dim).lineLimit(2)
            }.padding(.horizontal, 10).padding(.vertical, 5).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    func go(style: String, exclude: String) {
        guard !sent else { return }          // one pick, one song
        let n = desk.unsureCount
        if n > 0 {
            let a = NSAlert(); a.messageText = "\(n) word\(n == 1 ? "" : "s") not checked. Send anyway?"
            a.informativeText = "They are underlined in gold in the lyrics; a click shows the options."
            a.addButton(withTitle: "Send Anyway"); a.addButton(withTitle: "Check Them First")
            guard a.runModal() == .alertFirstButtonReturn else { return }
        }
        sent = true
        desk.saveLyrics(quiet: true)
        let words = desk.regionLyricsText
        if desk.hasRegion {
            do { let u = try desk.exportRegion(); desk.status = "Region cut: \(u.lastPathComponent)" } catch { desk.status = "Region not cut: \(error.localizedDescription)" }
        }
        desk.busy = "Sending to Suno…"
        suno.send(lyrics: words, style: style, exclude: exclude, title: title.isEmpty ? desk.title : title, credits: Self.price,
                  progress: { p in progress = p }) { ok, msg in
            desk.busy = ""
            result = msg; progress = ok ? "Done." : "Stopped."
            if ok, let f = desk.fromSuno.last { desk.open(folder: f) }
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
            if !desk.busy.isEmpty { ProgressView().controlSize(.small); Text(desk.busy).font(sk.value(11)).foregroundStyle(sk.accent) }
            if desk.editedCount > 0 { Text("\(desk.editedCount) lines changed").font(sk.value(11)).foregroundStyle(sk.accent) }
            if desk.unsureCount > 0 {
                Text("\(desk.unsureCount) unsure word\(desk.unsureCount == 1 ? "" : "s")").font(sk.value(11)).foregroundStyle(WordChip.gold)
                Button("Next unsure") { desk.nextUnsure() }.help("Jump to the next unsure word (Tab)")
            }
            Button("Recognise Lyrics") { desk.recognise() }.disabled(!desk.busy.isEmpty || desk.audioURL == nil)
                .help("Hear the song, organise it into verses and choruses, time every word (the old lyrics go to versions/)")
            Toggle("Follow", isOn: $follow).toggleStyle(.checkbox).font(sk.value(11))
            Button("Refresh") { desk.refreshAsking() }.help("Reload the lyrics and song from disk (⌘R); keeps the play position and in/out")
            Button("Save") { desk.saveLyrics() }
        })) {
            if desk.diskChanged {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(sk.accent)
                    Text(desk.dirty ? "Lyrics changed on disk (you have unsaved edits here)" : "Lyrics changed on disk").font(sk.value(12))
                    Spacer()
                    Button("Refresh") { desk.refreshAsking() }
                    Button("Ignore") { desk.noteDiskState(); desk.diskChanged = false }
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 6).fill(sk.accent.opacity(0.14)))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(sk.accent.opacity(0.6)))
            }
            if desk.lines.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Text("No lyrics for this song yet.").font(sk.label(16)).foregroundStyle(sk.dim)
                    Button("Recognise Lyrics") { desk.recognise() }.disabled(!desk.busy.isEmpty || desk.audioURL == nil)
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
        if line.tag && editing == line.id {
            TextField("", text: $draft, onCommit: { commit(); editing = nil })
                .textFieldStyle(.plain).font(sk.label(13)).foregroundStyle(sk.accent).focused($focused)
                .padding(4).frame(maxWidth: 260)
                .background(RoundedRectangle(cornerRadius: 5).fill(sk.well))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(sk.accent, lineWidth: 1))
                .onAppear { draft = tagName(line.text); focused = true }
                .onExitCommand { editing = nil }
                .padding(.top, 14)
        } else if line.tag {
            Text(tagName(line.text).uppercased())
                .font(sk.label(12)).tracking(0.5).foregroundStyle(sk.accent.opacity(0.75))
                .padding(.top, 14).padding(.bottom, 2)
                .help("\(line.text) · double-click: rename · right-click: section menu")
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { editing = line.id }
                .onTapGesture { if let s = line.start { desk.player.seek(s) } }
                .contextMenu {
                    Button("Rename Section") { editing = line.id }
                    Menu("Call It") {
                        ForEach(["Intro", "Verse 1", "Verse 2", "Verse 3", "Pre-Chorus", "Chorus", "Bridge", "Outro"], id: \.self) { n in
                            Button(n) { desk.edit(line.id, n) }
                        }
                    }
                    Button("Move Section Start Up") { desk.moveLine(line.id, -1) }
                    Button("Move Section Start Down") { desk.moveLine(line.id, 1) }
                    Divider()
                    Button("Remove Section (keep its lines)") { desk.deleteLine(line.id) }
                }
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
                if line.words.contains(where: { $0.unsure }) {
                    HStack(spacing: 0) {
                        ForEach(Array(line.words.enumerated()), id: \.offset) { k, w in
                            WordChip(line: line, k: k, word: w, color: wordColor(sk, w), size: current ? 26 : 21, lead: k > 0)
                        }
                    }
                } else {
                    karaoke(sk)
                        .font(current ? sk.label(26) : sk.label(21))
                        .animation(.easeOut(duration: 0.15), value: current)
                }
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
                Button("Move Line Up") { desk.moveLine(line.id, -1) }
                Button("Move Line Down") { desk.moveLine(line.id, 1) }
                Button("New Section Starts Here") { desk.insertSection(before: line.id) }
                if line.edited { Button("Back to Suno's Words") { desk.revertLine(line.id) } }
                Divider()
                Button("Delete Line") { desk.deleteLine(line.id) }
            }
            .help(line.start.map { "\(fmt($0)) · click: jump · double-click: edit · right-click: suggest" } ?? "double-click: edit")
            .popover(isPresented: $suggest, arrowEdge: .trailing) { SuggestView(line: line, close: { suggest = false }) }
        }
    }

    func commit() { Desk.shared.edit(line.id, draft.trimmingCharacters(in: .whitespaces)) }

    func wordColor(_ sk: Skin, _ w: Word) -> Color {
        guard current else { return past ? sk.dim.opacity(0.75) : sk.dim }
        return w.end <= time ? sk.accent : (w.start <= time ? .white : sk.ink)
    }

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

/// one word of a line with an unsure word in it; the unsure one has a dotted gold underline and opens its options
struct WordChip: View {
    static let gold = Color(red: 0.95, green: 0.76, blue: 0.25)
    let line: LyricLine
    let k: Int
    let word: Word
    let color: Color
    let size: CGFloat
    let lead: Bool
    @State private var open = false
    @State private var own = ""
    var body: some View {
        let sk = SkinStore.shared.skin
        HStack(spacing: 0) {
            if lead { Text(" ").font(sk.label(size)) }
            Text(word.w).font(sk.label(size)).foregroundColor(word.unsure ? Self.gold : color)
                .overlay(alignment: .bottom) {
                    if word.unsure {
                        Path { p in p.move(to: .zero); p.addLine(to: CGPoint(x: 400, y: 0)) }
                            .stroke(Self.gold, style: StrokeStyle(lineWidth: 1.6, dash: [2, 3])).frame(height: 2).clipped().offset(y: 2)
                    }
                }
                .onTapGesture { if word.unsure || !word.alts.isEmpty { open = true } }
                .help(word.unsure ? "Not sure of this word: click for the options" : (word.alts.isEmpty ? "" : "Click for the other options"))
                .popover(isPresented: $open, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Which word is sung?").font(sk.value(11)).foregroundStyle(sk.dim).padding(.bottom, 4)
                        ForEach(Array(Set(word.alts + [word.w])).sorted(), id: \.self) { a in
                            Button { Desk.shared.pickWord(line.id, k, a); open = false } label: {
                                HStack {
                                    Image(systemName: "checkmark").opacity(a == word.w ? 1 : 0)
                                    Text(a).font(sk.label(15))
                                    Spacer()
                                    Text("\(Syllables.count(a)) syl").font(sk.value(10)).foregroundStyle(sk.dim)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).padding(.vertical, 3)
                        }
                        Divider()
                        HStack {
                            TextField("Type my own…", text: $own, onCommit: { Desk.shared.pickWord(line.id, k, own); open = false })
                                .textFieldStyle(.roundedBorder).frame(width: 170)
                            Button("Use") { Desk.shared.pickWord(line.id, k, own); open = false }.disabled(own.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }.padding(12).frame(minWidth: 240)
                }
        }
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
        Panel(title: "Player", trailing: AnyView(HStack(spacing: 10) {
            if desk.hasRegion {
                Text("In \(fmt(desk.regionIn))  /  Out \(fmt(desk.regionOut))  /  \(fmt(desk.regionLength))")
                    .font(sk.value(12)).foregroundStyle(sk.accent).monospacedDigit()
                Button("Clear") { desk.clearRegion() }.buttonStyle(.borderless).help("Clear in and out (Alt-X)")
            } else {
                Text("I / O: mark in and out").font(sk.value(11)).foregroundStyle(sk.dim)
            }
            Text(desk.sectionsNote).font(sk.value(11)).foregroundStyle(desk.sections.isEmpty ? sk.dim.opacity(0.6) : sk.dim).lineLimit(1)
        })) {
            WaveformView().frame(maxWidth: .infinity, maxHeight: .infinity)
            if desk.zoom > 1.01 { ZoomBar().frame(height: 8) }
            HStack(spacing: 12) {
                RoundButton(symbol: "backward.end.fill", size: 30) { desk.jumpLine(-1) }.help("Previous line (↑)")
                RoundButton(symbol: player.playing ? "pause.fill" : "play.fill", size: 40, lit: player.playing) { player.toggle() }
                    .help("Play / pause (Space)")
                RoundButton(symbol: "forward.end.fill", size: 30) { desk.jumpLine(1) }.help("Next line (↓)")
                Text("\(fmt(player.time))  /  \(fmt(player.duration))").font(sk.value(16)).foregroundStyle(sk.accent).monospacedDigit()
                Button("In") { desk.markIn() }.help("In point at the playhead (I)")
                Button("Out") { desk.markOut() }.help("Out point at the playhead (O)")
                Toggle("Loop", isOn: $desk.loop).toggleStyle(.button).disabled(!desk.hasRegion).help("Play only the region, round and round (L)")
                Spacer()
                if !desk.status.isEmpty { Text(desk.status).font(sk.value(11)).foregroundStyle(sk.dim).lineLimit(1) }
                Spacer()
                Button { desk.zoomBy(1 / 1.6, around: nil) } label: { Image(systemName: "minus.magnifyingglass") }.help("Zoom out (⌘-scroll, pinch)")
                Button { desk.zoomBy(1.6, around: nil) } label: { Image(systemName: "plus.magnifyingglass") }.help("Zoom in (⌘-scroll, pinch)")
                Button("Fit") { desk.zoomToSelection() }.help(desk.hasRegion ? "Zoom to the in/out region" : "The whole song")
                Image(systemName: "speaker.wave.2.fill").foregroundStyle(sk.dim)
                Slider(value: Binding(get: { Double(player.volume) }, set: { player.volume = Float($0) }), in: 0...1)
                    .frame(width: 90).tint(sk.accent)
            }
        }
    }
}

/// the scroll bar under a zoomed waveform: the thumb is the part on screen, drag it to move
struct ZoomBar: View {
    @ObservedObject var desk = Desk.shared
    var body: some View {
        let sk = SkinStore.shared.skin
        GeometryReader { g in
            let dur = max(desk.player.duration, 1), vis = desk.visible
            let tw = max(20, g.size.width * CGFloat(vis / dur)), x = (g.size.width - tw) * CGFloat(desk.viewStart / max(0.001, dur - vis))
            ZStack(alignment: .leading) {
                Capsule().fill(sk.well)
                Capsule().fill(sk.accent.opacity(0.6)).frame(width: tw).offset(x: x.isFinite ? x : 0)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let f = Double(max(0, min(1, (v.location.x - tw / 2) / max(1, g.size.width - tw))))
                desk.viewStart = f * max(0, dur - vis)
            })
        }
    }
}

extension Desk {
    var visible: Double { max(1, player.duration) / max(1, zoom) }
    var viewEnd: Double { viewStart + visible }
    func clampView() { viewStart = max(0, min(viewStart, max(1, player.duration) - visible)) }
    func zoomBy(_ f: Double, around t: Double?) {
        let c = t ?? (player.time >= viewStart && player.time <= viewEnd ? player.time : viewStart + visible / 2)
        let frac = (c - viewStart) / visible
        zoom = max(1, min(400, zoom * f))
        viewStart = c - frac * visible; clampView()
    }
    func zoomToSelection() {
        guard hasRegion, regionLength > 0.2 else { zoom = 1; viewStart = 0; return }
        let pad = regionLength * 0.05
        zoom = max(1, min(400, max(1, player.duration) / (regionLength + 2 * pad)))
        viewStart = regionIn - pad; clampView()
    }
    /// keep the playhead on screen while playing zoomed in
    func follow(_ t: Double) {
        guard zoom > 1.01, t < viewStart || t > viewEnd else { return }
        viewStart = t - visible * 0.1; clampView()
    }
}

/// where the waveform sits in its window (for ⌘-scroll from the app's event monitor)
final class WaveGeometry { static var frame: CGRect = .zero; static var width: CGFloat = 1 }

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

    @State private var dragging: Int = 0          // 0 seek, 1 in marker, 2 out marker
    @State private var pinch: Double = 1

    var body: some View {
        let sk = SkinStore.shared.skin
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let dur = max(player.duration, 1)
            let v0 = desk.viewStart, vis = desk.visible
            let X: (Double) -> CGFloat = { t in CGFloat((t - v0) / vis) * w }
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6).fill(sk.well)
                Canvas { ctx, size in
                    let laneTop: CGFloat = 18, laneBottom: CGFloat = 30
                    let waveH = size.height - laneTop - laneBottom
                    let mid = laneTop + waveH / 2
                    // the sections: coloured bands behind the wave, names on top
                    for s in desk.sections where s.end >= v0 && s.start <= v0 + vis {
                        let x0 = max(0, X(s.start)), x1 = min(size.width, X(s.end))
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
                    // the in/out region, shaded; outside it dimmed
                    if desk.hasRegion {
                        let a = X(desk.regionIn), b = X(desk.regionOut)
                        ctx.fill(Path(CGRect(x: a, y: 0, width: max(1, b - a), height: size.height - 14)), with: .color(sk.accent.opacity(0.10)))
                        ctx.fill(Path(CGRect(x: 0, y: 0, width: max(0, a), height: size.height - 14)), with: .color(Color.black.opacity(0.35)))
                        ctx.fill(Path(CGRect(x: b, y: 0, width: max(0, size.width - b), height: size.height - 14)), with: .color(Color.black.opacity(0.35)))
                    }
                    // the wave
                    let peaks = desk.peaks
                    if !peaks.isEmpty {
                        let cols = Int(size.width)
                        let playedX = X(player.time)
                        var playedPath = Path(), restPath = Path()
                        for x in 0..<cols {
                            let t0 = v0 + Double(x) / Double(cols) * vis, t1 = v0 + Double(x + 1) / Double(cols) * vis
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
                        guard let s = l.start, s >= v0, s <= v0 + vis else { continue }
                        ctx.fill(Path(CGRect(x: X(s), y: laneTop + waveH - 6, width: 1, height: 6)), with: .color(sk.ink.opacity(0.35)))
                    }
                    // the section tags of the lyrics, grey lane
                    let tags = desk.tagLane
                    for (i, t) in tags.enumerated() {
                        let x0 = max(0, X(t.start))
                        let x1 = min(size.width, i + 1 < tags.count ? X(tags[i + 1].start) : X(dur))
                        guard x1 > 0, x0 < size.width else { continue }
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
                    let steps: [Double] = [0.5, 1, 2, 5, 10, 15, 30, 60]
                    let step = steps.first { vis / $0 <= 12 } ?? 60
                    var t = (v0 / step).rounded(.down) * step
                    while t <= v0 + vis {
                        let x = X(t)
                        if x >= 0 {
                            ctx.fill(Path(CGRect(x: x, y: size.height - 14, width: 1, height: 4)), with: .color(sk.dim.opacity(0.6)))
                            let label = step < 1 ? String(format: "%@.%d", fmt(t), Int((t * 10).truncatingRemainder(dividingBy: 10))) : fmt(t)
                            ctx.draw(Text(label).font(.system(size: 8.5, design: .monospaced)).foregroundColor(sk.dim.opacity(0.8)),
                                     at: CGPoint(x: x + 2, y: size.height - 5), anchor: .leading)
                        }
                        t += step
                    }
                    // in and out markers with their flags
                    for (tt, name) in [(desk.inPoint, "IN"), (desk.outPoint, "OUT")] {
                        guard let tt else { continue }
                        let x = X(tt)
                        ctx.fill(Path(CGRect(x: x - 1, y: 0, width: 2, height: size.height - 14)), with: .color(.white))
                        let flag = CGRect(x: name == "IN" ? x : x - 26, y: laneTop, width: 26, height: 13)
                        ctx.fill(Path(roundedRect: flag, cornerRadius: 3), with: .color(.white))
                        ctx.draw(Text(name).font(.system(size: 8.5, weight: .heavy)).foregroundColor(.black), at: CGPoint(x: flag.midX, y: flag.midY))
                    }
                    // the position
                    let px = X(player.time)
                    ctx.fill(Path(CGRect(x: px - 0.75, y: 0, width: 1.5, height: size.height - 14)), with: .color(sk.accent))
                    ctx.fill(Path(ellipseIn: CGRect(x: px - 4, y: laneTop - 4, width: 8, height: 8)), with: .color(sk.accent))
                }
                if desk.peaks.isEmpty {
                    Text("reading the waveform…").font(.system(size: 11)).foregroundStyle(sk.dim).frame(width: w, height: h)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let t = v0 + Double(max(0, min(1, v.location.x / w))) * vis
                    if v.translation == .zero || dragging == 0 && abs(v.translation.width) < 0.5 {
                        let near: (Double?) -> Bool = { p in p.map { abs(X($0) - v.startLocation.x) < 7 } ?? false }
                        dragging = near(desk.inPoint) ? 1 : (near(desk.outPoint) ? 2 : 0)
                    }
                    switch dragging {
                    case 1: desk.inPoint = min(t, (desk.outPoint ?? dur) - 0.1); desk.syncLoop()
                    case 2: desk.outPoint = max(t, (desk.inPoint ?? 0) + 0.1); desk.syncLoop()
                    default: player.seek(min(dur, t))
                    }
                }
                .onEnded { _ in dragging = 0 })
            .simultaneousGesture(MagnificationGesture()
                .onChanged { m in desk.zoomBy(Double(m) / pinch, around: nil); pinch = Double(m) }
                .onEnded { _ in pinch = 1 })
            .background(GeometryReader { gg in Color.clear.onAppear { WaveGeometry.frame = gg.frame(in: .global) }
                .onChange(of: gg.frame(in: .global)) { f in WaveGeometry.frame = f } })
            .onChange(of: player.time) { t in if player.playing { desk.follow(t) } }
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

