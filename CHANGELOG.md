## 0.65.3 – 2027-01-01
- **Endzeit beim Schnellladen mit Navigationsziel stimmt wieder.** Lädt das Auto für die Weiterfahrt (in Home Assistant „Fahrtenladung“), meldet Tesla eine viel zu frühe Zeit, vermutlich bis genug für die Fahrt im Akku ist. Ladecockpit zeigt dann die Zeit bis zum Ladelimit und rechnet sie aus deinen eigenen Schnellladungen. Reichen die dafür noch nicht, zählen wie bisher Ladeleistung und kWh je Prozent. Ohne Fahrtenladung bleibt die Zeit von Tesla.
- **Kein „0 A“ mehr beim Schnellladen.** Tesla meldet beim Laden mit Gleichstrom immer 0 Ampere. Diese Zeile entfällt dann in Web-App und Handy-App.
## 0.65.2 – 2026-12-30
- **Fehlerbehebung: Das Ladefenster ließ sich scheinbar nicht speichern, wenn das Auto schläft.** Mit „Ladelimit auch im Auto setzen“ wartete der Server mit der Antwort, bis Home Assistant das Auto geweckt hatte, bis zu 45 Sekunden. Die Handy-App bricht nach 30 Sekunden ab und zeigte weiter die alten Werte, obwohl die neuen schon gespeichert waren. Jetzt antwortet der Server nach höchstens 8 Sekunden und stellt das Auto im Hintergrund um. Wer mehrmals kurz hintereinander speichert, weckt das Auto nicht mehr mehrfach gleichzeitig, und es gilt der letzte Stand.
## 0.65.1 – 2026-12-30
- **Fehlerbehebung: Ältere Außentemperaturen fehlten bei einer Wetter-Entität.** Ist als Außentemperatur eine `weather.`-Entität eingestellt, führt Home Assistant dafür keine Langzeitstatistik, und der Verbrauch je Außentemperatur blieb auf die Tage seit dem ersten eigenen Messwert beschränkt. Ladecockpit nimmt für die Zeit davor jetzt die Außentemperatur des Autos. Die Einstellung und die laufende Messung bleiben gleich.
## 0.65.0 – 2026-12-30
- **Winter gegen Sommer rechnet den Akkustand mit.** Verbrauch und Kosten pro 100 km je Sommer- und Winterzeit, Jahreszeit, bestem Monat und im Vorjahresvergleich zählten bisher nur die geladenen kWh. War der Akku am Anfang eines Zeitraums voll und am Ende leer, kam zu wenig heraus, und der nächste Zeitraum bekam die fehlende Energie dazu. Jetzt zählt der Akkustand an beiden Grenzen mit. Fehlt er an einer Grenze, bleibt es für den ganzen Vergleich bei der bisherigen Rechnung. Geladene kWh und Kosten ändern sich nicht.
- **Akku-Verlust im Stand: Die Teile ergeben den Gesamtwert.** Wächter, Klima, Schlaf und die übrigen Teile zusammen ergaben einen anderen Verlust pro Tag als der Wert darüber, weil ihre Aufteilung nur aus Standzeiten mit bekanntem Fahrzeugzustand kommt. Die Anteile bleiben, werden aber auf den Gesamtwert verteilt.
- **Verbrauch je Außentemperatur auch für ältere Tage.** Akkustand und Außentemperatur vor dem ersten eigenen Messwert holt Ladecockpit beim Start einmal aus der Langzeitstatistik von Home Assistant, wie schon den Kilometerstand. Eigene Messwerte bleiben unverändert; Ladetempo, Akku-Gesundheit und Standverlust nutzen weiter nur sie.
- **Handy-App: Bestwerte lesbar.** Preise pro kWh stehen mit drei Nachkommastellen da (vorher 0,2 €), Kosten pro 100 km mit zwei, Kilometer ohne, und Monate als „November 2026“ statt „2026-11“.
## 0.64.0 – 2026-12-29
- **Günstiger ab …** Fährst du mit Navigation zu einem Supercharger, an dem du schon warst, und kommst kurz vor der günstigen Zeit am Abend an, sagt der Tipp zum Navigationsziel das dazu: „Du kommst gegen 18:40 Uhr an. Spätestens ab 20:12 Uhr war es dort zuletzt günstiger: 0,39 € statt 0,53 € pro kWh.“ Nach der Ankunft steht dort, dass sich Warten lohnen kann, solange das Auto das Ziel noch meldet. Grundlage sind deine eigenen Rechnungen der letzten 90 Tage: Der Standort braucht zwei Tarife und mindestens zwei günstige Ladungen am Abend. Wann genau Tesla umschaltet, steht in keiner Rechnung, deshalb „spätestens ab“. Den Hinweis gibt es nur, wenn genau einer deiner Supercharger zum Ziel passt und es höchstens drei Stunden bis zur günstigen Zeit sind. Neue Felder `route_charge.cheaper_from` und `route_charge.matches` im Dashboard-JSON.
## 0.63.1 – 2026-12-29
- **Fehlerbehebung: Standverlust zählte Laden als Klima.** Lief beim Schnellladen die Klimaanlage, nahm Ladecockpit die Ladeleistung (z. B. 130 kW) als gemessene Klimaleistung. Fast der ganze Verlust im Stand stand dann bei *Klima*, auch wenn der Wächter-Modus die Ursache war. Ladeleistung zählt jetzt nicht mehr mit, auch nicht in schon gespeicherten Werten; die Aufteilung stimmt damit direkt nach dem Update.
- **Wächter-Modus je Ort: weniger vergebliche Versuche.** Solange jemand im Auto sitzt, wartet Ladecockpit mit dem Einschalten bis nach dem Aussteigen. Klappt das Schalten bei wachem Auto nicht, folgt der nächste Versuch nach 5, 10, 20, 40 und dann alle 60 Minuten statt immer alle 5 Minuten; nach der nächsten Fahrt beginnt das von vorn. Den Grund, den Home Assistant nennt, schreibt der Server jetzt ins Log.
- **Reicht es bis morgen: Ausreißer zählen nicht mehr.** Als übliche Strecke eines Wochentags gilt jetzt der mittlere Wert (Median) der letzten acht Wochen statt des Durchschnitts, eine einzelne lange Reise verschiebt ihn also nicht mehr. Bundesweite Feiertage zählen wie ein Sonntag, wenn die Zeitzone `Europe/Berlin` ist.
## 0.63.0 – 2026-12-23
- **Handy-App: Sicherung einspielen.** Unter *Auswertung → Berichte & Export* steht neben *Datensicherung* jetzt *Sicherung einspielen*, das ging bisher nur in der Web-App. Du wählst die ZIP-Datei auf dem Handy aus; bevor etwas ersetzt wird, nennt die App die Datei und fragt nach. Danach steht da, wie viele Ladungen und Rechnungen eingespielt wurden. Eine defekte oder fremde Datei ändert nichts, die Tesla-Anmeldung bleibt erhalten. Im Modus „Nur Handy“ und in der Demo gibt es den Punkt nicht.
## 0.62.2 – 2026-12-23
- Neues Basis-Image mit Python 3.14.11 und aktuellen Debian-Paketen: schließt bekannte Lücken in OpenSSL, glibc und weiteren Systembibliotheken. An den Funktionen ändert sich nichts.
## 0.62.1 – 2026-12-20
- **Handy-App: Jahreszeiten auf Deutsch.** Unter *Statistiken → Winter gegen Sommer → Jahreszeiten im Detail* standen die Jahreszeiten englisch und klein geschrieben („winter“, „spring“ …). Jetzt stehen dort Winter, Frühling, Sommer und Herbst.
## 0.62.0 – 2026-12-17
- **Akku niedrig.** Fällt der Akku unter die Untergrenze des Ladefensters plus 5 Prozentpunkte (`LOW_MARGIN`; im Winter mit dem Winterfenster 20–80 % also unter 25 %) und lädt das Auto nicht, meldet Ladecockpit das einmal: „Akku 24 % · etwa 150 km Reichweite, deine Untergrenze ist 20 %. Frei in der Nähe: Willich 6 von 12 (4 km).“ Freie Plätze nennt es, wenn Tesla sie gerade für die Supercharger rund ums Auto liefert (0.58.0), sonst den günstigsten Ladetermin. Wieder gemeldet wird erst, wenn der Akku dazwischen mindestens 5 Punkte über der Schwelle war, meist also nach dem Laden. Es zählt nur ein frischer Akkustand, nicht der letzte bekannte Wert aus der Tiefgarage. Die Meldung kommt wie die anderen Hinweise über die Handy-App oder Home Assistant, dazu das Event `ladecockpit_notice` (`kind: low`); der Blueprint *notices on your phone* hat dafür einen eigenen Schalter. Abschalten mit `LOW_NOTIFY=0`. Wer bisher eine eigene Automation „Akku niedrig“ in Home Assistant hat, schaltet sie aus, sonst kommt es doppelt.
- **Fehlerbehebung: Home Assistant antwortet nicht mit Daten.** Liefert ein vorgeschalteter Proxy statt Home Assistant mit HTTP 200 eine Anmeldeseite, brach das Lesen einzelner Werte, der Zonen für den Wächter-Modus und des Verlaufs mit einem Fehler ab (die Einstellung des Wächter-Modus gab HTTP 500). Das zählt jetzt wie „nicht erreichbar“.
- Abhängigkeiten aktualisiert: FastAPI 0.168.0 → 0.168.3, Starlette 1.10.0 → 1.11.2, Uvicorn 0.56.0 → 0.58.0, pypdf 7.3.1 → 7.4.2 (mit Sicherheitskorrekturen beim Lesen von PDFs), opentelemetry-api 1.46.1 → 1.46.2, PyYAML 6.0.4 → 6.0.5.
## 0.61.0 – 2026-12-17
- **Rechnungen von EnBW mobility+ einlesen.** Wer mit App oder Ladekarte von EnBW lädt, lädt die Rechnung in der EnBW-App herunter (*Profil → Rechnungen*) und fügt das PDF unter *Export → Andere Anbieter* hinzu. Ort, Beginn, Dauer, kWh, Preis und Betrag kommen aus der Rechnung, andere Posten wie eine Blockiergebühr stehen getrennt von der Ladeenergie. Eine Rechnung mit mehreren Ladungen wird mit einer Meldung abgelehnt statt falsch eingelesen. EnBW verschickt die Rechnungen nicht per Mail, der Postfach-Abruf holt weiterhin nur Electra.
## 0.60.0 – 2026-12-15
- **Benachrichtigungen direkt von der Handy-App (Android).** In den Einstellungen der App gibt es den Schalter *Benachrichtigungen*. Ist er an, zeigt die App neue Rechnungen, Hinweise (Akku-Verlust im Stand, Budget, *Reicht es bis morgen*, Termine, rechtzeitig abstecken), Monats- und Jahresbericht und Probleme mit der Verbindung selbst, ohne Home Assistant und ohne fremden Dienst. Sie fragt dafür etwa alle 15 Minuten den eigenen Server, auch wenn sie geschlossen ist, und beim Laden etwa alle 3 Minuten, damit der Hinweis zum Abstecken noch hilft. Ein Tipp öffnet die passende Stelle. Jede Art hat einen eigenen Kanal und lässt sich in den Einstellungen von Android einzeln abschalten; auf dem Sperrbildschirm steht nur „Neue Mitteilung“.
- Solange ein Handy selbst meldet, legt Ladecockpit dieselben Meldungen nicht mehr als Benachrichtigung in Home Assistant an; hat sich drei Tage keines gemeldet, übernimmt wieder Home Assistant. Die Events (`ladecockpit_invoice`, `ladecockpit_notice` …) kommen unverändert. Wer sie per Blueprint aufs Handy schickt, schaltet diese Automationen aus, sonst kommt es doppelt.
- Rechnungen, Monatsbericht und Verbindungsprobleme meldet die App auch ganz ohne Home Assistant.
- Neu im Server: `PUT /api/notices` und `GET /api/notices/new` mit eigenem Schlüssel je Handy, der nur Mitteilungen lesen darf. Ein neues App-Passwort macht die Schlüssel ungültig.
## 0.59.3 – 2026-12-12
- **Handy-App: Update-Prüfung für das gemeinsame Release-Schema.** Die App fragt jetzt die Liste der letzten Releases ab statt nur das neueste und nimmt das neueste mit `ladecockpit-….apk`. Sie versteht Tags `vX.Y.Z` und `mobile-vX.Y.Z`. Damit kann die App später eigene Releases `mobile-vX.Y.Z` bekommen, ohne dass installierte Apps Updates verpassen. Ein Release ohne APK bietet kein Update mehr an (vorher: Link auf die Release-Seite).
- Die APK hängt jetzt der gemeinsame Workflow aus `uekala/.github` an das Release und prüft danach, dass sie wirklich dranhängt.
## 0.59.2 – 2026-12-12
- Abhängigkeiten aktualisiert: FastAPI 0.165.1 → 0.168.0, Uvicorn 0.55.0 → 0.56.0, pypdf 7.2.0 → 7.3.1, idna 3.21 → 3.22, uvloop 0.23.0 → 0.24.0.
## 0.59.1 – 2026-12-11
- **Handy-App: Rücksprung nach der Tesla-Anmeldung.** Android friert die App ein, solange der Browser vorne ist; die Weiterleitung auf `http://localhost:8077/auth/callback` lief dann ins Leere (*ERR_CONNECTION_TIMED_OUT*). Jetzt reicht es, die Adresse im Browser zu kopieren und zur App zurückzuwechseln: Der Dialog *Bei Tesla neu anmelden* übernimmt sie aus der Zwischenablage, wenn sie zu genau dieser Anmeldung gehört, und meldet sich an. Dazu ein Knopf zum Einfügen im Adressfeld. Scheitert eine Anmeldung, schreibt der Server jetzt den Grund ins Log.
## 0.59.0 – 2026-12-11
- **Neu bei Tesla anmelden aus der Handy-App.** In der Handy-App unter *Verbindungen* gibt es jetzt den Knopf *Bei Tesla neu anmelden*, etwa um die Fahrzeugdaten für die freien Supercharger-Plätze (0.58.0) zu erlauben. Die Verbindung muss dafür nicht getrennt werden. Die App öffnet die Tesla-Anmeldung im Browser; zeigt die Weiterleitung auf `http://localhost:…`, nimmt die App sie selbst an, sonst fügt man die Adresse aus dem Browser in das Feld ein. Neu im Server: `POST /auth/start` (beginnt die Anmeldung wie `/auth/login`, liefert aber die Tesla-Adresse als JSON, damit der Browser das App-Passwort nicht braucht).
## 0.58.0 – 2026-12-10
- **Freie Plätze an Superchargern in der Nähe.** Unterwegs fragt Ladecockpit bei Tesla, wie viele Plätze an den Superchargern rund ums Auto gerade frei sind: während der Fahrt mit Navigationsziel oder wenn der Akku höchstens 20 Prozentpunkte über der Untergrenze ist, alle 5 Minuten. Ein schlafendes Auto wird nie geweckt. Die Liste (Name, Entfernung, frei/gesamt, geschlossen) steht unter *Nächster Ladestopp* in der Web-App, mit Knopf *Jetzt abfragen* bzw. *Aktualisieren* (`POST /api/nearby/refresh`, höchstens einmal pro Minute). Oben steht ein Tipp mit den nächsten Superchargern, an denen etwas frei ist, in der Handy-App unter *Fahrzeughinweise* mit Knopf zum Aktualisieren. Schlägt der Navigations-Tipp einen bekannten Supercharger vor, der in der Liste ist, nennt er auch die freien Plätze dort. Tesla liefert das nur für die Supercharger in der Nähe des Autos (meist vier bis sechs im Umkreis von 20 bis 50 km), nicht für das Ziel. Braucht zusätzlich die Berechtigung Fahrzeugdaten (`vehicle_device_data`, in der Tesla-Entwickler-App *Vehicle Information*): einmal neu bei Tesla anmelden. Ohne bleibt nur diese Anzeige leer, mit Hinweis. Abschalten mit `NEARBY_SITES=0`. Neues Feld `nearby` im Dashboard-JSON; `route_charge.stalls`.
## 0.57.0 – 2026-12-10
- **Monatsbudget fürs Laden.** Im Monatsüberblick der Web-App (*Monatsbudget festlegen*) und unter dem Monat im Cockpit der Handy-App legst du fest, wie viel Laden im Monat kosten darf. Es zählen Rechnungen und Laden zu Hause wie in der Monatssumme. Ein Balken zeigt den Stand, dazu was noch übrig ist (auch pro Tag) und die Hochrechnung mit deinem Laden der letzten 30 Tage. Läuft der Monat ab dem 7. voraussichtlich mindestens 5 % über das Budget oder ist es überschritten, steht oben ein Tipp, und je Monat gibt es höchstens eine Benachrichtigung „wird knapp“ und eine „überschritten“ in Home Assistant mit dem Event `ladecockpit_notice` (`kind: budget`); der Blueprint *notices on your phone* hat dafür einen eigenen Schalter. Der Betrag wird auf dem Server gespeichert (`PUT /api/budget`), sonst gilt `BUDGET_MONTH`. Abschalten der Benachrichtigung mit `BUDGET_NOTIFY=0`. Gehört zum Bereich *Kosten & Rechnungen*. Neue Felder `budget` und `budget_text` im Dashboard-JSON.
## 0.56.0 – 2026-12-10
- **Dein Tesla-Jahr.** Neuer Rückblick auf das Kalenderjahr in der Web-App und unter *Statistiken* in der Handy-App: gefahrene Kilometer, Ladungen, Ladekosten (Rechnungen und Laden zu Hause), was du gegenüber dem Verbrenner gespart hast und wie viele Liter Sprit nicht verbrannt wurden, Kosten pro 100 km mit Vergleich zum Vorjahr, Lieblings-Lader, Zahl der verschiedenen Ladeorte, längster Tag, Monat mit den meisten Kilometern, schnellste und günstigste Ladung, liebster Ladetag und der Anteil der Ladungen am Abend und in der Nacht. Bis Ende Dezember zeigt er das laufende Jahr, im Januar das Vorjahr. Vom 20. Dezember bis 15. Januar steht er als Tipp oben, und am 31. Dezember ab 18 Uhr gibt es einmal eine Benachrichtigung in Home Assistant und das Event `ladecockpit_notice` (`kind: year`); der Blueprint *notices on your phone* hat dafür einen eigenen Schalter. Abschalten mit `YEAR_NOTIFY=0`. Gehört zum Bereich *Statistiken*. Neue Felder `year_review` und `year_review_text` im Dashboard-JSON.
## 0.55.1 – 2026-12-10
- **Fehlerbehebung: Sensoren in Home Assistant blieben stehen.** Eine Schnellladung unter drei Minuten (etwa die eingelesene Electra-Ladung vom 05.12., 1,4 kWh in gut 2 Minuten) hat keine mittlere Ladeleistung. Der Vergleich *Vorheizen* brach daran ab, und mit ihm das Schreiben aller `sensor.ladecockpit_…` nach Home Assistant und das Dashboard. Solche Ladungen zählen jetzt im Vergleich mit, nur ohne Leistung; hat eine Gruppe gar keine, steht dort „–“.
## 0.55.0 – 2026-12-10
- **Bereiche ein- und ausblenden.** Die App kann inzwischen viel, und nicht jeder braucht alles. Drei Bereiche lassen sich jetzt ausblenden – in der Web-App über *Bereiche wählen* unten auf der Seite, in der Handy-App über das neue Symbol oben rechts:
  - *Kosten & Rechnungen*: Monatsüberblick, letzte Ladung mit Beleg, Preis-Radar, Ladeorte, Kostenverlauf, MultiPass, Abgleich mit Home Assistant und die Kostentipps. In der Handy-App verschwindet damit der Tab *Auswertung*; die Exporte (CSV, Fahrtenbuch, Sicherung) stehen dann unter *Ladevorgänge*.
  - *Auto & Automatik*: Ladefenster ändern, Reise-Knopf, Wächter-Modus je Ort, Akku-Verlust im Stand, Wann abstecken, Vorheizen, Mehrverbrauch, Reicht es bis morgen und der Ladeplan aus dem Kalender.
  - *Statistiken*: Akku-Gesundheit, Verbrauch nach Außentemperatur, Jahreszeiten, Rekorde, Fahrverhalten und Jahresvergleich. Sind Statistiken und Auto & Automatik aus, entfällt in der Handy-App der Tab *Statistiken*.
