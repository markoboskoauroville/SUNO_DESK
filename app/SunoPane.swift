// SunoPane.swift: his Suno inside the desk. The engine sits behind `WebPane`, so the embedded Chromium (CEF, Marko
// 14.12.2026: "Chromium you need to code into this desk from open source") replaces WKWebView without touching the rest.
// The page functions are the same as the Suno Controller extension's (CHROME_SUNO_CONTROLLER extension/background.js
// pList / pFill): read his songs from Suno's own feed with the page's session, fill the Create form. Create is NEVER
// pressed by the app: Marko presses it himself in the pane (no credits are spent by the desk).
import AppKit
import SwiftUI
import WebKit

protocol WebPane: AnyObject {
    var view: NSView { get }
    var url: String { get }
    func load(_ url: URL)
    /// runs an async JavaScript function BODY (may use await, must `return` a JSON-serialisable value); result as JSON text
    func run(_ body: String, completion: @escaping (Result<String, Error>) -> Void)
    func back()
    func reload()
}

final class WKPane: NSObject, WebPane, WKNavigationDelegate, WKUIDelegate {
    let web: WKWebView
    var view: NSView { web }
    var url: String { web.url?.absoluteString ?? "" }
    var onChange: (() -> Void)?

    override init() {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .default()                       // his sign-in stays between starts
        c.preferences.javaScriptCanOpenWindowsAutomatically = true
        c.mediaTypesRequiringUserActionForPlayback = .all     // the pane never plays by itself
        web = WKWebView(frame: .zero, configuration: c)
        super.init()
        web.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Safari/605.1.15"
        web.navigationDelegate = self; web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.setValue(false, forKey: "drawsBackground")
    }
    func load(_ u: URL) { web.load(URLRequest(url: u)) }
    func back() { web.goBack() }
    func reload() { web.reload() }
    func run(_ body: String, completion: @escaping (Result<String, Error>) -> Void) {
        let wrapped = "const __r = await (async () => { \(body) })(); return JSON.stringify(__r);"
        web.callAsyncJavaScript(wrapped, arguments: [:], in: nil, in: .page) { r in
            switch r {
            case .success(let v): completion(.success(v as? String ?? "null"))
            case .failure(let e): completion(.failure(e))
            }
        }
    }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { onChange?() }
    func webView(_ w: WKWebView, didCommit n: WKNavigation!) { onChange?() }
    // sign-in pop-ups (Google, Discord, Apple) open in the same pane
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? {
        if let u = a.request.url { w.load(URLRequest(url: u)) }
        return nil
    }
}

enum Engine {
    /// true when the embedded Chromium started (main.swift); false = WebKit fallback
    static var chromium = false
    static var name: String { chromium ? "Chromium \(CEFRuntime.versionString.split(separator: "+").last.map(String.init) ?? "")" : "WebKit" }
}

/// the embedded Chromium (CEF) behind WebPane: cef/bridge/CEFBridge.mm (DevTools Runtime.evaluate, promises awaited)
final class CEFPane: NSObject, WebPane, CEFWebViewDelegate {
    let web = CEFWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    var view: NSView { web }
    var url: String { web.currentURL ?? "" }
    var onChange: (() -> Void)?
    override init() { super.init(); web.delegate = self }
    func load(_ u: URL) { web.load(u.absoluteString) }
    func back() { web.goBack() }
    func reload() { web.reload() }
    func run(_ body: String, completion: @escaping (Result<String, Error>) -> Void) {
        web.evaluateJavaScript("(async () => { \(body) })()", detailedCompletion: { json, err in
            if let json { completion(.success(json)) }
            else { completion(.failure(NSError(domain: "Chromium", code: 1, userInfo: [NSLocalizedDescriptionKey: err ?? "JavaScript failed"]))) }
        })
    }
    func cefWebView(_ v: CEFWebView, didChangeURL url: String) { onChange?() }
    func cefWebView(_ v: CEFWebView, didFinishLoadWithStatus s: Int) { onChange?() }
}

enum SunoJS {
    /// his songs from Suno's feed, with the page's own session (signed in): id, title, style, exclude, lyrics, model, duration
    static func list(_ n: Int) -> String { """
        const m = document.cookie.match(/(?:^|; )__session=([^;]+)/);
        if (!m) return { error: "not signed in to Suno in the pane" };
        const out = [];
        for (let p = 0; out.length < \(n) && p < 20; p++) {
          const r = await fetch("https://studio-api.prod.suno.com/api/feed/v2?page=" + p, { headers: { Authorization: "Bearer " + m[1] } });
          if (!r.ok) return { error: "feed " + r.status, clips: out };
          const j = await r.json(); const clips = j.clips || j;
          if (!clips.length) break;
          for (const c of clips) out.push({ id: c.id, title: c.title, status: c.status, style: c.metadata?.tags || "",
            exclude: c.metadata?.negative_tags || "", lyrics: c.metadata?.prompt || "", model: c.major_model_version || c.model_name || "",
            duration: c.metadata?.duration ?? null, created: c.created_at, audio_url: c.audio_url || null, image_url: c.image_url || null });
        }
        return { clips: out.slice(0, \(n)) };
        """ }

