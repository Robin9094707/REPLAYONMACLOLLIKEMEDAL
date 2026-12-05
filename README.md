# 🧰 Simplex Suite

**Die Werkzeugkiste für deinen Mac: Replay-Recorder wie Medal, Taskmanager, Aufräumen & Deinstallieren, App-Starter, Windows-Tastatur, Fenster-Assistent und Dock-Vorschauen.**

(Früher „Simplex Recorder“. Einstellungen werden übernommen.)
Die App läuft unauffällig in der Menüleiste und nimmt im Hintergrund auf, sobald ein Spiel läuft (z. B. **Minecraft Java Edition**). Ein Tastendruck speichert die **letzten 30 Sekunden** als Clip.

[Simplex Suite für macOS, Simplex Remote für iPhone und Python-Relay herunterladen](downloads/README.md)

## 📱 Remote-Zugang mit Simplex Remote für iPhone

| | |
|---|---|
| 🛰 **Eigener Server** | `server/relay.py` auf deinem VPS (z. B. CubeCoders AMP, Python App Runner). Erzeugt beim ersten Start ein Passwort in `simplex_relay.json`, änderbar ohne Neustart. Anleitung: [server/README.md](server/README.md) |
| 🔐 **Ende-zu-Ende verschlüsselt** | AES-GCM zwischen Mac und iPhone. Der Server sieht weder Bild noch Eingaben oder Passwörter |
| 🔗 **Koppeln per QR-Code** | Mac: Einstellungen → Remote → QR-Code. iPhone: **+** → scannen |
| 📊 **Live-Daten ohne Verbindung** | Online-Status, Laufzeit, CPU, RAM, Temperatur, Akku, Clipping-Status, aktive Apps |
| 🖐 **Touch-Steuerung** | Mac spiegeln, Touch- oder Trackpad-Modus, Rechtsklick, Ziehen, Scrollen, Zoom |
| 🖥 **iPhone als Bildschirm** | Als zweiter Bildschirm oder Hauptbildschirm, hoch oder quer (virtueller Monitor, experimentell) |
| ⌨️ **Tastatur & Zwischenablage** | Bildschirm- und Hardware-Tastatur, ⌘/⌥/⌃/⇧-Leiste, Zwischenablage in beide Richtungen |
| ⚡️ **Schnellmenü** | Anpassbar: alle Apps beenden (außer der Suite), Sperren, Clip, Screenshot, Musik, Lautstärke, Mission Control … |
| 🔓 **Entsperren mit Face ID** | Mac-Passwort im iPhone-Schlüsselbund, geschützt durch Face ID |

**IPA installieren:** Die IPA aus GitHub Actions ist unsigniert. Installiere sie mit **Sideloadly** oder **AltStore** und deiner Apple-ID. Mit einer kostenlosen Apple-ID muss die App alle 7 Tage neu signiert werden.

**Grenzen:** Vor der Anmeldung (nach einem Neustart mit FileVault) läuft keine App, die Suite startet ab dem Login automatisch. Entsperren per Face ID funktioniert bei gesperrtem Bildschirm eines angemeldeten Benutzers.

## Clips und Alben

Web, iPhone und Mac können Serverclips zu Alben zusammenfassen und per Link freigeben. Entfernst du einen Clip aus einem Album oder löschst du das Album, bleiben die Originale und ihre eigenen Links erhalten. Über **Freigabe beenden** wird der Albumlink ungültig. Die Suche kombiniert Titel, Spiel und Datum. Für Alben den Relay auf Version 1.3 aktualisieren und das bestehende Clip-Verzeichnis behalten.

## Zwischenablage und macOS-Extras

Unter **Einstellungen → System → Zwischenablage** aktivierst du den lokalen Verlauf. Das optionale Kürzel **⇧⌥⌘V** und das Menüleistensymbol öffnen die Suche. Kopiere alte Einträge zurück, füge sie mit Bedienungshilfen direkt in die vorherige App ein oder lösche sie einzeln beziehungsweise gesammelt. Text und Bilder bis 10 MB pro Eintrag laufen standardmäßig nach sieben Tagen ab. Die Ansicht zeigt den belegten Speicher.