- Was ausgeblendet ist, verschwindet ganz, auch seine Tipps. Immer da bleiben das Auto mit dem Akku, *Nächster Ladestopp*, die Ladungen, die Exporte und die Einrichtung. Der Server speichert die Wahl, sie gilt also auf allen Geräten. Standard ist alles an.
- Ausblenden ändert nur die Ansicht: Automatiken (Ladelimit im Auto, Reise, Wächter) und Benachrichtigungen in Home Assistant laufen weiter, wie sie eingestellt sind. `sensor.ladecockpit_…` und `GET /api/ha` bleiben vollständig.
- Neu im Server: `GET`/`PUT /api/areas`; das Dashboard-JSON hat das Feld `areas` und lässt die Felder ausgeblendeter Bereiche weg.
## 0.54.0 – 2026-12-10
- **Klassische Ansicht in der Handy-App.** In den Einstellungen der Handy-App (Zahnrad) gibt es jetzt *Design: Klassisch / Dynamisch*, wie in der Fußzeile der Web-App. Die Wahl gilt für Web-App und Handy gemeinsam (`PUT /api/look`); die Handy-App folgt beim Laden dem Design des Servers. Klassisch sieht aus wie die Web-App: Weiß bzw. Schwarz mit grauen Karten, Blau für Aktionen, Grün für den Akku, hell oder dunkel wie das Handy. Dynamisch ist das bisherige Aussehen der Handy-App. Im Modus „Nur Handy“ merkt sich das Handy die Wahl selbst.
## 0.53.0 – 2026-12-09
- **Ladeplan aus dem Kalender.** Ladecockpit liest die Termine deiner Kalender in Home Assistant (`HA_ENT_CALENDAR`, eine oder mehrere `calendar.`-Entitäten, mit Komma getrennt) für die nächsten 7 Tage (`CALENDAR_DAYS`). Für jeden Termin mit Ort berechnet es die Strecke ab der Zone *Home* hin und zurück, den Akkubedarf mit deinem Verbrauch bei der aktuellen Temperatur und den voraussichtlichen Akkustand vorher (übliche Verbrauch pro Tag bis dahin, Termine nacheinander ohne Laden dazwischen). Reicht es nicht für die Untergrenze, steht oben ein Tipp („Termin „Kundentermin“ Freitag 09:30 in Hamburg: hin und zurück etwa 576 km, das braucht rund 98 % … Plane unterwegs einen Ladestopp ein.“ bzw. „lade vorher auf mindestens 74 %“), und etwa anderthalb Tage vorher gibt es einmal eine Benachrichtigung in Home Assistant und das Event `ladecockpit_notice` (`kind: calendar`); der Blueprint *notices on your phone* hat dafür einen eigenen Schalter. Die nächsten drei Termine mit Fahrt stehen unter *Nächster Ladestopp* (Web-App) und im Cockpit der Handy-App. Den Ort (nie den Titel) schlägt Ladecockpit bei OpenStreetMap nach (Nominatim, Route über OSRM; die Koordinate von *Home* auf etwa 100 m gerundet), jeden Ort nur einmal; `MAP_LOOKUP=0` schaltet die Kartendienste ab. Ohne Route zählt die Luftlinie mal 1,3. Abschalten der Benachrichtigung mit `CALENDAR_NOTIFY=0`. Neues Feld `calendar` im Dashboard-JSON.
## 0.52.0 – 2026-12-09
- **Reicht es bis morgen?** Ladecockpit schaut abends auf den nächsten Tag: deine übliche Strecke an diesem Wochentag (Ø der letzten 8 Wochen, Tage ohne Fahrt zählen mit), die Temperatur aus der Tagesvorhersage einer Wetter-Entität in Home Assistant (`HA_ENT_WEATHER`, sonst `HA_ENT_OUTSIDE_TEMP`, wenn das eine `weather.`-Entität ist, sonst der Schnitt der letzten 24 Stunden), dein Verbrauch bei dieser Temperatur aus *Verbrauch nach Außentemperatur* und der übliche Standverlust. Fiele der Akku unter die Untergrenze, steht ab 16 Uhr oben ein Tipp („Morgen fährst du meist 64 km, bei etwa −2 °C. Das braucht rund 17 % – du kämest mit 12 % an, unter deiner Untergrenze von 20 %. Heute noch laden?“), und ab 20 Uhr (`TOMORROW_HOUR`) gibt es einmal am Tag eine Benachrichtigung in Home Assistant und das Event `ladecockpit_notice` (`kind: tomorrow`) mit dem günstigsten Ladestopp, wenn Ladecockpit einen kennt. Der Blueprint *notices on your phone* schickt sie aufs Handy. Lädt das Auto gerade, bleibt es still. Abschalten mit `TOMORROW_NOTIFY=0`. Die Vorhersage fragt Ladecockpit höchstens einmal pro Stunde ab (`weather.get_forecasts`). Neues Feld `tomorrow` im Dashboard-JSON.
## 0.51.0 – 2026-12-09
- **Mehrverbrauch ohne Grund.** Ladecockpit rechnet die Außentemperatur aus deinem Verbrauch heraus: Aus deinen eigenen Tagen (bis zu einem Jahr, ohne die letzten drei Wochen) lernt es, wie der Verbrauch von der Temperatur abhängt, und sagt damit für die letzten 21 Tage voraus, was das Auto bei genau diesen Temperaturen hätte brauchen sollen. Braucht es mindestens 8 % mehr, gibt es einen Tipp: „Dein Tesla braucht seit 21 Tagen 12 % mehr, als die Außentemperatur (im Schnitt 3 °C) erklärt – etwa 0,90 € mehr pro 100 km. Häufige Gründe: zu wenig Reifendruck, Winterreifen, ein Dachträger, mehr Autobahn oder Heizen.“ Der Vergleich steht auch unter *Verbrauch nach Außentemperatur* (Web-App) und in den *Statistiken* der Handy-App. Braucht Akkustand, Kilometerstand und Außentemperatur aus Home Assistant. Neues Feld `drift` im Dashboard-JSON.
## 0.50.0 – 2026-12-09
- **Hat sich das Vorheizen gelohnt?** Neuer Bereich in Web-App und Handy-App (*Statistiken*): Schnellladungen bei Kälte (unter 10 °C außen, ohne Temperatur-Entität alle) mit und ohne vorgeheizten Akku im Vergleich – Ladungen, Minuten pro 10 % bis 50 % (aus dem Akkustand während der Ladung), Ø-Leistung und Außentemperatur. Als vorgeheizt zählt eine Ladung, wenn die Akkuheizung der Tesla-Integration in der Stunde davor mindestens 5 Minuten lief. Dazu, wie viele Minuten eine Ladung von 20 auf 70 % mit Vorheizen schneller war und was das Heizen im Schnitt gekostet hat (Laufzeit mal Leistung der Akkuheizung aus dem Standverlust, sonst 4 kW, zum Ø-Preis deiner Ladungen). Mit mindestens zwei Ladungen in jeder Gruppe gibt es einen Tipp. Ausgewertet wird ab dem Tag, seit dem Ladecockpit die Akkuheizung kennt. Neues Feld `preheat` im Dashboard-JSON.
## 0.49.0 – 2026-12-09
- **Rechtzeitig abstecken.** Aus deinen eigenen Schnellladungen (Ø ab 25 kW) und dem Akkustand, den Ladecockpit dabei ohnehin speichert, rechnet es aus, wie viele Minuten 10 % in jedem Bereich des Akkus dauern, und wo der Knick liegt: ab wie viel Prozent jedes Prozent mindestens doppelt so lange dauert wie im schnellsten Bereich. Der neue Bereich *Wann abstecken* (Web-App, Handy-App unter *Statistiken*) zeigt das Profil und den Rückblick auf die letzten 90 Tage: „Bei 6 von 11 Schnellladungen hast du über 65 % hinaus geladen, im Schnitt 14 min für 17 %. Im schnellen Bereich wären es 4 min gewesen.“ Beim Schnellladen steht unter der Akkuanzeige und oben als Tipp, wann der Knick erreicht ist („Ab 65 % wird es langsam: bis dahin noch 10 min, gegen 16:48“) – mit Navigationsziel auch, ab wie viel Prozent der Akku bis dorthin mit deiner Untergrenze und 3 % Reserve reicht. Ist der Punkt erreicht und das Ladelimit noch mindestens 3 % entfernt, gibt es einmal je Ladung eine Benachrichtigung in Home Assistant und das neue Event `ladecockpit_notice` (`kind: unplug`, `title`, `text`, `soc`, `knee`, `need`, `destination`). Der neue Blueprint *Ladecockpit – notices on your phone* schickt sie aufs Handy. Abschalten mit `UNPLUG_NOTIFY=0` (Option *Beim Schnellladen ans Abstecken erinnern*). Ladecockpit rechnet nur, es beendet kein Laden. Neues Feld `unplug` (`profile`, `review`, `live`) im Dashboard-JSON.
## 0.48.0 – 2026-12-09

- **Wächter-Modus je Ort, auf Wunsch automatisch.** An sicheren Orten – Zonen von Home Assistant wie *Home* oder *Arbeit* mit der Tiefgarage – schaltet Ladecockpit den Wächter-Modus aus, überall sonst ein. Einstellen in der Web-App und in der Handy-App unter *Akku-Verlust im Stand* → *Wächter-Modus je Ort* (oder `SENTRY_AUTO=1` und `SENTRY_SAFE_ZONES=home, Arbeit`); zur Auswahl stehen die Zonen aus Home Assistant. Standard aus.
- Den Ort liest Ladecockpit aus dem Standort-Tracker der Tesla-Integration (`device_tracker.…_standort`), geschaltet wird `switch.turn_on`/`turn_off` auf dem Wächter-Schalter – nur über Home Assistant, nie direkt bei Tesla. Das passiert einmal je Abstellen, meist innerhalb von 10 Minuten nach dem Parken (so oft fragt die Integration das Auto ab), nie während der Fahrt. Schaltest du den Wächter danach von Hand um, bleibt das bis zum nächsten Abstellen.
- **Ohne Empfang (Tiefgarage)** erreicht kein Befehl das Auto. Ladecockpit weckt es dann nicht immer wieder, sondern versucht es erst, wenn das Auto sich wieder meldet – und nur, wenn es dann noch am selben Ort steht; fährt es schon, entfällt der Befehl. Damit der Wächter in einer Tiefgarage ohne Empfang sicher aus ist, den Ort zusätzlich in der Tesla-App ausschließen (Wächter-Modus → Zuhause/Arbeit/Favoriten ausschließen); der Dialog sagt das auch.
- Die Zeile erscheint nur, wenn Home Assistant Wächter-Schalter und Standort des Autos hat. Neu im Server: `GET`/`PUT /api/sentry-auto`.

## 0.47.0 – 2026-12-09

- **Reise-Knopf: einmal auf 100 % laden.** Unter der Akkuanzeige (Web-App) bzw. in der Akkukarte (Handy-App) steht *Reise: auf 100 % laden*. Ein Tipp stellt das Ladelimit im Auto über die Tesla-Integration von Home Assistant auf 100 % (`number.set_value` auf der Ladelimit-Entität, wie beim Ladefenster). Nach der Fahrt stellt Ladecockpit es von selbst zurück – auf das Ladelimit der Jahreszeit, wenn *Ladelimit auch im Auto setzen* an ist, sonst auf das Limit, das vorher im Auto stand.
- „Nach der Fahrt“ heißt: Das Auto hat seit dem Tipp geladen (mindestens 3 Prozentpunkte mehr oder 97 %; war es schon so voll, zählt das) und ist danach mindestens 5 km gefahren. Die 100 % gelten also für die Abfahrt; am Supercharger unterwegs und über Nacht am Hotel lädt das Auto wieder bis zum normalen Limit, und nach einer kurzen Fahrt lädt es daheim nicht noch einmal auf 100 %. Für eine lange Rückfahrt einfach noch einmal tippen. Fährst du nicht los, endet die Reise nach 3 Tagen, damit der volle Akku nicht lange steht. *Reise beenden* stellt sofort zurück.
- Steht das Auto beim Tipp oder beim Zurückstellen ohne Empfang (Tiefgarage), holt Ladecockpit es nach, sobald das Auto sich wieder meldet, ohne es bis dahin immer wieder zu wecken; so lange steht ein Tipp im Cockpit. Solange eine Reise läuft, stellt der Wechsel der Jahreszeit nichts um und der Hinweis „anderes Ladelimit im Auto“ entfällt.
- Der Knopf erscheint nur, wenn Home Assistant die Ladelimit-Entität hat; ohne Tipp schreibt Ladecockpit nichts ins Auto. API: `POST /api/trip` startet, `DELETE /api/trip` beendet; das Dashboard-JSON hat `status.trip` und `status.trip_available`, `sensor.ladecockpit_battery` das Attribut `trip`.

## 0.46.0 – 2026-12-09

