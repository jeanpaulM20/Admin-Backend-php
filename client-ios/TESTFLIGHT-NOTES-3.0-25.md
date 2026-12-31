# TestFlight-Notizen — SIHLTRAINING 3.0 (25)

Zum Einfügen in App Store Connect → TestFlight → Build 25 → «Testdetails» → «Zu testende Inhalte». Danach «Sichern» klicken.

```
Build 25: Aufräumarbeiten im Code, nichts Sichtbares neu. Ersetzt Build 24 — bitte diesen testen.

Geändert (ohne sichtbare Wirkung)
• Code nur umsortiert: Datentypen und Zustandsklassen liegen jetzt an ihrem Platz.

Bitte testen (mit echtem Konto, wie für Build 24)
• Anmelden, abmelden, erneut anmelden.
• Training aufzeichnen und speichern — mit und ohne Foto.
• Training im Flugmodus speichern: Wird es nach Rückkehr des Netzes nachgereicht?
• Chat: Nachricht senden, eintreffende Nachricht erscheint von selbst.
• Trainingsplan offen lassen, während der Trainer ihn ändert: Aktualisiert er sich?
• Trainingsplan: Übungsbilder, «Gefällt mir», Kommentare.
• Touren: Liste, Detail, GPX teilen und importieren, Routenplaner, Ortssuche, «Meine Routen», Assistent.
• Profil: Sensoren, Mitteilungen ein/aus, Polar, Rechnung mit QR-Code.
• Kalender: Termin buchen, absagen, exportieren.
• Guthaben: Paket kaufen.
```

## Stand

- 35 von 35 Tests bestanden (16 bisherige, 10 Architektur-Tests, 9 Tests für das Speichern), keine Warnungen.
- Im Simulator im Demo-Modus geprüft: Routenplaner mit Berechnung, Ortung, Ortssuche.
- Nicht geprüft: Sensoren-Seite nach dem Verschieben, Trainingsplan-Detail, alles mit echtem Konto.
- Bewusst belassen: Ortssuche und Einmal-Ortung nutzen Apples Dienste direkt, ohne eigene Schnittstelle.