Dort kannst du auch **Wach bleiben** für 15 bis 120 Minuten mit optional aktivem Bildschirm einschalten und Simplex-Screenshots als PNG in die Zwischenablage kopieren lassen.

## Simplex Deck

Öffne **Simplex Deck** über das Menüleistensymbol der Suite. Mit **Taste hinzufügen** stellst du bis zu 96 Tasten zusammen. Du kannst Apps und Webseiten öffnen, lokale Skripte und Apple-Kurzbefehle ausführen, Replay-Clips speichern oder mehrere Aktionen mit Wartezeiten zu einem Makro verbinden. Farbe, Symbol und Reihenfolge sind anpassbar.

- **Simplex SMP** ist als Status-Taste vorbereitet. Sie fragt die Anzahl der Spieler direkt beim Minecraft-Java-Server ab und aktualisiert sich im geöffneten Deck etwa alle 20 Sekunden. Für weitere Server gibst du deren Java-Host und TCP-Port an.
- **Prism Launcher** startet eine bestimmte Minecraft-Instanz über ihre Instanz-ID. Die ID ist der Ordnername unter **Rechtsklick auf die Instanz → Instanzordner**.
- **Makros vom Mac teilen**: Wähle **Nur am Mac**, **Jedes Mal fragen** oder **Automatisch bei erreichbarem iPad**. Das iPad zeigt den laufenden Schritt und das Ergebnis. Optional blendet es vorübergehend die Live-Vorschau des Mac-Bildschirms ein. Für das automatische Öffnen muss Simplex Remote auf dem entsperrten iPad im Vordergrund sein.
- Für **Apple Sidecar** hinterlegst du den Namen deines iPads unter **Einstellungen → Deck**. Automatisches Verbinden und Vollbild sind für das ausgewählte iPad voreingestellt. Das Deck öffnet sich auf dem erweiterten iPad-Bildschirm, wenn ein weiterer Monitor aktiv ist. Sobald nur das iPad übrig ist, schließt sich das Deck und der Mac-Schreibtisch bleibt sichtbar. **Verbinden & Deck öffnen** löst einen manuellen Versuch aus. Bei gespiegeltem Display wähle in macOS „Als separaten Bildschirm verwenden“. Für systemweites Vollbild auf dem iPad müssen Bildschirme in Mission Control eigene Spaces haben. Ist die Einstellung aus, wird das Deck auf dem iPad maximiert. Die Suite speichert die Position relativ zum angrenzenden Monitor. Für dein Setup verschiebst du das iPad in **Systemeinstellungen → Displays → Anordnen** unter den linken Monitor und kannst die Position unter **Deck → Einstellungen → Apple Sidecar** ausdrücklich sichern. Der automatische Verbindungsversuch nutzt die Sidecar-Schnittstelle von macOS und kann je nach Systemversion ausfallen. Das Mac-Deck lässt sich dann wie gewohnt manuell verschieben.
- Im Deck kannst du die Rastergröße auswählen und einzelne Kacheln auf klein, normal, breit oder groß stellen. Unter **Bearbeiten** kannst du die ganze Kachel auf ein freies Feld oder auf eine andere Kachel ziehen. Ein Klick auf den Griff und danach auf das Zielfeld verschiebt sie ebenfalls. Deine Positionen und Lücken bleiben gespeichert. **Raster aufräumen** ordnet die Kacheln wieder automatisch an.
- Unter **Hinzufügen → System-Widgets** gibt es einzelne Kacheln für CPU, GPU, Arbeitsspeicher und CPU-Temperatur. Grün, Gelb und Rot kennzeichnen die Höhe der Auslastung beziehungsweise Temperatur. Die GPU-Kachel zeigt einen Messwert, wenn macOS ihn für die Hardware bereitstellt. Ohne CPU-Temperatursensor zeigt die Temperaturkachel den Thermalstatus von macOS.
- **Musik-Player** zeigt Titel und Interpret aus Apple Music oder Spotify am Mac. Aktiviere die Titelanzeige unter **Deck → Einstellungen → Live-Widgets** und erlaube macOS-Automation für deinen Player. Für Zurück, Play/Pause und Weiter braucht das Deck Bedienungshilfen. Die Größe „Groß“ enthält zusätzlich die Lautstärkesteuerung.
- **Live-Übersicht** bündelt Wiedergabe, Mac-Netzwerk, Simplex-Mitteilungen, Sidecar-Status und Uhrzeit. Im Kacheleditor wählst du die Felder und die Größe, bis hin zu einer ganzen Rasterzeile. Für den WLAN-Namen kann macOS die Standortfreigabe anfordern. Der Glockenknopf öffnet die noch im macOS-Mitteilungszentrum vorhandenen Simplex-Mitteilungen. Über den kleinen Pfeil im Popover öffnest du die macOS-Mitteilungszentrale per Fn + N.
- Unter **Deck → Einstellungen → Hintergrund** kannst du Studio, Graphit, Papier und Blockwelt einzeln dezent animieren oder ein eigenes Video einfügen. Das Video läuft stumm als Schleife und wird beim Import auf maximal 1280 × 720 bei 24 Bildern pro Sekunde gebracht. Die Option „Bewegung reduzieren“ respektiert das Deck.
- Die Kacheloption **Tastenton** spielt einen importierten Sound. Unter **Hinzufügen → Mac-Sitzung** legst du Tasten zum Ausschalten, Neustarten oder Abmelden an. Sitzungsaktionen laufen am Mac nach Bestätigung, auch wenn du das Fenster über Sidecar bedienst.
- Für **Minecraft Java** wählst du den Makro-Schritt „Minecraft-Befehle ausführen“ und gibst einen Befehl pro Zeile ein. Ein fehlender Schrägstrich wird ergänzt. Öffne eine Welt oder einen Server und erlaube die Bedienungshilfen. Unter **Deck → Einstellungen → Minecraft-Befehle** kannst du die Chat-Taste (zum Beispiel `E`), die Senden-Taste und die Wartezeiten für alle Makros einstellen. Unter **Steuerung** kann jeder Makro-Schritt den Deck-Standard überschreiben. Das Deck meldet das Absenden. Minecraft verarbeitet die Befehle mit den Rechten des Spielers.
- Der **Vollbildknopf** wechselt das Deck in den Vollbildmodus. Unter **Deck → Einstellungen → Aussehen → Deck-Leiste** kannst du die Leiste im Vollbild automatisch ausblenden. Der kleine Knopf unten rechts und **⇧⌘D** holen sie zurück. Unter **Kachelabstände** wählst du zwischen engen, normalen und weiten Abständen.
- Bei **Skripten** kannst du eine lokale Skriptdatei mit optionalen Argumenten auswählen oder ein mehrzeiliges Shell-Skript direkt in der Taste schreiben. Beide lassen sich mit weiteren Makro-Schritten kombinieren.