- **Ladefenster nach Jahreszeit, direkt in der App einstellbar.** Unter der Akkuanzeige (Web-App) und beim Ladelimit (Handy-App) öffnet ein Tipp auf das Ladefenster den Dialog *Ladefenster*: Untergrenze und Ladelimit, dazu auf Wunsch ein eigenes Fenster für den Winter mit frei wählbaren Monaten (Standard November bis März) – z. B. Winter 20–80 %, Sommer 15–75 %. Der Server speichert die Werte; sie gehen vor den Umgebungsvariablen, ein Neustart ist nicht nötig.
- Die Untergrenze der Jahreszeit steuert „Bald laden“, die Ladestopp-Prognose, die Warnung bei Navigation und die Akkufarbe. Web-App und Handy-App zeigen „Winter: Ladefenster 20–80 %“. Lädt das Auto auf ein anderes Ladelimit als eingestellt, erscheint ein Tipp.
- **Auf Wunsch stellt Ladecockpit das Ladelimit auch im Auto um.** Der Schalter *Ladelimit auch im Auto setzen* im Dialog (oder `SOC_TARGET_TO_CAR=1`) gibt das Limit der Jahreszeit über die Tesla-Integration von Home Assistant ans Auto (`number.set_value` auf der Ladelimit-Entität) – beim Speichern und beim Wechsel der Jahreszeit; die Tesla-App zeigt dann dasselbe. Dazwischen bleibt ein von Hand gewähltes Limit (z. B. 100 % für eine Reise) unangetastet. Steht das Auto ohne Empfang (Tiefgarage) oder ist es sonst nicht erreichbar, wartet Ladecockpit und holt das Umstellen nach, sobald das Auto sich wieder meldet – ohne es bis dahin immer wieder zu wecken (das kostet bei Tesla Guthaben); so lange steht ein Tipp im Cockpit. Der Schalter ist aus, solange du ihn nicht einschaltest, und erscheint nur, wenn Home Assistant die Ladelimit-Entität hat. Direkt an Tesla schickt Ladecockpit weiterhin keine Befehle.
- **Auto länger ohne Empfang (Tiefgarage): kein Fehlalarm mehr.** Meldet sich das Auto nicht, stand bisher schon nach zwei Stunden „Tesla-Integration hängt“ im Cockpit, `binary_sensor.ladecockpit_problem` ging an und Home Assistant benachrichtigte. Jetzt zeigt Ladecockpit ruhig „nicht erreichbar seit …, vermutlich ohne Empfang“, den letzten Stand und – ab einem halben Tag – den aus deinem üblichen Standverlust geschätzten Akkustand, mit Hinweis, wenn er unter die Untergrenze fallen dürfte. Ein Problem mit Benachrichtigung wird daraus erst nach 24 Stunden (`CAR_OFFLINE_ALERT_H`, `0` = nie). Ladungen und Rechnungen kommen in der Zeit weiter von Tesla; Kilometerstand und Ladelimit holt Ladecockpit nach, sobald das Auto sich meldet.
- Wer lieber Variablen setzt: `SOC_FLOOR_WINTER`, `SOC_TARGET_WINTER`, `SOC_TARGET_TO_CAR` und `WINTER_MONTHS` (z. B. `11-3` oder `12,1,2`) neben `SOC_FLOOR`/`SOC_TARGET`. Ohne Winterwerte bleibt alles wie bisher.
- In Home Assistant trägt `sensor.ladecockpit_battery` dazu `season`, `season_target` und `battery_floor`.
- Weboberfläche, Design „Dynamisch“: Die Zeilen unter den Ladeanzeigen (Ladefenster, Navigation, Vorkonditionierung) lagen übereinander und stehen jetzt untereinander; der Dialog *Betreiber zuordnen* hat dort jetzt denselben Rahmen wie im klassischen Design.

## 0.45.0 – 2026-12-08

- **Handy-App: helles Thema.** Die App folgt der Systemeinstellung (hell oder dunkel).
- **Handy-App: verständliche Fehler bei der Tesla-Anmeldung.** Statt des rohen Fehlertexts steht dort, was los ist und was hilft – keine Verbindung, Zeitüberschreitung oder eine unerwartete Antwort.
- **Handy-App: größere Schrift.** Texte mit 9 bis 11 Punkt sind auf 12 angehoben. In der Verbindungskarte steht der Datenstand jetzt unter der Zusammenfassung statt daneben.
- **Handy-App: Reichweiten-Verlauf für die Sprachausgabe.** Der gewählte Wert wird vorgelesen, Wischen wechselt zum Nachbarpunkt.
- Weboberfläche: die drei kleinsten Textstile sind etwas größer. Sonst ist der Server unverändert.

## 0.44.0 – 2026-12-07

- **Handy-App: Modus „Nur Handy“ (Vorschau).** Ladecockpit läuft jetzt auch ganz ohne Server und ohne Home Assistant. In den Verbindungseinstellungen führt *Nur Handy, ohne Server (Vorschau)* zur Tesla-Anmeldung (Client ID der eigenen Tesla-Developer-App, Secret optional); danach *Ladecockpit nur auf dem Handy nutzen* einschalten. Die App holt die Ladehistorie selbst bei Tesla, beim ersten Mal ganz, danach die letzten 30 Tage, von sich aus höchstens einmal pro Stunde und beim Ziehen zum Aktualisieren höchstens alle 2 Minuten (je Seite eine Tesla-Anfrage, etwa 0,002 $). Ladungen und Rechnungs-PDFs liegen auf dem Handy, die Anmeldung im geschützten Speicher. Daraus rechnet die App wie der Server: Monat und Monatsverlauf, Preis-Radar (gesamt und je Standort), Standorte, MultiPass (aus Rechnungsnummer, Betreibername und Preis), Gutschriften, Blockiergebühren, Gesamtwerte, Ladungen mit Suche, Jahresauswahl und einige Tipps. Rechnungen öffnen sich als PDF zum Teilen, der CSV-Export funktioniert. Noch nicht ohne Server: Akku, Kilometerstand und alles, was daraus folgt (Ladestopp-Prognose, Strecke, Kosten pro 100 km, Standverlust, Akku-Gesundheit, Fahrtenbuch), Ladekurve, Monats- und Jahres-PDF, Rechnungs-ZIP, Datensicherung und Betreiber-Zuordnung. Ausschalten verbindet wieder mit dem Server; *Auf dem Handy gespeicherte Ladungen löschen* räumt auf.
- Der Testmodus aus 0.38.0 ist in dieser Seite aufgegangen (*Verbindung testen*).
- Der Server ist unverändert.

## 0.43.2 – 2026-12-07

- **Verbrenner-Vergleich und Kosten pro 100 km korrigiert.** Bisher galten alle Ladungen eines Monats als Preis der im Monat gefahrenen Strecke. Am Monatsanfang ergab das Unsinn: 52,5 kWh für 72 km waren 33,51 € pro 100 km und „Gespart −13,42 €“, obwohl der Strom größtenteils für spätere Fahrten geladen war. Jetzt kosten 100 km den Verbrauch (kWh pro 100 km aus bis zu einem Jahr Laden und Fahren, ab 500 km) zum Durchschnittspreis der Ladungen des Monats. Gilt für Monatsübersicht, Monatsverlauf, Handy-App und Home Assistant. Die letzten 30 Tage rechnen mit demselben Verbrauch, aber zum Durchschnittspreis der Ladungen dieser 30 Tage, damit der Wert am Monatsanfang nicht an wenigen Ladungen hängt.

## 0.43.1 – 2026-12-07

- **Fahrtenbuch mit genauen Zeiten.** Abfahrt und Ankunft kommen jetzt aus der Fahrstufe (P oder nicht), die Ladecockpit seit 0.31.0 mitschreibt, statt aus dem Kilometerstand, den Tesla nur alle paar Minuten meldet. Ein Halt von wenigen Minuten unterwegs gehört weiter zur Fahrt. Fahrten mit nur einem Kilometerstand (lange Funkstille) bekommen so auch ihre Abfahrt. Ohne Fahrstufe bleibt es wie bisher.
- Der Zähler der Tesla-Abfragen löscht Einträge, die älter als gut ein Jahr sind; bisher wuchs er unbegrenzt.
- Demo: Die Ladekurve funktioniert für jede Kennung einer Ladung.

## 0.43.0 – 2026-12-06

- Interaktive Akku-Verlaufsdiagramme mit Zeitraumfilter (30 Tage, 90 Tage, 12 Monate oder gesamter Verlauf).
- Weitere mobile Statistikdiagramme: Verbrauch nach Außentemperatur, Winter-/Sommervergleich, Fahrstrecke nach Wochentag und Fahrten nach Streckenlänge.

## 0.42.0 – 2026-12-06

- **Verbrenner-Vergleich abgesichert.** Die Mindestfahrstrecke von 100 km wird auch bei veralteten oder widersprüchlichen API-Werten in Web-App, Handy-App und Home Assistant eingehalten.
- Versionsstände von Anwendung, Integration und Add-on auf 0.42.0 abgestimmt.

## 0.41.0 – 2026-12-06

- **Handy-App: eigener Statistik-Tab.** Akku-Gesundheit, Verbrauch nach Außentemperatur, Winter-/Sommervergleich, Standverlust, Bestwerte und Fahrverhalten werden aus denselben Dashboard-Daten wie in der Weboberfläche angezeigt.


# Changelog

## 0.40.0 – 2026-12-06

- Import von Electra-Laderechnungen per PDF-Upload und optional automatischem IMAP-Abruf.
- Externe Ladevorgänge werden als eigener Anbieter (network: direct) in Web-App, mobiler App, CSV, Monatsauswertung und Home Assistant berücksichtigt.
- Tesla-Abgleich bleibt auf Tesla-Ladevorgänge begrenzt; Rechnungsimporte werden anhand der Rechnungsnummer dedupliziert.


## 0.39.1 – 2026-12-05

- **Ladeende kommt schneller an.** Die Tesla-Integration in Home Assistant fragt das Auto nur alle 10 Minuten ab. Ladecockpit las deshalb nach dem Abstecken am Schnelllader noch bis zu 10 Minuten „lädt · 49 kW“, obwohl das Auto längst abgesteckt war. Jetzt bittet Ladecockpit Home Assistant beim Schnellladen (ab 25 kW oder 0 kW bei „lädt“) alle 2 Minuten um eine Abfrage (`homeassistant.update_entity` auf `HA_ENT_CHARGING`). Das Ladeende steht so nach höchstens etwa 2 Minuten im Cockpit, und die Rechnung wird entsprechend früher geholt. An der Wallbox bleibt es beim Takt der Integration. Jede Abfrage kostet bei Tesla etwa 0,002 $, eine halbe Stunde am Supercharger also rund 0,03 $; nach 2 Stunden Laden hört Ladecockpit auf. Einstellbar mit `CHARGE_REFRESH_SECONDS` (Option *Beim Schnellladen abfragen alle*), mindestens 60, `0` schaltet ab.

## 0.39.0 – 2026-12-05

- **Hängt die Tesla-Integration, sagt Ladecockpit es.** Liefert Home Assistant zwei Stunden lang für Akku, Reichweite und Kilometerstand nur „unbekannt“, hängt meist die Tesla-Integration. Dann steht oben in Web-App und Handy-App ein Tipp, `binary_sensor.ladecockpit_problem` geht mit `kind: car_stale` an, und Home Assistant bekommt einmal eine Benachrichtigung mit dem Hinweis, die Integration neu zu laden. Kommen wieder Werte, verschwindet beides. Ein schlafendes Auto behält in HA seine letzten Werte und löst nichts aus. Neues Feld `sync.car_stale_since` im Dashboard-JSON.
- **Standverlust ohne Lücken.** Standzeiten, in denen Home Assistant meist gar keinen Zustand vom Auto hatte, zählen nicht mehr zur Aufteilung nach Verbrauchern. Bisher landete so ein Ausfall als großer Anteil „ohne Empfang“ in der Aufteilung. Die Akku-Verluste selbst zählen weiter. Neues Feld `standby.drain.skipped`.
- **Verbrauch in Home Assistant über 30 Tage.** `sensor.ladecockpit_consumption` zeigt jetzt die abgerechneten kWh pro 100 km der letzten 30 Tage. Bisher war es der laufende Monat, der in den ersten Tagen „unbekannt“ blieb (unter 50 km) und stark schwankte, weil eine Ladung kurz vor Monatsende nur für die Fahrten danach zählte. Der Monatswert steht weiter als Attribut `month_kwh_per_100` da, dazu `month_distance`, `distance_30_days` und `cost_per_100_30_days`. Neues Feld `month.last_30` im Dashboard-JSON.
- Intern: Alle Python-Pakete, auch die indirekt genutzten, stehen jetzt mit fester Version in `requirements.txt` (erzeugt aus `requirements.in` mit `tools/lock-requirements.sh`). Tests und Image bauen so mit denselben Versionen; bei 0.38.0 hatte das Image ein neueres opentelemetry-api als die Tests. Außerdem startet die CI jedes gebaute Image und ruft Gesundheitscheck, Seite und Dashboard auf, und ein Release veröffentlicht das Image erst nach diesem Probestart.

## 0.38.1 – 2026-12-04

- **Fehlerbehebung: Ladecockpit 0.38.0 lief nicht.** Im Image von 0.38.0 steckte opentelemetry-api 1.46.0, das FastAPI 0.165 nicht verträgt. Jede Anfrage endete mit „500 Internal Server Error“, auch die Web-App, die Handy-App und der Gesundheitscheck. opentelemetry-api ist jetzt auf 1.45.3 festgelegt.

## 0.38.0 – 2026-12-04

- **Handy-App: Testmodus „Tesla direkt, ohne Server“.** Ein erster Schritt zu einer Handy-App, die ohne Ladecockpit-Server und ohne Home Assistant auskommt. In den Verbindungseinstellungen öffnet *Test: Tesla direkt, ohne Server* eine eigene Seite: Client ID (und optional Secret) der eigenen Tesla-Developer-App eintragen, *Bei Tesla anmelden*, danach *Ladehistorie abrufen*. Die Anmeldung läuft per PKCE im Browser des Handys. Mit der Weiterleitungs-Adresse `http://localhost:8077/auth/callback`, die die meisten Developer-Apps für Ladecockpit schon haben, nimmt die App die Rückmeldung von Tesla selbst an; klappt das nicht, fügt man die Adresse aus dem Browser (mit `code=`) ein. Angezeigt werden die Zahl der Ladungen und die neuesten zehn mit Ort, kWh und Betrag, bei einem Fehler Teslas HTTP-Status und Meldung. Der Test soll klären, ob Tesla die Anmeldung vom Handy und – bei einer Open-Source-App ohne Secret – die Ladehistorie freigibt. Er liest nur die Ladehistorie, speichert die Anmeldung im geschützten Speicher des Handys und berührt weder den Server noch das Cockpit.
- Der Server ist unverändert.

## 0.37.0 – 2026-12-04

- **Vorkonditionierung im Cockpit.** Heizt das Auto im Stand den Akku vor oder klimatisiert es den Innenraum vor, steht das im Auto-Block der Web-App und der Handy-App: „Akku und Innenraum werden vorkonditioniert · innen 15 → 21 °C“ (oder „Akku wird vorgeheizt“, „Innenraum wird vorklimatisiert“). Auch per Tesla-App eingeschaltetes Klima zählt, außer es sitzt jemand im Auto. Ladecockpit liest dafür aus der Tesla-Integration in Home Assistant die Entitäten *Vorkonditionierung*, *Batterieheizung*, *Klima*, *Innentemperatur* und *Benutzer anwesend* (Tesla Fleet, Teslemetry oder Tessie; sie müssen in HA aktiviert sein). Der Hinweis erscheint nur, solange das Auto wach ist und in P steht – beim Fahren ist die Klimaanlage normal, und schläft das Auto, zeigt HA oft noch den letzten Wert. Ladecockpit steuert nichts. Neues Feld `vehicle.conditioning` im Dashboard-JSON.

## 0.36.0 – 2026-12-04

- **Handy-App: Widget für den Startbildschirm (Android).** Akku, Ladezustand („Lädt · 104 kW“ oder das Ladelimit), Kosten und Ladungen des Monats und bis wann du laden solltest, auf einen Blick. Ein Tipp öffnet die App. Das Widget zeigt den Stand, den die App zuletzt geladen hat („Stand 07:05“), denn das Passwort für den Server bleibt im geschützten Speicher der App. Hinzufügen: lange auf den Startbildschirm drücken → *Widgets* → *Ladecockpit*.
- Der Server ist unverändert.

## 0.35.0 – 2026-12-04

- **Fahrtenbuch.** Unter *Export* gibt es je Jahr und je Monat ein Fahrtenbuch als CSV (`/api/logbook/2026.csv`, `/api/logbook/2026-11.csv`): jede Fahrt mit Datum, Abfahrt, Ankunft, Kilometerstand bei Abfahrt und Ankunft und Strecke, dazu leere Spalten für Ziel, Zweck und Notiz und die Summe. Die Fahrten kommen aus dem Kilometerstand, ohne zusätzliche Tesla-Abfragen; liegt für eine Fahrt nur ein Messwert vor (lange Funkstille), bleibt die Abfahrt leer. Es ist eine Hilfe für die Abrechnung mit dem Arbeitgeber, kein vom Finanzamt anerkanntes elektronisches Fahrtenbuch. In der Handy-App unter *Berichte & Export* (*Fahrtenbuch 2026*, mit Vorschau und Teilen).
- **Laden am Navigationsziel.** Ist im Auto ein Ziel gesetzt und steht dort ein Supercharger, an dem du schon geladen hast, steht oben ein Tipp: „Am Ziel Hamburg kennst du den Supercharger Hamburg-Ost: Ø 0,41 € pro kWh, am günstigsten nachts (0–6 Uhr, 0,36 €).“ Kommt das Auto unter deiner Untergrenze (`SOC_FLOOR`) an, sagt der Tipp das zuerst. Verglichen wird der Ort im Ziel mit deinen Standorten, denn die Tesla-Integration liefert das Ziel nur als Text. Neues Feld `route_charge` im Dashboard-JSON.

