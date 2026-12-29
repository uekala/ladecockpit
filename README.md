# Ladecockpit

**Ladekosten und Rechnungen für Tesla Model S, 3, X und Y: deine echten Laderechnungen in einer selbst gehosteten Web-App – Home Assistant ist optional.**

![Ladecockpit mit Demo-Daten, während das Auto lädt: am Desktop im dynamischen Design mit Bild des Autos, leuchtendem Akku-Ring, Leistung, Uhrzeit und Countdown bis zum Ladelimit, nächstem Ladestopp und letzter Rechnung; auf einem Handy das Preis-Radar des dynamischen Designs mit dem aktuellen Zeitfenster; auf einem zweiten Handy das klassische Design hell](docs/screenshot-de.png)

Ladecockpit holt deine echten Laderechnungen direkt über die Tesla Fleet API (abgerechnete kWh, Preis pro kWh, Blockiergebühr, Standort und PDF) und speichert sie lokal. Du kannst die Web-App allein nutzen oder optional Home Assistant für Live-Fahrzeugdaten, Sensoren und Automationen anbinden.

## Funktionen

- **Echte Rechnungen, automatisch.** Ladecockpit erkennt das Ladeende, holt die Rechnung innerhalb weniger Minuten und meldet sie genau einmal an Home Assistant. Ein Blueprint bucht sie in deine eigenen Helfer.
- **Preis-Radar.** Zeigt aus deinen eigenen Rechnungen, zu welcher Uhrzeit und an welchem Supercharger du am günstigsten lädst.
- **MultiPass.** Fremde Ladesäulen, die über Tesla MultiPass bezahlt werden, erkennt Ladecockpit in den Tesla-Rechnungen und weist sie getrennt aus, mit eigenem Ø-Preis. Eine Liste zeigt jede Drittanbieter-Station, an der MultiPass bei dir schon funktioniert hat – Anbieter, Ladungen, Ø-Preis, letzte Nutzung und Kartenlink –, damit du weißt, wo die Tesla-App angenommen wird.
- **Nächster Ladestopp.** Sagt anhand deines Verbrauchs voraus, wann der Akku die Untergrenze erreicht (Standard: 10 %), und wann und wo du vorher am günstigsten lädst: die beste Kombination aus Supercharger und Uhrzeit aus deinen eigenen Rechnungen.
- **Monatsübersicht.** Kosten, kWh, Ø-Preis, Kosten pro 100 km/mi und was das Laden in der Nebenzeit gegenüber dem Tagespreis deiner Ladeorte gespart hat (aus deinen eigenen Rechnungen) – oder ein Vergleich mit einem eigenen Referenzpreis oder den Spritkosten eines zweiten Autos.
- **Vorjahresvergleich.** Dieser Monat und dieses Jahr bis heute gegen dieselben Tage im Vorjahr: Kosten, kWh, Ladungen, Preis pro kWh und, mit Kilometerstand, Strecke sowie kWh und Kosten pro 100 km.
- **Gesamtwerte mit Strecke.** Alle Ladungen seit der ersten Rechnung, dazu die gefahrene Strecke in dieser Zeit und was 100 km im Schnitt gekostet haben.
- **Neuer Preis an einem Standort.** Ändert ein Supercharger seinen Preis, sagt Ladecockpit es („seit 20.11. kostet eine kWh 0,40 € statt 0,37 €“). Die Standort-Tabelle zeigt den aktuellen Preis neben dem Durchschnitt.
- **Ersparnis ggü. Verbrenner.** Was dieselbe Strecke mit Benzin oder Diesel gekostet hätte (feste Werte oder live aus Home Assistant, z. B. ein Spritpreis-Sensor), pro Monat und aufs Jahr hochgerechnet.
- **Monatsbericht.** Am Monatsersten eine Zusammenfassung des Vormonats als Event und Benachrichtigung in Home Assistant.
- **Tesla-Gutschriften richtig verbucht.** Ladungen, die teilweise mit Tesla-Gutschriften bezahlt wurden (z. B. Gratis-Supercharging zum Neuwagen), zeigen Gezahltes, Listenpreis und Gutschrift. Preisvergleiche nutzen den Listenpreis, eine Gutschrift lässt also keinen Supercharger billig aussehen.
- **Laden zu Hause.** Mit dem Energiezähler deiner Wallbox und deinem Strompreis (auch dynamische Tarife) fließt das Laden zu Hause in Kosten pro 100 km/mi und Ersparnis ein.
- **Akku-Gesundheit.** Reichweite bei 100 % im Zeitverlauf, aus den Messwerten, die Ladecockpit ohnehin speichert, dazu der Supercharger-Anteil.
- **Verbrauch nach Außentemperatur und Jahreszeit.** Wie viel mehr Akku das Auto bei Kälte braucht, dazu Strecke, kWh und Kosten pro 100 km für Winter- und Sommerzeit und für die vier Jahreszeiten.
- **So fährst du.** Strecke pro Tag, Fahrten pro Woche, typische und längste Fahrt, Strecke nach Wochentag und Tageszeit, alles aus dem Kilometerstand.
- **Rekorde.** Günstigste, teuerste, schnellste und größte Ladung, längste Tagesstrecke, sparsamster Monat; eine neue Bestmarke gibt einen Tipp.
- **Monats-PDF.** Deckblatt mit allen Ladungen (netto, MwSt., brutto, Gutschriften) plus alle Rechnungen eines Monats in einer PDF – für Steuer oder Arbeitgeber.
- **Jahresübersicht.** Eine Seite je Jahr mit einer Zeile pro Monat: Ladungen, kWh, netto, MwSt., brutto und Gutschriften – für die Steuererklärung oder die Abrechnung mit dem Arbeitgeber. Mit Kilometerstand auch die gefahrene Strecke und was 100 km gekostet haben.
- **Fahrtenbuch.** Jede Fahrt eines Jahres oder Monats aus dem Kilometerstand als CSV – Datum, Abfahrt, Ankunft, Kilometerstände, Strecke und Spalten für Ziel und Zweck. Eine Hilfe für den Arbeitgeber, kein vom Finanzamt anerkanntes elektronisches Fahrtenbuch.
- **Datensicherung.** Ladehistorie, Messwerte und Rechnungen in einer Datei herunterladen und auf einem anderen Gerät wieder einspielen. Die Tesla-Anmeldung ist bewusst nicht enthalten.
- **Geführte Einrichtung.** Fehlt der Tesla-Zugang, führt die Web-App in fünf Schritten durch die Tesla-Developer-App, mit der Weiterleitungs-Adresse zum Kopieren.
- **Ladeleistung und Verbrauch.** Ø kW pro Ladung und pro Supercharger, kWh pro 100 km/mi inklusive Ladeverlusten.
- **Ladekurve.** Zu jeder Ladung die Leistung über die Minuten und der Akkustand – in der Web-App unter *Letzte Ladung*, in der Handy-App in den Details. Die Werte speichert Ladecockpit beim Laden aus `HA_ENT_CHARGE_POWER`; für ältere Ladungen nimmt es den Verlauf von Home Assistant.
- **Langsame Ladungen erkannt.** Hat eine Ladung deutlich weniger Leistung bekommen als sonst an diesem Supercharger, wird sie markiert, mit dem üblichen Wert und den häufigen Gründen (kalter Akku, geteilte oder gedrosselte Säule).
- **Abgleich.** Vergleicht deine Summen in Home Assistant mit den Rechnungen.
- **Export.** Alle Ladungen als CSV, alle Rechnungen eines Monats als ein ZIP.
- **Problem-Meldung.** Benachrichtigung in Home Assistant, wenn die Tesla-Anmeldung abläuft oder der Abgleich wiederholt fehlschlägt.
- **Sensoren fürs Dashboard.** Nächster Ladestopp, Akku, Monatskosten, letzte Ladung und Preistipp als Entitäten in Home Assistant, dazu eine fertige Dashboard-Sektion.
- **Live beim Laden.** Während das Auto lädt, zeigt die Web-App die Leistung in kW, wann das Ladelimit erreicht ist und einen Countdown dorthin, und folgt dem Akku alle 10 Sekunden – in der Web-App und in der Handy-App. Sonst aktualisieren beide alle 30 Sekunden.
- **Tipps und Einrichtungsprüfung.** Was auffällt (Preisänderung, langsame Ladung, Standverlust, Reifendruck …) steht oben als Tipp; Tipps lassen sich mit × ausblenden. Die Einrichtungsprüfung sagt, welche Entität fehlt, und unterscheidet ein schlafendes Auto ohne Empfang von einem Einrichtungsfehler.
- **Sprungleiste.** Auf der langen Seite springt eine Leiste oben zu Auto, Monat, Tipps, Preisen, Standorten, Kosten, Akku, Fahren, Ladungen und System. Seltene Bereiche (Akku-Gesundheit, Jahreszeiten, Rekorde, Fahrten, Vorjahr, Abgleich) sind zugeklappt, bis du sie öffnest; der Browser merkt sich die Wahl.
- **Bereiche ein- und ausblenden.** Zu viel auf einmal? *Kosten & Rechnungen*, *Auto & Automatik* (Ladefenster, Reise, Wächter, Standverlust, Abstecken, Vorheizen, Mehrverbrauch, Reicht es bis morgen, Kalender) und *Statistiken* lassen sich in der Web-App (unten *Bereiche wählen*) und in der Handy-App (Symbol oben) ausblenden; sie verschwinden dann ganz, auch ihre Tipps. Die Wahl gilt für alle Geräte. Automatiken und Benachrichtigungen laufen weiter.
- **Zwei Designs.** *Klassisch*, ruhig und nah an der App des Autos, oder *Dynamisch*, ein Cockpit bei Nacht: der Akku als leuchtender Ring, durch den beim Laden Energie fließt, Licht, das dem Akku und der Tageszeit folgt, Zahlen, die hochzählen, und ein Preis-Radar, das das aktuelle Zeitfenster markiert.
- **Dein Auto, wie es aussieht.** Ein Bild deines Teslas aus Teslas eigenem Konfigurator, für jedes Model S, 3, X, Y und den Cybertruck: Generation, Ausstattung, Farbe, Felgen und Ansicht in der Web-App wählen (das Modell wird aus der FIN erkannt). Das Bild geht als `sensor.ladecockpit_car` auch an Home Assistant.
- **Standverlust-Alarm.** Verliert das Auto beim Parken auffällig viel Akku (Standard: ab 3 % am Tag) oder wacht es ständig auf, gibt es einen Tipp, eine Benachrichtigung in Home Assistant und das Event `ladecockpit_standby_alert` mit dem Hauptverursacher. Einstellbar mit `STANDBY_ALERT_PCT`, 0 schaltet ab.
- **Wofür der Akku im Stand Strom braucht.** Der Verlust beim Parken aufgeteilt auf Wächter-Modus, Klima, Kabinenschutz, Akkuheizung, Schlaf und „wach ohne erkennbaren Grund“ (meist Apps, die das Auto wecken) – geschätzt aus den Zuständen in Home Assistant, siehe [Standverlust](#standverlust).
- **Laden am Navigationsziel.** Liegt am Navi-Ziel ein Supercharger, an dem du schon warst, nennt ein Tipp seinen Preis und die günstigste Tageszeit, und wenn du kurz vor der günstigen Zeit am Abend ankommst, ab wann es dort zuletzt günstiger war; kommt das Auto unter der Untergrenze an, warnt er.
- **Ladelimit, Navigation, Vorkonditionierung und Reifendruck aus dem Auto.** Ladelimit live statt fester Einstellung, Ladestrom und Phasen beim Laden, „Ankunft mit x %“ bei aktivem Navigationsziel, ein Hinweis, wenn das Auto vorkonditioniert, und ein Tipp, wenn der Reifendruck zu niedrig ist – siehe [Weitere Werte](#weitere-werte-aus-der-tesla-integration).
- **Rechtzeitig abstecken.** Aus deinen eigenen Schnellladungen ein Ladeprofil: wie lange 10 % in jedem Bereich des Akkus dauern und ab wie viel Prozent es deutlich langsamer wird. Beim Schnellladen sagt Ladecockpit, wann dieser Punkt erreicht ist – mit Navigationsziel auch, ab wann der Akku bis dorthin reicht –, und meldet sich einmal je Ladung über Home Assistant (Event `ladecockpit_notice`, Blueprint *notices on your phone*). Dazu ein Rückblick, wie viele Minuten du im Schnitt über diesem Punkt geladen hast. Abschalten mit `UNPLUG_NOTIFY=0`.
- **Hat sich das Vorheizen gelohnt?** Schnellladungen bei Kälte mit und ohne vorgeheizten Akku im Vergleich: wie viel schneller der Akku bis 50 % stieg, wie viele Minuten eine typische Ladung dadurch kürzer war und was das Heizen gekostet hat. Braucht die Entität *Batterieheizung* der Tesla-Integration.
- **Mehrverbrauch ohne Grund.** Ladecockpit rechnet die Außentemperatur aus deinem Verbrauch heraus und meldet, wenn das Auto in den letzten drei Wochen trotzdem deutlich mehr braucht als an deinen eigenen Tagen mit gleicher Temperatur – meist Reifendruck, Winterreifen, Dachträger, Autobahn oder Heizen.
- **Akku niedrig.** Fällt der Akku unter die Untergrenze des Ladefensters plus 5 Prozentpunkte (im Winter gilt die Winter-Untergrenze) und lädt das Auto nicht, meldet Ladecockpit das einmal je Entladung, mit Reichweite und den Superchargern in der Nähe, an denen gerade etwas frei ist, sonst dem günstigsten Ladetermin (`LOW_NOTIFY`, `LOW_MARGIN`).
- **Reicht es bis morgen?** Abends rechnet Ladecockpit mit deiner üblichen Strecke am nächsten Wochentag (bundesweite Feiertage zählen wie ein Sonntag), der Temperaturvorhersage aus Home Assistant und deinem Verbrauch bei dieser Temperatur. Fiele der Akku unter die Untergrenze, gibt es einen Tipp und um 20 Uhr eine Benachrichtigung mit dem günstigsten Ladestopp (`TOMORROW_NOTIFY`, `TOMORROW_HOUR`, `HA_ENT_WEATHER`).
- **Ladeplan aus dem Kalender.** Für Termine mit Ort in deinen Kalendern von Home Assistant rechnet Ladecockpit die Strecke ab *Home* (OpenStreetMap: Nominatim und OSRM, gesendet wird nur der Ort), den Akkubedarf bei der aktuellen Temperatur und den Akkustand vorher. Reicht es nicht, gibt es einen Tipp („lade vorher auf mindestens 74 %“ oder „plane einen Ladestopp ein“) und etwa anderthalb Tage vorher eine Benachrichtigung (`HA_ENT_CALENDAR`, `CALENDAR_DAYS`, `CALENDAR_NOTIFY`).
- **Dein Tesla-Jahr.** Rückblick auf das Kalenderjahr: Kilometer, Ladungen, Kosten, Ersparnis gegenüber dem Verbrenner, Lieblings-Lader und Bestwerte; am 31. Dezember als Benachrichtigung (`YEAR_NOTIFY`).
- **Monatsbudget.** Lege in der App fest, wie viel Laden im Monat kosten darf; Ladecockpit zeigt den Stand, rechnet den Monat hoch und warnt, wenn er über das Budget zu laufen droht (`BUDGET_MONTH`, `BUDGET_NOTIFY`).
- **Freie Plätze an Superchargern in der Nähe.** Unterwegs mit Navigationsziel oder wenig Akku fragt Ladecockpit bei Tesla, wie viele Plätze an den Superchargern rund ums Auto gerade frei sind, und zeigt sie im Cockpit und beim Ladestopp-Tipp. Tesla liefert das nur für die Säulen in der Nähe des Autos, nicht am Ziel. Braucht zusätzlich die Fahrzeugdaten: einmal neu bei Tesla anmelden (`NEARBY_SITES`).
- **Reise-Knopf.** Ein Tipp stellt das Ladelimit im Auto über Home Assistant auf 100 %; nach der Abfahrt mit vollem Akku stellt Ladecockpit es von selbst zurück – siehe [Reise-Knopf](#reise-knopf).
- **Funktioniert auch offline.** Speichert einen eigenen Verlauf von Akkustand und Kilometerstand, z. B. für ein Auto in der Tiefgarage ohne Empfang.
- **Sparsam bei der Tesla-API.** Live-Daten kommen aus Home Assistant. Tesla wird nur nach der Ladehistorie gefragt, etwa 150–200 Abfragen im Monat (≈ 0,40 $) – das liegt meist deutlich unter dem monatlichen Guthaben, das Tesla privaten Entwicklerkonten derzeit gibt.
- **Fast nur lesend.** Direkt an Tesla schickt Ladecockpit keine Befehle. Einzige Ausnahme ist das Ladelimit, und nur auf deinen Wunsch über die Tesla-Integration von Home Assistant (Ladefenster, Reise-Knopf).
- **Läuft eigenständig mit Docker** auf NAS, Mini-PC oder Homeserver. Home Assistant ist optional und ergänzt Live-Fahrzeugdaten, Sensoren und Automationen.
- **Kostenlos und Open Source.** Kein Kaufpreis, kein Abo, keine Werbung, kein Pflichtkonto und keine Ladecockpit-Cloud.
- Deutsch und Englisch, Demo-Modus ohne Zugangsdaten, als App auf den Handy-Startbildschirm legbar.

## So funktioniert es

**Eigenständig:** Ladecockpit verbindet sich direkt mit der Tesla Fleet API, importiert Ladehistorie und Rechnungen und speichert Ladungen, PDFs und Tokens im lokalen Datenverzeichnis. Web-App, Monats-PDF und CSV-Export funktionieren ohne Home Assistant.

**Optionale Home-Assistant-Anbindung:** Wenn eingerichtet, kann Ladecockpit zusätzlich Fahrzeug-Entitäten lesen, Sensoren veröffentlichen und Rechnungs-Events für Automationen senden. Live-Akku-/Ladedaten und HA-basierte Vergleiche benötigen passende Entitäten.

1. Die Tesla-Ladehistorie wird nach Zeitplan abgeglichen (Standard: alle 6 Stunden).
2. Nach einer Ladung kann die optionale Erkennung des Ladestatus in Home Assistant häufigere Rechnungsprüfungen auslösen.
3. Neue Rechnungen können bei eingerichteter HA-Verbindung einmalig als Event `ladecockpit_invoice` gesendet werden.
4. Beim ersten Abgleich werden vorhandene Ladungen importiert, aber nicht an Home Assistant gesendet, damit bestehende Summen nicht doppelt gezählt werden.

## Voraussetzungen

- Home Assistant OS oder Supervised (für die App), **oder** Docker auf einem Gerät, das rund um die Uhr läuft
- Ein Tesla-Konto und eine **Tesla Developer App** mit Fleet-API-Zugang
- Optional: Home Assistant mit einer Integration, die die Entitäten deines Autos bereitstellt (Tesla Fleet, Teslemetry, Tessie, …). Für Ladehistorie, Rechnungen, Web-App und Exporte ist Home Assistant nicht erforderlich.

## Als Home-Assistant-App installieren

Diese Variante ist sinnvoll, wenn du Ladecockpit in der Home-Assistant-Seitenleiste und Rechnungs-Events/Sensoren nutzen möchtest. Für eine eigenständige private Installation nutze Docker weiter unten.

[![Ladecockpit-Repository zu Home Assistant hinzufügen](https://my.home-assistant.io/badges/supervisor_add_addon_repository.svg)](https://my.home-assistant.io/redirect/supervisor_add_addon_repository/?repository_url=https%3A%2F%2Fgithub.com%2Fuekala%2Fladecockpit)

1. Auf den Button klicken oder `https://github.com/uekala/ladecockpit` unter Einstellungen → Apps → App Store → ⋮ → Repositories hinzufügen.
2. **Ladecockpit** installieren. Im Reiter **Konfiguration** Tesla Client ID/Secret und die Entitäten deines Autos eintragen, dann starten.
3. **Ladecockpit** in der Seitenleiste öffnen und den drei Anmelde-Schritten dort folgen.
4. Rechnungen mit dem Blueprint buchen (siehe [Schritt 5](#5-rechnungen-in-home-assistant-buchen)).

Immer nur ein Ladecockpit gleichzeitig betreiben. Zwei Instanzen würden jede Rechnung doppelt melden. Details stehen in der [App-Dokumentation](ladecockpit-app/DOCS.md).

## Handy-App (Vorschau)

Eine eigene App für Android und iOS zeigt dasselbe Dashboard wie die Web-App in vier Tabs (*Cockpit*, *Ladevorgänge*, *Auswertung*, *Statistiken*, auch per Wischen) und spricht nur mit deinem eigenen Ladecockpit – über Tailscale oder dein Heimnetz, ohne Cloud dazwischen. Sie ist eine Vorschau. Für Android hängt ab 0.12.7 an jedem [Release](https://github.com/uekala/ladecockpit/releases) eine signierte APK (`ladecockpit-<version>.apk`), die sich als Update über die vorige installieren lässt. Ab 0.12.8 fragt die Android-App beim Start einmal bei GitHub, ob es ein neueres Release gibt, und bietet den Download an – Ladedaten werden dabei nicht übertragen, und die Prüfung lässt sich in den Verbindungseinstellungen abschalten. Für iOS wird sie selbst gebaut. Unverschlüsseltes HTTP nimmt sie nur für private und Tailscale-Adressen an, alles andere braucht HTTPS. Vorher ein Passwort setzen (`APP_PASSWORD` bei Docker, *Mobiles App-Passwort* in der Home-Assistant-App). Einrichtung und Build stehen in [mobile/README.md](mobile/README.md) (englisch).

**Ohne Server: Modus „Nur Handy“ (Vorschau, ab 0.44.0).** Die App kann sich auch selbst bei Tesla anmelden (eigene Tesla-Developer-App, Weiterleitungs-Adresse `http://localhost:8077/auth/callback`), die Ladehistorie samt Rechnungen holen und das Cockpit auf dem Handy berechnen: Monat, Monatsverlauf, Preis-Radar, Standorte, MultiPass, Gutschriften, Gesamtwerte, Ladungen, Rechnungs-PDFs und CSV. Ohne Server und Home Assistant fehlen Akku, Kilometerstand und alles, was einen Verlauf braucht. Einschalten unter Verbindungseinstellungen → *Nur Handy, ohne Server (Vorschau)*.

**Zwei Adressen, zu Hause und unterwegs.** In den Verbindungseinstellungen stehen *Externe Adresse (unterwegs)*, etwa die Tailscale-Adresse `https://ladecockpit.<tailnet>.ts.net`, und optional *Interne Adresse (Heimnetz)*, etwa `http://192.168.1.10:8077` oder `http://ladecockpit.fritz.box:8077`. Im WLAN versucht die App zuerst die interne, über mobile Daten zuerst die externe Adresse. Antwortet die erste nicht innerhalb von 6 Sekunden, nimmt sie die andere und bleibt dabei. Ein falsches Passwort löst keinen Wechsel aus. Erreicht die App den Server gar nicht, sagt sie, was wahrscheinlich fehlt: unterwegs mit einer Heimnetz-Adresse oder Tailscale auf dem Handy aus.

**Widget (Android).** Akku, Ladezustand, Kosten des Monats und bis wann du laden solltest, auf dem Startbildschirm; lange auf den Startbildschirm drücken → *Widgets* → *Ladecockpit*. Es zeigt den Stand, den die App zuletzt geladen hat.

**Benachrichtigungen (Android, ab 0.60.0).** Mit dem Schalter *Benachrichtigungen* in den Einstellungen meldet sich die App selbst: neue Rechnungen, Hinweise, Monats- und Jahresbericht und Verbindungsprobleme, ohne Home Assistant und ohne fremden Dienst. Sie fragt dafür etwa alle 15 Minuten deinen Server (beim Laden etwa alle 3), auch wenn sie geschlossen ist; ruht das Handy lange, verschiebt Android das. Unterwegs muss der Server erreichbar sein, sonst kommen die Meldungen nach. Solange ein Handy selbst meldet, legt Ladecockpit dieselben Meldungen nicht mehr in Home Assistant an. Schickst du die Events per Blueprint aufs Handy, schalte diese Automationen aus, sonst kommt es doppelt.

Die App lädt das Cockpit im selben Takt wie die Web-App neu (beim Laden alle 10 Sekunden, sonst alle 30) und pausiert im Hintergrund. Die App folgt der Sprache deines Ladecockpits (`APP_LANG`, Deutsch oder Englisch). Ist der Server nicht erreichbar, etwa weil Tailscale aus ist, zeigt sie den letzten Stand, den das Handy gespeichert hat, mit Datum und Uhrzeit. Die Ladevorgänge lassen sich nach Ort oder Betreiber durchsuchen. Eine optionale Sperre in den Verbindungseinstellungen fragt nach Fingerabdruck, Gesicht oder der Geräte-PIN, bevor die App etwas zeigt.

Auf dem Handy funktioniert auch die Web-App selbst gut: im Browser öffnen und zum Startbildschirm hinzufügen.

## Schnellstart mit Docker (Demo)

```bash
git clone https://github.com/uekala/ladecockpit.git
cd ladecockpit
cp .env.example .env      # für die deutsche Oberfläche: APP_LANG=de
docker compose up -d --build
```

`http://localhost:8077` öffnen. Ohne Zugangsdaten läuft die App mit Beispieldaten.

## Einrichtung

### 1. Tesla Developer App

Nutzt du schon die Tesla-Fleet-Integration in Home Assistant (oder ein anderes Fleet-API-Tool) mit eigener Developer App, kannst du sie weiterverwenden:

1. Auf [developer.tesla.com](https://developer.tesla.com) deine App öffnen.
2. `http://localhost:8077/auth/callback` unter **Zulässige Weiterleitungs-URI(s)** hinzufügen.
3. Prüfen, dass der Scope **Vehicle Charging Management** (Ladeverwaltung) aktiviert ist. Tesla bündelt darin Ladehistorie und Lade-Befehle. Ladecockpit liest nur. Für die freien Plätze an Superchargern in der Nähe zusätzlich **Vehicle Information** (Fahrzeugdaten) aktivieren; ohne bleibt nur diese Anzeige leer.
4. Client ID und Secret notieren.

Fängst du ganz neu an? Die Fleet API antwortet nur Apps, deren Domain mit einem Public Key registriert ist. Die [Doku der Tesla-Fleet-Integration von Home Assistant](https://www.home-assistant.io/integrations/tesla_fleet/) erklärt, wie man die App anlegt und den Schlüssel registriert. Teslas eigene Schritte stehen in der [Fleet-API-Doku](https://developer.tesla.com/docs/fleet-api).

**Experimentell: Open-Source-App ohne Secret.** Tesla bietet für quelloffene Projekte [Open-Source-Apps](https://developer.tesla.com/docs/fleet-api/authentication/open-source-tokens) an, die ohne Client Secret auskommen. Trägst du nur die Client ID ein und lässt das Secret leer, meldet sich Ladecockpit auf diesem Weg an (PKCE). Tesla beschränkt solche Apps auf die Discovery-Stufe; ob Ladehistorie und Rechnungen dort abrufbar sind, ist noch nicht bestätigt.

### 2. Konfigurieren

```bash
cp .env.example .env
```

**Für den eigenständigen Betrieb erforderlich:** `TESLA_CLIENT_ID` und `TESLA_CLIENT_SECRET`. Für die deutsche Oberfläche `APP_LANG=de` setzen. Eigenständige Live-Installationen benötigen standardmäßig `APP_PASSWORD`. Vor dem Start ein langes, einzigartiges Passwort in `.env` setzen. Der Demo-Modus funktioniert weiterhin ohne Passwort.

**Optionale Home-Assistant-Anbindung:** `HA_URL` und `HA_TOKEN` (Home Assistant → Profil → Sicherheit → Langlebige Zugriffstoken) nur setzen, wenn du HA-Funktionen nutzen möchtest. Ergänze nur die Entitäten, die du tatsächlich hast:

| Einstellung | Beispiel | Schaltet frei |
|---|---|---|
| `HA_ENT_SOC` | `sensor.my_tesla_battery_level` | Akku-Anzeige, Prognose |
| `HA_ENT_RANGE` | `sensor.my_tesla_battery_range` | Reichweite |
| `HA_ENT_ODOMETER` | `sensor.my_tesla_odometer` | Strecke pro Monat, Kosten pro 100 km/mi |
| `HA_ENT_CHARGING` | `sensor.my_tesla_charging` | Rechnung direkt nach dem Ladeende; Live-Ansicht beim Laden |
| `HA_ENT_CHARGE_POWER`, `HA_ENT_TIME_TO_FULL` | `sensor.my_tesla_charger_power`, `sensor.my_tesla_time_to_full_charge` | kW und Uhrzeit, wann das Ladelimit erreicht ist, beim Laden |
| `HA_ENT_FUEL_CONSUMPTION` / `FUEL_CONSUMPTION`, `HA_ENT_FUEL_PRICE` / `FUEL_PRICE` | `7.5`, `sensor.spritpreis` | Ersparnis ggü. Verbrenner |
| `HA_ENT_FUEL_COST_TOTAL`, `HA_ENT_FUEL_LITRES_TOTAL` | `input_number.tankkosten_gesamt`, `input_number.tankliter_gesamt` | der wirklich bezahlte Literpreis (Ø der letzten 90 Tage) statt des Spritpreises; beide Summen steigen bei jedem Tanken |
| `FUEL_PRICE_DAILY` | `1` | die Strecke jedes Tages mit dem Tagesdurchschnitt von `HA_ENT_FUEL_PRICE` statt mit dem bezahlten Preis |
| `HA_ENT_REFERENCE_PRICE` / `REFERENCE_PRICE` | `input_number.supercharger_preis`, `0.49` | der Monat im Vergleich mit einem eigenen Preis statt mit dem Tagespreis deiner Ladeorte aus den Rechnungen; `0` schaltet den Vergleich ab |
| `HA_ENT_HOME_ENERGY`, `HA_ENT_HOME_PRICE` / `HOME_PRICE` | `sensor.wall_connector_energy`, `0.32` | Laden zu Hause |
| `HA_ENT_OUTSIDE_TEMP` | `weather.home` | Verbrauch nach Temperatur |
| `HA_ENT_DRAIN` | `sentry=switch.mein_waechter` | nur nötig, wenn die automatische Suche eine Entität für den [Standverlust](#standverlust) nicht findet |
| `CHARGE_REFRESH_SECONDS` | `120` | beim Schnellladen (ab 25 kW) Home Assistant so oft um eine Abfrage des Autos bitten, damit das Ladeende nach Minuten statt nach bis zu 10 Minuten ankommt; kostet bei Tesla etwa 0,002 $ je Abfrage, höchstens 2 Stunden je Ladung; `0` schaltet ab |
| `CAR_OFFLINE_ALERT_H` | `24` | meldet sich das Auto nicht (Tiefgarage ohne Empfang), zeigt Ladecockpit ruhig den letzten und den geschätzten Akkustand; erst nach so vielen Stunden wird daraus ein Problem mit Benachrichtigung; `0` meldet nie |
| `LOW_NOTIFY`, `LOW_MARGIN` | `1`, `5` | melden, wenn der Akku unter Untergrenze + so viele Prozentpunkte fällt, einmal je Entladung; 0 = aus |
| `HA_ENT_WEATHER`, `TOMORROW_NOTIFY`, `TOMORROW_HOUR` | `weather.home`, `1`, `20` | abends melden, wenn die übliche Strecke morgen den Akku unter die Untergrenze bringt; die Temperatur kommt aus der Vorhersage der Wetter-Entität |
| `HA_ENT_CALENDAR`, `CALENDAR_DAYS`, `CALENDAR_NOTIFY` | `calendar.privat`, `7`, `1` | Ladeplan aus Terminen mit Ort: Strecke ab der Zone Home über OpenStreetMap (nur der Ort wird gesendet), Tipp und Benachrichtigung, wenn der Akku nicht reicht; leer = aus |
| `YEAR_NOTIFY` | `1` | am 31. Dezember ab 18 Uhr der Jahresrückblick als Benachrichtigung (`ladecockpit_notice`, `kind: year`) |
| `BUDGET_MONTH`, `BUDGET_NOTIFY` | `120`, `1` | Monatsbudget für Ladekosten (in der App einstellbar, das geht vor); Tipp und Benachrichtigung, wenn es knapp wird oder überschritten ist; 0 = aus |
| `NEARBY_SITES` | `1` | Freie Plätze an Superchargern rund ums Auto, unterwegs alle 5 Minuten (weckt das Auto nicht, braucht den Scope Fahrzeugdaten); 0 = aus |
| `UNPLUG_NOTIFY` | `1` | beim Schnellladen einmal je Ladung melden, sobald es deutlich langsamer wird (oder der Akku fürs Navigationsziel reicht); `0` schaltet ab |
| `STANDBY_ALERT_PCT` | `3` | Standverlust-Alarm ab so viel Prozent am Tag (bei der letzten Standzeit); `0` schaltet ab |
| `SOC_TARGET`, `SOC_FLOOR` | `80`, `10` | Ladelimit und Untergrenze für die Prognose; das Ladelimit aus dem Auto hat Vorrang, wenn die Integration es liefert |
| `SOC_TARGET_WINTER`, `SOC_FLOOR_WINTER`, `WINTER_MONTHS`, `SOC_TARGET_TO_CAR` | `80`, `20`, `11-3`, `1` | eigenes Ladefenster für den Winter (Standard November bis März, auch `12,1,2`); außerhalb gelten `SOC_TARGET`/`SOC_FLOOR` als Sommerfenster. Die Untergrenze steuert „Bald laden“, die Ladestopp-Prognose und die Warnung unterwegs. Steht im Auto ein anderes Ladelimit, zeigt Ladecockpit einen Hinweis. Mit `SOC_TARGET_TO_CAR=1` (oder dem Schalter im Dialog) setzt es das Limit über die Tesla-Integration von Home Assistant auch im Auto: beim Ändern und beim Jahreszeitwechsel, ein von Hand gewähltes Limit bleibt dazwischen stehen. Einfacher geht es in der App: ein Tipp auf das Ladefenster unter der Akkuanzeige öffnet den Dialog; dort gespeicherte Werte gehen vor diesen Variablen |
| `SENTRY_AUTO`, `SENTRY_SAFE_ZONES` | `1`, `home, Arbeit` | Wächter-Modus je Ort: an sicheren Orten (Zonen von Home Assistant) aus, sonst an – über die Tesla-Integration von Home Assistant, einmal je Abstellen, eingeschaltet wird erst nach dem Aussteigen; von Hand Umgeschaltetes bleibt bis zum nächsten Abstellen. Einfacher in der App: Statistik → Akku-Verlust im Stand → *Wächter-Modus je Ort*; dort Gespeichertes geht vor diesen Variablen. Standard aus |

Bei `HA_URL` die IP von Home Assistant eintragen, denn `.local`-Namen werden im Container oft nicht aufgelöst. Ohne `HA_URL` und `HA_TOKEN` bleiben die eigenständigen Tesla-Funktionen verfügbar; HA-spezifische Anzeigen und Live-Messwerte stehen dann nicht zur Verfügung. Alle Einstellungen stehen in [.env.example](.env.example).

### 3. Starten

```bash
docker compose up -d --build
docker compose logs -f      # erwartet: "Ladecockpit … started (live, …)"
```

Alternativ das fertige Image nutzen (siehe `docker-compose.yml`): `ghcr.io/uekala/ladecockpit:latest` für amd64 und arm64.

### 4. Mit Tesla verbinden

Auf dem Rechner, auf dem der Container läuft, `http://localhost:8077` öffnen und **Bei Tesla anmelden** klicken. Danach startet sofort der erste Abgleich.

Die Redirect-URI zeigt auf `localhost`. Läuft der Container woanders, gibt es zwei Wege:
- Einen SSH-Tunnel öffnen: `ssh -L 8077:localhost:8077 dein-server`.
- Nach der Anmeldung die komplette Adresse aus der Browserzeile kopieren und unter „Die Weiterleitung nach der Anmeldung landet nicht hier?“ einfügen. Die Seite selbst lädt dann nicht, das ist in Ordnung.

### 5. Optional: Rechnungen in Home Assistant buchen

Dieser Abschnitt ist nur nötig, wenn du Home Assistant verwendest. Eine eigenständige Installation benötigt weder Helfer noch Blueprint.

1. Zwei **Zahlen**-Helfer anlegen (Einstellungen → Geräte & Dienste → Helfer), z. B. „Lademenge gesamt“ (kWh) und „Ladekosten gesamt“. Das **Maximum hoch** setzen (z. B. 1000000), denn der Standardwert 100 ist schnell erreicht. Optional einen **Text**-Helfer für die letzte Ladung anlegen.
2. Blueprint importieren:

   [![Home Assistant öffnen und den Blueprint-Import mit diesem Blueprint starten.](https://my.home-assistant.io/badges/blueprint_import.svg)](https://my.home-assistant.io/redirect/blueprint_import/?blueprint_url=https%3A%2F%2Fgithub.com%2Fuekala%2Fladecockpit%2Fblob%2Fmain%2Fblueprints%2Fautomation%2Fladecockpit%2Fbook_invoice.yaml)

3. Daraus eine Automation erstellen und die Helfer auswählen. Unter *Additional actions* kannst du z. B. eine Benachrichtigung ergänzen. Dort stehen die Variablen `site`, `kwh`, `total`, `price_per_kwh`, `idle_fee`, `currency`, `network`, `avg_power_kw`, `typical_power_kw`, `slow` und `text` zur Verfügung. `slow` ist `true`, wenn die Ladung weniger als 60 % der Leistung bekam, die du an dieser Station sonst bekommst.
4. `HA_ENT_COST_TOTAL` und `HA_ENT_KWH_TOTAL` auf die beiden Helfer setzen, dann zeigt die App den Abgleich.

**Benachrichtigung aufs Handy.** Ein zweiter Blueprint schickt jede neue Rechnung als Benachrichtigung, zum Beispiel an die Home-Assistant-App: Ort, kWh, Betrag und Preis pro kWh. Er braucht keine Helfer.

[![Home Assistant öffnen und den Blueprint-Import mit diesem Blueprint starten.](https://my.home-assistant.io/badges/blueprint_import.svg)](https://my.home-assistant.io/redirect/blueprint_import/?blueprint_url=https%3A%2F%2Fgithub.com%2Fuekala%2Fladecockpit%2Fblob%2Fmain%2Fblueprints%2Fautomation%2Fladecockpit%2Fnotify_invoice.yaml)

**Hinweise aufs Handy.** Ein dritter Blueprint schickt Ladecockpits Hinweise (Event `ladecockpit_notice`) als Benachrichtigung, derzeit die Erinnerung beim Schnellladen, dass sich Weiterladen kaum noch lohnt.

[![Home Assistant öffnen und den Blueprint-Import mit diesem Blueprint starten.](https://my.home-assistant.io/badges/blueprint_import.svg)](https://my.home-assistant.io/redirect/blueprint_import/?blueprint_url=https%3A%2F%2Fgithub.com%2Fuekala%2Fladecockpit%2Fblob%2Fmain%2Fblueprints%2Fautomation%2Fladecockpit%2Fnotify_notice.yaml)

Optional: [`homeassistant/ladecockpit_package.yaml`](homeassistant/ladecockpit_package.yaml) bringt einen `rest_command`, um die Rechnungssuche selbst anzustoßen.

### 6. Sensoren und Dashboard

Ladecockpit legt diese Entitäten in Home Assistant selbst an (abschaltbar mit der App-Option `publish_entities` bzw. `PUBLISH_ENTITIES=false`):

| Entität | Zustand | Nützliche Attribute |
|---|---|---|
| `sensor.ladecockpit_next_charge` | Datum des nächsten Ladestopps | `text`, `days`, `plan` (wann und wo laden), `plan_saving` |
| `sensor.ladecockpit_battery` | Akkustand in %, bei Funkstille der letzte bekannte Wert | `range`, `last_known`, `as_of` |
| `sensor.ladecockpit_month_cost` | Ladekosten im laufenden Monat (Langzeitstatistik, jeden Monat eine neue Summe) | `energy_kwh`, `price_per_kwh`, `cost_per_100`, `kwh_per_100`, `distance_cost`, `fuel_equivalent`, `fuel_per_100`, `savings`, `fuel_comparison_min_distance`, `projected_year_cost`, `previous_cost` |
| `sensor.ladecockpit_month_energy` | geladene kWh im laufenden Monat, Rechnungen plus Laden zu Hause (Langzeitstatistik, jeden Monat eine neue Summe; passt ins Energie-Dashboard) | `invoice_kwh`, `home_kwh`, `sessions` |
| `sensor.ladecockpit_last_charge` | Kosten der letzten Ladung | `network`, `site`, `energy_kwh`, `price_per_kwh`, `avg_power_kw`, `typical_power_kw`, `slow`, `start_soc`, `text` |
| `sensor.ladecockpit_price_tip` | deine günstigste Uhrzeit als Satz | `best_time`, `best_site`, `insights` |
| `sensor.ladecockpit_range_at_100` | Reichweite bei 100 % (Langzeitstatistik) | `change_pct`, `since`, `supercharger_share` |
| `sensor.ladecockpit_consumption` | abgerechnete kWh pro 100 km/mi in den letzten 30 Tagen | `month_kwh_per_100`, `distance_30_days`, `by_temperature`, `temperature_tip`, `by_season`, `winter_kwh_per_100`, `summer_kwh_per_100`, `standby_pct_per_day`, `standby_cost_per_month`, `standby_split_pct`, `month_vs_last_year_cost_pct`, `distance_per_day`, `trips_per_week` |
| `sensor.ladecockpit_car` | Name des Autos, z. B. `Model 3 Performance`; sein Bild ist das Entitätsbild | `image`, `image_front`, `image_side`, `image_rear`, `model`, `trim`, `paint`, `wheels` |
| `sensor.ladecockpit_multipass` | Anzahl der Drittanbieter-Stationen, an denen MultiPass funktioniert hat | `text`, `stations` (Standort, Anbieter, Ladungen, Ø-Preis, letzte Nutzung, `map_url`), `operators`, `sessions`, `price_per_kwh` |
| `binary_sensor.ladecockpit_problem` | `on`, wenn die Tesla-Anmeldung abgelaufen ist, der Abgleich fehlschlägt, eine Entität fehlt oder Home Assistant seit 2 Stunden keine Werte vom Auto hat (`car_stale`) | `kind`, `message`, `last_sync` |

Ohne die Integration unten werden sie über die REST-API geschrieben und haben keine eindeutige ID. Sie lassen sich dann nicht in der Oberfläche umbenennen und fehlen nach einem Neustart von Home Assistant ein paar Minuten. Eine fertige Dashboard-Sektion steht in [`homeassistant/dashboard_card.yaml`](homeassistant/dashboard_card.yaml).

### Home-Assistant-Integration

Die optionale Integration in [`custom_components/ladecockpit`](custom_components/ladecockpit) macht daraus echte Entitäten: mit eindeutiger ID und einem Gerät *Ladecockpit*, umbenennbar, einem Bereich zuordenbar und nach einem Neustart sofort wieder da. Die Entitäts-IDs bleiben gleich, Dashboards und Automationen laufen also weiter.

1. Ab Home Assistant 2026.11 im Marketplace, davor in HACS: `https://github.com/uekala/ladecockpit` als benutzerdefiniertes Repository hinzufügen (in HACS Typ *Integration*), *Ladecockpit* herunterladen und Home Assistant neu starten. Wer Ladecockpit schon über HACS hat, muss nichts tun: Der Marketplace übernimmt es samt Updates. (Ohne beides: `custom_components/ladecockpit` nach `config/custom_components` kopieren.)
2. *Einstellungen → Geräte & Dienste → Integration hinzufügen → Ladecockpit*. Einzugeben gibt es nichts.

Innerhalb von fünf Minuten findet die App die Integration und schickt ihr jeden Wert als Event `ladecockpit_state`, statt Zustände zu schreiben. App und Integration brauchen keine gemeinsamen Einstellungen; das klappt mit der Home-Assistant-App und mit dem Docker-Container. Nach dem Entfernen der Integration Home Assistant neu starten, dann schreibt die App wieder Zustände.

### Bild deines Autos

Oben in der Web-App steht dein Tesla. Ohne eigene Auswahl errät Ladecockpit Modell und Generation aus der FIN in der Ladehistorie (oder `TESLA_VIN`). Über **Anpassen** wählst du Modell und Generation, Ausstattung, Felgen, Farbe und Ansicht – Model S, 3, X und Y aller Generationen seit 2012 und den Cybertruck. Angeboten werden nur Kombinationen, die Teslas Konfigurator darstellen kann, das Bild ist also nie halb leer. Die Auswahl wird in Ladecockpit gespeichert, nicht im Auto: Es ist nur ein Bild.

Die Bilder lädt dein Browser direkt von Teslas Bildserver (`static-assets.tesla.com`). Sie kosten keine Fleet-API-Abfragen. In Home Assistant trägt `sensor.ladecockpit_car` das Bild als Entitätsbild (Kachel-Karten mit `show_entity_picture: true`) und als Attribut je Ansicht, z. B. für eine Markdown-Karte:

```yaml
type: markdown
text_only: true
content: >-
  <img src="{{ state_attr('sensor.ladecockpit_car', 'image') }}" width="100%">
```

### Daten im Event

`ladecockpit_invoice` enthält:

| Feld | Beispiel |
|---|---|
| `session_id` | `"1234567"` |
| `site` | `"Weiterstadt"` |
| `start`, `end` | ISO-Zeitstempel in deiner Zeitzone |
| `kwh` | `18.0` (abgerechnet) |
| `charge_cost`, `idle_fee`, `total` | `6.66`, `0.0`, `6.66` |
| `price_per_kwh` | `0.37` |
| `currency` | `"EUR"` |
| `network` | `"supercharger"` oder `"multipass"` |
| `avg_power_kw`, `typical_power_kw` | `47`, `118` – mittlere Leistung dieser Ladung und was du an diesem Standort üblicherweise bekommst (`null`, bis es dort zwei andere Ladungen mit mindestens 20 kWh gibt) |
| `slow` | `true`, wenn die Ladung weniger als 60 % der üblichen Leistung bekam (nur bei Ladungen ab 20 kWh, die unter 50 % begonnen haben) |
| `text` | `"18.0 kWh · 6,66 € · 0,37 €/kWh · 21. Okt., 18:18"` |

### Datensicherung und Umzug

In der Web-App unter **Exporte und Sicherung** gibt es **Sicherung herunterladen** und **Sicherung einspielen**, in der Handy-App unter **Auswertung → Berichte & Export** die Punkte **Datensicherung** und **Sicherung einspielen**. Die Datei (`ladecockpit-backup-JJJJ-MM-TT.zip`) enthält die Ladehistorie, die Messwerte von Akku und Kilometerstand, die Einstellungen aus der Web-App und alle bereits geholten Rechnungen.

- Die Tesla-Anmeldung steckt nicht in der Datei. Nach einem Umzug auf ein anderes Gerät meldest du dich dort einmal neu bei Tesla an.
- Beim Einspielen wird die Ladehistorie der Installation durch die aus der Sicherung ersetzt. Die Datei wird vorher geprüft; eine defekte oder fremde Datei ändert nichts.
- Bereits an Home Assistant gemeldete Ladungen bleiben als gemeldet markiert und werden nicht doppelt gebucht.
- Für Skripte: `GET /api/backup.zip` liefert die Datei, `POST /api/restore` spielt sie ein (Inhalt: die ZIP-Datei, `Content-Type: application/zip`).

**Von der Home-Assistant-App zu Docker umziehen**

1. In der Home-Assistant-App die Sicherung herunterladen (oben). Ohne Sicherung holt die neue Installation Ladehistorie und Rechnungen erneut von Tesla; verloren gehen dann nur Angaben, die du selbst gepflegt hast, etwa zugeordnete Betreiber.
2. Die Optionen der App als Umgebungsvariablen übernehmen (Abschnitt *Konfigurieren*). `APP_PASSWORD` ist Pflicht; nimmst du das bisherige *Mobile App-Passwort*, ändert sich in der Handy-App nur die Adresse. Für `HA_URL` und `HA_TOKEN` ein langlebiges Zugriffstoken anlegen.
3. Die Home-Assistant-App stoppen, erst dann den Container starten. Beide nutzen denselben Tesla-Zugang und dasselbe Abfrage-Kontingent und dürfen nicht gleichzeitig laufen.
4. Im Container einmal neu bei Tesla anmelden und, falls vorhanden, die Sicherung einspielen.
5. In Home Assistant bleiben Integration, Blueprint, Sensoren und Entitäts-IDs unverändert. Dashboard-Karten, die die Web-App über die Seitenleiste öffnen (`navigation_path: /app/<Kennung>_ladecockpit`), zeigen danach ins Leere: auf die Adresse des Containers umstellen (`action: url`, z. B. `http://<IP des Servers>:8077`).
6. Erst wenn alles läuft, die Home-Assistant-App deinstallieren.

### Jahresübersicht

Unter **Export** steht je Jahr mit Ladungen eine **Jahresübersicht** als PDF (`/api/year/2026.pdf`): eine Zeile pro Monat mit Ladungen, kWh, netto, MwSt., brutto und Gutschriften, darunter die Summe, der MultiPass-Anteil und das Laden zu Hause. Die Rechnungen selbst hängen an den Monatsberichten. Ist eine Entität für den Kilometerstand eingetragen, stehen je Monat auch die gefahrene Strecke und die Kosten pro 100 km in der Tabelle, darunter die Strecke des Jahres mit Kosten und kWh pro 100 km. Dafür zählt alles Laden des Jahres – die Rechnungen und das Laden zu Hause – geteilt durch die Strecke. Ladecockpit hebt Kilometerstände gut ein Jahr auf; beginnen sie erst im Laufe des Jahres, steht das dabei („seit 15.03.2026“), und es zählt nur das Laden ab diesem Tag. Das Monats-PDF nennt neben der Strecke ebenfalls die Kosten und kWh pro 100 km.

### Monatsbericht

Am Monatsersten feuert Ladecockpit `ladecockpit_month_report` mit den Zahlen des Vormonats: `label`, `sessions`, `kwh`, `cost`, `price_per_kwh`, `distance`, `cost_per_100`, `kwh_per_100`, `multipass_cost`, `idle_fees`, `fuel_equivalent`, `savings`, `title` und `text` (ein fertiger Satz). Mit der Option `month_report` bzw. `MONTH_REPORT` gibt es zusätzlich eine Benachrichtigung in Home Assistant. Aufs Handy:

```yaml
triggers:
  - trigger: event
    event_type: ladecockpit_month_report
actions:
  - action: notify.mobile_app_dein_handy
    data:
      title: "{{ trigger.event.data.title }}"
      message: "{{ trigger.event.data.text }}"
```

### Standverlust

Unter *Akku-Verlust im Stand* steht, wie viel Akku dein Tesla beim Parken verliert (letzte 90 Tage, Standzeiten ab 6 Stunden ohne Laden). Seit 0.30.0 steht darunter, wofür der Strom draufgeht.

**Ehrlich vorweg:** Tesla gibt keinen Verbrauch je Verbraucher heraus – weder die Fleet API noch Home Assistant. Die Aufteilung ist deshalb eine Schätzung. Ladecockpit speichert, wann das Auto wach war und was dabei lief, zählt für jede Standzeit die Stunden je Zustand und verteilt den gemessenen Verlust danach. Am Anfang mit typischen Leistungswerten (Schlaf ≈ 15 W, wach ≈ 200 W, Wächter ≈ 100 W zusätzlich, Klima ≈ 2 kW, Kabinenschutz ≈ 1 kW, Akkuheizung ≈ 4 kW), ab 10 Standzeiten aus deinen eigenen Daten nachgerechnet (höchstens das Vierfache, mindestens ein Viertel der Richtwerte). Die Anteile ergeben zusammen genau den gemessenen Verlust. Was das Auto wach hält, bekommt auch das wache Grundrauschen: Läuft der Wächter, zählt die ganze Wachzeit zum Wächter. *Wach ohne erkennbaren Grund* ist, was übrig bleibt – meist Apps oder Dienste, die das Auto abfragen und so wecken. Dazu zählt Ladecockpit, wie oft das Auto im Stand aufgewacht ist.

Die Zustände kommen aus Home Assistant (Integrationen Tesla Fleet, Teslemetry oder Tessie). Ladecockpit sucht sie selbst im Entitätsregister, beim Auto, zu dem die Akkustand-Entität gehört:

| Zustand | Entität (Tesla Fleet) |
|---|---|
| wach/schlafend | *Status* (`binary_sensor`, an = wach) |
| Wächter-Modus | *Wächter-Modus* (`switch`) |
| Klima | *Klima* (`climate`) |
| Überhitzungsschutz | *Überhitzungsschutz in der Kabine kühlt aktiv* (`binary_sensor`) |
| Vorklimatisieren | *Vorkonditionierung* (`binary_sensor`) |
| Akkuheizung | *Batterieheizung* (`binary_sensor`) |

Die letzten vier sind in der Tesla-Fleet-Integration standardmäßig deaktiviert. Die Web-App und die Handy-App sagen, welche fehlen; einschalten unter *Einstellungen → Geräte & Dienste → Tesla Fleet → dein Auto → Entitäten*. Das kostet keine zusätzlichen Tesla-Abfragen, Home Assistant holt diese Werte ohnehin. Beim ersten Start übernimmt Ladecockpit die letzten 10 Tage aus dem Verlauf von Home Assistant; die Aufteilung erscheint ab 3 Standzeiten mit erfassten Zuständen. Findet die automatische Suche eine Entität nicht, gibst du sie mit `HA_ENT_DRAIN` an, z. B. `HA_ENT_DRAIN=sentry=switch.mein_waechter; awake=binary_sensor.mein_status` (Schlüssel: `awake`, `sentry`, `climate`, `cop`, `precondition`, `heater`).

Seit 0.31.0 nutzt Ladecockpit zwei weitere Werte der Integration, wenn sie eingeschaltet sind: die *Leistung* (`sensor` mit `drive_state_power`) und die *Fahrstufe* (`drive_state_shift_state`). Meldet das Auto im Stand mindestens dreimal eine Leistung, während nur Klima, Kabinenschutz oder Akkuheizung lief, ersetzt der gemessene Wert den Richtwert (in der Web-App „≈ x kW vom Auto gemessen“). Tesla meldet die Leistung in ganzen kW, für das wache Auto ohne Verbraucher (≈ 0,2 kW) reicht das nicht. Die Fahrstufe P zeigt Abstellen und Losfahren auf die Minute; ohne sie gelten die Zeiten der Kilometerstände.

Grenzen: Der Akkustand kommt nur in ganzen Prozent, und bei Kälte sinkt die Anzeige auch ohne Verbrauch. Schläft das Auto, zählen Wächter, Klima und Heizung nicht, auch wenn Home Assistant noch den letzten Wert zeigt. Zeiten ohne Empfang (Tiefgarage) stehen als *Ohne Empfang* da. Das Dashboard-JSON hat dafür `standby.drain`, der Sensor `sensor.ladecockpit_consumption` das Attribut `standby_split_pct`.

### Reise-Knopf

Unter der Akkuanzeige steht *Reise: auf 100 % laden* (Web-App und Handy-App), sobald Home Assistant die Ladelimit-Entität der Tesla-Integration hat. Ein Tipp setzt das Ladelimit im Auto auf 100 %. Zurückgestellt wird von selbst:

- **nach der Abfahrt:** Das Auto hat seit dem Tipp geladen (mindestens 3 Prozentpunkte mehr oder 97 %) und ist danach mindestens 5 km gefahren. Die 100 % gelten damit für die erste Etappe; am Supercharger unterwegs, über Nacht am Hotel und nach einer kurzen Fahrt wieder daheim lädt das Auto bis zum normalen Limit. Für eine lange Rückfahrt den Knopf noch einmal drücken.
- **nach 3 Tagen ohne Abfahrt,** damit ein voller Akku nicht lange steht,
- oder mit *Reise beenden*.

Zurück geht es auf das Ladelimit der Jahreszeit, wenn *Ladelimit auch im Auto setzen* an ist, sonst auf das Limit, das vor der Reise im Auto stand. Ist das Auto nicht erreichbar (Tiefgarage), holt Ladecockpit Setzen und Zurückstellen nach, sobald es sich wieder meldet. Für Automationen: `POST /api/trip` und `DELETE /api/trip`, Attribut `trip` an `sensor.ladecockpit_battery`.

### Weitere Werte aus der Tesla-Integration

Ladecockpit liest (ohne zusätzliche Tesla-Abfragen; geschrieben wird nur das Ladelimit, und nur wenn du es einschaltest) diese Werte der Integration Tesla Fleet, Teslemetry oder Tessie, wenn die Entitäten eingeschaltet sind. Gefunden werden sie wie beim Standverlust im Entitätsregister:

- **Ladelimit** (`charge_state_charge_limit_soc`): ersetzt `SOC_TARGET` in Akkuanzeige, Ladefenster, Countdown und Ladeprognose („Ladelimit aus dem Auto“). Der letzte Wert gilt weiter, wenn das Auto offline ist.
- **Ladestrom und Phasen** (`charge_state_charger_actual_current`, `charge_state_charge_current_request`, `charge_state_charger_phases`): beim Laden unter der Akkuanzeige, z. B. „16 A · 3 Phasen“ oder „11 von 16 A“.
- **Navigation** (`drive_state_active_route_destination`, `…_energy_at_arrival`, `…_minutes_to_arrival`): Ist ein Ziel gesetzt, steht im Cockpit „Unterwegs nach Hamburg · Ankunft mit 23 % · in 42 min“.
- **Reifendruck** (`vehicle_state_tpms_soft_warning_*`, `vehicle_state_tpms_pressure_*`): Warnt das Auto, gibt es oben in den Tipps einen Hinweis mit Reifen und Druck.
- **Vorkonditionierung** (`climate_state_is_preconditioning`, `charge_state_battery_heater_on`, Klima-Entität, `climate_state_inside_temp`, `vehicle_state_is_user_present`, Status): Heizt das Auto im Stand den Akku vor oder klimatisiert es den Innenraum, steht im Cockpit z. B. „Akku und Innenraum werden vorkonditioniert · innen 15 → 21 °C“. Nur solange das Auto wach ist und in P steht.

Navigation, Ladestrom und Vorkonditionierung erscheinen nur, solange der Stand höchstens 15 Minuten alt ist. Das Dashboard-JSON hat dafür `vehicle` und `status.target_source`. Knöpfe, Fenster, Sitzheizung, Hupe und Mediaplayer nutzt Ladecockpit bewusst nicht. Befehle ans Auto gibt es nur zwei, beide standardmäßig aus und nur über Home Assistant: das Ladelimit des Ladefensters (`SOC_TARGET_TO_CAR`) und den Wächter-Modus je Ort (`SENTRY_AUTO`).

### MultiPass

Tesla rechnet MultiPass-Ladungen (fremde Ladesäulen, bezahlt über dein Tesla-Konto) über dieselbe Ladehistorie ab wie Supercharger-Ladungen. Die Fleet API hat kein Feld, das das Netz nennt, die Rechnungsnummer aber schon, und Tesla schreibt sie in den Dateinamen der Rechnung: Supercharger-Rechnungen sind Serie „P“ (`4020P0019025690_DE-DE.pdf`), MultiPass-Rechnungen Serie „MSP“ (`4020MSP0000019849_DE-DE.pdf`, Tesla als Mobilitätsdienstleister). Das entscheidet das Netz, sobald die Rechnung gelistet ist, ohne Download, und es hat das letzte Wort vor allen anderen Hinweisen. Sagt ein Dateiname nichts, holt Ladecockpit die PDF einmal und liest die Nummer dort.

**Wer die Station betreibt.** Tesla gibt nur den Namen weiter, den der Betreiber dem Standort gegeben hat („Neustadt - KiK“, „Brunnenhausstr. 46, Neustadt“). Die MultiPass-Rechnung nennt zusätzlich die Adresse der Station, aber nicht den Betreiber. Ladecockpit holt deshalb die Rechnung jeder MultiPass-Ladung einmal (eine Tesla-Abfrage; die PDF bleibt fürs Ansehen und das Monats-PDF), liest die Adresse und sucht sie bei Stationen in Deutschland im öffentlichen Ladesäulenregister der Bundesnetzagentur, in dem jeder öffentliche Ladepunkt mit Betreiber steht: gleiche Postleitzahl, gleiche Straße, gleiche oder nächste Hausnummer. Die Web-App, `sensor.ladecockpit_multipass`, das Event an Home Assistant, der CSV-Export und das Monats-PDF zeigen dann den Betreiber (z. B. „SEW“ oder „Electra“) mit der Adresse darunter statt des Standortnamens. Das Register (etwa 50 MB, monatlich aktualisiert) wird nur geladen, wenn eine neue Station dazukommt, höchstens alle 12 Stunden, Zeile für Zeile gelesen und nicht aufbewahrt; eine Station, die es nicht kennt, wird nach 30 Tagen erneut gesucht. Abschalten mit `OPERATOR_LOOKUP=false` (Option *Betreiber im Ladesäulenregister nachschlagen*). Außerhalb Deutschlands oder ohne Treffer im Register fragt Ladecockpit OpenStreetMap, das Ladestationen in ganz Europa verzeichnet: Aus der Adresse wird eine Koordinate (nominatim.openstreetmap.org), und die Ladestationen im Umkreis von 400 m werden mit ihrem Betreiber aufgelistet (overpass-api.de). Übernommen wird der Betreiber nur, wenn die Karte keinen Zweifel lässt – alle Stationen dort gehören einem Betreiber, oder eine liegt höchstens 50 m von der Adresse und der nächste Betreiber mindestens 50 m weiter weg. Sonst bleibt die Station ohne Betreiber, statt einen falschen zu bekommen. Jede Adresse wird einmal gefragt (ohne Treffer nach 30 Tagen erneut), höchstens 8 Adressen pro Abgleich, und gesendet wird nur die Adresse der Station – nichts über dich, dein Auto oder die Rechnung. Firmennamen werden als die Marke gezeigt, die man kennt („Enel X Way Italia S.r.l.“ → „Enel X Way“; die Tabelle ist `app/operators.py`). Abschalten mit `MAP_LOOKUP=false` (Option *Betreiber über OpenStreetMap suchen*). Kartendaten © OpenStreetMap-Mitwirkende (ODbL). Wo die Karte nichts sagt, kommt der Betreiber aus dem Standortnamen: eine bekannte Marke oder der Teil vor dem Bindestrich („Green Energy Nord - AC E5“ → „Green Energy Nord“). Wo auch das nicht reicht, ordnest du den Betreiber selbst zu: in der Web-App unter *Standorte* (*Betreiber zuordnen*) oder in der Handy-App in den Details eines Ladevorgangs. Das gilt sofort für alle Ladungen an dieser Station, ohne Neustart. Für ganze Gruppen von Stationen gibt es außerdem `SITE_OPERATORS=Hafenstadt=Fastned; Parkhaus Mitte=Stadtwerke` (Option *Betreiber selbst zuordnen*) – ein Text aus Standortname oder Adresse, Gleichheitszeichen, Betreiber. Was dort steht, hat das letzte Wort, und die Station zählt als MultiPass.

Solange die Rechnung noch fehlt, geht Ladecockpit nach Hinweisen: eine andere Abrechnungs- oder Rechnungsart als bei Supercharger-Ladungen, Begriffe wie „roaming“ oder „partner“ in Teslas Feldern oder der Name eines bekannten Betreibers (IONITY, EnBW, Fastned, …) im Standortnamen. Der schwächste Hinweis ist der Preis: Eine Ladung, deren Standortname nicht die Form hat, die Tesla seinen Superchargern gibt („Ort, Land“, z. B. „Bergstadt, Germany“), und die mehr als 0,50 €/kWh gekostet hat, zählt als MultiPass; Supercharger, die zu Spitzenzeiten teurer sind, bleiben Supercharger, weil ihr Name diese Form hat. Die Schwelle stellst du mit `MULTIPASS_MIN_PRICE` ein (in der Home-Assistant-App die Option `multipass_min_price`); 0 schaltet die Regel ab. Die Rechnung hat das letzte Wort. Die Regel wird bei jedem Lesen angewandt, eine verbesserte Regel in einer späteren Version ordnet also auch ältere Ladungen neu ein.

**Wo MultiPass schon funktioniert hat.** Aus den Rechnungen listet Ladecockpit jede Drittanbieter-Station mit mindestens einer MultiPass-Ladung: den Anbieter (eine bekannte Marke im Standortnamen, sonst der Teil vor dem Bindestrich wie bei „Allego - ATU Neustadt“, außer dieser Teil ist ein Ort aus deinen eigenen Standortnamen wie bei „Neustadt - KiK“), Anzahl der Ladungen, Ø-Preis, das letzte Mal und einen Link, der die Station in Google Maps sucht. Die Anbieter stehen als Chips darüber, so siehst du auf einen Blick, welche Netze MultiPass bei dir schon angenommen haben. Neueste zuerst. Das sortiert nur Rechnungen um, die schon da sind – keine zusätzlichen Tesla-Abfragen. Es ist ein Protokoll deiner eigenen Ladungen, kein Verzeichnis: Ob eine Station, an der du noch nicht warst, MultiPass annimmt, zeigen die Tesla-App und die Karte im Auto, wenn Drittanbieter-Ladestationen eingeblendet sind. In Home Assistant steht dieselbe Liste in `sensor.ladecockpit_multipass`, z. B. für eine Markdown-Karte:

```yaml
type: markdown
content: |
  {% for s in state_attr('sensor.ladecockpit_multipass', 'stations') or [] %}
  - [{{ s.site }}]({{ s.map_url }}) · {{ s.sessions }}× · zuletzt {{ s.last_label }}
  {% else %}
  {{ state_attr('sensor.ladecockpit_multipass', 'text') }}
  {% endfor %}
```

Wird eine MultiPass-Ladung als Supercharger angezeigt (oder umgekehrt), bitte ein Issue mit der anonymisierten Ausgabe von `/api/debug/raw` für diese Ladung aufmachen. Im Log steht außerdem, welche Felder Ladecockpit noch nicht kennt.

### Andere Ladekarten

Ladungen mit einer fremden Ladekarte erscheinen nicht in Teslas Ladehistorie. Unter Export → Andere Anbieter kannst du aktuell Rechnungen von Electra und EnBW mobility+ als PDF hochladen. Electra-Rechnungen kommen per Mail: Ist ein IMAP-Postfach eingerichtet, liest Ladecockpit es regelmäßig und ausschließlich lesend aus. Die Nachrichten bleiben ungelesen und werden nicht verschoben.

Bei Docker auf Unraid liegt das persistente Datenverzeichnis in /mnt/user/appdata/ladecockpit/data und wird nach /data eingebunden. **Vor einer Umstellung von einem bestehenden Docker-Volume zuerst den bisherigen Inhalt von /data sichern und in dieses Verzeichnis kopieren**, sonst startet Ladecockpit mit einer leeren Datenbank und ohne bisherige Rechnungen/Tokens.

Konfiguration in .env: IMAP_HOST, IMAP_PORT (Standard 993), IMAP_USER, IMAP_PASSWORD, IMAP_FOLDER (Standard INBOX), MAILBOX_INTERVAL_MIN (Standard 30) und MAILBOX_DAYS (erster Suchzeitraum, Standard 120). Für Gmail ein App-Passwort statt des normalen Kontopassworts verwenden. Zugangsdaten nicht in Git einchecken.

Unterstützt werden aktuell Rechnungen von Electra und EnBW mobility+. EnBW verschickt sie nicht per Mail: In der EnBW-App unter *Profil → Rechnungen* herunterladen und hier hochladen (eine Ladung pro Rechnung). Der Upload-Endpunkt lautet POST /api/import/invoice mit Content-Type: application/pdf.

## Schnittstelle (API)

| Pfad | Zweck |
|---|---|
| `/` | Web-App |
| `GET /api/dashboard` | Alles, was die Web-App zeigt, als JSON |
| `GET /api/ha` | Flache Werte für REST-Sensoren |
| `POST /api/sync` | In kurzen Abständen nach einer neuen Rechnung suchen |
| `POST /api/sync/now` | Jetzt synchronisieren |
| `GET /api/session/<id>/curve` | Ladekurve einer Ladung: Leistung und Akkustand über die Zeit |
| `GET /api/invoice/<id>` | Rechnungs-PDF (lokal zwischengespeichert) |
| `GET /api/invoices/<JJJJ-MM>.zip` | Alle Rechnungen eines Monats |
| `GET /api/report/<JJJJ-MM>.pdf` | Deckblatt und alle Rechnungen eines Monats in einem PDF |
| `GET /api/invoice/<id>/pages`, `GET /api/report/<JJJJ-MM>/pages` | Seitenzahl eines PDFs, für die PDF-Ansicht in der Home-Assistant-App |
| `GET /api/invoice/<id>/page/<n>.png`, `GET /api/report/<JJJJ-MM>/page/<n>.png` | Eine Seite als Bild |
| `GET /api/logbook/<JJJJ>.csv`, `GET /api/logbook/<JJJJ-MM>.csv` | Fahrtenbuch eines Jahres oder Monats |
| `GET /api/export.csv` | Alle Ladungen als CSV |
| `GET /api/areas` / `PUT /api/areas` | Sichtbare Bereiche: `{"costs": true, "auto": false, "stats": true}`; ausgeblendete fehlen im Dashboard-JSON |
| `PUT /api/look` | Design der Web-App: `{"look": "classic"}` oder `{"look": "dynamic"}` |
| `PUT /api/hint` / `DELETE /api/hints/hidden` | Einen Tipp der Einrichtungsprüfung ausblenden (`{"id": "no_home", "hidden": true}`) / alle ausgeblendeten Tipps wieder zeigen |
| `GET /api/car` | Bild des Autos mit allem, was sich auswählen lässt |
| `POST /api/car/preview` | Bild für eine Auswahl, nichts wird gespeichert |
| `PUT /api/car` / `DELETE /api/car` | Auswahl speichern / Auto wieder anhand der VIN erkennen |
| `PUT /api/notices` | Mitteilungen eines Handys ein- oder ausschalten (`{"phone": "<Kennung>", "enabled": true}`); liefert den Schlüssel für den Abruf |
| `GET /api/notices/new?after=<id>` | Neue Mitteilungen, nur mit diesem Schlüssel (`Authorization: Bearer …`) |
| `GET /api/debug/raw` | Letzte Rohantwort von Tesla, um Feldnamen zu prüfen |
| `GET /healthz` | Zustandsprüfung |

## Kosten

Die Tesla Fleet API kann je nach aktueller Tesla-Preisliste, Kontoguthaben und Nutzung pro Abfrage Kosten verursachen. Ladecockpit begrenzt die Abfragen auf Ladehistorie und Rechnungsabruf; die tatsächlichen Kosten hängen unter anderem von Ladungen, Synchronisationsintervall und Verfügbarkeit der Rechnungen ab. Frühere Kostenschätzungen sind keine Preisgarantie. Tesla gibt privaten Entwicklerkonten derzeit ein monatliches Guthaben, das die 150–200 Abfragen von Ladecockpit im Monat üblicherweise abdeckt; den Verbrauch zeigt die Übersicht deiner App auf developer.tesla.com. `API_BUDGET_REQUESTS` (Standard 1500) ist eine harte Obergrenze. Die App zeigt den Zählerstand des laufenden Monats. Die Software selbst ist kostenlos; mögliche Tesla-API-Kosten sind davon getrennt.

## Datenschutz und Sicherheit

- Die Web-App lädt nichts von anderen Diensten nach, außer dem Bild deines Autos aus Teslas Konfigurator; die Schriften bringt sie selbst mit. Ganz unten auf der Seite wählst du das Design: klassisch (ruhig, nah an der App des Autos) oder dynamisch (ein Cockpit bei Nacht, das sich bewegt und dem Akku folgt).
- Alles bleibt bei dir: Tokens, Rechnungen und Messwerte liegen im Docker-Volume `ladecockpit-data` (SQLite und PDF-Cache).
- Ladecockpit spricht mit Tesla und – nur wenn eingerichtet – deinem Home Assistant. Für MultiPass-Stationen in Deutschland lädt es, sofern nicht abgeschaltet, das öffentliche Ladesäulenregister der Bundesnetzagentur herunter; über dich wird dabei nichts gesendet. Für Stationen, die das Register nicht kennt (alle im Ausland), fragt es, sofern nicht abgeschaltet, OpenStreetMap: Die Adresse der Ladestation geht an nominatim.openstreetmap.org, ihre Koordinate an overpass-api.de – wie bei jedem Abruf sehen diese Server deine IP-Adresse, sonst nichts von dir. Die Web-App lädt außerdem das Bild deines Autos von Teslas Bildserver. Die Kartenlinks der MultiPass-Stationen öffnen eine Google-Maps-Suche nach dem Stationsnamen – nur wenn du einen anklickst.
- **Live-Installationen mit Docker/Standalone benötigen standardmäßig `APP_PASSWORD`.** Vor dem Start ein langes, einzigartiges Passwort in `.env` setzen. Der Demo-Modus funktioniert weiterhin ohne Passwort. Home-Assistant-Installationen nutzen die Anmeldung von Home Assistant über Ingress. Den optionalen direkten Port niemals ungeschützt öffentlich freigeben; dafür einen vertrauenswürdigen Reverse-Proxy mit Anmeldung oder ein privates VPN verwenden.
- `APP_PASSWORD` aktiviert HTTP-Basic-Authentifizierung. Basic Auth verschlüsselt die Verbindung nicht: HTTPS oder ein vertrauenswürdiges verschlüsseltes VPN wie Tailscale verwenden. `APP_REQUIRE_PASSWORD=false` ist eine ausdrückliche Deaktivierung und nur hinter einem vertrauenswürdigen Reverse-Proxy mit eigener Anmeldung sinnvoll.
- Die eigene `.env` nie committen. Sie steht bereits in `.gitignore`.

## Fehlersuche

- **„Entität in Home Assistant nicht gefunden“**: die `HA_ENT_…`-Einstellungen unter Entwicklerwerkzeuge → Zustände prüfen.
- **Rechnungsbeträge fehlen oder sind 0**: `/api/debug/raw` öffnen und die Felder mit dem vergleichen, was `app/tesla.py` liest. Gern ein Issue mit anonymisiertem Beispiel aufmachen.
- **„Tesla-Anmeldung abgelaufen“**: Refresh-Tokens sind nur einmal gültig und laufen nach längerer Nichtnutzung ab. Einfach neu verbinden.

## Entwicklung

```bash
python -m venv .venv && . .venv/bin/activate
pip install -r requirements.txt -r requirements-dev.txt
pytest
APP_MODE=demo uvicorn app.main:app --reload --port 8077
python -m scripts.build_preview preview.html    # eigenständige Seite mit Demo-Daten
```

## Hinweis

Ladecockpit ist ein Community-Projekt und steht in keiner Verbindung zu Tesla, Inc. Tesla und Supercharger sind Marken von Tesla, Inc. Nutzung auf eigene Verantwortung. Im Zweifel die Rechnungen in der Tesla-App prüfen.

## Lizenz

[MIT](LICENSE)
