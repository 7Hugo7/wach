# wach

Haelt einen Mac bei geschlossenem Deckel wach. macOS, bash.

```
wach install     Daemon einrichten (sudo, einmalig)
wach netz        wach, solange das Netzteil steckt
wach akku        wach, auch ohne Netzteil
wach aus         normales Schlafverhalten
wach status      aktueller Zustand
wach temp        Thermal Pressure messen
wach uninstall   Daemon entfernen
```

Bei dauerhaft kritischer Temperatur schaltet der Daemon automatisch auf `aus`.

## Menüleiste

`menubar/` enthält eine kleine AppKit-App: Icon oben in der Leiste, Status
(wach/schläft, Strom, Thermik) und Umschalten zwischen netz / akku / aus.
Sie schreibt nur die Modusdatei, `pmset` schaltet weiter der Daemon.

```
menubar/build.sh            baut, installiert und startet ~/Applications/Wach.app
```

Autostart: im Menü „Beim Anmelden starten“ anhaken (legt einen LaunchAgent an).