## 0.34.0 – 2026-12-04

- **Ladekurve.** Zu jeder Ladung zeigt Ladecockpit, wie die Leistung über die Minuten verlief, dazu den Akkustand: in der Web-App unter *Letzte Ladung*, in der Handy-App in den Details jeder Ladung („Spitze 150 kW · Ø 108 kW · 20–70 %“). So sieht man, ob ein kalter Akku, eine geteilte oder gedrosselte Säule oder das normale Abflachen ab etwa 50–60 % gebremst hat. Während das Auto lädt, speichert Ladecockpit dafür die Ladeleistung (`HA_ENT_CHARGE_POWER`) etwa alle 10 Sekunden; für ältere Ladungen nimmt es den Verlauf aus Home Assistant (meist die letzten 10 Tage). Neuer Endpunkt `GET /api/session/<id>/curve`.
- **Standverlust-Alarm.** Hat das Auto beim letzten Parken mindestens 3 % Akku am Tag verloren oder ist es dabei mindestens 8-mal aufgewacht, steht oben ein Tipp mit dem Hauptverursacher („Beim letzten Parken hat dein Tesla 4,2 % Akku in 14 Stunden verloren – 7,2 % am Tag. Etwa 80 % davon gingen auf den Wächter-Modus.“), und Home Assistant bekommt einmal je Standzeit eine Benachrichtigung und das Event `ladecockpit_standby_alert` (Felder `start`, `end`, `hours`, `pct`, `pct_day`, `kwh`, `wakes`, `cause`, `cause_share`, `title`, `text`). Die Schwelle stellst du mit `STANDBY_ALERT_PCT` ein (Option *Standverlust-Alarm ab*); 0 schaltet ab.

## 0.33.0 – 2026-12-04

- **Seltene Bereiche zugeklappt.** Die Web-App ist lang. Akku-Gesundheit, Verbrauch nach Temperatur, Jahreszeiten, Rekorde, *So fährst du*, Vorjahresvergleich und Abgleich sind jetzt zu, bis du sie öffnest; ein Tipp auf die Überschrift klappt auf und zu. Standverlust, MultiPass, Export und System lassen sich ebenso zuklappen. Der Browser merkt sich deine Wahl. Die Sprungleiste und die Knöpfe an den Tipps öffnen ihr Ziel. Beim Drucken ist alles offen.
- **Handy-App: Wischen zwischen den Tabs.** Nach links oder rechts wischen wechselt zwischen *Cockpit*, *Ladevorgänge* und *Auswertung*. Diagramme und Tabellen, die selbst waagrecht scrollen, gehen vor.
- **Handy-App: Cockpit auf einen Blick.** Unten im Auto-Block stehen jetzt Kosten, Ladungen und Ø-Preis des Monats, so passen Akku, Ladeende und Kosten auf den ersten Bildschirm. Der Verbindungsstand steht nur noch oben, wenn etwas nicht stimmt (keine Verbindung, letzter gespeicherter Stand, Tesla- oder Home-Assistant-Fehler), sonst unten im Cockpit.
- Intern: Die Web-App liegt in `app/static/web` (Gerüst, drei CSS-Dateien und das Skript in Abschnitten) statt in einer 3.400-Zeilen-Datei; ausgeliefert wird weiter eine einzige Seite. Die Handy-App ist von einer 4.000-Zeilen-`main.dart` auf eine Datei je Tab aufgeteilt. In der Bedienung ändert das nichts.
- `.env.example`: `HA_POLL_SECONDS=30` (der Standard seit 0.26.0).

## 0.32.0 – 2026-12-04

- **Jahresübersicht mit Kilometern.** Ist eine Entität für den Kilometerstand eingetragen, zeigt die Jahresübersicht je Monat die gefahrene Strecke und was 100 km gekostet haben – auch für Monate, in denen nur gefahren oder zu Hause geladen wurde. Unter der Tabelle steht die Strecke des Jahres: „Gefahrene Strecke: 13.272 km · 7,87 EUR pro 100 km · 21,7 kWh pro 100 km“, darunter, was dafür gezählt hat (alles Laden des Jahres, Rechnungen und Laden zu Hause). Ladecockpit hebt Kilometerstände gut ein Jahr auf; beginnen sie erst im Laufe des Jahres, heißt es „Gefahrene Strecke seit 15.03.2026“, und es zählt nur das Laden ab diesem Tag. Ohne Kilometerstand bleibt die Jahresübersicht, wie sie war.
- Das Monats-PDF nennt neben der gefahrenen Strecke jetzt auch die Kosten und kWh pro 100 km.
- **Strecke in den Gesamtwerten.** Die Karte *Gesamt* der Handy-App zeigt die gefahrene Strecke seit der ersten Ladung, die Kosten und den Verbrauch pro 100 km; in der Web-App stehen Strecke und Kosten pro 100 km über *Alle Ladungen*. Gezählt wird ab dem letzten Kilometerstand vor der ersten Ladung. Beginnen die Kilometerstände erst später, steht „Strecke gemessen seit …“ bzw. „ab …“ dabei. Neu im Dashboard unter `totals`: `distance`, `distance_since`, `per_100`, `kwh_per_100`.

## 0.31.0 – 2026-12-03

- **Ladelimit aus dem Auto.** Kennt Home Assistant das Ladelimit (Entität *Ladelimit* der Tesla-Integration), nimmt Ladecockpit es statt der Einstellung `SOC_TARGET`: Akkuanzeige, Ladefenster („Ladelimit aus dem Auto“), Countdown und Ladeprognose. Ist das Auto offline, gilt der letzte Wert.
- **Ladestrom und Phasen.** Beim Laden steht unter der Akkuanzeige z. B. „16 A · 3 Phasen“, bekommt das Auto weniger als angefragt „11 von 16 A“.
- **Navigation.** Ist im Auto ein Ziel gesetzt, zeigt das Cockpit „Unterwegs nach … · Ankunft mit x % · in y min“ – in der Web-App und in der Handy-App.
- **Reifendruck.** Warnt das Auto vor zu niedrigem Reifendruck, steht oben in den Tipps, welcher Reifen mit wie viel Druck – zu wenig Druck kostet Reichweite.
- **Standverlust genauer.** Meldet das Auto im Stand seine Leistung, während nur Klima, Kabinenschutz oder Akkuheizung läuft, ersetzt der gemessene Wert den Richtwert („≈ 4,0 kW vom Auto gemessen“). Die Fahrstufe P zeigt Abstellen und Losfahren auf die Minute statt nur über die Kilometerstände.
- Alle Werte findet Ladecockpit selbst im Entitätsregister von Home Assistant (Tesla Fleet, Teslemetry, Tessie); sie kosten keine zusätzlichen Tesla-Abfragen. Neues Feld `vehicle` und `status.target_source` im Dashboard-JSON. Befehls-Entitäten (Knöpfe, Fenster, Sitzheizung …) bleiben ungenutzt.

## 0.30.3 – 2026-12-03

- **Handy-App: interne und externe Adresse.** Die beiden Felder heißen jetzt *Externe Adresse (unterwegs)* und *Interne Adresse (Heimnetz, optional)*. Die App erkennt weiter selbst, ob das Handy im WLAN oder über mobile Daten unterwegs ist, und nimmt die passende Adresse. Neu: Ist die interne Adresse ein Name, dem man das Heimnetz nicht ansieht (etwa `http://ladecockpit.fritz.box:8077`), gilt sie trotzdem als Heimnetz-Adresse.
- Der Server ist unverändert.

## 0.30.2 – 2026-12-03

- **Handy-App: zwei Adressen, zu Hause und unterwegs.** In den Verbindungseinstellungen gibt es ein zweites, optionales Feld *Zweite Adresse*, etwa die Heimnetz-Adresse (`http://192.168.…:8077`) neben der Tailscale-Adresse (`https://….ts.net`). Im WLAN versucht die App zuerst die Heimnetz-Adresse, über mobile Daten zuerst die andere. Antwortet die erste nicht innerhalb von 6 Sekunden, nimmt die App die zweite und bleibt für Rechnungen, Berichte und Bilder bei der Adresse, die geantwortet hat. Ein falsches Passwort löst keinen Wechsel aus. Wer nur eine Adresse einträgt, merkt keinen Unterschied.
- **Handy-App: Hinweis auf Tailscale.** Erreicht die App den Server nicht (Zeitüberschreitung oder nicht erreichbar), sagt sie jetzt, was wahrscheinlich fehlt: Ist eine Adresse aus dem Heimnetz eingetragen (etwa `http://192.168.…:8077`) und das Handy über mobile Daten unterwegs, erklärt sie, dass diese Adresse nur im WLAN zu Hause funktioniert, und verweist auf Tailscale und die Tailscale-Adresse des Servers. Ist eine Tailscale-Adresse eingetragen (100.64.0.0/10 oder `*.ts.net`) und Tailscale auf dem Handy aus, bittet sie, Tailscale einzuschalten. Die App erkennt WLAN, mobile Daten und VPN an den Netzwerkschnittstellen des Handys und braucht dafür keine neue Berechtigung. Verrät das System nichts, kommt bei einer Heimnetz-Adresse ein vorsichtiger Hinweis („Bist du unterwegs?“).
- Der Server ist unverändert.

## 0.30.1 – 2026-12-03

- **Für welche Autos die App ist.** Unter dem Namen steht jetzt „Ladekosten und Rechnungen für Tesla Model S, 3, X und Y“: in der Kopfzeile der Web-App, im Cockpit der Handy-App, in der Beschreibung der Home-Assistant-App und in der README. Der Name bleibt Ladecockpit, denn die Fleet-API-Vereinbarung von Tesla verbietet „Tesla“ im Namen einer App (§ 7) und erlaubt es nur als Kompatibilitätshinweis zusammen mit den Modellnamen (§ 14.4).
- Am Handy war der Untertitel der Web-App bisher ausgeblendet. Jetzt steht er dort in einer eigenen Zeile unter dem Namen.
- Sonst ändert sich nichts.

## 0.30.0 – 2026-12-03

- **Wofür der Akku im Stand Strom braucht.** Unter *Akku-Verlust im Stand* steht jetzt, wie sich der Verlust auf Wächter-Modus, Klima und Vorklimatisieren, Überhitzungsschutz der Kabine, Akkuheizung, Schlaf, *wach ohne erkennbaren Grund* und *ohne Empfang* verteilt – in Prozent, kWh pro Tag, Kosten im Monat und Stunden am Tag, dazu wie oft das Auto im Stand geweckt wurde und eine aufklappbare Liste der letzten Standzeiten. Tesla gibt keinen Verbrauch je Verbraucher heraus; Ladecockpit schätzt ihn aus den Zuständen in Home Assistant: Für jede Standzeit zählt es die Stunden je Zustand und verteilt den gemessenen Verlust mit typischen Leistungswerten, ab 10 Standzeiten mit Werten aus deinen eigenen Daten. Was das Auto wach hält, trägt auch das wache Grundrauschen.
- Die Zustände sucht Ladecockpit selbst im Entitätsregister von Home Assistant (Tesla Fleet, Teslemetry, Tessie; beim Auto der Akkustand-Entität), stündlich neu. Fehlen Entitäten oder sind sie deaktiviert, sagen Web-App und Handy-App, welche man einschalten soll. Beim ersten Start kommen die letzten 10 Tage aus dem Verlauf von Home Assistant. Neue Umgebungsvariable `HA_ENT_DRAIN` für Entitäten, die die Suche nicht findet.
- Der Standverlust-Tipp nennt den größten Verbraucher, wenn er mindestens ein Viertel ausmacht (z. B. „etwa 48 % davon gehen auf den Wächter-Modus“). Neues Feld `standby.drain` im Dashboard-JSON, Attribut `standby_split_pct` an `sensor.ladecockpit_consumption`.
- **Handy-App:** neue Karte *Akku-Verlust im Stand* in der Auswertung mit der Aufteilung; der Standverlust-Tipp springt dorthin.

## 0.29.0 – 2026-12-03

- **ntfy entfernt.** Die Push-Nachrichten über ntfy sind raus: die Optionen `NTFY_URL` und `NTFY_TOKEN` (im Add-on *Push aufs Handy (ntfy-Thema)* und *ntfy-Zugangstoken*), die Zeile *Push aufs Handy (ntfy)* mit *Testnachricht senden* in der Web-App und der Endpunkt `/api/push/test`. Neue Rechnungen, Probleme und der Monatsbericht kommen weiter über Home Assistant (Event, Benachrichtigung, Blueprint). Ohne Home Assistant gibt es keinen Monatsbericht mehr als Nachricht; er steht wie bisher in der Web-App und im Monats-PDF. Ein noch gesetztes `NTFY_URL` wird einfach ignoriert.
- Die Handy-App ist unverändert.

## 0.28.3 – 2026-12-03

- **Betreiber an Autobahn-Adressen.** Auf manchen MultiPass-Rechnungen steht als Straße die Autobahn, etwa „Rijksweg 15 4“ (Hausnummer 4 an der A15 bei Ridderkerk). OpenStreetMap fand dafür nur die Autobahn irgendwo auf ihrer Länge, und der Betreiber blieb unbekannt. Jetzt fragt Ladecockpit zusätzlich mit der letzten Zahl als Hausnummer und, in den Niederlanden, nach der Postleitzahl, die dort fast auf die Straße genau ist. Die genaue Postleitzahl zählt vor einer Straße ohne Hausnummer.
- Alle Stationen, für die die Karte bisher keinen Betreiber fand, werden beim nächsten Abgleich noch einmal gesucht (höchstens 8 Adressen je Abgleich). Im Log steht, wenn eine Adresse nur über die Postleitzahl gefunden wurde.
- Die Handy-App ist unverändert.

## 0.28.2 – 2026-12-01

- **Meldungen bleiben lesbar.** Die Meldung am unteren Rand der Weboberfläche stand immer 3,6 Sekunden, auch wenn sie einen langen Fehlertext trug. Jetzt richtet sich die Dauer nach der Länge (3,6 bis 9 Sekunden).
- **Fehler sind als Fehler zu erkennen.** Schlägt etwas fehl (Speichern, Abruf, Sicherung, Download), ist die Meldung rot und wird von Vorleseprogrammen sofort angesagt. Bisher sah sie aus wie eine Erfolgsmeldung.
- Die Handy-App ist unverändert.

## 0.28.1 – 2026-12-01

- **Sprungleiste.** Die Weboberfläche hat oben eine Leiste mit den Bereichen der Seite (Auto, Monat, Tipps, Preise, Standorte, Kosten, Akku, Fahren, Ladungen, System). Sie bleibt beim Scrollen stehen, springt zum Bereich und zeigt, wo du gerade bist. Auf dem Handy ist die Seite über zehn Bildschirme lang; bisher half nur Scrollen.
- **Schneller.** Die Seite und die Daten werden komprimiert übertragen: rund 55 KB statt 215 KB je Aufruf.
- Die Handy-App ist unverändert.

## 0.28.0 – 2026-11-29

- **Standverlust.** Neuer Bereich *Akku-Verlust im Stand*: wie viel Akku dein Tesla beim Parken verliert, in Prozent und kWh pro Tag und als Kosten im Monat (zum Ø-Preis deiner Ladungen), dazu die Standzeit mit dem höchsten Verlust und die letzte. Ausgewertet werden die letzten 90 Tage, jede Standzeit ab 6 Stunden ohne Laden (Rechnung oder Laden zu Hause). Verglichen wird der Akkustand beim Abstellen mit dem ersten Wert nach dem Losfahren – das funktioniert auch ohne Empfang, etwa in einer Tiefgarage. Die paar km bis zu diesem Wert rechnet Ladecockpit mit dem eigenen Fahrverbrauch heraus (aus *Verbrauch nach Außentemperatur*, sonst aus den kWh pro 100 km); solange der nicht bekannt ist, zählen nur Standzeiten ohne Strecke. Ab 1 % pro Tag gibt es einen Tipp (Wächter-Modus, Kabinenschutz, Apps, die das Auto wecken). Neues Feld `standby` im Dashboard-JSON.
- **Vorjahresvergleich.** Dieser Monat und dieses Jahr bis heute gegen dieselben Tage im Vorjahr: Kosten, Energie, Ladungen, Preis pro kWh und – wo der Kilometerstand reicht – Strecke, kWh und Kosten pro 100 km, jeweils mit Änderung in Prozent. Erscheint, sobald es im Vorjahreszeitraum Ladungen oder Strecke gibt. Ladecockpit liest dafür den Kilometerstand der letzten 400 statt 365 Tage. Neues Feld `yoy`.
- **Rekorde.** Günstigste, teuerste, schnellste und größte Ladung, längste Tagesstrecke, meiste Kilometer in einem Monat sowie sparsamster und günstigster Monat. Ist deine letzte Ladung der letzten 7 Tage ein neuer Bestwert, steht sie mit *neu* da und es gibt einen Tipp. Neues Feld `records`.
- **Fahrten.** *So fährst du*: Strecke pro Tag, Anteil der Tage mit Fahrt, Fahrten pro Woche, typische und längste Fahrt, Strecke nach Wochentag und Tageszeit und die Fahrten nach Länge (unter 10, 10–50, 50–150, ab 150 km). Alles aus dem Kilometerstand der letzten 12 Monate, ohne zusätzliche Tesla-Abfragen. Neues Feld `driving`.
- Der Sensor `sensor.ladecockpit_consumption` hat die neuen Attribute `standby_pct_per_day`, `standby_kwh_per_day`, `standby_cost_per_month`, `month_vs_last_year_cost_pct`, `month_vs_last_year_kwh_per_100_pct`, `best_price_per_kwh`, `best_power_kw`, `best_kwh_per_100`, `distance_per_day`, `trips_per_week` und `trip_median`.
- Die Handy-App ist unverändert.

