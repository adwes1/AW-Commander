# AW-Commander

Version **0.0.1a** ist eine erste Alpha eines nativen Dateimanagers mit zwei Dateibereichen für Apple Silicon ab macOS 14.

## Bauen und starten

Mit Xcode und der Swift-Toolchain im Projektverzeichnis ausführen.

```sh
swift test
./scripts/build-app.sh
open dist/AW-Commander.app
```

Das Skript erzeugt eine lokal signierte arm64-App. Sie ist nicht notarisiert.

## Bedienung

| Taste | Funktion |
| --- | --- |
| Tab | Zwischen den Dateibereichen wechseln |
| ↑ ↓ | Auswahl bewegen |
| ← → | Zum übergeordneten Ordner wechseln oder Ordner öffnen |
| Enter | Ausgewählten Eintrag öffnen |
| Einfügen oder Umschalt + Leertaste | Markierung umschalten und weitergehen |
| Leertaste oder F3 | Quick Look öffnen oder schließen |
| Ctrl + Q | Seitenvorschau mit EXIF-Daten umschalten |
| F1 | Hilfe zu den Funktionstasten |
| F5 | Auswahl zum Kopieren in den gegenüberliegenden Ordner einreihen |

Kopieraufträge laufen nacheinander. Ein Klick auf einen Auftrag zeigt den Verlauf der Übertragungsrate. Die Kopierengine versucht zunächst einen Dateisystemklon und verwendet andernfalls gepufferte Lese- und Schreibzugriffe. Vorhandene Ziele werden nicht überschrieben. Die Warteschlange bleibt nur während der laufenden Sitzung erhalten.

Das Netzwerksymbol öffnet den SMB-Browser. Server können auch per Hostname oder IP-Adresse eingegeben werden. Das Auswurfsymbol neben dem Auge trennt die aktuell geöffnete Netzwerkfreigabe nach Bestätigung.