### Themes, eigene Bilder und JavaScript-Widgets

Wähle im Deck oben über die Palette **Studio**, **Graphit**, **Papier** oder das Minecraft-inspirierte Theme **Blockwelt**. Unter **Bearbeiten → Icon und Bild** kannst du ein Systemsymbol angeben, ein eigenes Bild oder GIF wählen, einen Text- oder Emoji-Platzhalter setzen oder das Icon ausblenden. Importierte Bilder können als Icon oder als Hintergrund der Taste dienen. Icon-Größe, Titelanzeige und Akzentfarbe lassen sich pro Taste einstellen. Die Suite übernimmt eine Kopie in ihren Anwendungsdaten. **Einstellungen → Deck** enthält die Vorschau der Themes und den Schalter für GIF-Animationen.

Unter **Einstellungen → Deck → Theme bearbeiten** kannst du Hintergrund, Kacheln, Text, Bedienelemente und Ecken für jedes Theme getrennt anpassen. Bei **Blockwelt** kannst du auch die Pixel-Landschaft ausblenden.

**Hinzufügen → Bild / GIF** legt eine reine Bildkachel an. **Hinzufügen → Weblink** öffnet eine Adresse beim Antippen im Standardbrowser. Als Darstellung kannst du für den Link ebenfalls ein Bild oder GIF einsetzen.