    /// fill the Create form (Advanced): lyrics (Lexical editor state), style, exclude, title. Create is NOT pressed.
    static func fill(lyrics: String, style: String, exclude: String, title: String) -> String {
        func lit(_ s: String) -> String {
            let d = try? JSONSerialization.data(withJSONObject: [s]); let a = String(data: d ?? Data(), encoding: .utf8) ?? "[\"\"]"
            return String(a.dropFirst().dropLast())
        }
        return """
        const a = { lyrics: \(lit(lyrics)), style: \(lit(style)), exclude: \(lit(exclude)), title: \(lit(title)) };
        const wait = ms => new Promise(r => setTimeout(r, ms));
        const setVal = (el, v) => {
          const proto = el.tagName === "TEXTAREA" ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
          Object.getOwnPropertyDescriptor(proto, "value").set.call(el, v);
          el.dispatchEvent(new Event("input", { bubbles: true }));
        };
        for (let i = 0; i < 20 && !document.querySelector('[aria-label="Lyrics editor"]'); i++) {
          const adv = [...document.querySelectorAll("button")].find(b => b.textContent.trim() === "Advanced");
          if (adv && adv.getAttribute("aria-selected") !== "true") adv.click();
          await wait(400);
        }
        const done = {};
        const ed = document.querySelector('[aria-label="Lyrics editor"]');
        if (!ed || !ed.__lexicalEditor) return { error: "Suno's lyrics editor not found (open Create, Advanced)" };
        const e = ed.__lexicalEditor, cur = e.getEditorState().toJSON();
        const para = t => ({ children: t ? [{ detail: 0, format: 0, mode: "normal", style: "", text: t, type: "text", version: 1 }] : [],
          direction: null, format: "", indent: 0, type: "paragraph", version: 1, textFormat: 0, textStyle: "" });
        e.setEditorState(e.parseEditorState(JSON.stringify({ root: { ...cur.root, children: a.lyrics.split("\\n").map(para) } })));
        done.lyrics = a.lyrics.length;
        const st = document.querySelector('textarea[aria-label="Styles"]');
        if (st && a.style) { setVal(st, a.style.slice(0, 1000)); done.style = a.style.length; }
        const ex = document.querySelector('input[placeholder="Exclude styles"]');
        if (ex && a.exclude) { setVal(ex, a.exclude); done.exclude = true; }
        const ti = document.querySelector('input[placeholder^="Song Title"]');
        if (ti && a.title) { setVal(ti, a.title); done.title = a.title; }
        await wait(500);
        const cs = document.querySelector('button[aria-label="Create song"]');
        const credits = (document.body.innerText.match(/([0-9][0-9,. ]*)\\s*credits/i) || [])[1] || null;
        return { filled: done, create_enabled: cs ? !cs.disabled : false, credits_left: credits };
        """
    }

    /// press Create (only ever from Send to Suno, after Marko picked the reference: one press per pick)
    static let create = """
        const cs = document.querySelector('button[aria-label="Create song"]');
        if (!cs || cs.disabled) return { error: "Suno's Create button is not ready" };
        cs.click(); return { clicked: true, at: new Date().toISOString() };
        """
    /// the credits Suno shows (balance) and whether a captcha is up
    static let credits = """
        const t = document.body.innerText;
        const m = t.match(/([0-9][0-9,.]*)\\s*credits/i);
        const captcha = !!document.querySelector('iframe[src*="hcaptcha.com"],iframe[src*="turnstile"],iframe[src*="challenges.cloudflare.com"]');
        return { balance: m ? m[1] : null, captcha, signedIn: /(?:^|; )__session=/.test(document.cookie), href: location.href };
        """
    static let signedIn = "return { signedIn: /(?:^|; )__session=/.test(document.cookie), href: location.href, title: document.title };"
}

/// the pane in SwiftUI: a slim bar (back, reload, address, Songs) over the page
final class SunoModel: ObservableObject {
    static let shared = SunoModel()
    let pane: WebPane
    @Published var url = ""
    @Published var busy = ""
    init() {
        if Engine.chromium {
            let p = CEFPane(); pane = p
            p.onChange = { [weak self] in DispatchQueue.main.async { self?.url = p.url } }
        } else {
            let p = WKPane(); pane = p
            p.onChange = { [weak self] in DispatchQueue.main.async { self?.url = p.url } }
        }
        pane.load(URL(string: "https://suno.com/me")!)
    }

