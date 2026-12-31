# TestFlight-Notizen — SIHLTRAINING 3.0 (26)

Zum Einfügen in App Store Connect → TestFlight → Build 26 → «Testdetails» → «Zu testende Inhalte». Danach «Sichern» klicken.

```
Build 26: Aufräumarbeiten im Code, nichts Sichtbares neu. Ersetzt Build 24 und 25 — bitte diesen testen.

Geändert (ohne sichtbare Wirkung)
• Ortssuche und «Wo bin ich?» auf der Touren-Karte intern neu angebunden.

Bitte besonders testen
• Touren: Ort tippen, Vorschlag wählen — springt die Karte hin?
• Touren: Ort tippen und «Suchen» drücken, ohne Vorschlag zu wählen.
• Touren: Standort-Knopf — springt die Karte zum eigenen Standort?
• Standort in den Einstellungen verbieten, dann Standort-Knopf: Erscheint der Hinweis?

Bitte testen (mit echtem Konto, wie für Build 24)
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
```

## Stand

- 47 von 47 Tests bestanden (16 bisherige, 10 Architektur-Tests, 9 Tests für das Speichern, 12 für Ortssuche und Ortung), keine Warnungen.
- Im Simulator im Demo-Modus geprüft: Ortung mit frischer Berechtigung, Ortssuche mit gewähltem Vorschlag.
- Nicht geprüft: Freitext-Suche über «Suchen», abgelehnte Berechtigung in der laufenden App, echtes Gerät, alles mit echtem Konto.