Ein eigenes Widget legst du über **Hinzufügen → JavaScript-Widget** an. Die Vorschau im Editor führt deinen Entwurf aus und zeigt das Ergebnis oder einen Skriptfehler. Das Widget kann beim Antippen oder in festgelegten Intervallen aktualisieren. Die lokale JavaScript-Laufzeit stellt die folgenden Werte über `mac` bereit.

| Feld | Wert |
| --- | --- |
| `cpuPercent`, `memoryPercent` | CPU- und RAM-Auslastung in Prozent |
| `diskFreeGB` | Freier Speicher in GB |
| `replaySeconds`, `recording` | Replay-Puffer und Status der Bildschirmaufnahme |
| `time` | Unix-Zeit in Sekunden |
| `simplexSMP?.online`, `simplexSMP?.max` | Letzte Spielerzahl und Kapazität der vorhandenen Simplex-SMP-Statuskachel |

Ein Widget darf einen Text, eine Zahl oder ein Objekt mit `value`, `detail`, `progress` (0 bis 1), `icon` (SF-Symbolname) und `color` (Hex-RGB) zurückgeben.

```js
return {
  value: mac.cpuPercent + " %",
  detail: "CPU-Auslastung",
  progress: mac.cpuPercent / 100,
  color: "#6E975C"
};
```

Widgets haben ein Zeitlimit von drei Sekunden pro Lauf. Sie erhalten ausschließlich die Widget-Daten und die JavaScript-Standardbibliothek. Sollen beim Tippen Apps oder Shell-Skripte starten, erstelle dafür eine Makro-Taste. Bilder, Themes und JavaScript-Widgets sind Teil des Mac-Decks. Auf dem iPad zeigt **Sidecar** dieses Deck mit allen Anpassungen. Simplex Remote für iPhone bietet weiterhin den Remote-Zugang zum Mac.

## Suite-Werkzeuge

| | |
|---|---|
| 🧰 **Dashboard in der Menüleiste** | Werkzeug-Symbol, ein Klick zeigt CPU, Temperatur, RAM und freien Speicher als Anzeigen, die Clip-Steuerung, Schnellzugriffe und alle aktiven Apps mit Verbrauch. Einzelne Apps beenden oder **alle auf einmal** |
| 📊 **Taskmanager** | Sortierbare Tabelle (CPU, Speicher, Prozesse), Verlaufskurven, Hintergrundprozesse, Beenden und Sofort-Beenden |
| 🗑 **Aufräumen & Deinstallieren** | Programme **restlos** entfernen (Einstellungen, Caches, Container, Startobjekte; Apple-Apps sind geschützt), **große Dateien** finden, Caches, Logs, Xcode-Daten, Papierkorb und alte Installer sicher löschen |
| 🔎 **App-Starter** | **Windows-Taste antippen** öffnet ein Startmenü mit allen Apps und Suche |
| ⌨️ **Windows-Tastatur** | **Strg+C/V/X/A/Z/Y/S/F …** wirken wie ⌘, dazu Pos1/Ende und Strg+Pfeiltasten. Ausgenommen sind Terminals, VMs und Spiele |
| ❌ **Rotes X beendet** | Wird das letzte Fenster geschlossen, beendet sich die App ganz (mit Ausnahmen, z. B. Musik) |
| 🪟 **Dock-Vorschau** | Fenster-Miniaturen beim Darüberfahren im Dock, Klick holt das Fenster nach vorne |
| 🪄 **Fenster-Assistent** | Fenster an den Rand ziehen, um sie einzurasten. Wahlweise nur für Spiele oder für alle Programme |