## 0.27.0 – 2026-11-29

- **Fehlende Kilometerstände kommen aus Home Assistant.** Lief Ladecockpit eine Zeit lang nicht – nach einer Neuinstallation, einem Umzug auf einen anderen Server oder bei einem Ausfall –, fehlte diese Strecke bisher. Monatsstrecke, Kosten pro 100 km, Verbrenner-Vergleich, Ersparnis und Jahreshochrechnung waren dann zu niedrig bzw. schief (etwa 861 statt 2.163 km im Monat). Beim Start liest Ladecockpit jetzt die Stundenwerte des Kilometerzählers aus der Langzeitstatistik von Home Assistant (bis zu einem Jahr zurück) und füllt damit die Zeit vor dem ersten eigenen Messwert und Lücken über drei Stunden, in denen das Auto gefahren ist. Dafür nutzt Ladecockpit die WebSocket-API von Home Assistant mit demselben Zugang; die Entität des Kilometerstands braucht eine Statistik (`state_class`), was bei der Tesla-Integration der Fall ist.
- Der Sensor `sensor.ladecockpit_month_cost` hat die neuen Attribute `distance_cost` (was die Strecke laut Rechnungen gekostet hat – der faire Vergleichswert zu `fuel_equivalent`) und `distance_since`.
- Neue Abhängigkeit: websockets 17.4 (war über uvicorn schon im Image).
- Die Handy-App ist unverändert.

## 0.26.1 – 2026-11-29

- **Verbrauch nach Jahreszeit und Winter-/Sommerzeit war viel zu hoch.** Ladecockpit zählte alle Ladungen der letzten zwölf Monate, die Strecke aber nur ab dem ersten aufgezeichneten Kilometerstand. Wer erst später mit der Aufzeichnung begonnen hat, sah dadurch Werte wie 70 oder über 100 kWh pro 100 km. Jetzt zählen Energie und Kosten nur ab dem ersten Kilometerstand und nicht in Lücken, deren Kilometersprung als Messfehler verworfen wird. Betrifft die Tabellen in der Web-App und die Attribute `winter_kwh_per_100`, `summer_kwh_per_100`, `by_season` usw. von `sensor.ladecockpit_consumption`.
- Die Handy-App ist unverändert.

## 0.26.0 – 2026-11-29

- **Anzeige folgt dem Laden enger.** Web-App und Handy-App laden das Cockpit jetzt alle 10 Sekunden neu, solange das Auto lädt (bisher 15 Sekunden in der Web-App), sonst alle 30 Sekunden (bisher jede Minute). Der Server gibt den Takt vor (neues Feld `refresh` in `status` im Dashboard-JSON), damit beide Apps gleich schnell sind. Ladecockpit fragt Home Assistant beim Laden alle 10 statt 15 Sekunden ab, sonst standardmäßig alle 30 statt 60 Sekunden (`HA_POLL_SECONDS`). Wie aktuell die Werte sind, hängt zusätzlich davon ab, wie oft die Tesla-Integration in Home Assistant das Auto abfragt.
- Web-App: Kommt der Tab wieder nach vorn oder das Netz zurück, lädt sie sofort, wenn der letzte Stand älter als ein Takt ist. Die erste Aktualisierung nach dem Öffnen kommt beim Laden schon nach 10 Sekunden statt erst nach einer Minute.
- **Handy-App aktualisiert sich selbst.** Bisher lud sie nur beim Start, beim Ziehen nach unten und über den Knopf. Jetzt lädt sie im selben Takt wie die Web-App nach – ohne Ladeanzeige, damit nichts flackert –, pausiert im Hintergrund und holt beim Zurückkehren in die App sofort den aktuellen Stand.
- Weboberfläche, helles Design: Blaue Textknöpfe („Zum Preisradar →“) und grüne Beträge sind etwas dunkler und haben jetzt mindestens 4,5:1 Kontrast, auch auf grauen Karten. Die Füllfarbe der Knöpfe bleibt.
- Die waagrecht scrollenden Tabellen (Verbrauch nach Temperatur, Jahreszeiten u. a.) lassen sich mit Tab erreichen und mit den Pfeiltasten scrollen.
- Screenreader: Der Inhalt steht in `<main>`, die Kartenlinks nennen „Karte – Ort“, der ausgegraute PDF-Knopf in der Vorschau ist als nicht verfügbar markiert.
- Weboberfläche: Antwortet Teslas Bilddienst nicht, steht statt einer großen leeren Fläche nur eine schmale Zeile mit Autosymbol und „Erneut laden“. Die Ladeanzeige rückt nach oben.
- Handy-App intern: Server-Anbindung und Fehlertexte liegen in `cockpit_client.dart` statt in `main.dart` (keine Änderung in der Bedienung).

## 0.25.1 – 2026-11-28

- **Weniger bezahlte Tesla-Anfragen bei dauerhaften Fehlern.** Lehnt Tesla die Abfrage selbst ab (etwa wegen fehlender Berechtigung oder falscher Region), fragte Ladecockpit alle 30 Minuten erneut – und auch jede Ablehnung zählt bei Tesla als bezahlte Anfrage. Jetzt verdoppelt sich die Pause mit jeder Ablehnung in Folge (30 Minuten, 1, 2, 4 Stunden …) bis zum normalen Takt. Nach Netz- oder Serverstörungen versucht Ladecockpit es weiter nach 30 Minuten erneut, und die Problem-Benachrichtigung kommt wie bisher nach drei Fehlschlägen.
- Der deutsche Monatsbericht nennt die Strecke in Meilen, wenn der Kilometerzähler des Autos Meilen liefert, statt immer „km“.
- Die Anleitung zur Integration nennt den Marketplace, der ab Home Assistant 2026.11 HACS ablöst. Wer die Integration schon über HACS hat, muss nichts tun.
- Die Optionen *Bezeichnung für Spritkosten*, *Ladelimit*, *Regelmäßiger Abgleich* und *Monatslimit Tesla-Abfragen* haben jetzt eine Beschreibung.
- Abhängigkeiten aktualisiert: httpx 0.29.0, pypdf 7.2.0.
- Die Handy-App ist unverändert.

## 0.25.0 – 2026-11-28

- **Vier Jahreszeiten.** Der Bereich *Winterzeit und Sommerzeit* in der Web-App hat eine zweite Tabelle *Nach Jahreszeit*: Strecke, Verbrauch (kWh pro 100 km) und Kosten pro 100 km der letzten zwölf Monate für Winter (Dezember–Februar), Frühling (März–Mai), Sommer (Juni–August) und Herbst (September–November). Auf der Südhalbkugel – erkannt an einer Zeitzone mit Sommerzeit im Januar – sind die Jahreszeiten um ein halbes Jahr versetzt. Wie bei Winter- und Sommerzeit zeigt eine Jahreszeit mit weniger als 300 km „Noch zu wenig Strecke“, und die aktuelle ist mit *jetzt* markiert. Neue Felder `quarters` und `current_quarter` in `seasons` im Dashboard-JSON; der Sensor `sensor.ladecockpit_consumption` hat die neuen Attribute `by_season` (je Jahreszeit `id`, `label`, `current`, `distance`, `kwh_per_100`, `cost_per_100`, `price_per_kwh`) und `quarter_now`.
- Die Handy-App ist unverändert.

## 0.24.0 – 2026-11-28

- **Winter gegen Sommer.** Neuer Bereich *Winterzeit und Sommerzeit* in der Web-App: Strecke, Verbrauch (kWh pro 100 km) und Kosten pro 100 km der letzten zwölf Monate, geteilt nach der Zeitumstellung der eingestellten Zeitzone (ohne Zeitumstellung April bis September als Sommer). Energie und Kosten kommen aus den Rechnungen plus Laden zu Hause, Ladeverluste zählen also mit. Eine Jahreszeit mit weniger als 300 km zeigt „Noch zu wenig Strecke“. Liegen beide vor und unterscheiden sie sich um mindestens 5 %, gibt es einen Tipp („In der Winterzeit braucht dein Tesla … – rund 25 % mehr Strom im Winter“). Neues Feld `seasons` im Dashboard-JSON; der Sensor `sensor.ladecockpit_consumption` hat neue Attribute `winter_kwh_per_100`, `summer_kwh_per_100`, `winter_cost_per_100`, `summer_cost_per_100`, `winter_distance`, `summer_distance`, `winter_price_per_kwh`, `summer_price_per_kwh`, `season_now`, `winter_more_kwh_pct`, `winter_more_cost_pct` und `season_tip`.
- Handy-App: Fehlermeldungen beim Teilen, Exportieren und bei Tipps sind verständlich formuliert statt roher Ausnahmetexte („Exception: …“); Netzwerkfehler klingen wie beim Laden des Cockpits.
- Handy-App: Die Zurück-Taste führt aus „Ladevorgänge“ und „Auswertung“ erst zum Cockpit, statt die App zu schließen.
- Handy-App: Die Knöpfe an den Tipps unter *Was auffällt*, die zum Preisradar führen (*Zum Preisradar*, *Radar für …*), taten nichts, wenn der Preisradar weiter unten auf der Seite lag – die Liste hatte ihn noch nicht gebaut. Jetzt scrollen sie zum Preisradar und wählen bei einem Standort diesen aus.

## 0.23.4 – 2026-11-22

- **Ein Auto ohne Verbindung ist kein Einrichtungsproblem.** Schläft das Auto oder hat es keinen Empfang und Home Assistant startet neu, hat die Auto-Integration keine Werte, bis das Auto wieder online ist. Die Einrichtungsprüfung meldete dann Akkustand, Reichweite, Kilometerstand und Ladestatus als „gerade nicht verfügbar“ und bat, die Einrichtung zu prüfen. Wenn jetzt jede Entität des Autos existiert, aber keinen Wert hat, und Ladecockpit schon Werte des Autos gespeichert hat, sagt die Einrichtungsprüfung „Auto offline – Werte vom letzten Stand 21.11. 21:12“ und zeigt keine Warnung. Eine einzelne Entität ohne Wert bei verbundenem Auto, eine Entität, die es nicht gibt, und ein Auto, das noch nie einen Wert geliefert hat, werden weiter markiert. Neues Feld `offline` in `setup.checks` (Zeitpunkt des letzten Stands), `offline` je Entität.
- **Tipps lassen sich ausblenden.** Einen Tipp der Einrichtungsprüfung („Lädst du auch zu Hause? …“) blendest du in der Web-App und in der Handy-App mit × aus; *Ausgeblendete Tipps wieder zeigen* holt sie zurück. Eine halb eingerichtete Funktion (z. B. ein Verbrenner-Vergleich ohne Spritpreis) bleibt stehen, bis sie behoben ist. Ausgeblendete Tipps werden auf dem Server gespeichert und kommen mit in die Datensicherung. API: `PUT /api/hint` (`{"id": "no_home", "hidden": true}`), `DELETE /api/hints/hidden`; neue Felder `dismissable` je Hinweis und `hidden` (Zahl der ausgeblendeten Tipps) in `setup.checks`.
- Handy-App: Das Cockpit sagt „Auto offline“ statt eines orangen „Ladestatus nicht verfügbar“, solange es die letzten bekannten Werte zeigt; × neben jedem Tipp und *Ausgeblendete Tipps wieder zeigen* in der Einrichtungsprüfung.

## 0.23.3 – 2026-11-21

- Web-App auf dem Handy: Der Kartenpunkt neben einer MultiPass-Station ist jetzt ein Knopf mit 44 × 44 px statt eines 16 px breiten Symbols und lässt sich leicht antippen – in beiden Designs, auch in der Home-Assistant-App.
- Die Handy-App ist unverändert.

## 0.23.2 – 2026-11-21

- Mehr Tests für die Verbindung zu Tesla: ein abgelaufenes Zugriffstoken, der Zeitfilter, das Blättern durch viele Ladungen und das monatliche Abfrage-Budget. Im Gebrauch ändert sich nichts.
- Die Handy-App ist unverändert.

## 0.23.1 – 2026-11-21

- **Weniger Tesla-Abfragen, wenn Tesla um Geduld bittet.** Antwortet die Fleet API mit *Too many requests* (HTTP 429), wartet Ladecockpit jetzt so lange, wie Tesla sagt (`Retry-After`, sonst 5 Minuten), bevor es wieder fragt – auch bei den schnellen Abgleichen nach dem Laden –, statt die Anfrage zu wiederholen und das monatliche Abfrage-Budget aufzubrauchen. Im Log steht eine Zeile statt eines Fehlers mit Traceback; nach drei fehlgeschlagenen Abgleichen in Folge erscheint wie bisher die Problem-Benachrichtigung.
- Die Handy-App ist unverändert.

## 0.23.0 – 2026-11-21

- **Neuer Preis an einem Standort.** Hat sich der Preis eines Standorts geändert, sagt Ladecockpit das: „Neuer Preis in Altdorf: seit 20.11. kostet eine kWh 0,40 € statt 0,37 € (+0,03 €/kWh).“ Die Standort-Tabelle zeigt den aktuellen Preis jetzt neben dem Durchschnitt, der die älteren Ladungen weiter enthält. Eine Änderung zählt nur, wenn die Ladungen davor und danach jeweils einen einheitlichen Preis haben, die Preise mindestens 0,02 auseinanderliegen und einige Ladungen zur gleichen Tageszeit stattfanden – ein Preis nach Tageszeit oder ein Standort mit günstigem Nachtpreis gilt also nie als Änderung. Der Tipp bleibt 60 Tage stehen. Neues Feld `price_changes` in `/api/dashboard`, `price_now` und `price_since` in `sites`.
- **Langzeitstatistik in Home Assistant.** `sensor.ladecockpit_month_cost` hat jetzt `state_class: total` mit dem Monatsanfang als `last_reset`. Home Assistant behält die Monatssummen damit dauerhaft statt etwa zehn Tage. Neuer Sensor `sensor.ladecockpit_month_energy`: die in diesem Monat geladenen kWh (Rechnungen plus Laden zu Hause), ebenfalls mit Langzeitstatistik – er kann ins Energie-Dashboard.
- **Home-Assistant-Integration (optional).** `custom_components/ladecockpit`, über HACS als benutzerdefiniertes Repository installierbar, macht aus den Entitäten von Ladecockpit echte: mit eindeutiger ID und Gerät, umbenennbar, einem Bereich zuordenbar und gleich nach einem Neustart wiederhergestellt. Die Entitäts-IDs bleiben gleich; die Integration übernimmt die Zustände, die die App vorher geschrieben hat. Einzustellen gibt es nichts: Innerhalb von fünf Minuten findet die App die geladene Integration (`/api/config`) und schickt jeden Wert als Event `ladecockpit_state`, statt Zustände zu schreiben, einmal pro Stunde alle erneut. Ohne die Integration ändert sich nichts.
- Tests der Integration gegen Home Assistant selbst (`tests_ha`, eigener CI-Job); `httpx2` für den Testclient, damit die Tests nicht mehr warnen.
- Handy-App: eigenes Symbol für den Tipp zum neuen Preis.

## 0.22.0 – 2026-11-21

- **Referenzpreis aus deinen Rechnungen.** Ohne eigenen Referenzpreis nimmt Ladecockpit jetzt den Tagespreis deiner Standorte aus den Rechnungen: Ladungen nachts oder früh am Morgen an einem Standort mit günstigerem Nachtpreis zählen zum Tagespreis dieses Standorts, alle anderen zu ihrem eigenen Preis. Die Monatskarte zeigt „Zum Tagespreis deiner Standorte“, die Rechnungen und was das Laden zur günstigen Zeit gespart hat, und ein Tipp sagt es dazu („Laden nachts und früh am Morgen hat dir diesen Monat 9,00 € gespart …“). Verglichen werden nur ausgewiesene Preise, eine Preisänderung, ein teurer Standort oder eine Gutschrift von Tesla zählt also nie als Ersparnis; der Vergleich erscheint ab einer Ersparnis von 0,50. Eine *Entität Referenzpreis* oder ein *Referenzpreis pro kWh* hat weiter das letzte Wort, und `0` schaltet den Vergleich ab. Neue Felder `reference_source`, `reference_saving` und `reference_off_kwh` in `compare` von `/api/dashboard`.
- Die Demo zeigt den neuen Vergleich statt eines festen Referenzpreises.
- Die Handy-App ist unverändert; sie zeigt den neuen Tipp zusammen mit den anderen.

## 0.21.1 – 2026-11-21

