// Suggest.swift: three other ways to sing one line, with the syllable count of the line it replaces (Marko, 14.12.2026:
// the text help runs on the free key ring, behind a click, never by itself). Keys are read at run time from
// ~/Downloads/API/groq-api 8-keys.txt, never shown or written anywhere; a key ending 5WeT (the paid one) is never used.
// A refused key (401/403/429) passes the call to the next one; the one that worked is tried first next time.
import Foundation
import SwiftUI

enum LineHelper {
    static let keyFile = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/API/groq-api 8-keys.txt")
    static let model = "openai/gpt-oss-120b"
    static var first = 0

    static func keys() -> [String] {
        guard let t = try? String(contentsOf: keyFile, encoding: .utf8),
              let re = try? NSRegularExpression(pattern: "gsk_[A-Za-z0-9]+") else { return [] }
        var out: [String] = []
        for m in re.matches(in: t, range: NSRange(t.startIndex..., in: t)) {
            guard let r = Range(m.range, in: t) else { continue }
            let k = String(t[r])
            if !k.hasSuffix("5WeT") && !out.contains(k) { out.append(k) }
        }
        return out
    }

    static func fail(_ s: String) -> NSError { NSError(domain: "Suggest", code: 1, userInfo: [NSLocalizedDescriptionKey: s]) }

    static func suggest(line: String, syllables: Int, before: String, after: String, done: @escaping (Result<[String], Error>) -> Void) {
        let ks = keys()
        guard !ks.isEmpty else { done(.failure(fail("no free key found"))); return }
        let system = "You are a lyricist helping to rewrite one line of a song so it can be sung on the same melody. "
            + "Answer with exactly three alternative lines, one per line, no numbering, no quotes, no comments."
        let user = """
        Song line: \(line)
        Line before: \(before.isEmpty ? "(none)" : before)
        Line after: \(after.isEmpty ? "(none)" : after)

        Write three alternatives in the same language as the song line. Each must have exactly \(syllables) syllables \
        (the singer sings \(syllables) notes here), keep the meaning, keep the stressed syllables on the same places, and \
        keep the sound of the last word if it rhymes with a neighbour line.
        """
        func attempt(_ i: Int) {
            guard i < ks.count else { DispatchQueue.main.async { done(.failure(fail("every free key refused the call"))) }; return }
            let slot = (first + i) % ks.count
            var req = URLRequest(url: URL(string: "https://api.groq.com/openai/v1/chat/completions")!)
            req.httpMethod = "POST"; req.timeoutInterval = 60
            req.setValue("Bearer \(ks[slot])", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let body: [String: Any] = ["model": model, "temperature": 0.8,
                                       "messages": [["role": "system", "content": system], ["role": "user", "content": user]]]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            URLSession.shared.dataTask(with: req) { data, resp, err in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if code == 200, let data,
                   let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                   let text = ((j["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])?["content"] as? String {
                    first = slot
                    let lines = text.split(separator: "\n").map {
                        $0.trimmingCharacters(in: CharacterSet(charactersIn: " \t-•*\"'0123456789.)"))
                    }.filter { !$0.isEmpty }
                    DispatchQueue.main.async { done(.success(Array(lines.prefix(3)))) }
                } else if [401, 403, 429].contains(code) || (code == 0 && err != nil) {
                    attempt(i + 1)
                } else {
                    DispatchQueue.main.async { done(.failure(fail("the helper answered HTTP \(code)"))) }
                }
            }.resume()
        }
        attempt(0)
    }
}

/// the popover under a line: three suggestions, each with its syllable count; a click puts it in the line (undo: right-click, Back to Suno's Words)
struct SuggestView: View {
    let line: LyricLine
    let close: () -> Void
    @State private var options: [String] = []
    @State private var note = "thinking…"

    var body: some View {
        let sk = SkinStore.shared.skin
        let target = Syllables.count(line.original.isEmpty ? line.text : line.original)
        VStack(alignment: .leading, spacing: 8) {
            Text("Other ways to sing it  ·  \(target) syllables").font(sk.label(14))
            Text(line.text).font(.system(size: 12)).foregroundStyle(sk.dim)
            Divider()
            if options.isEmpty {
                HStack {
                    if note == "thinking…" { ProgressView().controlSize(.small) }
                    Text(note).foregroundStyle(sk.dim)
                }
            }
            ForEach(options, id: \.self) { o in
                Button {
                    Desk.shared.edit(line.id, o); close()
                } label: {
                    HStack {
                        Text(o).font(sk.label(15)).foregroundStyle(sk.ink)
                        Spacer()
                        let n = Syllables.count(o)
                        Text("\(n)").font(sk.value(12)).foregroundStyle(n == target ? sk.dim : sk.hot)
                    }.padding(.vertical, 4).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            HStack {
                Spacer()
                Button("Again") { ask() }.disabled(note == "thinking…")
                Button("Close") { close() }
            }
        }
        .padding(14).frame(width: 440)
        .onAppear { ask() }
    }

    func ask() {
        let lines = Desk.shared.lines
        let i = lines.firstIndex { $0.id == line.id } ?? 0
        let before = lines[..<i].last { !$0.tag }?.text ?? ""
        let after = i + 1 < lines.count ? (lines[(i + 1)...].first { !$0.tag }?.text ?? "") : ""
        let target = Syllables.count(line.original.isEmpty ? line.text : line.original)
        options = []; note = "thinking…"
        LineHelper.suggest(line: line.text, syllables: target, before: before, after: after) { r in
            switch r {
            case .success(let o): options = o; note = o.isEmpty ? "no answer, press Again" : ""
            case .failure(let e): note = e.localizedDescription
            }
        }
    }
}