Systemzugriff: **Bildschirmaufnahme** (Clips, Dock-Vorschau) und **Bedienungshilfen** (Tastatur, Fenster, rotes X, Dock).

## Clip-Funktionen

| | |
|---|---|
| 🎮 **Automatische Spielerkennung** | Minecraft Java (auch über Prism, Lunar, CurseForge …), Steam- und Epic-Spiele, Apps der Kategorie „Spiele“, bekannte Engines. Eigene Regeln: „Immer aufnehmen“ oder „Nie aufnehmen“ |
| 🪟 **Nur das Spielfenster** | Standard-Modus: Nur das Spielfenster wird aufgenommen, egal wo es liegt oder was darüber ist. Die Titelleiste wird weggeschnitten, Vollbild und Größenänderung laufen ohne Unterbrechung |
| ⌨️ **Globale Tastenkürzel** | **⌥⇧S** = Clip, **⌥⇧L** = langer Clip (z. B. 2 min), **⌥⇧X** = Screenshot, **⌥⇧P** = Pause. Frei belegbar und auch im Vollbild nutzbar |
| 🪄 **Fenster-Assistent** | Spielfenster an den oberen Rand ziehen: Es füllt den Bildschirm, Menüleiste und Dock bleiben sichtbar. Linker/rechter Rand ergibt eine Bildschirmhälfte, **⌥⇧F** passt ein bzw. stellt wieder her. Braucht die Bedienungshilfen-Berechtigung |
| 🎬 **Start-Animation** | Einblendung „Clipping aktiv“, sobald ein Spiel erkannt wurde |
| 🎯 **Ein-/Ausschließen** | Aktuelles Programm direkt im Menüleisten-Menü als Spiel markieren oder ausschließen. Auf der Spiele-Seite: Suche, Umschalter und „Programm hinzufügen“ |
| ✨ **Einblendung im Spiel** | Kleine Einblendung „Clip gespeichert“ über dem Spiel, die selbst nicht aufgenommen wird |
| 🎚 **Qualitäts-Voreinstellungen** | Sparsam · Ausgewogen · Maximal · Butterweich (120 FPS) |
| 📋 **Komfort** | Clip automatisch in die Zwischenablage (für Discord), im Finder zeigen, Puffer-Timer in der Menüleiste |
| ⚡️ **Effizient** | ScreenCaptureKit + Hardware-Encoder (HEVC/H.264). Der Puffer liegt im RAM, die SSD wird nicht dauerhaft beschrieben. Ohne laufendes Spiel wird nichts aufgenommen |
| 💾 **Speicherort frei wählbar** | z. B. die externe Festplatte, mit Speicheranzeige (Clips / andere Daten / frei). Optional automatisches Aufräumen alter Clips |
| 🔁 **Bleibt aktiv** | Autostart beim Anmelden. Egal ob ⌘Q, „Sofort beenden“ oder Absturz: launchd startet die App nach wenigen Sekunden neu. Nur „Simplex Suite beenden“ im eigenen Menü stoppt sie bis zur nächsten Anmeldung |
| ⏸ **Ruhemodus** | Pausieren für 15 Min., 1 Std., 3 Std. oder unbegrenzt |
| 🔊 **Audio** | Spiel- und Systemton, optional Mikrofon (ab macOS 15) |
| 🎞 **Clip-Galerie** | Vorschaubilder, Filter nach Spiel, Drag & Drop in Discord, Kopieren, Papierkorb |
| ⚙️ **Viele Einstellungen** | Clip-Länge (10 s bis 5 min), 30/60/120 FPS, Auflösung, Codec, Bitrate, Aufnahmebereich, Mauszeiger, Sounds, Mitteilungen |