- Abhängigkeiten aktualisiert: FastAPI 0.165.0, pypdf 7.1.1.
- Blueprint *Rechnung buchen*: Der Text der Ladung wird auf die Höchstlänge der Entität *Text der letzten Ladung* gekürzt (standardmäßig 100 Zeichen). Ein langer MultiPass-Betreibername lässt Home Assistant den Text also nicht mehr ablehnen und die weiteren Aktionen überspringen.
- Mehr Tests für die Verbindung zu Home Assistant (Zustände, Verlauf, Events, Fehler).
- Die Handy-App ist unverändert.

## 0.21.0 – 2026-11-21

- **Benachrichtigungen aufs Handy ohne Home Assistant.** Neue Optionen *Push aufs Handy (ntfy-Thema)* (`NTFY_URL`) und *ntfy-Zugangstoken* (`NTFY_TOKEN`): Ladecockpit schickt jede neue Rechnung („⚡ Neue Rechnung · Lindenau“ – kWh, Betrag, Preis pro kWh), Probleme mit der Tesla-Anmeldung oder dem Abgleich (und wenn sie gelöst sind) und den Monatsbericht an ein ntfy-Thema – auf ntfy.sh oder deinem eigenen Server. Abonnierst du dasselbe Thema in der ntfy-App (Android, iOS), kommen die Nachrichten auch an, wenn das Handy nicht im Heimnetz ist, und ohne den Home-Assistant-Blueprint. Gesendet werden nur Ladungen, die nach dem Setzen der Option beginnen, jede einmal. *Testnachricht senden* unter *Betrieb* in der Web-App prüft die Einrichtung (`POST /api/push/test`). Der Monatsbericht läuft jetzt auch bei Installationen ohne Home Assistant. Auf ntfy.sh ist der Name des Themas das Geheimnis: lang und zufällig wählen.
- Der Vergleich mit einem Verbrenner nimmt, was die Strecke wirklich gekostet hat: Die Zeile *Tesla* passt jetzt centgenau zu den Rechnungen (vorher wurde sie aus den gerundeten Kosten pro 100 km zurückgerechnet und konnte ein paar Cent abweichen), die Ersparnis damit auch. Neues Feld `distance_cost` in `month` und `monthly`.
- Die Handy-App ist unverändert.

## 0.20.0 – 2026-11-21

- **Einrichtung Schritt für Schritt.** Bis Ladecockpit läuft, zeigt die Web-App die Einrichtung als geprüfte Liste statt als feste Anleitung: Tesla-Entwickler-App → bei Tesla anmelden → erster Abgleich, danach (optional) Home Assistant, seine Entitäten und weitere Optionen. Jeder Schritt sagt, was Ladecockpit gerade sieht („Client ID ist gesetzt.“, „12 Ladungen abgerufen, letzte 21.11. 09:14“, „1 von 5 Entitäten liefert keinen passenden Wert“, eine abgelaufene Tesla-Anmeldung mit der Meldung von Tesla); der nächste offene Schritt ist markiert und öffnet seine Anleitung – die Tesla-Anleitung, die Anmeldung oder *Jetzt abgleichen*. *Erneut prüfen* liest alles neu ein. Sind alle nötigen Schritte erledigt, wandert die Liste in die eingeklappte *Einrichtungsprüfung*. `setup.checks.steps` in `/api/dashboard`, auch ohne Home Assistant.
- Die Einrichtungsprüfung warnt nicht mehr, dass *Zeit bis voll* oder *Ladeleistung* nicht verfügbar sind, solange das Auto nicht lädt – diese Entitäten haben nur beim Laden einen Wert („nur beim Laden“).
- Handy-App: Die Einrichtungskarte nennt den nächsten Schritt („Nächster Schritt: Bei Tesla anmelden“) und listet die Schritte, die offen sind oder ein Problem haben.

## 0.19.0 – 2026-11-21

- **Tipps als Karten.** Was Ladecockpit auffällt – die günstigste Zeit und der günstigste Standort, Nachtpreise, MultiPass, Blockiergebühren, langsame Ladungen, Gutschriften – steht jetzt als Karten weit oben in der Web-App und unter *Auswertung* in der Handy-App, jede mit einem Weg dorthin, worum es geht: „Radar für Mainz“, „Zu den Ladungen“ (die Handy-App füllt die Suche mit dem Standort), „Zu diesem Monat“.
- **Preis-Radar je Standort.** Chips über dem Radar wechseln von allen Standorten zu einem deiner häufigen Standorte (ab 3 Ladungen dort). Die Zeitfenster vermischen so nicht mehr die Preise verschiedener Standorte. `site_radar` in `/api/dashboard`.
- **Einrichtungsprüfung.** Web-App und Handy-App sagen, welche Optionen noch etwas bringen würden („Du hast einen Spritpreis-Sensor – mit *Spritpreis als Tagesdurchschnitt* …“, „Ohne *Entität Kilometerstand* gibt es keine Strecke …“), und zeigen jede Entität aus Home Assistant mit aktuellem Wert und Einheit – eine Entität, die fehlt, nicht verfügbar ist, keine Zahl liefert oder eine unerwartete Einheit hat, wird markiert. In der Home-Assistant-App sagt ein Hinweis, wie man Optionen einblendet, die die Konfiguration versteckt. `setup.checks` in `/api/dashboard`.
- **Kosten pro 100 km neben dem Verbrenner.** Das Monatsdiagramm der Web-App wechselt zwischen Kosten, kWh und Kosten pro 100 km, letztere für jeden Monat mit dem Verbrenner neben dem Tesla (`fuel_per_100` in `monthly`). Die Handy-App hat denselben Vergleich als eigenes Diagramm.
- **Handy-App: Vergleich mit einem Verbrenner.** Das Cockpit zeigt den Monat wie die Web-App: Verbrenner (mit dem Literpreis – Tagesdurchschnitt, bezahlt oder fest), Tesla und was du gespart hast.
- **Exporte an einem Ort.** Die Web-App sammelt CSV, Datensicherung (herunterladen und einspielen), Jahresübersichten und Monatsberichte mit ihren Rechnungen in einem Bereich *Exporte und Datensicherung*. Die Handy-App kann die Datensicherung jetzt auch teilen oder speichern.
- **Handy-App: Barrierefreiheit.** Zahlen, die Zeilen des Radars, der Vergleich und die Diagramme werden jeweils als ein Satz vorgelesen, Überschriften sind als Überschriften ausgezeichnet, und bei großer Systemschrift stehen die Zahlen des Monats einzeln untereinander.

## 0.18.0 – 2026-11-21

- **Spritpreis als Tagesdurchschnitt.** Neue Option *Spritpreis als Tagesdurchschnitt* (`FUEL_PRICE_DAILY`, standardmäßig aus): Der Vergleich mit einem Verbrenner berechnet die Strecke jedes Tages mit dem Tagesdurchschnitt von *Spritpreis aus Entität* – z. B. dem günstigsten E10-Preis in deiner Nähe, der sich viele Male am Tag ändert – statt mit dem Literpreis, den du bezahlt hast. Jeder Preis zählt so lange, wie er angezeigt wurde. Die Web-App zeigt den Durchschnitt über den Monat, gewichtet nach den Kilometern jedes Tages („Verbrenner (8,3 L/100 km · Ø 1,92 €/L je Tag)“); Monatsverlauf, Monatsbericht und Hochrechnung folgen. Ein Tag ohne Preis nimmt den nächstgelegenen Tag mit Preis (bis zu 7 Tage entfernt). Ladecockpit speichert die Werte der Spritpreis-Entität jetzt selbst und holt beim ersten Start die letzten 10 Tage aus Home Assistant; Monate davor behalten den bezahlten Preis.
- Die Handy-App ist unverändert.

## 0.17.0 – 2026-11-15

- **Nacht- und Tagpreis je Standort.** Viele Supercharger sind nachts und früh am Morgen günstiger als tagsüber. Ladecockpit findet jetzt beide Preise in deinen eigenen Rechnungen und zeigt sie unter dem Preis-Radar, in der Web-App und in der Handy-App: „Lindenau · Nacht 0,28 € · Tag 0,46 €“, mit den Zeiten, zu denen du günstig geladen hast, und wie viel weniger deine teuren kWh an diesen Standorten gekostet hätten. Zwei Preise bekommt ein Standort nur, wenn sie mindestens 0,06 €/kWh auseinanderliegen, jede günstigere Ladung vor 10 oder ab 20 Uhr begann und eine teurere tagsüber – sonst könnte eine Preisänderung als Tarif durchgehen. Bis du an einem Standort zu beiden Zeiten geladen hast, sagt der Abschnitt, wie er sich füllt. Neuer Tipp in den Auswertungen; `tariffs` in `/api/dashboard`.

## 0.16.1 – 2026-11-15

- Das Log sagt, was die Suche bei OpenStreetMap für jede Station gefunden hat und warum sie eine ohne Betreiber gelassen hat: „OpenStreetMap, Station in Hafenstadt: mehrere Betreiber in der Nähe (Fastned 30 m, Allego 45 m)“, „die Adresse wurde auf der Karte nicht gefunden“, „keine Ladestation im Umkreis von 400 m auf der Karte“. Genannt wird nur der Ort. Stationen, die bisher keinen Betreiber bekommen haben, werden noch einmal gefragt, damit der Grund nach dem Update erscheint.
- Die Handy-App ist unverändert.

## 0.16.0 – 2026-11-15

- **Betreiber in ganz Europa.** Bisher wusste Ladecockpit nur in Deutschland, wer eine MultiPass-Station betreibt (aus dem Register der Bundesnetzagentur); im Ausland zeigte es den Standortnamen oder eine Adresse. Jetzt fragt es für jede Station, die das Register nicht kennt, OpenStreetMap: Die Adresse aus der Rechnung wird zu einer Koordinate, und die Ladestationen drumherum verraten den Betreiber. Übernommen wird er nur, wenn die Karte keinen Zweifel lässt – alle Stationen im Umkreis von 400 m gehören einem Betreiber, oder eine liegt höchstens 50 m entfernt und der nächste andere Betreiber mindestens 50 m weiter; sonst bleibt die Station, wie sie war, statt einen falschen Namen zu bekommen. Jede Adresse wird einmal gefragt, höchstens 8 pro Abgleich; gesendet wird nur die Adresse der Station (an nominatim.openstreetmap.org und overpass-api.de). Neue Option *Betreiber über OpenStreetMap suchen* (`MAP_LOOKUP`, standardmäßig an). Kartendaten © OpenStreetMap-Mitwirkende.
- Firmennamen aus dem Register und der Karte erscheinen als die Marke, die man kennt: „Enel X Way Italia S.r.l.“ → „Enel X Way“, „The New Motion B.V.“ → „Shell Recharge“, „Aral AG“ → „Aral pulse“. Die Tabelle (`app/operators.py`) beginnt mit etwa 50 Namen europäischer Netze und wächst weiter.
- Was du selbst zuordnest, in der App oder unter *Betreiber selbst zuordnen*, hat weiter das letzte Wort.

## 0.15.0 – 2026-11-15

- **Den Betreiber einer Station in der App zuordnen.** Für Fremdstationen (MultiPass), deren Betreiber Ladecockpit nicht kennt: *Betreiber zuordnen* unter *Standorte* in der Web-App oder in den Details einer Ladung in der Handy-App. Aus den bekannten Betreibern wählen oder einen Namen eintippen. Das gilt sofort für jede Ladung an dieser Station – vergangene und künftige – ohne Neustart und ist Teil der Datensicherung. Die Option `SITE_OPERATORS` bleibt für ganze Gruppen von Stationen. API: `GET /api/operators`, `PUT /api/operator`.
- **Handy-App: Filter als Chips.** *Zeitraum*, *Netzwerk* und *Standort* stehen als Chips unter dem Suchfeld statt in einer eingeklappten Karte; ein aktiver Filter zeigt seinen Wert und verschwindet mit einem Tipp auf sein ✕. Eine Zeile darunter fasst zusammen, was zu sehen ist: „12 Ladevorgänge · 384,0 kWh · 142,10 €“.
- **Handy-App: Preis pro kWh bei jeder Ladung.** Mit einem Punkt, der eine günstige Ladung (grün) von einer teuren (orange) unterscheidet, gemessen an deinem eigenen Durchschnitt.
- Handy-App: Rechnungen lassen sich als PDF teilen oder speichern, und ein Doppeltipp vergrößert die angetippte Stelle und wieder zurück.
- Handy-App: Ein leeres Ergebnis sagt, warum („Keine Ladevorgänge für „…“ gefunden“), und bietet an, die Filter zurückzusetzen.
- MultiPass wird erklärt, wo es auftaucht: „bei einem anderen Betreiber geladen, über Tesla abgerechnet“. Die Zeile der Gutschrift heißt *Gutschrift von Tesla*.

## 0.14.6 – 2026-11-15

- **Open-Source-Apps von Tesla (experimentell).** Mit einer Client ID und ohne Client Secret meldet sich Ladecockpit per PKCE an, so wie Tesla es für „Open Source Apps“ vorsieht. Tesla beschränkt solche Apps auf seine Discovery-Stufe; ob Ladehistorie und Rechnungen dort verfügbar sind, muss sich im Gebrauch zeigen. Installationen mit Client Secret funktionieren wie bisher.
- Pakete aktualisiert: FastAPI 0.163.0, pypdf 7.1.0.

## 0.14.5 – 2026-11-14

- Handy-App: Rechnungen, Monatsberichte und die Jahresübersicht lassen sich mit zwei Fingern vergrößern. Vorher waren die Seiten nur in Bildschirmbreite lesbar.
- **Betreiber selbst zuordnen.** Außerhalb Deutschlands kann Ladecockpit oft nicht sagen, wer eine MultiPass-Station betreibt. Neue Option *Betreiber selbst zuordnen* (`SITE_OPERATORS`): ein Text aus Standortname oder Adresse, ein Gleichheitszeichen und der Betreiber, mehrere durch Semikolon getrennt – `Hafenstadt=Fastned; Parkhaus Mitte=Stadtwerke`. Was du dort setzt, hat das letzte Wort, und die Station zählt als MultiPass.

## 0.14.4 – 2026-11-14

- **Preis-Radar: Der niedrigste Preis ist wieder der günstigste.** 0.14.2 übersprang Zeitfenster und Standorte mit nur ein oder zwei Ladungen, sodass direkt neben einem niedrigeren Preis ein teurerer als „am günstigsten“ beschriftet sein konnte. Jetzt bekommt immer der niedrigste Preis die Beschriftung, und wenn wenig dahintersteht, sagt die App das: „am günstigsten · nur 1 Ladung“. Gilt für die Handy-App, die Web-App und den Tipp unter dem Radar.

## 0.14.3 – 2026-11-14

- Gleicher Inhalt wie 0.14.2, erneut veröffentlicht: Das Docker-Image und die APK von 0.14.2 waren nicht aus dem richtigen Stand gebaut. Wer die APK 0.14.2 installiert hat, installiert 0.14.3.

## 0.14.2 – 2026-11-14

- **Preis-Radar: Eine einzelne Ladung macht keine Tageszeit und keinen Standort mehr zum günstigsten.** Ein Zeitfenster braucht drei Ladungen und ein Standort zwei, bevor es als günstigstes genannt wird; bis dahin heißt es „zu wenige für eine Aussage“. Gilt für die Handy-App, die Web-App und den Tipp unter dem Radar.
- Handy-App: Die Übersichtskarte des Preis-Radars sagt jetzt, wozu jeder Preis gehört – günstigste Tageszeit und günstigster Standort, jeweils mit eigenem Preis –, statt beides unter einer Überschrift zu vermischen.
- Handy-App: Preise im Preis-Radar haben wie überall zwei Nachkommastellen, „1 Ladevorgang“ steht nicht mehr in der Mehrzahl, und die Zeilen unter den Zeitfenstern haben ihr überflüssiges „€/kWh“ verloren.
- `solid` in `slots` von `/api/dashboard` sagt, ob ein Zeitfenster genug Ladungen hat.

## 0.14.1 – 2026-11-12

- Handy-App: gebaut mit Flutter 3.50 und dem eigenständigen Paket `material_ui`, das die Material-Bibliothek ersetzt, die Flutter 3.50 abkündigt. Im Gebrauch ändert sich nichts.
- Web-App, Home-Assistant-App und Docker-Image sind unverändert.

## 0.14.0 – 2026-11-12

- **Handy-App: Ladungen durchsuchen.** Ein Suchfeld über der Liste findet Ladungen nach Ort, Betreiber oder Adresse, zusätzlich zu den drei Filtern. Die Liste umfasst jetzt bis zu 400 Ladungen statt 40.
- **Handy-App: optionale Sperre.** *App sperren* in den Verbindungseinstellungen fragt beim Öffnen und nach einer Minute im Hintergrund nach Fingerabdruck, Gesicht oder der PIN des Handys. Standardmäßig aus; ein Handy ohne Displaysperre sperrt die App nie.
- **Kürzere Ortsnamen.** Ladungen im eigenen Land stehen mit dem Ort in der Liste – *Lindenau* statt *Lindenau, Germany*. Ladungen im Ausland behalten das Land. `place` in `/api/dashboard` enthält den Namen.
- **Benachrichtigung bei jeder neuen Rechnung.** Ein zweiter Home-Assistant-Blueprint (`notify_invoice.yaml`) schickt Ort, kWh, Betrag und Preis an die Home-Assistant-App auf deinem Handy, auf Wunsch nur für Ladungen, die deutlich langsamer als üblich waren. Er braucht keine Helfer.