    func readLibrary(done: ((Int, String?) -> Void)? = nil) {
        busy = "reading your songs from Suno…"
        pane.run(SunoJS.list(400)) { r in
            DispatchQueue.main.async {
                self.busy = ""
                switch r {
                case .success(let s):
                    let d = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:]
                    if let e = d["error"] as? String { Desk.shared.status = "Suno: \(e)"; done?(0, e); return }
                    let c = d["clips"] as? [[String: Any]] ?? []
                    if !c.isEmpty { Desk.shared.storeLibrary(c); Desk.shared.status = "\(c.count) songs read from your Suno" }
                    done?(c.count, nil)
                case .failure(let e): Desk.shared.status = "Suno pane: \(e.localizedDescription)"; done?(0, e.localizedDescription)
                }
            }
        }
    }

    func json(_ s: String) -> [String: Any] { (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:] }

    /// balance and captcha, read from the Create page
    func readCredits(done: @escaping ([String: Any]) -> Void) {
        let go = { self.pane.run(SunoJS.credits) { r in DispatchQueue.main.async { done(self.json((try? r.get()) ?? "{}")) } } }
        if pane.url.contains("suno.com/create") { go() }
        else { pane.load(URL(string: "https://suno.com/create")!); DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: go) }
    }

    // ------------------------------------------------------------------ the Dispatcher (one holder of suno-web at a time)
    static let dispatchPath = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/dispatch").path
    @discardableResult
    static func dispatch(_ args: [String]) -> String {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = ["python3", dispatchPath] + args
        let o = Pipe(); p.standardOutput = o; p.standardError = Pipe()
        do { try p.run() } catch { return "" }
        p.waitUntilExit()
        return String(data: o.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    }

    /// Send to Suno: ONE song for ONE pick of Marko's. Lease suno-web, fill Create, press it once, log the credits, release;
    /// then follow Suno's feed until the new clips are ready and bring them onto the desk. Never repeats by itself.
    func send(lyrics: String, style: String, exclude: String, title: String, credits: Int, progress: @escaping (String) -> Void,
              done: @escaping (Bool, String) -> Void) {
        progress("Waiting for Suno to be free…")
        DispatchQueue.global(qos: .userInitiated).async {
            let out = Self.dispatch(["acquire", "suno-web", "--who", APP_NAME, "--what", "Create: \(title)", "--ttl", "600", "--wait", "120", "--json"])
            let lease = (try? JSONSerialization.jsonObject(with: Data(out.utf8))) as? [String: Any] ?? [:]
            guard let token = lease["token"] as? String, lease["state"] as? String == "granted" else {
                DispatchQueue.main.async { done(false, "Suno is in use by another job (the Dispatcher said no). Nothing was sent.") }
                return
            }
            DispatchQueue.main.async {
                progress("Filling Suno's Create form…")
                self.fill(lyrics: lyrics, style: style, exclude: exclude, title: title) { s in
                    let f = self.json(s)
                    guard f["error"] == nil, f["create_enabled"] as? Bool == true else {
                        DispatchQueue.global().async { Self.dispatch(["release", token]) }
                        done(false, "Suno's form was not ready: \(f["error"] as? String ?? "Create is not enabled"). Nothing was sent."); return
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {       // human pace: a breath between filling and pressing
                        let pressed = Date()
                        self.pane.run(SunoJS.create) { r in
                            let c = self.json((try? r.get()) ?? "{}")
                            DispatchQueue.global().async {
                                if c["clicked"] as? Bool == true {
                                    Self.dispatch(["log", token, "--service", "suno", "--kind", "song", "--credits", "\(credits)", "--free", "no"])
                                }
                                Self.dispatch(["release", token])
                            }
                            DispatchQueue.main.async {
                                guard c["clicked"] as? Bool == true else { done(false, "Create was not pressed: \(c["error"] as? String ?? "unknown")"); return }
                                progress("Suno is making \(title)…")
                                self.follow(title: title, since: pressed, style: style, lyrics: lyrics, tries: 0, progress: progress, done: done)
                            }
                        }
                    }
                }
            }
        }
    }

    /// Suno's feed every 10 s (up to 8 minutes): the clips with this title made after the press; when ready, downloaded onto the desk
    func follow(title: String, since: Date, style: String, lyrics: String, tries: Int, progress: @escaping (String) -> Void,
                done: @escaping (Bool, String) -> Void) {
        guard tries < 48 else { done(false, "Suno is still working after 8 minutes; the songs will be in your Suno library."); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
            self.pane.run(SunoJS.list(20)) { r in
                let clips = (self.json((try? r.get()) ?? "{}")["clips"] as? [[String: Any]] ?? []).filter { c in
                    guard c["title"] as? String == title, let cr = c["created"] as? String,
                          let d = ISO8601DateFormatter.withFraction.date(from: cr) ?? ISO8601DateFormatter().date(from: cr) else { return false }
                    return d >= since.addingTimeInterval(-90)
                }
                DispatchQueue.main.async {
                    let ready = clips.filter { ($0["status"] as? String) == "complete" && ($0["audio_url"] as? String) != nil }
                    if !clips.isEmpty && ready.count == clips.count {
                        progress("Bringing \(ready.count) new songs onto the desk…")
                        self.bring(ready, title: title, lyrics: lyrics, done: done)
                    } else {
                        progress("Suno is making \(title)… \(clips.isEmpty ? "" : "\(ready.count) of \(clips.count) ready")")
                        self.follow(title: title, since: since, style: style, lyrics: lyrics, tries: tries + 1, progress: progress, done: done)
                    }
                }
            }
        }
    }

    /// each new clip becomes a song folder (song.mp3, song.json, the lyrics it was made with); registered on the Download Monitor
    func bring(_ clips: [[String: Any]], title: String, lyrics: String, done: @escaping (Bool, String) -> Void) {
        let group = DispatchGroup()
        var made: [URL] = []
        for (n, c) in clips.enumerated() {
            guard let id = c["id"] as? String, let au = c["audio_url"] as? String, let u = URL(string: au) else { continue }
            let f = Desk.home.appendingPathComponent("\(title) (suno \(id.prefix(8)))")
            try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
            let mp3 = f.appendingPathComponent("song.mp3")
            let mon = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Developer/DOWNLOAD_MONITOR/dlmon.py").path
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            p.arguments = ["python3", mon, "add", "sunodesk-\(id.prefix(8))", "--name", "\(title) \(n + 1) (Suno)", "--want-mb", "8",
                           "--file", mp3.path, "--info", "Suno Desk: new song from Send to Suno"]
            try? p.run()
            var song: [String: Any] = ["title": "\(title) \(n + 1)", "audio": mp3.path, "suno_id": id, "style": c["style"] ?? "",
                                       "model": c["model"] ?? "", "made_by": "Send to Suno"]
            if let e = c["exclude"] as? String, !e.isEmpty { song["exclude"] = e }
            let lines: [[String: Any]] = lyrics.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                .map { ["text": $0, "tag": $0.hasPrefix("["), "words": []] }
            if let d = try? JSONSerialization.data(withJSONObject: song, options: [.prettyPrinted]) { try? d.write(to: f.appendingPathComponent("song.json")) }
            if let d = try? JSONSerialization.data(withJSONObject: ["source": "the lyrics sent to Suno", "lines": lines], options: [.prettyPrinted]) {
                try? d.write(to: f.appendingPathComponent("lyrics.json"))
            }
            group.enter()
            URLSession.shared.downloadTask(with: u) { tmp, _, _ in
                if let tmp { try? FileManager.default.removeItem(at: mp3); try? FileManager.default.moveItem(at: tmp, to: mp3); made.append(f) }
                group.leave()
            }.resume()
        }
        group.notify(queue: .main) {
            Desk.shared.fromSuno.append(contentsOf: made.sorted { $0.path < $1.path })
            Desk.shared.reloadLibrary()
            done(!made.isEmpty, made.isEmpty ? "The songs are ready in Suno but could not be downloaded." : "\(made.count) new songs are on the desk: Songs menu, \(title).")
        }
    }

    /// opens Create and fills it; the answer comes back to `done` (Create is never pressed here)
    func fill(lyrics: String, style: String, exclude: String, title: String, done: @escaping (String) -> Void) {
        busy = "filling Suno's Create form…"
        let go = {
            self.pane.run(SunoJS.fill(lyrics: lyrics, style: style, exclude: exclude, title: title)) { r in
                DispatchQueue.main.async {
                    self.busy = ""
                    switch r {
                    case .success(let s): done(s)
                    case .failure(let e): done("{\"error\": \"\(e.localizedDescription)\"}")
                    }
                }
            }
        }
        if pane.url.contains("suno.com/create") { go() }
        else { pane.load(URL(string: "https://suno.com/create")!); DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: go) }
    }
}

extension ISO8601DateFormatter {
    static let withFraction: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
}

struct WebPaneView: NSViewRepresentable {
    let pane: WebPane
    func makeNSView(context: Context) -> NSView { pane.view }
    func updateNSView(_ v: NSView, context: Context) {}
}
