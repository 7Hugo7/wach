# wach

Hält einen Mac bei geschlossenem Deckel wach. macOS, bash.

```
wach install     Daemon einrichten (sudo, einmalig)
wach netz        wach, solange das Netzteil steckt
wach akku        wach, auch ohne Netzteil
wach aus         normales Schlafverhalten
wach status      aktueller Zustand
wach temp        Thermal Pressure messen
wach tablet      Android-Tablet auf den Mac spiegeln (scrcpy)
wach uninstall   Daemon entfernen
```

Bei dauerhaft kritischer Temperatur schaltet der Daemon automatisch auf `aus`.

## Tablet spiegeln

Braucht `scrcpy` (`brew install scrcpy`). Das Tablet muss USB-Debugging an haben.

```
wach tablet          Bildschirm spiegeln
wach tablet wlan     einmalig am Kabel: aufs WLAN umstellen, Adresse merken
wach tablet kabel    zurück aufs Kabel (WLAN-Adresse bleibt gemerkt)
wach tablet aus      Spiegelung beenden
wach tablet status   verbundene Geräte zeigen

wach tablet setze ton an|aus              Ton mit übertragen
wach tablet setze groesse 1280|1920|0     0 = unskaliert
wach tablet setze fps 30|60
wach tablet setze bitrate 8M|16M|32M
wach tablet setze tabletschirm an|aus     aus = Tablet-Display dunkel
```

Die Einstellungen liegen in `~/Library/Application Support/wach/tablet-settings`
und stehen auch im Menü unter „Einstellungen“. Läuft gerade eine Spiegelung,
startet sie nach einer Änderung neu. `WACH_SCRCPY_ARGS` übergeht alles.

Nach `wach tablet wlan` kann das Kabel ab: `wach tablet` verbindet sich dann
von selbst wieder mit der gemerkten Adresse
(`~/Library/Application Support/wach/tablet`).

Ohne IPv4 im WLAN (iPhone-Hotspot) nimmt wach die Link-Local-IPv6 des Tablets;
die bleibt im selben Netz über Hotspot-Neustarts gleich. Nach einem Neustart des
Tablets oder in einem anderen WLAN braucht es einmal wieder das Kabel und
`wach tablet wlan`.

## Menüleiste

`menubar/` enthält eine kleine AppKit-App: Icon oben in der Leiste, Status
(wach/schläft, Strom, Thermik), Umschalten zwischen netz / akku / aus und das
Spiegeln des Tablets (⌘T).
Sie schreibt nur die Modusdatei, `pmset` schaltet weiter der Daemon. Für die
Tablet-Befehle bringt sie eine eigene Kopie von `wach` mit, die `build.sh` ins
Bundle legt; nach Änderungen am Skript also neu bauen.

```
menubar/build.sh            baut, installiert und startet ~/Applications/Wach.app
```

Autostart: im Menü „Beim Anmelden starten“ anhaken (legt einen LaunchAgent an).