## 0.13.1 – 2026-11-12

- Handy-App: Im Filter der Ladevorgänge war die Beschriftung *Zeitraum* oben abgeschnitten; die Felder haben jetzt mehr Platz.
- Web-App, Home-Assistant-App und Docker-Image sind unverändert.

## 0.13.0 – 2026-11-12

- **Datensicherung und Wiederherstellung.** In der Web-App unter *Verbindungen & API-Kosten*: Ladehistorie, Messwerte und Rechnungen als eine Datei herunterladen und wieder einspielen, zum Beispiel auf einem anderen Gerät. Die Tesla-Anmeldung bleibt bewusst außen vor. Eine Datei wird geprüft, bevor sich etwas ändert; Ladungen, die schon an Home Assistant gemeldet wurden, werden nicht doppelt gebucht. Auch als `GET /api/backup.zip` und `POST /api/restore`.
- **Jahresübersicht.** Eine PDF-Seite je Jahr mit einer Zeile pro Monat – Ladungen, kWh, netto, MwSt., brutto und Gutschriften – dazu die Summe, der MultiPass-Anteil und das Laden zu Hause. Unter *Export* in der Web-App, in den Berichten der Handy-App und als `/api/year/2026.pdf`. `years` in `/api/dashboard` listet die Jahre mit Ladungen.
- **Geführte Einrichtung.** Ohne Tesla-Zugang führt die Web-App in fünf Schritten durch die Tesla-Entwickler-App, mit der Weiterleitungsadresse zum Kopieren. Die Demo bietet dieselbe Anleitung.
- **Handy-App auf Englisch.** Die App folgt der Sprache des Servers (`APP_LANG`) und vor der ersten Verbindung der Sprache des Handys. Zahlen und Datum folgen ebenfalls.
- **Handy-App ohne Verbindung.** Ist der Server nicht erreichbar, zeigt die App die letzten Zahlen, die das Handy gespeichert hat, mit Datum und Uhrzeit.

## 0.12.10 – 2026-11-12

- **Handy-App: deutsches Zahlenformat.** Beträge und Zahlen haben ein Dezimalkomma und einen Punkt zwischen den Tausendern: `65,10 €`, `0,40 €/kWh`, `1.234,5 kWh`.
- **Handy-App: klarere Karten im Cockpit.** *Letzter Ladevorgang* zeigt unter dem Titel Standort, Datum und Betrag statt einer internen ID, *Gesamt* Ladungen, Energie und Kosten, *Ladeprognose* die Prognose und *Fahrzeug* Modell, Lack und Felgen. Aufgeklappt listen die Karten nur, was etwas bedeutet: keine internen IDs oder Bildadressen, Gebühren und Gutschriften nur, wenn es welche gibt. Als Netz steht Supercharger oder MultiPass da.
- Handy-App: Der Prognosetext wurde durch einen Strich ersetzt, wenn er ein großes T enthielt; behoben.
- Handy-App: Die Hinweise unter Serveradresse und Passwort werden nicht mehr abgeschnitten.
- Web-App, Home-Assistant-App und Docker-Image sind unverändert.

## 0.12.9 – 2026-11-12

- **Handy-App: keine grauen Kästen mehr.** Die aufklappbaren Karten (Verbindungen, letzte Ladung, Summen, Ladeprognose, Fahrzeug, Filter, Standorte, Monate) erschienen als graue Kästen und luden nichts. Sie lasen ihren Auf-/Zu-Zustand aus demselben Speicherplatz wie die Scrollposition der Seite und scheiterten daran. Jede Karte hat jetzt ihren eigenen Platz.
- Handy-App: Die Zahlen in der Monatsübersicht werden kleiner, statt abgeschnitten zu werden, wenn ein Titel zwei Zeilen braucht.
- Neue Tests zeichnen jeden Tab und jede Karte der Handy-App mit Demo-Daten und mit jeweils einem fehlenden Teil der Daten.
- Web-App, Home-Assistant-App und Docker-Image sind unverändert.

## 0.12.8 – 2026-11-12

- **Die Handy-App meldet Updates.** Unter Android fragt die App einmal pro Start bei GitHub, ob es ein neueres Release gibt, und zeigt ein Banner mit *Update laden*; Android bietet dann an, die APK über die installierte App zu installieren. Abgerufen werden nur die öffentlichen Release-Angaben, Ladedaten werden nicht gesendet. Die Prüfung lässt sich in den Verbindungseinstellungen abschalten (*Nach Updates suchen*). Test-Builds und iOS prüfen nie.
- Web-App, Home-Assistant-App und Docker-Image sind unverändert.

## 0.12.7 – 2026-11-12

- **Android-App zum Herunterladen.** Jedes Release hat jetzt eine signierte APK im Anhang (`ladecockpit-<version>.apk` mit ihrer SHA-256-Prüfsumme). Sie installiert sich als Update über die vorige, ein GitHub-Konto ist nicht nötig.
- Handy-App: Die App-ID ist jetzt `io.github.uekala.ladecockpit` für Android und iOS. Ein Test-Build mit der alten ID `com.example.ladecockpit` muss einmal deinstalliert werden.
- Handy-App: Die Monatsübersicht zeigt Kosten und Durchschnittspreis mit zwei Nachkommastellen.
- `mobile/tool/setup-android-signing.sh` brach mit einem Syntaxfehler ab; behoben und mit Tests abgedeckt.
- Neue Bildschirmfotos im README.
- Web-App, Home-Assistant-App und Docker-Image sind unverändert.

## 0.12.6 – 2026-11-11

- **Handy-App im neuen Design.** Dunkles Cockpit-Design mit Auto und Akku im Mittelpunkt, größeren Zahlen und klareren Karten. Die Funktionen sind unverändert.
- Android-Signierung: Ein Skript richtet den Signierschlüssel auf dem eigenen Rechner ein (`mobile/tool/setup-android-signing.sh`); `mobile/README.md` beschreibt, wie man ein signiertes Update prüft.
- Web-App, Home-Assistant-App und Docker-Image sind unverändert.

## 0.12.5 – 2026-11-11

- **Die Handy-App verbindet sich mit jedem Ladecockpit im eigenen Netz.** Unverschlüsseltes HTTP wird für Tailscale-Adressen (`100.64.0.0/10`, `*.ts.net`), Heimnetze (`10.x`, `172.16–31.x`, `192.168.x`, `fc00::/7`) und lokale Namen (`*.local`, `*.home.arpa`, `*.internal`, Namen ohne Punkt) akzeptiert. Jede andere Adresse braucht HTTPS. Vorher war unverschlüsseltes HTTP nur für eine feste Adresse erlaubt.
- **Docker ohne Home Assistant, beschrieben.** Das README führt durch die eigenständige Einrichtung; Home Assistant bleibt durchgehend optional. Hinweis für Docker-Nutzer: Seit 0.12.3 braucht eine Live-Installation `APP_PASSWORD` (HTTP Basic Auth), um zu starten. Der Demo-Modus nicht.
- Handy-App: Ein unbekannter Verbindungsfehler zeigt seine Diagnose in einer eigenen Zeile.
- Android-Builds werden mit einem dauerhaften Schlüssel signiert, sobald er im Repository eingerichtet ist, sodass sich eine neue APK als Update installiert.
- Fehlermeldungen und Ideen haben eigene Issue-Formulare.
- Abhängigkeiten aktualisiert: fastapi 0.161.1 → 0.162.4, fpdf2 2.8.9 → 2.9.0, pypdf 6.21.4 → 7.0.1, pypdfium2 5.14.0 → 5.15.2, tzdata ≥ 2026.6. GitHub Actions auf Versionen umgestellt, die unter Node 24 laufen.

## 0.12.4 – 2026-11-09

- **Monatsbericht und Rechnungsansicht bleiben nicht mehr an einer kaputten Rechnungsdatei hängen.** Ein Download, der kein PDF ist oder abgebrochen wurde, wird nicht mehr behalten; Ladecockpit holt die Rechnung beim nächsten Bedarf erneut.
- Abhängigkeiten aktualisiert: pypdf 6.21.2 → 6.21.4 (Sicherheitskorrekturen).

## 0.12.3 – 2026-11-08

- **Sicherer Zugang für die Handy-App.** Die optionale Einstellung *Mobiles App-Passwort* schützt den direkten Zugriff auf Port 8077 mit HTTP Basic Auth. Der direkte Zugriff bleibt gesperrt, bis ein Passwort gesetzt ist; Ingress nutzt weiter die Anmeldung von Home Assistant.
- Der direkte Port ist optional und darf nur in einem vertrauenswürdigen privaten Netz oder VPN genutzt werden. Nie öffentlich freigeben.

## 0.12.2 – 2026-11-07

- **Ladestationen nach ihrer Rechnungsadresse getrennt.** Verwendet Tesla für verschiedene Stationen denselben allgemeinen Standortnamen, hält Ladecockpit diese Orte in der MultiPass-Übersicht und der Standort-Statistik jetzt auseinander, wenn sich ihre Adressen aus den Rechnungen unterscheiden. Das behebt Fälle wie zwei ALDI-Stationen in Talheim, die als ein Ort erschienen.

## 0.12.1 – 2026-11-02

- **Genauere Treffer im Ladesäulenregister.** Rechnung und Register schreiben eine Straße nicht immer gleich („Brunnenhaustraße“ und „Brunnenhausstr.“). Fast gleich geschriebene Straßen zählen jetzt als dieselbe Straße, und dieselbe Hausnummer geht vor einer nahen – vorher konnte eine Station den Betreiber eines Nachbarstandorts weiter die Straße hinunter bekommen. Stationen, die nach der alten Regel zugeordnet wurden, werden einmal neu nachgeschlagen.
- **Das im Standortnamen genannte Ladenetz hat Vorrang.** „Aral pulse Brassertstraße 124“ zeigt *Aral pulse*, nicht die Firma dahinter im Register (BP Europa). Nennt der Standortname nur einen Gastgeber – einen Supermarkt wie Aldi, Lidl oder Kaufland oder „Stadtwerke“ –, sagt weiter das Register, wer die Station betreibt.

## 0.12.0 – 2026-11-02

- **Betreiber statt Adressen.** MultiPass-Stationen erscheinen jetzt mit der Firma, die sie betreibt, und der Adresse darunter – „SEW · Brunnenhausstraße 46, Neustadt“ statt „Brunnenhausstr. 46, Neustadt“, „Electra“ statt „Neustadt - KiK“. Ladecockpit holt die Rechnung jeder MultiPass-Ladung einmal, liest die Adresse der Station und schlägt Stationen in Deutschland im öffentlichen Ladesäulenregister der Bundesnetzagentur nach (gleiche Postleitzahl und Straße, gleiche oder nächste Hausnummer). Das Register wird nur heruntergeladen, wenn eine neue Station dazukommt, höchstens alle 12 Stunden, Zeile für Zeile gelesen und nicht aufbewahrt. Außerhalb Deutschlands oder ohne Treffer im Register kommt der Betreiber weiter aus dem Standortnamen. Neue Option *Betreiber im Ladesäulenregister nachschlagen* (`OPERATOR_LOOKUP`, standardmäßig an).
- Betreiber und Adresse stehen in der Liste der Ladungen, der Standort-Tabelle, der MultiPass-Karte (ihr Kartenlink sucht jetzt die Adresse), der Karte der letzten Ladung, `sensor.ladecockpit_multipass` und `sensor.ladecockpit_last_charge` (`operator`, `address`), dem Event an Home Assistant (`operator`, `address` und der Betreiber in `text`), dem CSV-Export (zwei neue Spalten am Ende) und dem Monats-PDF. Der Preistipp nennt sie auch („SEW (Brunnenhausstraße 46, Neustadt)“).
- Der Kurzname aus dem Register wird genommen, wenn er den Betreiber nennt („SEW“ statt „SEW Seestadt Energie und Wasser“); lange Firmennamen werden auf das gekürzt, wie man sie nennt.
- **Die Rechnungsnummer entscheidet über das Netz.** Tesla schreibt die Rechnungsnummer in den Dateinamen der Rechnung: Reihe „P“ für Supercharger, „MSP“ für MultiPass. Das legt das Netz jetzt vor jedem anderen Hinweis fest – ohne das PDF herunterzuladen –, sodass ein Supercharger auf einem Supermarktparkplatz ein Supercharger bleibt. Supercharger-Rechnungen werden nicht mehr nur zur Prüfung des Netzes heruntergeladen.
- **Die Tesla-Anmeldung bleibt nach einem Aussetzer bestehen.** Eine einzelne abgelehnte Token-Erneuerung markiert die Tesla-Anmeldung nicht mehr als abgelaufen (und schickt keine Problem-Benachrichtigung mehr); erst eine zweite in Folge.
- Das Ladesäulenregister wird im Hintergrund gelesen, die Web-App reagiert dabei weiter.

## 0.11.3 – 2026-11-02

- **Sauberes Beenden.** Wenn Home Assistant die App stoppt oder aktualisiert, endet Ladecockpit nach dem Herunterfahren jetzt mit Exitcode 0 statt 143. Home Assistant warnt nicht mehr, die App habe „SIGTERM nicht behandelt“. Hintergrundaufgaben räumen auf, bevor der Prozess endet.
- **Shell-Stationen erkannt.** „OBN 0317 - Shell Diessemer Bruch“ zeigt jetzt den Betreiber *Shell Recharge* statt der Stationsnummer „OBN 0317“: Shell gilt als bekanntes Netz, und eine Stationsnummer vor dem Bindestrich wird nie als Betreiber genommen.

## 0.11.2 – 2026-11-01

- **MultiPass nach Preis.** Bis die Rechnung geprüft ist, zählt eine Ladung als MultiPass, deren Standortname nicht die Form hat, die Tesla seinen Superchargern gibt („Ort, Land“, z. B. „Bergstadt, Germany“), und die mehr als 0,50 €/kWh gekostet hat – auch wenn der Betreiber keine bekannte Marke ist. Supercharger, die zu Spitzenzeiten teuer sind, bleiben Supercharger. Neue Einstellung `MULTIPASS_MIN_PRICE` (Option *MultiPass ab Preis* in der Home-Assistant-App), 0 schaltet die Regel ab.
- Der Betreiber einer MultiPass-Station wird jetzt auch aus dem Teil des Standortnamens vor dem Bindestrich genommen („Green Energy Nord - AC E5“ → „Green Energy Nord“), sodass `operators` in `sensor.ladecockpit_multipass` auch Netze listet, die nicht auf der Markenliste stehen. Ein Ort wird nicht für ein Netz gehalten: Ist der Teil vor dem Bindestrich ein Ort aus deinen eigenen Standortnamen („Neustadt - KiK“, mit Neustadt aus „Brunnenhausstr. 46, Neustadt“ oder einem Supercharger wie „Bergstadt, Germany“), bleibt der Betreiber leer.
- Beides stand schon unter 0.11.1, war aber nicht in dessen Image.

## 0.11.1 – 2026-11-01

- **MultiPass an der Rechnung erkannt.** MultiPass-Ladungen an Stationen, deren Name nichts verrät (z. B. „Brunnenhausstr. 46, Neustadt“ oder „Green Energy Nord - AC E5“), wurden als Supercharger-Ladungen gezählt. Ladecockpit liest das Netz jetzt aus der Rechnung: MultiPass-Rechnungen haben eine Nummer mit „MSP“ (Tesla als Mobilitätsanbieter), Supercharger-Rechnungen nicht. Die Rechnung jeder neuen Ladung wird einmal geholt, bevor die Ladung an Home Assistant geht, und aufbewahrt – sie oder den Monatsbericht anzusehen braucht dann keine weitere Abfrage. Nach dem Update werden die Ladungen der letzten 120 Tage geprüft, höchstens 25 pro Abgleich. Die Rechnung hat das letzte Wort, auch gegenüber dem Betreibernamen: Ein Supercharger auf einem Supermarktparkplatz bleibt ein Supercharger.
- Heruntergeladene MultiPass-Rechnungen heißen `multipass-….pdf`.
- Die Tests schlagen am Monatsersten nicht mehr fehl.

## 0.11.0 – 2026-10-27

