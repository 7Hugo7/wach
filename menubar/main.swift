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

// Mitgeliefert im Bundle (build.sh), sonst die installierte Fassung.
let wachBin = Bundle.main.path(forResource: "wach", ofType: nil) ?? "/usr/local/bin/wach"
let tabletConf = NSHomeDirectory() + "/Library/Application Support/wach/tablet-settings"

/// Eine Einstellung im Tablet-Menue: ein Schluessel und die Werte zur Auswahl.
struct Setting {
    let key: String
    let title: String
    let fallback: String
    let choices: [(value: String, label: String)]
}

let tabletSettings: [Setting] = [
    Setting(key: "ton", title: "Ton", fallback: "aus",
            choices: [("an", "Ton übertragen"), ("aus", "Ohne Ton")]),
    Setting(key: "groesse", title: "Auflösung", fallback: "1280",
            choices: [("1280", "bis 1280 px"), ("1920", "bis 1920 px"), ("0", "unskaliert")]),
    Setting(key: "fps", title: "Bildrate", fallback: "60",
            choices: [("30", "30 fps"), ("60", "60 fps")]),
    Setting(key: "bitrate", title: "Qualität", fallback: "16M",
            choices: [("8M", "8 Mbit/s"), ("16M", "16 Mbit/s"), ("32M", "32 Mbit/s")]),
    Setting(key: "tabletschirm", title: "Tablet-Display", fallback: "an",
            choices: [("an", "bleibt an"), ("aus", "aus beim Spiegeln")]),
]

func readConf() -> [String: String] {
    guard let text = try? String(contentsOfFile: tabletConf, encoding: .utf8) else { return [:] }
    var out: [String: String] = [:]
    for line in text.split(separator: "\n") {
        let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
        if parts.count == 2 { out[parts[0]] = parts[1] }
    }
    return out
}

struct Tablet {
    var id: String        // Seriennummer oder ip:port
    var model: String?    // z. B. SM_P613
    var wireless: Bool { id.contains(":") }
    var label: String { (model?.replacingOccurrences(of: "_", with: " ") ?? id) + (wireless ? " (WLAN)" : " (USB)") }
}