## Installation

1. Lade die neueste Version herunter:
   - Unter [Downloads](downloads/README.md) oder unter **Actions → Build Simplex Suite, Remote & Server** im Artefakt `SimplexSuite-…` (enthält `.dmg` und `.zip`).
2. DMG öffnen und **Simplex Suite** in den Ordner **Programme** ziehen.
3. Die App ist nicht von Apple notarisiert. Beim ersten Start: **Rechtsklick → Öffnen**, oder im Terminal:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/Simplex Suite.app"
   ```
4. Der Einrichtungsassistent führt durch die Bildschirmaufnahme-Erlaubnis, den Speicherort und den Autostart.

> **Hinweis:** Weil die App nur ad-hoc signiert ist, fragt macOS nach einem **Update** (neuer Build) eventuell erneut nach der Bildschirmaufnahme-Erlaubnis. In diesem Fall den alten Eintrag unter *Systemeinstellungen › Datenschutz & Sicherheit › Bildschirm- & Systemaudioaufnahme* entfernen und neu erlauben.

## Selbst bauen

Benötigt einen Mac mit Xcode 16 oder neuer:

```bash
./scripts/build_app.sh      # → dist/Simplex Suite.app, .zip, .dmg
```

Jeder Push baut automatisch über GitHub Actions (`.github/workflows/build.yml`). Ein Tag wie `v1.0.0` erzeugt zusätzlich ein GitHub-Release:

```bash
git tag v1.0.0 && git push origin v1.0.0
```

## So funktioniert es

- **GameDetector**: prüft alle 3 Sekunden die Fensterliste (sehr günstig) und reagiert zusätzlich sofort auf App-Start und App-Wechsel.
- **ReplayEngine**: ScreenCaptureKit → VideoToolbox-Hardware-Encoder → Ringpuffer im RAM (1 Keyframe pro Sekunde).
- **ClipExporter**: Jede Spur wird parallel geschrieben. Video wird ohne Neukodierung in eine `.mp4` kopiert und ist damit sofort fertig. Audio wird zu AAC kodiert.
- **LaunchAgent** (`~/Library/LaunchAgents/com.simplex.recorder.agent.plist`): `RunAtLoad` für den Autostart, `KeepAlive = true` für den Neustart nach jedem Beenden. Protokoll: `~/Library/Logs/SimplexRecorder/agent.log`.

### Komplett entfernen

```bash
launchctl bootout gui/$(id -u)/com.simplex.recorder.agent
rm ~/Library/LaunchAgents/com.simplex.recorder.agent.plist
rm -rf "/Applications/Simplex Suite.app"
defaults delete com.simplex.recorder
```

Systemvoraussetzung: **macOS 14 Sonoma oder neuer** (Apple Silicon & Intel).

### Server-Clips und lokaler Speicher am Mac

**Clips → Auf dem Server** zeigt die Clip-Bibliothek des verbundenen Relays,
auch wenn ein Clip nie auf diesem Mac lag. Du kannst direkt abspielen, in Alben
sammeln, Links kopieren oder eine Datei herunterladen.

Unter **Clips → Festplattensymbol → Lokale Kopien aufräumen** werden nur
bestätigte Kopien in den Papierkorb verschoben: Die aktuelle Datei muss zum
Servereintrag passen und die Videodatei auf dem Relay abrufbar sein. Nicht
hochgeladene oder geänderte Dateien bleiben am Mac. Die Serverkopie bleibt
unangetastet. Speicherplatz wird nach dem Leeren des Papierkorbs frei.
**Neue Clips nur auf dem Server behalten** macht das nach erfolgreichen
Uploads automatisch. Bei Serverfehlern bleibt die lokale Kopie erhalten.