- **Neues Design: Dynamisch.** Es ersetzt *Modern* (wer Modern genutzt hat, bekommt Dynamisch). Ein Cockpit bei Nacht, immer dunkel: Der Akku ist ein leuchtender Ring mit Strichen, Untergrenze und Ladelimit, neben dem Bild deines Autos. Beim Öffnen der Seite steigen die Kacheln nacheinander auf, der Ring zeichnet sich, Zahlen zählen hoch und Balken wachsen. Das Licht der Seite folgt dem Akku – grün, bernsteinfarben, wenn er knapp wird, rot unter der Untergrenze, cyan beim Laden – und der Tageszeit. Das Preis-Radar markiert das Zeitfenster, in dem du gerade bist; ein Tipp auf ein Fenster zeigt Ladungen, kWh und den Abstand zu deinem Durchschnitt. Ein Tipp oder Zeigen auf einen Monat im Verlauf zeigt seine Zahlen. Die Liste der Ladungen zeigt die neuesten sechs und öffnet den Rest auf Wunsch. Zahlen in Saira, Text in Geist (beide SIL Open Font License, mit der App ausgeliefert). *Klassisch* bleibt, wie es war, und bleibt der Standard.
- **Live beim Laden.** Während das Auto lädt, zeigt die Web-App *Lädt* mit der Leistung, wann das Ladelimit erreicht ist und wie lange das dauert, sekündlich heruntergezählt. Ladecockpit fragt Home Assistant beim Laden alle 15 Sekunden statt jede Minute, und die Web-App aktualisiert sich genauso oft. Zwei neue optionale Entitäten: *Entität Ladeleistung* (z. B. `sensor.my_tesla_charger_power`) und *Entität Zeit bis voll* (z. B. `sensor.my_tesla_time_to_full_charge`, ein Zeitstempel oder eine Dauer). Ohne sie wird das Ende aus der Leistung und den kWh pro Prozent geschätzt oder daraus, wie schnell der Akkustand steigt.
- Während das Auto lädt, wird der nächste Ladestopp vom Ladelimit aus berechnet.
- Die Demo zeigt jetzt ein Auto, das an einem Supercharger lädt.
- `status` in `/api/dashboard` hat `charging`, `power`, `rate` (% pro Stunde) und `finish`. `PUT /api/look` nimmt `classic` oder `dynamic` (`modern` funktioniert weiter und bedeutet `dynamic`).

## 0.10.0 – 2026-10-27

- **Der Spritpreis, den du wirklich bezahlt hast.** Der Verbrenner-Vergleich kann statt eines festen Preises oder des aktuellen Preises einer Tankstelle nehmen, was du wirklich pro Liter bezahlt hast. Dafür gibt es zwei neue Optionen, *Tankkosten gesamt* und *Getankte Liter gesamt* – zwei Entitäten, die mit jedem Tanken wachsen, z. B. die Helfer eines Tankbuchs in Home Assistant. Ladecockpit speichert täglich beide Werte und nimmt den Durchschnitt der letzten 90 Tage; bis 90 Tage beisammen sind oder nachdem die Summen zurückgesetzt wurden, nimmt es alles, was die Summen enthalten. Der bezahlte Preis geht vor *Spritpreis aus Entität* und dem festen Spritpreis; die Monatskarte sagt „… €/L bezahlt“, und ein Tipp zeigt, auf wie vielen Litern der Durchschnitt beruht.
- `compare.fuel` in `/api/dashboard` hat `source` (`paid`, `entity` oder `fixed`), `paid_days` und `paid_litres`.

## 0.9.0 – 2026-10-27

- **Design wählen: klassisch oder modern.** Ganz unten in der Web-App wechselt *Design* zwischen zwei Designs. *Klassisch* ist das Design von 0.8, ruhig und nah an der App des Autos. *Modern* ist neu: Preise tragen die Farben des Energielabels, von Dunkelgrün (günstiger als dein Durchschnitt) bis Rot (teurer) – das Preis-Radar wird zu Pfeilen auf dieser Skala, Standorte und Ladungen zeigen ihre Preisfarbe, und eine kleine Skala erklärt sie. Alles andere ist Tinte auf Papier: Bricolage Grotesque mit schmalen fetten Zahlen, ein Akkubalken aus 20 Segmenten wie im Display eines Autos, umrandete Knöpfe, Kacheln mit Haarlinie. Dunkel- und Hellmodus folgen in beiden Designs dem Gerät.
- Die Wahl wird in Ladecockpit gespeichert, jedes Handy und jeder Rechner zeigt also dasselbe. Klassisch bleibt der Standard.
- Beide Designs bringen ihre Schriften mit (Geist; Bricolage Grotesque). Ein Browser lädt nur die Dateien des genutzten Designs.
- Neue API: `PUT /api/look` mit `{"look": "classic"}` oder `{"look": "modern"}`; `GET /api/dashboard` hat `look`.

## 0.8.0 – 2026-10-27

- **Neues Design, ruhiger und näher an der App des Autos.** Auto und Akku eröffnen die Seite ohne Rahmen: das Bild deines Autos, der Akkustand in großen hellen Zahlen und ein schmaler grüner Akkubalken mit markiertem Ladefenster. Darunter flache Kacheln ohne Rahmen und Schatten, Zeilen mit dünnen Trennlinien statt gepunkteter Führungslinien, schlichte Tabellenziffern statt einer Schreibmaschinenschrift, Beschriftungen in normaler Schreibweise. Schwarz im Dunkelmodus, Weiß im Hellmodus, Blau für Aktionen und Balken, Grün für den Akku und das günstigste Zeitfenster.
- Die Monatskarte nimmt die volle Breite ein: Summe und Zahlen links, die Vergleichszeilen rechts.
- Die Schrift (Geist, SIL Open Font License) kommt mit Ladecockpit, die Seite lädt also keine Schriften mehr von Google.
- Auf Handys braucht der Kopf eine Zeile weniger, und der Name des Autos und *Anpassen* stehen nebeneinander.

## 0.7.1 – 2026-10-26

- **Übersichtlichere Monatskarte.** Die Zeilen unter der Monatssumme sind gruppiert, das Nützlichste zuerst: woraus sich die Summe zusammensetzt (nur bei mehr als einem Teil), der Vergleich mit einem Verbrenner, der Abgleich mit deinem Referenzpreis und der Sprit eines anderen Autos – jede Gruppe durch eine Linie getrennt.
- Der Verbrenner-Vergleich sagt jetzt, welche Strecke er nimmt (z. B. „604 km seit 16.10.“, wenn die Kilometerstände mitten im Monat beginnen), und zeigt die Tesla-Kosten für genau diese Strecke, sodass *Verbrenner − Tesla = gespart* auf der Karte aufgeht. Vorher konnte die Verbrenner-Zahl kleiner wirken als die Monatssumme, obwohl Geld gespart wurde.

## 0.7.0 – 2026-10-25

- **Langsame Ladungen.** Die mittlere Leistung jeder Ladung wird mit dem verglichen, was dein Auto am selben Supercharger üblicherweise bekommt (der Median deiner anderen Ladungen dort mit mindestens 20 kWh). Eine Ladung mit weniger als 60 % davon wird in der Liste der Ladungen (mit dem üblichen Wert) und auf der Karte der letzten Ladung markiert, und ein Tipp nennt die jüngste mit den häufigen Gründen: ein kalter Akku ohne Vorkonditionierung oder eine geteilte oder gedrosselte Ladesäule. Kurze Ladungen und Ladungen, die über 50 % Akku begonnen haben, gelten nie als langsam, weil sie absichtlich langsamer laden.
- Das Event `ladecockpit_invoice`, der Blueprint und `sensor.ladecockpit_last_charge` enthalten `avg_power_kw`, `typical_power_kw` und `slow` (der Sensor auch `start_soc`), z. B. um eine langsame Ladung in der Benachrichtigung zu erwähnen.
- Die Demo hat eine langsame Ladung nach einer langen Fahrt.

## 0.6.2 – 2026-10-25

- **Rechnungen in der Home-Assistant-App.** In der Companion-App von Home Assistant auf dem Handy taten die PDF-Links nichts oder endeten in einem Anmeldefehler: Die App hat keinen PDF-Betrachter, und Links, die ein neues Fenster öffnen, lassen die Anmeldung von Home Assistant zurück. In der App öffnen *Rechnung (PDF)* und der Monatsbericht jetzt eine Ansicht innerhalb von Ladecockpit mit den Seiten als Bilder (Tipp auf eine Seite vergrößert, Zurück schließt), mit einem Knopf *Herunterladen*, der das PDF aufs Handy speichert. ZIP- und CSV-Export laden genauso herunter. In einem normalen Browser ändert sich nichts.
- Neue API: `GET /api/invoice/<id>/pages`, `GET /api/invoice/<id>/page/<n>.png` und dasselbe für `/api/report/<JJJJ-MM>`. Rechnungsseiten werden einmal gezeichnet und neben dem PDF zwischengespeichert.

## 0.6.1 – 2026-10-25

- **Ruhigeres Log.** Ladecockpit schreibt nicht mehr jede Anfrage an Home Assistant und Tesla (etwa ein Dutzend Zeilen pro Minute) und die Zustandsprüfung ins Log. Warnungen und Fehler erscheinen weiter, echte Probleme fallen also wieder leicht auf.

## 0.6.0 – 2026-10-24

- **Wo MultiPass funktioniert hat.** Eine neue Liste aller Fremdstationen, an denen eine MultiPass-Ladung auf deinen Rechnungen steht: Betreiber, Ladungen, Durchschnittspreis, letzte Nutzung und ein Link, der die Station in Google Maps sucht. Die Betreiber erscheinen als Chips, du siehst also, welche Netze MultiPass bei dir schon angenommen haben. Die Liste ordnet nur Rechnungen neu, die Ladecockpit schon hat – keine zusätzlichen Tesla-Abfragen.
- Neue Entität `sensor.ladecockpit_multipass`: die Zahl dieser Stationen als Zustand, die Liste als Attribut `stations` (mit `map_url`), dazu `operators` und ein fertiger `text`. Der fertige Dashboard-Abschnitt zeigt sie, sobald es eine Station gibt.
- Die Demo hat eine zweite MultiPass-Station.

## 0.5.0 – 2026-10-24

- **Bild deines Autos.** Die Web-App zeigt deinen Tesla, gezeichnet von Teslas eigenem Konfigurator. Modell und Generation (Model S, 3, X und Y seit 2012, Cybertruck), Ausstattung (z. B. Performance oder Plaid), Felgen, Lack und Ansicht wählst du unter **Anpassen**. Angeboten werden nur Kombinationen, die Tesla zeichnen kann. Ohne Auswahl werden Modell und Generation an der VIN erkannt.
- Neue Entität `sensor.ladecockpit_car`: der Name des Autos als Zustand, sein Bild als Entitätsbild, dazu `image`, `image_front`, `image_side` und `image_rear` für Dashboards. Der fertige Dashboard-Abschnitt zeigt es.
- Neue API: `GET /api/car`, `POST /api/car/preview`, `PUT /api/car`, `DELETE /api/car`.

## 0.4.1 – 2026-10-23

- Neue Entitäten `sensor.ladecockpit_range_at_100` (mit Langzeitstatistik, für einen Verlauf der Akkugesundheit über Monate) und `sensor.ladecockpit_consumption` (abgerechnete kWh pro 100 km/mi in diesem Monat, dazu der Verbrauch nach Außentemperatur als Attribut `by_temperature`).

## 0.4.0 – 2026-10-23

- **MultiPass**: Ladungen an Fremdsäulen, die über Tesla MultiPass bezahlt werden, werden in der Tesla-Ladehistorie erkannt und getrennt gezeigt (Liste der Ladungen, Standorte, Monat, Preisvergleich). Das Event `ladecockpit_invoice`, der Blueprint und `sensor.ladecockpit_last_charge` enthalten `network` (`supercharger` oder `multipass`); `sensor.ladecockpit_month_cost` hat `multipass_cost` und `multipass_sessions`. Der CSV-Export hat eine neue letzte Spalte.
- **Ersparnis gegenüber einem Verbrenner**: Mit einem Verbrauch und einem Spritpreis (fest oder aus Entitäten) zeigt der Monat, was die Strecke mit Benzin oder Diesel gekostet hätte und was du gespart hast. Neue Optionen `fuel_consumption`, `entity_fuel_consumption`, `fuel_price`, `entity_fuel_price`.
- **Hochrechnung**: Kosten und Strecke pro Jahr aus den letzten 90 Tagen, mit der Ersparnis gegenüber dem Verbrenner.
- **Ladeplan**: Die Karte zum nächsten Stopp sagt, wann und wo du laden solltest, bevor der Akku die Untergrenze erreicht – der günstigste Supercharger und das günstigste Zeitfenster aus deinen eigenen Rechnungen, mit der erwarteten Ersparnis (`plan` an `sensor.ladecockpit_next_charge`).
- **Monatsbericht**: Am Monatsersten das Event `ladecockpit_month_report` mit den Zahlen des Vormonats und einem fertigen Text, dazu eine Benachrichtigung in Home Assistant (Option `month_report`).
- **Tesla-Gutschriften**: Ladungen, die teilweise mit Tesla-Guthaben bezahlt wurden (z. B. kostenloses Supercharging bei einem Neuwagen), zeigen jetzt Listenpreis und Gutschrift. Preis-Radar, Standorte, Ladeplan und MultiPass-Vergleich nutzen den Listenpreis, eine Gutschrift lässt einen Supercharger also nicht mehr günstig aussehen. Bezahlte Beträge sind unverändert. Der CSV-Export hat Listenpreis, Gutschrift und Nettobetrag.
- **Laden zu Hause**: optionaler Wallbox-Zähler und Strompreis (fest oder als Entität, bewertet zum Zeitpunkt des Ladens). Fließt in Monat, Kosten pro 100 km/mi, Ersparnis und Hochrechnung ein (`entity_home_energy`, `home_price`, `entity_home_price`). `sensor.ladecockpit_month_cost` ist jetzt die Summe inklusive Laden zu Hause (`invoice_cost`, `home_cost` als Attribute).
- **Akkugesundheit**: Reichweite bei 100 % im Zeitverlauf und der Supercharger-Anteil an der geladenen Energie (`range_at_100` an `sensor.ladecockpit_battery`).
- **Verbrauch nach Außentemperatur** (`entity_outside_temp`, Sensor oder Wetter-Entität).
- **Monats-PDF** `/api/report/<JJJJ-MM>.pdf`: Deckblatt mit netto, MwSt., brutto und Gutschriften, danach alle Rechnungen des Monats.
- Das Log nennt Felder in Teslas Ladehistorie, die Ladecockpit noch nicht kennt.
- Preistipps erscheinen nur bei Unterschieden ab 0,03 €/kWh.
- Behoben: Die Web-App scrollt auf schmalen Handys nicht mehr seitwärts.

## 0.3.0 – 2026-10-23

- **Sensoren in Home Assistant**: Ladecockpit legt `sensor.ladecockpit_next_charge`, `sensor.ladecockpit_battery`, `sensor.ladecockpit_month_cost`, `sensor.ladecockpit_last_charge`, `sensor.ladecockpit_price_tip` und `binary_sensor.ladecockpit_problem` jetzt selbst an. Kein YAML nötig. Option `publish_entities` / `PUBLISH_ENTITIES`.
- Fertiger Dashboard-Abschnitt mit eingebauten Karten: `homeassistant/dashboard_card.yaml`.
- Die REST-Sensoren in `homeassistant/ladecockpit_package.yaml` sind entfallen. Wer sie kopiert hat, entfernt sie, sonst kollidieren sie mit den neuen Entitäten.

## 0.2.1 – 2026-10-23

- Behoben: Bei einer Neuinstallation wurden Akkustand, Reichweite und Kilometerstand nicht aus dem Verlauf von Home Assistant übernommen (abgefragt wurde nur der erste der zehn Tage). Sie erscheinen jetzt sofort, auch wenn das Auto schläft und seine Entitäten `unknown` sind.

## 0.2.0 – 2026-10-23

- **Läuft als Home-Assistant-App**: aus diesem Repository in Home Assistant installieren, die Web-App öffnet sich über die Seitenleiste. Kein eigener Server oder PC nötig.
- Ladeleistung (mittlere kW) je Ladung und je Standort.
- kWh pro 100 km/mi (abgerechnete Energie inklusive Ladeverlusten) je Monat.
- Export: alle Ladungen als CSV, alle Rechnungen eines Monats als ZIP-Datei.
- Benachrichtigung in Home Assistant, wenn die Tesla-Anmeldung abgelaufen ist oder der Abgleich wiederholt fehlschlägt (Event `ladecockpit_problem`).
- Bei einer Neuinstallation werden Akkustand, Reichweite und Kilometerstand aus dem Verlauf von Home Assistant übernommen und erscheinen sofort.
- Die Web-App lässt sich mit eigenem Symbol auf den Startbildschirm eines Handys legen.
- Der Container läuft jetzt als root (nötig für die Home-Assistant-App).

## 0.1.0 – 2026-10-23

Erste öffentliche Version.

- Holt Supercharger-Rechnungen über die Tesla Fleet API (nur lesend) und schickt jede einmal als Event `ladecockpit_invoice` an Home Assistant.
- Blueprint, um Rechnungen in eigene `input_number`- und `input_text`-Helfer zu buchen.
- Erkennt das Ende einer Ladung an einer Entität in Home Assistant und sucht sofort nach der Rechnung.
- Web-App (Englisch/Deutsch) mit letzter Rechnung, Monatskosten, Kosten pro 100 km/mi, Preis-Radar nach Tageszeit und Standort, Prognose für den nächsten Ladestopp, Abgleich mit den Summen in Home Assistant und Verbrauch der Tesla-API.
- Führt eine eigene Historie von Akkustand und Kilometerstand, damit der letzte Wert sichtbar bleibt, während das Auto offline ist.
- Demo-Modus ohne Zugangsdaten.