struct Snapshot {
    var mode: Mode
    var onAC: Bool
    var sleepDisabled: Bool
    var thermal: String?
    var daemonInstalled: Bool
    var tablet: Tablet?
    var tabletOnCable: Bool   // haengt (auch) am Kabel
    var mirroring: Bool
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

/// Die App erbt den PATH des Finders, dort fehlt /opt/homebrew/bin: absolut suchen.
func tool(_ name: String) -> String? {
    for dir in ["/opt/homebrew/bin", "/usr/local/bin"] where FileManager.default.isExecutableFile(atPath: dir + "/" + name) {
        return dir + "/" + name
    }
    return nil
}

/// Erstes angeschlossenes Android-Geraet; ein per WLAN verbundenes hat Vorrang.
/// Dazu, ob eines am Kabel haengt: dann laesst sich zwischen beiden umschalten.
func readTablet() -> (Tablet?, Bool) {
    guard let adb = tool("adb") else { return (nil, false) }
    let lines = run(adb, ["devices", "-l"]).split(separator: "\n").dropFirst()
    var found: [Tablet] = []
    for line in lines {
        let fields = line.split(separator: " ").map(String.init).filter { !$0.isEmpty }
        guard fields.count >= 2, fields[1] == "device" else { continue }
        let model = fields.first { $0.hasPrefix("model:") }?.dropFirst("model:".count)
        found.append(Tablet(id: fields[0], model: model.map(String.init)))
    }
    return (found.first(where: { $0.wireless }) ?? found.first, found.contains { !$0.wireless })
}

func isMirroring() -> Bool {
    !run("/usr/bin/pgrep", ["-x", "scrcpy"]).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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

    let (tablet, onCable) = readTablet()
    return Snapshot(mode: mode, onAC: onAC, sleepDisabled: sleepDisabled, thermal: thermal,
                    daemonInstalled: FileManager.default.fileExists(atPath: daemonPlist),
                    tablet: tablet, tabletOnCable: onCable, mirroring: isMirroring())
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
        addTabletItems(s)
        menu.addItem(.separator())

        let login = NSMenuItem(title: "Beim Anmelden starten", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = FileManager.default.fileExists(atPath: agentPlist) ? .on : .off
        menu.addItem(login)

        let quit = NSMenuItem(title: "Beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    func addTabletItems(_ s: Snapshot) {
        let head = NSMenuItem(title: s.tablet.map { "Tablet: " + $0.label } ?? "Tablet: keines verbunden",
                              action: nil, keyEquivalent: "")
        head.isEnabled = false
        menu.addItem(head)

        let wachThere = FileManager.default.isExecutableFile(atPath: wachBin)

        if s.mirroring {
            let stop = NSMenuItem(title: "Spiegeln beenden", action: #selector(tabletStop), keyEquivalent: "")
            stop.target = self
            stop.image = NSImage(systemSymbolName: "stop.circle", accessibilityDescription: nil)
            menu.addItem(stop)
        } else {
            let start = NSMenuItem(title: "Bildschirm spiegeln", action: #selector(tabletStart), keyEquivalent: "t")
            start.target = self
            start.image = NSImage(systemSymbolName: "ipad.and.arrow.forward", accessibilityDescription: nil)
            // Ohne Geraet lohnt der Versuch nur, wenn eine WLAN-Adresse gemerkt ist.
            start.isEnabled = wachThere && (s.tablet != nil || tabletRemembered)
            menu.addItem(start)
        }

        // Umstellen geht nur am Kabel: scrcpy liest die IP vom angeschlossenen Geraet.
        if let t = s.tablet, !t.wireless {
            let wlan = NSMenuItem(title: "Auf WLAN umstellen", action: #selector(tabletWlan), keyEquivalent: "")
            wlan.target = self
            wlan.image = NSImage(systemSymbolName: "wifi", accessibilityDescription: nil)
            wlan.isEnabled = wachThere
            menu.addItem(wlan)
        }

        // Per WLAN verbunden, aber auch am Kabel: zurueckschalten anbieten.
        if let t = s.tablet, t.wireless, s.tabletOnCable {
            let kabel = NSMenuItem(title: "Auf Kabel umstellen", action: #selector(tabletKabel), keyEquivalent: "")
            kabel.target = self
            kabel.image = NSImage(systemSymbolName: "cable.connector", accessibilityDescription: nil)
            kabel.isEnabled = wachThere
            menu.addItem(kabel)
        }

        let conf = readConf()
        let settings = NSMenuItem(title: "Einstellungen", action: nil, keyEquivalent: "")
        settings.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: nil)
        let sub = NSMenu()
        for setting in tabletSettings {
            let current = conf[setting.key] ?? setting.fallback
            let group = NSMenuItem(title: setting.title, action: nil, keyEquivalent: "")
            group.isEnabled = false
            sub.addItem(group)
            for choice in setting.choices {
                let i = NSMenuItem(title: "   " + choice.label, action: #selector(tabletSet(_:)), keyEquivalent: "")
                i.target = self
                i.representedObject = [setting.key, choice.value]
                i.state = choice.value == current ? .on : .off
                i.isEnabled = wachThere
                sub.addItem(i)
            }
            if setting.key != tabletSettings.last?.key { sub.addItem(.separator()) }
        }
        settings.submenu = sub
        settings.isEnabled = wachThere
        menu.addItem(settings)

        if !wachThere {
            let hint = NSMenuItem(title: "wach ist nicht installiert", action: nil, keyEquivalent: "")
            hint.isEnabled = false
            menu.addItem(hint)
        }
    }

    var tabletRemembered: Bool {
        FileManager.default.fileExists(atPath:
            NSHomeDirectory() + "/Library/Application Support/wach/tablet")
    }

    /// Ruft das wach-Skript auf, damit die Logik an einer Stelle bleibt.
    func wach(_ args: [String], then delay: TimeInterval = 2) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: wachBin)
        p.arguments = args
        let err = Pipe()
        p.standardOutput = FileHandle.nullDevice
        p.standardError = err
        // Schlaegt der Aufruf fehl, das auch zeigen: sonst passiert beim Klick einfach nichts.
        p.terminationHandler = { proc in
            guard proc.terminationStatus != 0 else { return }
            let msg = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async {
                let a = NSAlert()
                a.messageText = "Tablet: hat nicht geklappt"
                a.informativeText = msg.isEmpty ? "wach \(args.joined(separator: " ")) ist fehlgeschlagen." : msg
                NSApp.activate(ignoringOtherApps: true)
                a.runModal()
            }
        }
        do { try p.run() } catch {
            let a = NSAlert()
            a.messageText = "wach nicht gefunden"
            a.informativeText = "\(wachBin) fehlt. Im Terminal: wach install"
            a.runModal()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.refresh() }
    }

    @objc func tabletSet(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String], pair.count == 2 else { return }
        // Laeuft gerade eine Spiegelung, startet wach sie neu; das dauert einen Moment.
        wach(["tablet", "setze", pair[0], pair[1]], then: isMirroring() ? 8 : 1)
    }

    @objc func tabletStart() { wach(["tablet"]) }
    @objc func tabletStop()  { wach(["tablet", "aus"]) }
    @objc func tabletWlan()  { wach(["tablet", "wlan"], then: 12) }
    @objc func tabletKabel() { wach(["tablet", "kabel"], then: 6) }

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
