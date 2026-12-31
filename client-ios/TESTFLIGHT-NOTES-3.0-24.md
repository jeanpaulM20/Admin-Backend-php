# TestFlight-Notizen — SIHLTRAINING 3.0 (24)

Zum Einfügen in App Store Connect → TestFlight → Build 24 → «Testdetails» → «Zu testende Inhalte». Danach «Sichern» klicken.

```
Build 24: grosser Umbau im Inneren, nichts Sichtbares neu. Bitte breit testen — fast jeder Bereich wurde angefasst.

Geändert (ohne sichtbare Wirkung)
• Ansichten greifen nicht mehr direkt auf Server-Dienste zu.
• Das Speichern eines Trainings läuft jetzt über eine einzige Stelle (vorher doppelt).
• Die Live-Aktualisierung im Trainingsplan nutzt dieselbe Verbindung wie der Chat.

Bitte testen (mit echtem Konto)
• Anmelden, abmelden, erneut anmelden.
• Training aufzeichnen und speichern — mit und ohne Foto.
• Training im Flugmodus speichern: Wird es nach Rückkehr des Netzes nachgereicht?
• Chat: Nachricht senden, eintreffende Nachricht erscheint von selbst.
• Trainingsplan offen lassen, während der Trainer ihn ändert: Aktualisiert er sich?
• Trainingsplan: Übungsbilder, «Gefällt mir», Kommentare.
• Touren: Liste, Detail, GPX teilen und importieren, Routenplaner, «Meine Routen», Assistent.
• Profil: Sensoren, Mitteilungen ein/aus, Polar, Rechnung mit QR-Code.
• Kalender: Termin buchen, absagen, exportieren.
• Guthaben: Paket kaufen.

Aus Build 23
• Auswertung: Fortschritt grün, Rückschritt rot wie bisher?
• Routenplaner: Punkt im See — erscheint «… ist nicht erreichbar»?
```

## Stand

- 33 von 33 Tests bestanden (16 bisherige, 8 Architektur-Tests, 9 Tests für das Speichern), keine Warnungen.
- Im Simulator im Demo-Modus geprüft: Aufzeichnung starten, beenden, speichern; Tourenliste, Tourdetail, Routenplaner, Route speichern, «Meine Routen»; Auswertung; Profil und Sensoren.
- Nicht geprüft: alles mit echtem Konto (Anmeldung, Chat, Trainingspläne samt Live-Aktualisierung, Rechnungen, Mitteilungen, echter Upload).
- Offen: Einige Datentypen stehen noch in Dienst-Dateien; vier kleine Modellklassen liegen noch bei den Ansichten.
