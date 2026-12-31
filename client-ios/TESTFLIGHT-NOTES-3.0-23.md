# TestFlight-Notizen — SIHLTRAINING 3.0 (23)

Zum Einfügen in App Store Connect → TestFlight → Build 23 → «Testdetails» → «Zu testende Inhalte». Danach «Sichern» klicken.

```
Build 23: Aufräumarbeiten im Code, nichts Sichtbares neu.

Geändert (ohne sichtbare Wirkung)
• Interner Aufbau bereinigt; ein neuer Test wacht über die Trennung der Schichten.

Bitte testen
• Kalender: einen Termin öffnen und in den Kalender exportieren.
• Trainingspläne: Werden die Übungsbilder geladen?
• Auswertung: Fortschritt grün, Rückschritt rot wie bisher?
• Routenplaner: einen Punkt in den See setzen — erscheint «… ist nicht erreichbar»?

Aus Build 22
• Anmeldung: Logo-Abstand auf dem iPhone Duo.
• Aufzeichnung: «Pause» so breit und hoch wie «Beenden».
• Touren: «Rundtour» gleich hoch wie die Nachbarknöpfe.
```

## Stand

- 23 von 23 Tests bestanden (16 bisherige, 7 Architektur-Tests), keine Warnungen.
- In der laufenden App nicht durchgeklickt: Termin-Export, Übungsbilder, Farben der Auswertung, Meldung «Punkt nicht erreichbar».
- Offen: Ansichten rufen Dienste noch direkt auf (rund 45 Stellen); Dienste sind fest verdrahtete Einzelinstanzen.
