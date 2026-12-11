// Menueleisten-App fuer wach: zeigt den Zustand und schaltet zwischen netz / akku / aus.
// Die App schreibt nur die Modusdatei (gehoert dem Benutzer). Umschalten von pmset macht
// weiterhin der root-Daemon (de.hugo.wachd), der die Datei alle 5 s liest.
import AppKit

let stateDir = "/Library/Application Support/wach"
let modeFile = stateDir + "/mode"
let thermFile = stateDir + "/thermal"
let daemonPlist = "/Library/LaunchDaemons/de.hugo.wachd.plist"
let agentLabel = "de.hugo.wach.menubar"
let agentPlist = NSHomeDirectory() + "/Library/LaunchAgents/\(agentLabel).plist"

enum Mode: String, CaseIterable {
    case netz, akku, aus

    var title: String {
        switch self {
        case .netz: return "Netz: wach, solange das Netzteil steckt"
        case .akku: return "Akku: wach, auch ohne Netzteil"
        case .aus:  return "Aus: normales Schlafverhalten"
        }
    }

    var symbol: String {
        switch self {
        case .netz: return "powerplug.fill"
        case .akku: return "bolt.fill"
        case .aus:  return "moon.zzz"
        }
    }
}

struct Snapshot {
    var mode: Mode
    var onAC: Bool
    var sleepDisabled: Bool
    var thermal: String?
    var daemonInstalled: Bool
}

func run(_ path: String, _ args: [String]) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return "" }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}

func readSnapshot() -> Snapshot {
    let raw = (try? String(contentsOfFile: modeFile, encoding: .utf8))?
        .trimmingCharacters(in: .whitespacesAndNewlines) ?? "aus"
    let mode = Mode(rawValue: raw) ?? .aus

    let ps = run("/usr/bin/pmset", ["-g", "ps"])
    let onAC = ps.split(separator: "\n").first?.contains("AC Power") ?? false

    let g = run("/usr/bin/pmset", ["-g"])
    let sleepDisabled = g.split(separator: "\n").contains {
        let f = $0.split(whereSeparator: { $0 == " " || $0 == "\t" })
        return f.count >= 2 && f[0] == "SleepDisabled" && f[1] == "1"
    }

    let thermal = (try? String(contentsOfFile: thermFile, encoding: .utf8))?
        .split(separator: " ").first.map(String.init)

    return Snapshot(mode: mode, onAC: onAC, sleepDisabled: sleepDisabled, thermal: thermal,
                    daemonInstalled: FileManager.default.fileExists(atPath: daemonPlist))
}

/// Kopfbereich als eigene View: normal lesbar statt grau wie deaktivierte Menuepunkte.
func headerItem(title: String, rows: [(String, String)]) -> NSMenuItem {
    let font = NSFont.menuFont(ofSize: 0)
    let titleLabel = NSTextField(labelWithString: title)
    titleLabel.font = NSFont.boldSystemFont(ofSize: font.pointSize)

    let grid = NSGridView(views: rows.map { key, value in
        let k = NSTextField(labelWithString: key)
        k.font = font
        k.textColor = .secondaryLabelColor
        let v = NSTextField(labelWithString: value)
        v.font = font
        v.textColor = .labelColor
        return [k, v]
    })
    grid.columnSpacing = 14
    grid.rowSpacing = 3

    let stack = NSStackView(views: rows.isEmpty ? [titleLabel] : [titleLabel, grid])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 6
    stack.edgeInsets = NSEdgeInsets(top: 4, left: 14, bottom: 4, right: 14)
    // Erst layouten, dann messen; etwas Luft rechts, sonst schneidet das Menue den
    // laengsten Wert an der Kante ab.
    stack.layoutSubtreeIfNeeded()
    let size = stack.fittingSize
    stack.frame = NSRect(x: 0, y: 0, width: max(ceil(size.width) + 8, 250), height: ceil(size.height))

    let item = NSMenuItem()
    item.view = stack
    return item
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    var timer: Timer?

    func applicationDidFinishLaunching(_ n: Notification) {
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func menuNeedsUpdate(_ menu: NSMenu) { refresh() }

    func refresh() {
        let s = readSnapshot()
        updateIcon(s)
        buildMenu(s)
    }

    func updateIcon(_ s: Snapshot) {
        guard let button = item.button else { return }
        let hot = ["Heavy", "Trapping", "Sleeping"].contains(s.thermal ?? "")
        let name = hot ? "flame.fill" : s.mode.symbol
        let img = NSImage(systemSymbolName: name, accessibilityDescription: "wach")
        img?.isTemplate = true
        button.image = img
        // Modus gesetzt, aber gerade nicht wirksam (netz ohne Kabel): Icon abblenden.
        button.appearsDisabled = s.mode != .aus && !s.sleepDisabled
        button.toolTip = "wach: \(s.mode.rawValue)"
    }

    func buildMenu(_ s: Snapshot) {
        menu.removeAllItems()

        var rows: [(String, String)] = [("Strom", s.onAC ? "Netzteil" : "Akku")]
        if let t = s.thermal { rows.append(("Thermik", t)) }
        if !s.daemonInstalled { rows.append(("⚠︎ Daemon fehlt", "im Terminal: wach install")) }
        menu.addItem(headerItem(title: s.sleepDisabled ? "Wach, auch mit Deckel zu" : "Schläft normal ein",
                                rows: rows))
        menu.addItem(.separator())

        for (idx, m) in Mode.allCases.enumerated() {
            let i = NSMenuItem(title: m.title, action: #selector(pick(_:)), keyEquivalent: "\(idx + 1)")
            i.target = self
            i.representedObject = m.rawValue
            i.state = m == s.mode ? .on : .off
            i.image = NSImage(systemSymbolName: m.symbol, accessibilityDescription: nil)
            i.isEnabled = s.daemonInstalled
            menu.addItem(i)
        }
        menu.addItem(.separator())

        let login = NSMenuItem(title: "Beim Anmelden starten", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = FileManager.default.fileExists(atPath: agentPlist) ? .on : .off
        menu.addItem(login)

        let quit = NSMenuItem(title: "Beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @objc func pick(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String else { return }
        do {
            try (raw + "\n").write(toFile: modeFile, atomically: false, encoding: .utf8)
        } catch {
            let a = NSAlert()
            a.messageText = "Modus konnte nicht gesetzt werden"
            a.informativeText = "\(modeFile) ist nicht beschreibbar. Im Terminal einmal 'wach install' ausführen."
            a.runModal()
            return
        }
        refresh()
        // Der Daemon zieht pmset innerhalb von 5 s nach; danach Icon/Status nochmal holen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.refresh() }
    }

    @objc func toggleLogin() {
        let fm = FileManager.default
        if fm.fileExists(atPath: agentPlist) {
            try? fm.removeItem(atPath: agentPlist)
        } else {
            let exe = Bundle.main.executablePath ?? CommandLine.arguments[0]
            let plist: [String: Any] = [
                "Label": agentLabel,
                "ProgramArguments": [exe],
                "RunAtLoad": true,
                "LimitLoadToSessionType": "Aqua",
            ]
            try? fm.createDirectory(atPath: (agentPlist as NSString).deletingLastPathComponent,
                                    withIntermediateDirectories: true)
            (plist as NSDictionary).write(toFile: agentPlist, atomically: true)
        }
        refresh()
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
