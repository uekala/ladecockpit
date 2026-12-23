// Englische Texte der App, mit dem deutschen Text im Code als Schlüssel.
// Ein Text, der hier fehlt, bleibt deutsch.
const Map<String, String> english = {
  'Neue Mitteilung':
      'New notification',
  'Benachrichtigungen sind an':
      'Notifications are on',
  'Ab jetzt meldet sich Ladecockpit hier.':
      'From now on Ladecockpit tells you here.',
  'Hinweise zum Auto und Laden':
      'Tips about the car and charging',
  'Neue Rechnungen':
      'New invoices',
  'Monats- und Jahresbericht':
      'Monthly and yearly report',
  'Benachrichtigungen konnten nicht umgestellt werden (HTTP {0}).':
      'Could not change the notifications (HTTP {0}).',
  'Benachrichtigungen':
      'Notifications',
  'Rechnungen, Hinweise und Berichte kommen direkt von dieser App statt aus Home Assistant. Sie sieht etwa alle 15 Minuten nach, beim Laden öfter.':
      'Invoices, tips and reports come straight from this app instead of Home Assistant. It checks about every 15 minutes, more often while charging.',
  'Arten und Töne wählen':
      'Choose kinds and sounds',
  'Android erlaubt Ladecockpit keine Benachrichtigungen.':
      'Android does not allow Ladecockpit to show notifications.',
  'Einstellungen':
      'Settings',
  'In der Zwischenablage ist keine Adresse mit Code.':
      'There is no address with a code on the clipboard.',
  'Zeigt der Browser danach „Website nicht erreichbar“: oben auf die Adresse tippen, sie kopieren und zur App zurückwechseln. Die App übernimmt sie dann selbst.':
      'If the browser then says the site cannot be reached: tap the address at the top, copy it and switch back to the app. The app picks it up by itself.',
  'Aus der Zwischenablage einfügen':
      'Paste from clipboard',
  'Bei Tesla neu anmelden':
      'Sign in to Tesla again',
  'Der Server kann die Tesla-Anmeldung noch nicht aus der App starten. Bitte Ladecockpit aktualisieren.':
      'The server cannot start the Tesla sign-in from the app yet. Please update Ladecockpit.',
  'Tesla-Anmeldung konnte nicht gestartet werden (HTTP {0}).':
      'Could not start the Tesla sign-in (HTTP {0}).',
  'Der Server hat keine Tesla-Anmeldeseite geliefert.':
      'The server did not return a Tesla sign-in page.',
  'Tesla-Anmeldung fehlgeschlagen (HTTP {0}).':
      'Tesla sign-in failed (HTTP {0}).',
  'Neu bei Tesla angemeldet. Der Abgleich läuft.':
      'Signed in to Tesla again. Sync is running.',
  'Bitte die Adresse aus dem Browser einfügen.':
      'Please paste the address from the browser.',
  'Melde dich im Browser bei Tesla an und setze alle Häkchen, auch Fahrzeugdaten.':
      'Sign in to Tesla in the browser and tick every box, including vehicle data.',
  'Verbinde mit Tesla …':
      'Connecting to Tesla …',
  'Warte auf die Rückkehr vom Browser …':
      'Waiting for the browser to come back …',
  'Adresse oder Code':
      'Address or code',
  'Verbinden':
      'Connect',
  'Freie Plätze aktualisieren':
      'Refresh free stalls',
  'Freie Plätze aktualisiert':
      'Free stalls updated',
  'Das Auto schläft. Ladecockpit weckt es nicht.':
      'The car is asleep. Ladecockpit does not wake it.',
  'Bitte neu bei Tesla anmelden und die Fahrzeugdaten erlauben.':
      'Please sign in to Tesla again and allow vehicle data.',
  'Gerade erst abgefragt – in einer Minute wieder.':
      'Just checked – try again in a minute.',
  'Tesla hat nicht geantwortet.':
      'Tesla did not answer.',
  'Abfrage fehlgeschlagen (HTTP {0}).':
      'Could not check (HTTP {0}).',
  'Monatsbudget festlegen':
      'Set a monthly budget',
  '{0} € über dem Budget':
      '€{0} over budget',
  'noch {0} € · hochgerechnet {1} €':
      '€{0} left · projected €{1}',
  '{0} € von {1} € Budget':
      '€{0} of €{1} budget',
  'Monatsbudget fürs Laden':
      'Monthly budget for charging',
  'Es zählen Rechnungen und Laden zu Hause. Ladecockpit warnt, wenn der Monat über das Budget zu laufen droht.':
      'Invoices and charging at home count. Ladecockpit warns you when the month is heading over budget.',
  'Budget pro Monat':
      'Budget per month',
  'Abschalten':
      'Turn off',
  'Budget gespeichert':
      'Budget saved',
  'Budget abgeschaltet':
      'Budget turned off',
  'Der Server kann das Budget noch nicht speichern. Bitte Ladecockpit aktualisieren.':
      'The server cannot save the budget yet. Please update Ladecockpit.',
  'Budget konnte nicht gespeichert werden (HTTP {0}).':
      'Could not save the budget (HTTP {0}).',
  'Dein Tesla-Jahr {0}':
      'Your Tesla year {0}',
  'Gefahren':
      'Driven',
  '{0} verschiedene Ladeorte':
      '{0} different chargers',
  '{0} % zum Vorjahr':
      '{0} % vs. last year',
  'Günstiger als Verbrenner':
      'Less than a combustion car',
  '{0} l Sprit nicht verbrannt':
      '{0} l of fuel not burned',
  'Lieblings-Lader':
      'Favourite charger',
  '{0}-mal':
      '{0} times',
  'Längster Tag':
      'Longest day',
  'Schnellste Ladung':
      'Fastest charge',
  'Günstigste Ladung':
      'Cheapest charge',
  'Dein Jahresrückblick.':
      'Your year in review.',
  'Das laufende Jahr bis heute.':
      'The current year so far.',
  'Zu deinem Tesla-Jahr':
      'To your Tesla year',
  'Bereiche':
      'Sections',
  'Bereiche der App':
      'Sections of the app',
  'Bereiche gespeichert':
      'Sections saved',
  'Kosten & Rechnungen':
      'Costs & invoices',
  'Auto & Automatik':
      'Car & automation',
  'Monatsüberblick, letzte Ladung, Auswertung mit Preis-Radar und Kostenverlauf, Kostentipps.':
      'Month overview, last charge, analysis with price radar and cost history, cost tips.',
  'Ladefenster, Reise-Knopf, Wächter-Modus je Ort, Akku-Verlust im Stand, Wann abstecken, Vorheizen, Mehrverbrauch, Reicht es bis morgen und der Ladeplan aus dem Kalender.':
      'Charge window, trip button, Sentry Mode by place, battery loss while parked, when to unplug, preheating, extra consumption, enough for tomorrow and the calendar plan.',
  'Akku-Gesundheit, Verbrauch nach Außentemperatur, Jahreszeiten, Rekorde und Fahrverhalten.':
      'Battery health, consumption by outside temperature, seasons, records and driving.',
  'Blende aus, was du nicht brauchst. Das Auto mit dem Akku, der nächste Ladestopp, deine Ladungen, die Exporte und die Einrichtung bleiben immer.':
      'Hide what you do not need. The car with its battery, the next charging stop, your charges, exports and setup always stay.',
  'Ausblenden ändert nur die Ansicht: Automatiken (Ladelimit im Auto, Reise, Wächter) und Benachrichtigungen laufen weiter, wie sie eingestellt sind. Die Wahl gilt auch für die Web-App.':
      'Hiding only changes the view: automations (charge limit in the car, trip, Sentry Mode) and notifications keep running as set. The choice also applies to the web app.',
  'Der Server kennt die Bereiche noch nicht. Bitte Ladecockpit aktualisieren.':
      'The server does not know sections yet. Please update Ladecockpit.',
  'Bereiche konnten nicht gespeichert werden (HTTP {0}).':
      'Could not save the sections (HTTP {0}).',
  'Termine mit Fahrt':
      'Appointments with a trip',
  '{0} {1} hin und zurück · {2} % → {3} %':
      '{0} {1} there and back · {2} % → {3} %',
  'Ladestopp':
      'charging stop',
  'auf {0} % laden':
      'charge to {0} %',
  'Aus deinem Kalender in Home Assistant, ohne Laden zwischendurch.':
      'From your calendar in Home Assistant, without charging in between.',
  'Mehr, als die Kälte erklärt?':
      'More than the cold explains?',
  'Letzte {0} Tage':
      'Last {0} days',
  'erwartet {0} · {1} % · im Schnitt {2} °C':
      'expected {0} · {1} % · on average {2} °C',
  'Erwartet aus deinen eigenen Tagen mit derselben Außentemperatur ({0} Tage davor).':
      'Expected from your own days with the same outside temperature ({0} days before that).',
  'noch keine':
      'none yet',
  '{0} Ladungen · {1} min pro 10 % · Ø {2} kW':
      '{0} charges · {1} min per 10 % · Ø {2} kW',
  'Noch zu wenige Schnellladungen mit und ohne Vorheizen für einen Vergleich.':
      'Too few fast charges with and without preheating to compare yet.',
  'Mit vorgeheiztem Akku ist eine Ladung von 20 auf 70 % etwa {0} min schneller.':
      'With a preheated battery a charge from 20 to 70 % is about {0} min faster.',
  'Bisher hat das Vorheizen das Laden kaum schneller gemacht.':
      'So far preheating has hardly made charging faster.',
  'Das Heizen kostete im Schnitt {0} kWh ({1}).':
      'Heating cost {0} kWh ({1}) on average.',
  'Hat sich das Vorheizen gelohnt?':
      'Did preheating pay off?',
  'Vorgeheizt':
      'Preheated',
  'Nicht vorgeheizt':
      'Not preheated',
  'Zum Vorheizen':
      'To preheating',
  'Schnellladungen (Ø ab 25 kW) unter {0} °C außen; vorgeheizt heißt: Die Akkuheizung lief in der Stunde vor dem Laden.':
      'Fast charges (Ø from 25 kW) below {0} °C outside; preheated means the battery heater ran in the hour before charging.',
  'Schnellladungen (Ø ab 25 kW); vorgeheizt heißt: Die Akkuheizung lief in der Stunde vor dem Laden.':
      'Fast charges (Ø from 25 kW); preheated means the battery heater ran in the hour before charging.',
  'Abstecken':
      'Unplug',
  'reicht schon für {0}':
      'enough for {0} already',
  'für {0} reichen {1} %':
      '{1} % are enough for {0}',
  'ab {0} % langsam, gegen {1}':
      'slow from {0} %, around {1}',
  'jetzt langsam: 10 % dauern etwa {0} min':
      'slow now: 10 % take about {0} min',
  'Zu Wann abstecken':
      'To when to unplug',
  'Wann abstecken':
      'When to unplug',
  'Minuten pro 10 %':
      'Minutes per 10 %',
  'Am schnellsten lädt dein Tesla mit etwa {0} min pro 10 %. Ab {1} % dauert jedes Prozent mindestens doppelt so lange – darüber lohnt sich Abstecken meist.':
      'Your Tesla charges fastest at about {0} min per 10 %. From {1} % each percent takes at least twice as long – beyond that, unplugging usually pays off.',
  'Bis {0} % lädt dein Tesla gleichmäßig schnell; einen klaren Punkt, ab dem es langsam wird, gibt es noch nicht.':
      'Up to {0} % your Tesla charges evenly fast; there is no clear point where it slows down yet.',
  'Letzte 90 Tage: Bei {0} von {1} Schnellladungen hast du über {2} % hinaus geladen, im Schnitt {3} min für {4} %. Im schnellen Bereich wären es {5} min gewesen.':
      'Last 90 days: in {0} of {1} fast charges you went past {2} %, on average {3} min for {4} %. In the fast range that would have taken {5} min.',
  'Letzte 90 Tage: Bei keiner von {0} Schnellladungen hast du weit über {1} % hinaus geladen.':
      'Last 90 days: in none of {0} fast charges did you charge much past {1} %.',
  'Aus dem Akkustand während {0} deiner Schnellladungen (Ø ab 25 kW). Ladecockpit rechnet nur, es beendet kein Laden.':
      'From the battery level during {0} of your fast charges (average from 25 kW). Ladecockpit only calculates; it does not stop charging.',
  'Mehrkosten':
      'Extra cost',
  'Vergleich mit Verbrenner: {0} {1}, Tesla {2}, {3} {4}':
      'Combustion car comparison: {0} {1}, Tesla {2}, {3} {4}',
  'Verbrauch im Temperaturvergleich':
      'Consumption by temperature',
  'Verbrauch Winter und Sommer':
      'Winter and summer consumption',
  'Lädt · {0} kW':
      'Charging · {0} kW',
  '{0} € diesen Monat':
      '€{0} this month',
  '{0} Ladungen':
      '{0} charges',
  'Laden bis {0}':
      'Charge by {0}',
  'Stand {0}':
      'As of {0}',
  'Fahrtenbuch {0}':
      'Logbook {0}',
  'ladecockpit-fahrtenbuch':
      'ladecockpit-logbook',
  'Ladecockpit – Fahrtenbuch {0}':
      'Ladecockpit – logbook {0}',
  'Jede Fahrt aus dem Kilometerstand, mit Spalten für Ziel und Zweck (CSV)':
      'Every trip from the odometer, with columns for destination and purpose (CSV)',
  'LADEKURVE':
      'CHARGING CURVE',
  'Ladekurve':
      'Charging curve',
  'Spitze {0} kW':
      'Peak {0} kW',
  'Ø {0} kW':
      'Avg {0} kW',
  '- - Akku':
      '- - Battery',
  'Wo die Linie früh abfällt oder flach bleibt, war der Akku kalt oder die Säule geteilt oder gedrosselt. Ab etwa 50–60 % sinkt die Leistung immer.':
      'Where the line drops early or stays flat, the battery was cold or the charger was shared or throttled. From about 50–60 % the power always drops.',
  'Diesen Monat':
      'This month',
  'Ladungen':
      'Charges',
  'Ø Preis':
      'Avg price',
  'Das hat nicht geklappt.':
      'That did not work.',
  'Das hat nicht geklappt: {0}':
      'That did not work: {0}',
  'Ladecockpit':
      'Ladecockpit',
  'Fahrzeughinweise':
      'Vehicle alerts',
  'Ladekosten und Rechnungen für Tesla Model S, 3, X und Y':
      'Charging costs and invoices for Tesla Model S, 3, X and Y',
  'Bitte zuerst die Serveradresse einrichten.':
      'Please set up the server address first.',
  'Bitte eine gültige HTTP- oder HTTPS-Serveradresse eingeben.':
      'Please enter a valid HTTP or HTTPS server address.',
  'Unverschlüsseltes HTTP ist aus Sicherheitsgründen nur im eigenen Netz erlaubt (Tailscale oder Heimnetz). Für andere Adressen bitte HTTPS verwenden.':
      'For security, plain HTTP is only allowed inside your own network (Tailscale or home network). Please use HTTPS for other addresses.',
  'die Rechnung':
      'the invoice',
  'Die Rechnung ist auf dem Server noch nicht verfügbar.':
      'The invoice is not available on the server yet.',
  'Anmeldung fehlgeschlagen. Bitte App-Passwort prüfen.':
      'Sign-in failed. Please check the app password.',
  'CSV-Export fehlgeschlagen (HTTP {0}).':
      'CSV export failed (HTTP {0}).',
  'Für diesen Monat sind keine Rechnungen vorhanden.':
      'There are no invoices for this month.',
  'Rechnungs-ZIP fehlgeschlagen (HTTP {0}).':
      'Invoice ZIP failed (HTTP {0}).',
  'den Monatsbericht':
      'the month report',
  'die Jahresübersicht':
      'the year overview',
  'Anmeldung fehlgeschlagen (HTTP 401/403). Bitte App-Passwort und Zugriffsrechte prüfen.':
      'Sign-in failed (HTTP 401/403). Please check the app password and access rights.',
  'Server antwortet mit HTTP {0}.':
      'The server answers with HTTP {0}.',
  'Ungültige Antwort vom Ladecockpit.':
      'Invalid answer from Ladecockpit.',
  'Zeitüberschreitung: Der Server hat nicht rechtzeitig geantwortet. Bitte Verbindung prüfen und erneut versuchen.':
      'Timeout: the server did not answer in time. Please check the connection and try again.',
  'Sichere Verbindung fehlgeschlagen: Bitte HTTPS-Zertifikat und Serveradresse prüfen.':
      'Secure connection failed: please check the HTTPS certificate and the server address.',
  'Adresse: {0}':
      'Address: {0}',
  'Port: {0}':
      'Port: {0}',
  'Server nicht erreichbar: Netzwerk, Serveradresse oder VPN/Tailscale-Verbindung prüfen.\nDiagnose: {0}':
      'Server not reachable: check the network, the server address or the VPN/Tailscale connection.\nDiagnosis: {0}',
  'Netzwerkfehler bei der HTTP-Verbindung: {0}':
      'Network error on the HTTP connection: {0}',
  'Der Server hat eine ungültige Antwort gesendet. Bitte später erneut versuchen.':
      'The server sent an invalid answer. Please try again later.',
  'Verbindung fehlgeschlagen.\nDiagnose: {0} · {1}':
      'Connection failed.\nDiagnosis: {0} · {1}',
  'Ladecockpit {0} ist verfügbar (installiert: {1}).':
      'Ladecockpit {0} is available (installed: {1}).',
  'Später':
      'Later',
  'Download-Seite: {0}':
      'Download page: {0}',
  'Update laden':
      'Get update',
  'Noch kein erfolgreicher Abruf':
      'No successful fetch yet',
  '{0}.{1}.{2}, {3}:{4} Uhr':
      '{2}-{1}-{0}, {3}:{4}',
  'Serververbindung':
      'Server connection',
  'Eine Serveradresse ist auf diesem Gerät hinterlegt.':
      'A server address is stored on this device.',
  'Hinterlege die Adresse deines Ladecockpit-Servers.':
      'Enter the address of your Ladecockpit server.',
  'SERVERZUGRIFF':
      'SERVER ACCESS',
  'Externe Adresse (unterwegs)':
      'External address (on the go)',
  'Adresse mit Port, z. B. über Tailscale. Ohne interne Adresse genügt auch die im Heimnetz.':
      'Address with port, e.g. over Tailscale. Without an internal address, the home network address is enough.',
  'Interne Adresse (Heimnetz, optional)':
      'Internal address (home network, optional)',
  'Die Adresse im Heimnetz, z. B. http://192.168.178.30:8077. Die App erkennt selbst, wo du bist: im WLAN nimmt sie die interne, über mobile Daten die externe und wechselt, wenn eine nicht antwortet.':
      'The address in your home network, e.g. http://192.168.178.30:8077. The app detects where you are: on Wi-Fi it uses the internal one, on mobile data the external one, and switches when one does not answer.',
  'ANMELDUNG':
      'SIGN-IN',
  'App-Passwort':
      'App password',
  'Optional – nur wenn dein Server ein Passwort verlangt':
      'Optional – only if your server asks for a password',
  'Nach Updates suchen':
      'Check for updates',
  'Fragt beim Start bei GitHub nach der neuesten Version. Es werden keine Ladedaten übertragen.':
      'Asks GitHub for the newest version at start. No charging data is sent.',
  'Die Zugangsdaten werden geschützt auf diesem Gerät gespeichert. Die Verbindung erfolgt direkt zu deinem Server.':
      'The credentials are stored protected on this device. The app connects directly to your server.',
  'Abbrechen':
      'Cancel',
  'Speichern & verbinden':
      'Save & connect',
  'Zuhause geladen':
      'Charged at home',
  '{0} kWh':
      '{0} kWh',
  '{0} €/kWh':
      '{0} €/kWh',
  '{0} km/Tag':
      '{0} km/day',
  '{0} km':
      '{0} km',
  '{0} kW':
      '{0} kW',
  '{0} %/Tag':
      '{0} %/day',
  '{0} €/100 km':
      '{0} €/100 km',
  '{0} kWh/100 km':
      '{0} kWh/100 km',
  '{0} Tage':
      '{0} days',
  'Ja':
      'Yes',
  'Nein':
      'No',
  'MultiPass':
      'MultiPass',
  'Supercharger':
      'Supercharger',
  'Kosten':
      'Costs',
  'Datum unbekannt':
      'Date unknown',
  '{0}.{1}.{2} · {3}:{4} Uhr':
      '{2}-{1}-{0} · {3}:{4}',
  'Alle Monate':
      'All months',
  'Alle Netzwerke':
      'All networks',
  'Alle Standorte':
      'All sites',
  'Ladevorgänge':
      'Sessions',
  'Alle Zeiträume':
      'All periods',
  'Filter':
      'Filter',
  'Aktiv':
      'Active',
  'Zeitraum':
      'Period',
  'Netzwerk':
      'Network',
  'Standort':
      'Site',
  'Filter zurücksetzen':
      'Reset filters',
  'Keine Ladevorgänge für diese Filter gefunden.':
      'No sessions found for these filters.',
  'Unbekannter Standort':
      'Unknown site',
  'Energie':
      'Energy',
  ' · Rechnung vorhanden':
      ' · invoice available',
  'Es werden die ersten 50 Treffer angezeigt.':
      'The first 50 results are shown.',
  '{0} Std. {1} Min.':
      '{0} h {1} min',
  '{0} Min.':
      '{0} min',
  'Beginn':
      'Start',
  'Ende':
      'End',
  'Ladedauer':
      'Duration',
  'Geladene Energie':
      'Energy charged',
  ' kWh':
      ' kWh',
  'Gesamtkosten':
      'Total costs',
  'Ladekosten':
      'Charging costs',
  'Standgebühren':
      'Idle fees',
  'Gutschrift':
      'Credit',
  'Preis pro kWh':
      'Price per kWh',
  ' {0}/kWh':
      ' {0}/kWh',
  'Effektivpreis (berechnet)':
      'Effective price (calculated)',
  'Durchschnittsleistung':
      'Average power',
  ' kW':
      ' kW',
  'Start-Ladestand':
      'Battery at start',
  'Betreiber':
      'Operator',
  'Adresse':
      'Address',
  'Ladevorgang':
      'Session',
  'Schließen':
      'Close',
  'Geladen':
      'Charged',
  'Rechnung vorhanden':
      'Invoice available',
  'ZEITRAUM':
      'PERIOD',
  'ENERGIE UND KOSTEN':
      'ENERGY AND COSTS',
  'STANDORT':
      'SITE',
  'Für diesen Ladevorgang ist keine Rechnung hinterlegt.':
      'There is no invoice for this session.',
  'Rechnung öffnen':
      'Open invoice',
  'Historische Durchschnittswerte aus deinen erfassten Ladevorgängen – keine Live-Tarife.':
      'Historic averages from your recorded sessions – no live tariffs.',
  'Preisradar':
      'Price radar',
  'Günstigste Ladezeit':
      'Cheapest time to charge',
  'Günstigster Standort':
      'Cheapest site',
  'Standort · {0}':
      'Site · {0}',
  'Tarif nach Ladezeit':
      'Price by time of day',
  'Zeitfenster':
      'Time slot',
  ' · Günstigste Zeit':
      ' · cheapest time',
  'Deine häufigsten Ladestandorte':
      'Your most frequent charging sites',
  '{0} Ladestandorte':
      '{0} charging sites',
  'Durchschnittspreise und Ladehäufigkeit':
      'Average prices and how often you charge there',
  ' · Günstigster':
      ' · cheapest',
  'Preiswerte basieren auf den erfassten Rechnungsdaten und sind keine Live-Tarife.':
      'Prices are based on the recorded invoice data and are no live tariffs.',
  'Ladecockpit – Rechnungen {0}':
      'Ladecockpit – invoices {0}',
  'Ladecockpit Rechnungen {0}':
      'Ladecockpit invoices {0}',
  'Jahresübersicht · {0}':
      'Year overview · {0}',
  'Monatsbericht · {0}':
      'Month report · {0}',
  'JAHRESÜBERSICHT':
      'YEAR OVERVIEW',
  'MONATSAUSWERTUNG':
      'MONTH REPORT',
  'Deine Ladekosten im Jahr':
      'Your charging costs of the year',
  'Dein Ladebericht':
      'Your charging report',
  'Seite':
      'page',
  'Seiten':
      'pages',
  'Seite konnte nicht geladen werden.':
      'The page could not be loaded.',
  'CSV-Export':
      'CSV export',
  '{0}{1} Zeilen insgesamt':
      '{0}{1} lines in total',
  'Ladecockpit – Ladevorgänge als CSV':
      'Ladecockpit – sessions as CSV',
  'Ladecockpit CSV-Export':
      'Ladecockpit CSV export',
  'CSV teilen / speichern':
      'Share / save CSV',
  'Kostenentwicklung':
      'Cost development',
  '{0} Monate':
      '{0} months',
  'Letzter Monat':
      'Last month',
  'Monatsdurchschnitt':
      'Monthly average',
  'über {0} Monate':
      'over {0} months',
  'nicht erfasst':
      'not recorded',
  'Preis nicht hinterlegt':
      'no price set',
  '{0}{1} € ({2}{3} %) gegenüber Vormonat':
      '{0}{1} € ({2}{3} %) compared with the month before',
  'Vormonat ohne erfasste Kosten – kein Prozentvergleich':
      'Month before without recorded costs – no percentage comparison',
  '{0} kWh · {1} öffentliche Ladevorgänge':
      '{0} kWh · {1} public sessions',
  'Öffentlich: {0} € · Zuhause: {1}\nEnergie: öffentlich {2} kWh · zuhause {3}':
      'Public: {0} € · Home: {1}\nEnergy: public {2} kWh · home {3}',
  'Öffentlich':
      'Public',
  'Zuhause · erfasste Kosten':
      'Home · recorded costs',
  'Nicht erfasste Heimladekosten werden nicht als 0 € gewertet. Balken zeigen nur bekannte Kosten; Vergleiche berücksichtigen nur die erfassten Beträge.':
      'Home charging costs that were not recorded do not count as 0 €. Bars show known costs only; comparisons use only the recorded amounts.',
  'Berichte & Export':
      'Reports & export',
  'Ladehistorie exportieren':
      'Export charging history',
  'Alle Ladevorgänge als CSV für Excel':
      'All sessions as CSV for Excel',
  'Jahresübersicht {0}':
      'Year overview {0}',
  'Eine Zeile je Monat, z. B. für Steuer oder Arbeitgeber':
      'One line per month, e.g. for tax or your employer',
  'MONATSBERICHTE':
      'MONTH REPORTS',
  '{0} Ladevorgänge · {1}':
      '{0} sessions · {1}',
  '{0} € erfasste Kosten':
      '{0} € recorded costs',
  'Rechnungen als ZIP teilen':
      'Share invoices as ZIP',
  'Monatsbericht ansehen':
      'View month report',
  'Sobald Monatsdaten vorhanden sind, erscheinen deine Berichte hier.':
      'Your reports appear here as soon as there is data for a month.',
  'Monatsbericht öffnen oder die zugehörigen Rechnungen gesammelt teilen.':
      'Open the month report or share its invoices in one file.',
  'Rechnung · {0}':
      'Invoice · {0}',
  'LADERECHNUNG':
      'CHARGING INVOICE',
  'PDF-Seite konnte nicht geladen werden.':
      'The PDF page could not be loaded.',
  'LETZTER BEKANNTER STAND':
      'LAST KNOWN STATE',
  'LIVE-FAHRZEUGDATEN':
      'LIVE VEHICLE DATA',
  'AKKUSTAND':
      'BATTERY LEVEL',
  'Wird geladen':
      'Charging',
  'Lädt derzeit nicht':
      'Not charging right now',
  'Ladestatus nicht verfügbar':
      'Charging state not available',
  'FAHRZEUGSTATUS':
      'VEHICLE STATUS',
  'Dein Ladecockpit':
      'Your Ladecockpit',
  'LÄDT':
      'CHARGING',
  'BATTERIE':
      'BATTERY',
  'REICHWEITE':
      'RANGE',
  'Ladelimit {0} %':
      'Charge limit {0} %',
  'Stand · {0}':
      'As of · {0}',
  'Voraussichtlich fertig · {0}':
      'Expected to finish · {0}',
  'Ladegeschwindigkeit · {0} % pro Stunde':
      'Charging speed · {0} % per hour',
  'Keine Fahrzeugdaten':
      'No vehicle data',
  'Fahrzeugdaten live':
      'Vehicle data live',
  'Letzter Stand':
      'Last known state',
  'Einrichtung fehlt':
      'Setup missing',
  'Verbunden':
      'Connected',
  'Nicht verbunden':
      'Not connected',
  'Tesla-Zugang muss zuerst auf dem Ladecockpit-Server eingerichtet werden.':
      'The Tesla access has to be set up on the Ladecockpit server first.',
  'Der Tesla-Zugang ist eingerichtet, aktuell besteht aber keine Verbindung.':
      'The Tesla access is set up, but there is no connection right now.',
  'Nicht eingerichtet · optional':
      'Not set up · optional',
  'Nicht erreichbar':
      'Not reachable',
  'Home Assistant ist eingerichtet, antwortet aktuell aber nicht.':
      'Home Assistant is set up but does not answer right now.',
  'Verbindung prüfen':
      'Check connection',
  'Tailscale ist auf dem Handy offenbar aus. Öffne die Tailscale-App, verbinde dich und tippe dann auf „Erneut versuchen“.':
      'Tailscale seems to be off on this phone. Open the Tailscale app, connect and then tap "Try again".',
  'Du bist über mobile Daten verbunden. Die Adresse {0} gibt es nur in deinem WLAN zu Hause. Schalte Tailscale ein und trag unter „Verbindung einrichten“ die Tailscale-Adresse deines Servers ein (sie beginnt mit 100.).':
      'You are on mobile data. The address {0} only exists in your Wi-Fi at home. Turn on Tailscale and enter your server\'s Tailscale address under "Set up connection" (it starts with 100.).',
  'Bist du unterwegs? Die Adresse {0} gibt es nur in deinem WLAN zu Hause. Unterwegs brauchst du Tailscale und die Tailscale-Adresse deines Servers (sie beginnt mit 100.).':
      'Are you away from home? The address {0} only exists in your Wi-Fi at home. Away from home you need Tailscale and your server\'s Tailscale address (it starts with 100.).',
  'Alles verbunden':
      'All connected',
  'Verbindungen':
      'Connections',
  'Tesla':
      'Tesla',
  'Status aktualisieren':
      'Refresh status',
  'Tesla-Fehler: {0}':
      'Tesla error: {0}',
  'Home Assistant':
      'Home Assistant',
  'Home-Assistant-Fehler: {0}':
      'Home Assistant error: {0}',
  'Letzte Synchronisation':
      'Last sync',
  'Letzter erfolgreicher App-Abruf':
      'Last successful fetch by the app',
  'Nächste Synchronisation':
      'Next sync',
  'Hinweis: {0}':
      'Note: {0}',
  'Ladevorgänge diesen Monat':
      'Sessions this month',
  'Gesamtkosten diesen Monat':
      'Total costs this month',
  'Unterwegs geladen':
      'Charged on the road',
  'Ø Preis unterwegs':
      'Avg price on the road',
  ' €/kWh':
      ' €/kWh',
  'Wird aktualisiert':
      'Refreshing',
  'Aktualisieren':
      'Refresh',
  'Verbindung':
      'Connection',
  'Daten werden aktualisiert':
      'Refreshing data',
  'Daten geladen':
      'Data loaded',
  'Letzter Stand · {0}':
      'Last known state · {0}',
  'Aktualisiert · {0}':
      'Updated · {0}',
  'Verbindung nicht möglich':
      'Cannot connect',
  'Keine Verbindung zum Server':
      'No connection to the server',
  'Aktualisierung fehlgeschlagen':
      'Refresh failed',
  'Du siehst den letzten Stand, den dein Handy gespeichert hat. {0}':
      'You see the last figures your phone has kept. {0}',
  'Die zuletzt geladenen Daten bleiben sichtbar. {0}':
      'The figures loaded last stay visible. {0}',
  'Erneut versuchen':
      'Try again',
  'Verbindung einrichten':
      'Set up connection',
  'Lade dein Cockpit':
      'Loading your cockpit',
  'Fahrzeug- und Ladedaten werden sicher vom Server abgerufen.':
      'Vehicle and charging data are fetched securely from the server.',
  'MONATSÜBERBLICK':
      'MONTH OVERVIEW',
  'Ladeaktivität und Kosten auf einen Blick':
      'Charging activity and costs at a glance',
  'Für diesen Monat liegen noch keine Kennzahlen vor.':
      'There are no figures for this month yet.',
  'Letzter Ladevorgang':
      'Last session',
  'Gesamt':
      'Total',
  'Ladeprognose':
      'Charging forecast',
  'Fahrzeug':
      'Vehicle',
  'Die Daten kommen direkt von deinem eigenen Ladecockpit.':
      'The data comes directly from your own Ladecockpit.',
  'Ladeaktivität':
      'Charging activity',
  'Deine Ladevorgänge':
      'Your sessions',
  'Finde frühere Ladungen und filtere nach Zeitraum, Ladenetz oder Standort.':
      'Find earlier sessions and filter by period, network or site.',
  'Noch keine Ladevorgänge':
      'No sessions yet',
  'Sobald dein Ladecockpit Ladevorgänge erfasst hat, erscheinen sie hier.':
      'Sessions appear here as soon as your Ladecockpit has recorded some.',
  'Kosten & Überblick':
      'Costs & overview',
  'Deine Auswertungen':
      'Your reports',
  'Behalte Ladepreise, Kostenentwicklung und deine Monatsberichte im Blick.':
      'Keep an eye on charging prices, cost development and your month reports.',
  'Noch nicht verbunden':
      'Not connected yet',
  'Richte die Verbindung zu deinem Ladecockpit ein, um Fahrzeugstatus, Ladevorgänge und Kosten hier zu sehen.':
      'Set up the connection to your Ladecockpit to see vehicle status, sessions and costs here.',
  'Cockpit':
      'Cockpit',
  'Auswertung':
      'Reports',
  'Statistiken':
      'Statistics',
  'Deine Fahrzeugstatistiken':
      'Your vehicle statistics',
  'Mehr über Akku und Fahrverhalten':
      'Learn more about your battery and driving',
  'Dieselben Langzeitdaten und Berechnungen wie in der Weboberfläche.':
      'The same long-term data and calculations as in the web interface.',
  'Noch keine Statistiken verfügbar':
      'No statistics available yet',
  'Sobald genügend Fahrzeug-, Lade- und Fahrdaten vorliegen, erscheinen die Auswertungen hier.':
      'The statistics will appear here once enough vehicle, charging and driving data is available.',
  'Die Statistiken werden vom Ladecockpit-Server geliefert. Fehlende Werte werden nicht geschätzt.':
      'Statistics are provided by the Ladecockpit server. Missing values are not estimated.',
  'Akku-Gesundheit':
      'Battery health',
  'Langfristige Entwicklung der vom Fahrzeug geschätzten Reichweite bei 100 % Ladung.':
      'Long-term trend of the range estimated by the vehicle at 100% charge.',
  'Geschätzte Reichweite im Wochenverlauf · Tippe auf den Verlauf':
      'Estimated range over time · Tap the chart',
  'Geschätzte Reichweite im Wochenverlauf':
      'Estimated range over time',
  'Zeitraum der Messreihe':
      'Chart period',
  'Für diesen Zeitraum liegen noch nicht genügend Messpunkte vor.':
      'There are not enough data points for this period yet.',
  '{0} Messpunkte · geschätzte Reichweite im Wochenverlauf':
      '{0} data points · estimated range over time',
  'Verbrauch je Außentemperatur':
      'Consumption by outside temperature',
  'Für den Temperaturvergleich liegen noch nicht genügend Daten vor.':
      'There is not enough data for a temperature comparison yet.',
  'Wie sich dein Energieverbrauch abhängig von der Außentemperatur verändert.':
      'How your energy consumption changes with outside temperature.',
  'Unter {0} °C':
      'Below {0} °C',
  'Über {0} °C':
      'Above {0} °C',
  '{0} bis {1} °C':
      '{0} to {1} °C',
  '{0} {1} · {2} Tage':
      '{0} {1} · {2} days',
  '{0} {1} · {2}':
      '{0} {1} · {2}',
  '{0} {1}':
      '{0} {1}',
  'Winter gegen Sommer':
      'Winter vs summer',
  'Aktuell':
      'Current',
  'Noch zu wenig Strecke':
      'Not enough distance yet',
  'Vergleich der letzten zwölf Monate nach Winter- und Sommerzeit sowie nach Jahreszeiten.':
      'Comparison of the last twelve months by winter/summer time and seasons.',
  'Bestwerte & Rekorde':
      'Best values & records',
  'Günstigster Ladepreis':
      'Lowest charging price',
  'Höchste Ladeleistung':
      'Highest charging power',
  'Größte Lademenge':
      'Largest charge',
  'Teuerster Ladepreis':
      'Highest charging price',
  'Längste Tagesstrecke':
      'Longest daily distance',
  'Meiste Kilometer im Monat':
      'Most kilometres in a month',
  'Effizientester Monat':
      'Most efficient month',
  'Günstigster Monat':
      'Cheapest month',
  'Noch keine Rekorde erfasst.':
      'No records yet.',
  'So fährst du':
      'How you drive',
  'Fahrtage':
      'Driving days',
  'Anteil der Fahrtage':
      'Share of days with driving',
  'Winterzeit':
      'Winter time',
  'Sommerzeit':
      'Summer time',
  'Noch nicht genügend Messwerte':
      'Not enough readings yet',
  'Seit {0}':
      'Since {0}',
  'Jahreszeiten im Detail':
      'Seasons in detail',
  'Frühling':
      'Spring',
  'Herbst':
      'Autumn',
  'Gesamtstrecke':
      'Total distance',
  'Durchschnitt über alle Kalendertage':
      'Average across all calendar days',
  'Strecke pro Fahrtag':
      'Distance per driving day',
  'Fahrten insgesamt':
      'Total trips',
  'Durchschnittliche Fahrt':
      'Average trip',

  '{0} {1} · {2} % der Strecke':
      '{0} {1} · {2}% of distance',

  'Fahrten pro Woche':
      'Trips per week',
  'Typische Fahrt':
      'Typical trip',
  'Längste Fahrt':
      'Longest trip',
  'Fahrleistung nach Wochentag':
      'Distance by weekday',
  'Fahrten nach Tageszeit':
      'Trips by time of day',
  'Fahrten nach Länge':
      'Trips by length',
  'Kurzstrecke':
      'Short trips',
  'Stadt':
      'City',
  'Regional':
      'Regional',
  'Langstrecke':
      'Long-distance trips',
  'Anteil {0} %':
      '{0}% share',
  '{0} Fahrten':
      '{0} trips',
  'Ausgewertet über {0} Tage Fahrdaten.':
      'Based on {0} days of driving data.',
  'Anmeldung fehlgeschlagen. Bitte App-Passwort und Zugriffsrechte prüfen.':
      'Sign-in failed. Please check the app password and access rights.',
  '{0} konnte nicht geladen werden (HTTP {1}).':
      'Could not load {0} (HTTP {1}).',
  'Ungültige Antwort für {0}.':
      'Invalid answer for {0}.',
  'Akkustand':
      'Battery level',
  'Reichweite':
      'Range',
  'Stand von':
      'As of',
  'Akku-Untergrenze':
      'Battery floor',
  'Ladelimit':
      'Charge limit',
  'Anzahl':
      'Count',
  'Reine Ladekosten':
      'Charging costs only',
  'Durchschnittspreis':
      'Average price',
  'Durchschnittliche Ladeleistung':
      'Average charging power',
  'Gutschriften':
      'Credits',
  'Ladenetz':
      'Network',
  'Voraussichtlicher Ladestopp':
      'Expected charging stop',
  'Prognose':
      'Forecast',
  'Tage bis zur Untergrenze':
      'Days until the floor',
  'Akkuverlust pro Tag':
      'Battery used per day',
  'Strecke pro Tag':
      'Distance per day',
  'Mögliche Ersparnis':
      'Possible saving',
  'Empfohlener Standort':
      'Recommended site',
  'Empfohlenes Datum':
      'Recommended date',
  'Modell':
      'Model',
  'Ausstattung':
      'Trim',
  'Farbe':
      'Colour',
  'Felgen':
      'Wheels',
  'Fahrzeug-ID':
      'Vehicle ID',
  'Baureihe':
      'Generation',
  'Reichweite bei 100 %':
      'Range at 100 %',
  'Veränderung':
      'Change',
  'Seit':
      'Since',
  'Messwerte':
      'Readings',
  'Supercharger-Anteil':
      'Supercharger share',
  'Kosten pro 100 km':
      'Costs per 100 km',
  'Verbrauch pro 100 km':
      'Consumption per 100 km',
  'Gefahrene Strecke':
      'Distance driven',
  'Strecke gemessen seit':
      'Distance measured since',
  'Ersparnis gegenüber Verbrenner':
      'Saving compared with a combustion car',
  'Vergleichbare Spritkosten':
      'Comparable fuel costs',
  'Bezeichnung':
      'Label',
  'Preis zur besten Ladezeit':
      'Price at the best time',
  'Preis am günstigsten Standort':
      'Price at the cheapest site',
  'Januar':
      'January',
  'Februar':
      'February',
  'März':
      'March',
  'April':
      'April',
  'Mai':
      'May',
  'Juni':
      'June',
  'Juli':
      'July',
  'August':
      'August',
  'September':
      'September',
  'Oktober':
      'October',
  'November':
      'November',
  'Dezember':
      'December',
  'Auswertungen':
      'Reports',
  'Ort oder Betreiber suchen':
      'Search place or operator',
  'DESIGN':
      'DESIGN',
  'Klassisch':
      'Classic',
  'Dynamisch':
      'Dynamic',
  'Gilt wie in der Web-App für alle Geräte mit diesem Server. Klassisch folgt hell und dunkel des Handys.':
      'Like in the web app, this applies to every device using this server. Classic follows the phone\'s light or dark setting.',
  'Design konnte nicht gespeichert werden (HTTP {0}).':
      'Could not save the design (HTTP {0}).',
  'App sperren':
      'Lock the app',
  'Fragt beim Öffnen nach Fingerabdruck, Gesicht oder der Geräte-PIN.':
      'Asks for fingerprint, face or the phone\'s PIN when the app opens.',
  'Ladecockpit entsperren':
      'Unlock Ladecockpit',
  'Ladecockpit ist gesperrt':
      'Ladecockpit is locked',
  'Entsperren':
      'Unlock',
  'Hier lädst du am günstigsten':
      'Where you charge cheapest',
  'Ladezeit · noch keine Ladevorgänge':
      'Time of day · no sessions yet',
  'Ladezeit · {0}':
      'Time of day · {0}',
  'Standort · noch keine Ladevorgänge':
      'Site · no sessions yet',
  '1 Ladevorgang':
      '1 session',
  '{0} Ladevorgänge':
      '{0} sessions',
  'noch wenig aussagekräftig':
      'too few to tell',
  'Günstigster Standort: {0} €/kWh':
      'Cheapest site: {0} €/kWh',
  '{0} · {1} · {2}{3}':
      '{0} · {1} · {2}{3}',
  ' (nur {0})':
      ' (only {0})',
  'Als PDF teilen oder speichern':
      'Share or save as PDF',
  'Betreiber gespeichert: {0}':
      'Operator saved: {0}',
  'Betreiber konnte nicht gespeichert werden (HTTP {0}).':
      'Could not save the operator (HTTP {0}).',
  'Betreiber korrigieren':
      'Correct operator',
  'Betreiber zuordnen':
      'Assign operator',
  'Der Server kann noch keine Betreiber zuordnen. Bitte Ladecockpit aktualisieren.':
      'The server cannot assign operators yet. Please update Ladecockpit.',
  'Die Rechnung konnte nicht geladen werden (HTTP {0}).':
      'Could not load the invoice (HTTP {0}).',
  'Filter entfernen':
      'Remove filter',
  'Gutschrift von Tesla':
      'Credit from Tesla',
  'Keine Ladevorgänge für „{0}“ gefunden.':
      'No sessions found for "{0}".',
  'MultiPass: Laden bei einem anderen Anbieter, abgerechnet über Tesla.':
      'MultiPass: charged at another operator, billed through Tesla.',
  'Andere Ladekarte':
      'Other charge card',
  'Mit Karte oder App eines anderen Anbieters bezahlt, nicht über Tesla. Aus der hochgeladenen Rechnung.':
      'Paid with another provider\'s card or app, not through Tesla. From the uploaded invoice.',
  'Speichern':
      'Save',
  'Wer betreibt diese Station?':
      'Who runs this station?',
  'Zuordnung entfernen':
      'Remove assignment',
  'Zuordnung entfernt':
      'Assignment removed',
  'z. B. Fastned':
      'e.g. Fastned',
  '{0} · gilt für alle Ladungen an dieser Station, auch die bisherigen.':
      '{0} · applies to every session at this station, past and future.',
  '{0}/kWh':
      '{0}/kWh',
  'Nacht- und Tagpreis je Standort':
      'Off-peak and peak price per site',
  'Viele Supercharger sind nachts und früh morgens günstiger (Nebenzeit) als tagsüber (Hauptzeit). Die Preise stammen aus deinen Rechnungen; die genauen Uhrzeiten zeigt die Tesla-App.':
      'Many Superchargers cost less at night and early in the morning (off-peak) than during the day (peak). The prices come from your invoices; Tesla\'s app shows the exact hours.',
  'Sobald du an einem Standort einmal nachts und einmal tagsüber geladen hast, stehen hier seine beiden Preise.':
      'Once you have charged at a site both at night and during the day, its two prices show up here.',
  'Nebenzeit erlebt um {0} Uhr':
      'Off-peak seen at {0}',
  'Nebenzeit':
      'Off-peak',
  'Hauptzeit':
      'Peak',
  'Deine {0} kWh aus der Hauptzeit an diesen Standorten hätten in der Nebenzeit {1} € weniger gekostet.':
      'Your {0} kWh at peak time at these sites would have cost €{1} less off-peak.',
  'Datensicherung':
      'Backup',
  'Datensicherung fehlgeschlagen (HTTP {0}).':
      'Backup failed (HTTP {0}).',
  'Der Server hat nicht rechtzeitig geantwortet. Bitte in den Ladevorgängen prüfen, ob die Sicherung eingespielt wurde.':
      'The server did not answer in time. Please check your charging sessions to see whether the backup was restored.',
  'Der Server kann noch keine Sicherung einspielen. Bitte Ladecockpit aktualisieren.':
      'The server cannot restore a backup yet. Please update Ladecockpit.',
  'Die Sicherung ist zu groß. Es wurde nichts geändert.':
      'The backup is too large. Nothing was changed.',
  'Die Sicherung stammt von einem neueren Ladecockpit. Bitte zuerst den Server aktualisieren. Es wurde nichts geändert.':
      'This backup was made by a newer Ladecockpit. Please update the server first. Nothing was changed.',
  'Die Datei ist keine lesbare Ladecockpit-Sicherung. Es wurde nichts geändert.':
      'This file is not a readable Ladecockpit backup. Nothing was changed.',
  'Einspielen fehlgeschlagen (HTTP {0}).':
      'Restore failed (HTTP {0}).',
  'Sicherung einspielen?':
      'Restore backup?',
  'Ladehistorie, Messwerte und Einstellungen auf deinem Server werden durch den Stand aus dieser Datei ersetzt. Was danach dazugekommen ist, geht verloren. Das lässt sich nicht rückgängig machen.':
      'The charging history, readings and settings on your server will be replaced with those in this file. Anything added since then is lost. This cannot be undone.',
  'Im Zweifel vorher unter „Datensicherung“ den jetzigen Stand speichern. Die Tesla-Anmeldung bleibt erhalten.':
      'If in doubt, save the current state under “Backup” first. The Tesla sign-in is kept.',
  'Ersetzen':
      'Replace',
  'Sicherung eingespielt: {0} Ladungen, {1} Rechnungen.':
      'Backup restored: {0} sessions, {1} invoices.',
  'Sicherung einspielen':
      'Restore backup',
  'Wird eingespielt …':
      'Restoring …',
  'Den Stand aus einer gespeicherten Sicherung wiederherstellen':
      'Bring back the state from a saved backup',
  'Einrichtung prüfen':
      'Setup check',
  'Gespart':
      'Saved',
  'Ladecockpit Datensicherung':
      'Ladecockpit backup',
  'Ladehistorie, Messwerte und Rechnungen in einer Datei teilen oder speichern':
      'Share or save charging history, readings and invoices in one file',
  'Pro 100 km: Tesla und Verbrenner':
      'Per 100 km: Tesla and combustion car',
  'Radar für {0}':
      'Radar for {0}',
  'Tesla ({0} € pro 100 km)':
      'Tesla ({0} € per 100 km)',
  'Verbrenner':
      'Combustion car',
  'Verbrenner ({0} L/100 km · {1} €/L bezahlt)':
      'Combustion car ({0} L/100 km · {1} €/L paid)',
  'Verbrenner ({0} L/100 km · {1} €/L)':
      'Combustion car ({0} L/100 km · {1} €/L)',
  'Verbrenner ({0} L/100 km · Ø {1} €/L je Tag)':
      'Combustion car ({0} L/100 km · Ø {1} €/L per day)',
  'Vergleich mit Verbrenner':
      'Compared with a combustion car',
  'Vergleich mit Verbrenner · {0} km':
      'Compared with a combustion car · {0} km',
  'Vergleich mit Verbrenner: {0} {1}, Tesla {2}, gespart {3}':
      'Compared with a combustion car: {0} {1}, Tesla {2}, saved {3}',
  'Was auffällt':
      'What stands out',
  'Zu den Ladevorgängen':
      'To the sessions',
  'Zum Monatsüberblick':
      'To the monthly overview',
  'Zum Preisradar':
      'To the price radar',
  '{0} Tipps für mehr Auswertungen':
      '{0} tips for more insights',
  '{0} von {1} Entitäten prüfen':
      '{0} of {1} entities need a look',
  '{0}: Tesla {1} €, Verbrenner {2} €':
      '{0}: Tesla {1} €, combustion car {2} €',
  'Nächster Schritt: {0}':
      'Next step: {0}',
  'Tipp ausblenden':
      'Hide tip',
  'Tipp ausgeblendet':
      'Tip hidden',
  'Tipps werden wieder gezeigt':
      'Tips are shown again',
  'Ausgeblendete Tipps wieder zeigen ({0})':
      'Show hidden tips again ({0})',
  'Konnte nicht gespeichert werden (HTTP {0}).':
      'Could not save (HTTP {0}).',
  'Auto offline':
      'Car offline',
  'Zum Standverlust':
      'To standby loss',
  'Schlaf':
      'Asleep',
  'Wach ohne erkennbaren Grund':
      'Awake for no visible reason',
  'Wächter-Modus':
      'Sentry Mode',
  'Klima & Vorklimatisieren':
      'Climate & preconditioning',
  'Überhitzungsschutz der Kabine':
      'Cabin Overheat Protection',
  'Akkuheizung':
      'Battery heater',
  'Ohne Empfang':
      'No reception',
  'wach/schlafend':
      'awake/asleep',
  'Klima':
      'climate',
  'Überhitzungsschutz (kühlt aktiv)':
      'Cabin Overheat Protection (actively cooling)',
  'Vorklimatisieren':
      'preconditioning',
  'Schätzung aus {0} Standzeiten: aufgeteilt danach, was lief; die Leistung je Verbraucher ist aus deinen eigenen Daten gerechnet. Die echte Aufteilung gibt Tesla nicht heraus.':
      'Estimate from {0} stops: split by what was running; the power of each item is fitted to your own data. Tesla does not report the real split.',
  'Schätzung mit typischen Leistungswerten: aufgeteilt danach, was lief. Ab 10 Standzeiten rechnet Ladecockpit mit deinen eigenen Daten.':
      'Estimate with typical power figures: split by what was running. From 10 stops on, Ladecockpit uses your own data.',
  'Die Aufteilung nach Verbrauchern erscheint nach {0} Standzeiten mit erfassten Zuständen (bisher {1}).':
      'The split by consumer appears after {0} stops with recorded car states ({1} so far).',
  'Akku-Verlust im Stand':
      'Battery lost while parked',
  '{0} Prozent Akku pro Tag im Stand':
      '{0} percent battery a day while parked',
  'pro Tag':
      'per day',
  '{0} kWh/Tag · {1} € im Monat':
      '{0} kWh/day · €{1} a month',
  '{0} kWh/Tag':
      '{0} kWh/day',
  'Wofür der Strom draufgeht':
      'What uses the energy',
  '{0} % · {1} kWh/Tag':
      '{0} % · {1} kWh/day',
  '{0} % · {1} %/Tag':
      '{0} % · {1} %/day',
  '{0} h am Tag':
      '{0} h a day',
  'Im Stand {0}× am Tag geweckt':
      'Woken {0}× a day while parked',
  'Für die Aufteilung diese Entitäten in Home Assistant einschalten: {0}':
      'For the split, switch these entities on in Home Assistant: {0}',
  'Akku und Innenraum werden vorkonditioniert':
      'Preconditioning battery and cabin',
  'Akku wird vorgeheizt':
      'Battery is warming up',
  'Innenraum wird vorklimatisiert':
      'Preconditioning the cabin',
  'innen {0} → {1} °C':
      'inside {0} → {1} °C',
  'innen {0} °C':
      'inside {0} °C',
  'Unterwegs nach {0}':
      'On the way to {0}',
  'Ankunft mit {0} %':
      'arriving with {0} %',
  'in {0} min':
      'in {0} min',
  '{0} A':
      '{0} A',
  '3 Phasen':
      '3 phases',
  '1 Phase':
      '1 phase',
  'Ladelimit {0} % (Auto)':
      'Charge limit {0} % (car)',
  'Ladefenster':
      'Charge window',
  'Ladefenster ändern':
      'Change the charge window',
  'Unter der Untergrenze meldet Ladecockpit „Bald laden“. In der Anzeige hat das im Auto eingestellte Ladelimit Vorrang.':
      'Below the lower bound Ladecockpit says "Charge soon". In the display the charge limit set in the car takes precedence.',
  'Ladelimit auch im Auto setzen':
      'Also set the charge limit in the car',
  'Über die Tesla-Integration in Home Assistant: beim Speichern und beim Wechsel der Jahreszeit. Die Tesla-App zeigt dann dasselbe Limit. Ein zwischendurch von Hand gewähltes Limit bleibt. Steht das Auto ohne Empfang, holt Ladecockpit es nach, sobald es sich wieder meldet.':
      'Through the Tesla integration in Home Assistant: when you save and when the season changes. The Tesla app then shows the same limit. A limit you set by hand in between stays. If the car has no reception, Ladecockpit catches up when it is back.',
  'Gespeichert. Ladelimit im Auto auf {0} % gesetzt':
      'Saved. Charge limit in the car set to {0} %',
  'Gespeichert. Das Auto ist gerade nicht erreichbar; Ladecockpit setzt das Limit, sobald es sich wieder meldet.':
      'Saved. The car cannot be reached right now; Ladecockpit sets the limit as soon as it is back.',
  'Ganzes Jahr':
      'All year',
  'Untergrenze':
      'Lower bound',
  'Im Winter ein anderes Fenster':
      'A different window in winter',
  'Winter':
      'Winter',
  'Sommer':
      'Summer',
  'Winter von':
      'Winter from',
  'Winter bis':
      'Winter until',
  'Ladefenster gespeichert':
      'Charge window saved',
  'Wächter-Einstellung konnte nicht geladen werden (HTTP {0}).':
      'Could not load the Sentry Mode setting (HTTP {0}).',
  'Wächter-Einstellung konnte nicht gespeichert werden (HTTP {0}).':
      'Could not save the Sentry Mode setting (HTTP {0}).',
  'Wächter-Modus aus bei {0}, sonst an':
      'Sentry Mode off at {0}, on elsewhere',
  'Wächter-Modus je Ort: aus':
      'Sentry Mode by place: off',
  'Wächter-Modus je Ort':
      'Sentry Mode by place',
  'Wächter-Modus automatisch schalten':
      'Switch Sentry Mode automatically',
  'Aus in diesen Zonen':
      'Off in these zones',
  'Home Assistant hat noch keine Zonen. Orte wie Zuhause oder die Tiefgarage bei der Arbeit legst du unter Einstellungen → Bereiche & Zonen an.':
      'Home Assistant has no zones yet. Add places such as home or the car park at work under Settings → Areas & zones.',
  'Bei jedem Abstellen schaltet Ladecockpit den Wächter-Modus in diesen Zonen aus und überall sonst ein – über die Tesla-Integration in Home Assistant, meist innerhalb von 10 Minuten nach dem Parken. Schaltest du von Hand um, bleibt das bis zum nächsten Abstellen. Ohne Empfang (Tiefgarage) erreicht kein Befehl das Auto: Ladecockpit holt es nach, sobald das Auto sich wieder meldet und noch dort steht. Damit es dort auch ohne Empfang sicher aus ist, den Ort zusätzlich in der Tesla-App ausschließen (Wächter-Modus → Zuhause/Arbeit/Favoriten ausschließen).':
      'Each time the car is parked, Ladecockpit switches Sentry Mode off in these zones and on everywhere else, through the Tesla integration in Home Assistant (usually within 10 minutes of parking). If you switch it by hand, that stays until the next stop. Without reception (underground car park) no command reaches the car: Ladecockpit tries once the car is back, if it is still parked there. To be safe there without reception, also exclude the place in the Tesla app (Sentry Mode → Exclude Home/Work/Favorites).',
  'Das Auto steht gerade: {0}.':
      'The car is at: {0}.',
  'außerhalb aller Zonen':
      'outside all zones',
  'Gespeichert. Wächter-Modus eingeschaltet':
      'Saved. Sentry Mode switched on',
  'Gespeichert. Wächter-Modus ausgeschaltet':
      'Saved. Sentry Mode switched off',
  'Gespeichert. Das Auto ist gerade nicht erreichbar; Ladecockpit schaltet, sobald es sich wieder meldet.':
      'Saved. The car cannot be reached right now; Ladecockpit switches once it is back.',
  'Wächter-Einstellung gespeichert':
      'Sentry Mode setting saved',
  'Der Server kann das Ladefenster noch nicht speichern. Bitte Ladecockpit aktualisieren.':
      'The server cannot save the charge window yet. Please update Ladecockpit.',
  'Ladefenster konnte nicht gespeichert werden (HTTP {0}).':
      'Could not save the charge window (HTTP {0}).',
  'Winter {0}–{1} %':
      'Winter {0}–{1} %',
  'Sommer {0}–{1} %':
      'Summer {0}–{1} %',
  'TESLA-DEVELOPER-APP':
      'TESLA DEVELOPER APP',
  'Client ID':
      'Client ID',
  'Client Secret (optional)':
      'Client secret (optional)',
  'Leer lassen für eine Tesla-„Open Source App“ (Anmeldung per PKCE).':
      'Leave empty for a Tesla "Open Source App" (sign-in with PKCE).',
  'Weiterleitungs-Adresse':
      'Redirect URI',
  'Muss in der Developer-App unter „Zulässige Weiterleitungs-URI(s)“ stehen. Mit http://localhost:… nimmt die App die Anmeldung selbst an.':
      'Must be listed under "Allowed Redirect URI(s)" in the developer app. With http://localhost:… the app receives the sign-in itself.',
  'Region':
      'Region',
  'Europa, Naher Osten, Afrika':
      'Europe, Middle East, Africa',
  'Nordamerika, Asien-Pazifik':
      'North America, Asia-Pacific',
  'Bei Tesla angemeldet':
      'Signed in to Tesla',
  'Nicht angemeldet':
      'Not signed in',
  'Abmelden':
      'Sign out',
  'Neu bei Tesla anmelden':
      'Sign in to Tesla again',
  'Bei Tesla anmelden':
      'Sign in to Tesla',
  'Warte auf die Weiterleitung von Tesla …':
      'Waiting for Tesla to redirect …',
  'Landet der Browser nach der Anmeldung auf einer Fehlerseite, kopiere dessen Adresse (sie enthält „code=“) und füge sie hier ein:':
      'If the browser ends up on an error page after signing in, copy its address (it contains "code=") and paste it here:',
  'Adresse nach der Anmeldung':
      'Address after sign-in',
  'Anmeldung abschließen':
      'Finish sign-in',
  'LADEHISTORIE':
      'CHARGING HISTORY',
  'Ein Abruf ist eine bezahlte Tesla-Anfrage (Bruchteil eines Cents, vom Monatsguthaben gedeckt).':
      'Each fetch is a paid Tesla request (a fraction of a cent, covered by the monthly credit).',
  '{0} Ladungen bei Tesla, die neuesten {1} abgerufen.':
      '{0} charges at Tesla, fetched the newest {1}.',
  '{0} Ladungen abgerufen.':
      'Fetched {0} charges.',
  'Bitte zuerst die Client ID deiner Tesla-Developer-App eintragen.':
      'Please enter the client ID of your Tesla developer app first.',
  'Die App kann die Weiterleitung nicht selbst annehmen ({0}). Füge die Adresse danach unten ein.':
      'The app cannot receive the redirect itself ({0}). Paste the address below afterwards.',
  'Der Browser ließ sich nicht öffnen.':
      'Could not open the browser.',
  'Keine Weiterleitung angekommen. Füge die Adresse aus dem Browser unten ein.':
      'No redirect arrived. Paste the address from the browser below.',
  'Bitte zuerst auf „Bei Tesla anmelden“ tippen.':
      'Please tap "Sign in to Tesla" first.',
  'Angemeldet. Jetzt „Ladecockpit nur auf dem Handy nutzen“ einschalten oder die Verbindung testen.':
      'Signed in. Now turn on "Use Ladecockpit on the phone only" or test the connection.',
  'Der Vergleich mit einem Verbrenner wird ab {0} km Fahrstrecke angezeigt. Aktuell erfasst: {1} km.':
      'The comparison with a combustion car is shown from {0} km driven. Currently recorded: {1} km.',
  'Nur Handy, ohne Server (Vorschau)':
      'Phone only, without a server (preview)',
  'Modus':
      'Mode',
  'Nur Handy, ohne Server':
      'Phone only, without a server',
  'Nur Handy (Vorschau)':
      'Phone only (preview)',
  'Ladecockpit ohne Server: Die App meldet sich direkt bei Tesla an, holt Ladehistorie und Rechnungen und rechnet das Cockpit selbst. Es wird nur gelesen. Anmeldung und Ladungen bleiben geschützt auf diesem Handy. Ohne Server und Home Assistant fehlen Akku, Kilometerstand und alles, was einen Verlauf braucht.':
      'Ladecockpit without a server: the app signs in to Tesla directly, fetches the charging history and invoices and works out the cockpit itself. It only reads. The sign-in and your charges stay protected on this phone. Without a server and Home Assistant there is no battery level, no odometer and nothing that needs a history.',
  'NUR HANDY':
      'PHONE ONLY',
  'Ladecockpit nur auf dem Handy nutzen':
      'Use Ladecockpit on the phone only',
  'Das Cockpit kommt dann von Tesla statt von deinem Server. Ausschalten verbindet wieder mit dem Server.':
      'The cockpit then comes from Tesla instead of your server. Turn it off to connect to the server again.',
  'Zuerst bei Tesla anmelden.':
      'Sign in to Tesla first.',
  'Auf dem Handy gespeicherte Ladungen löschen':
      'Delete the charges stored on the phone',
  'Die auf dem Handy gespeicherten Ladungen und Rechnungen sind gelöscht.':
      'The charges and invoices stored on the phone have been deleted.',
  'Verbindung testen':
      'Test the connection',
  'Im Modus „Nur Handy“ bei Tesla anmelden (Verbindungseinstellungen).':
      'In phone-only mode, sign in to Tesla (connection settings).',
  'Zu dieser Ladung gibt es noch keine Rechnung.':
      'There is no invoice for this charge yet.',
  'Im Modus „Nur Handy“ noch nicht verfügbar.':
      'Not available in phone-only mode yet.',
  'Verlauf der geschätzten Reichweite':
      'Estimated range over time',
  'Tesla hat nicht rechtzeitig geantwortet. Bitte gleich noch einmal versuchen.':
      'Tesla did not answer in time. Please try again in a moment.',
  'Keine Verbindung zu Tesla. Bitte die Internetverbindung prüfen und erneut versuchen.':
      'No connection to Tesla. Please check your internet connection and try again.',
  'Tesla hat unerwartet geantwortet. Bitte später erneut versuchen.':
      'Tesla sent an unexpected answer. Please try again later.',
  'Das hat nicht geklappt. Bitte erneut versuchen oder neu bei Tesla anmelden.':
      'That did not work. Please try again or sign in to Tesla again.',
  'Reise: auf 100 % laden':
      'Trip: charge to 100 %',
  'Reise vorbei: wieder {0} %, sobald das Auto erreichbar ist':
      'Trip over: back to {0} % as soon as the car can be reached',
  'Reise: {0} %, nach der Abfahrt wieder {1} %':
      'Trip: {0} %, back to {1} % after setting off',
  'Reise beenden':
      'End trip',
  'Das Auto ist gerade nicht erreichbar; Ladecockpit setzt 100 %, sobald es sich wieder meldet.':
      'The car cannot be reached right now; Ladecockpit sets 100 % as soon as it is back.',
  'Ladelimit im Auto auf 100 % gesetzt. Nach der Abfahrt wieder {0} %.':
      'Charge limit in the car set to 100 %. Back to {0} % after setting off.',
  'Reise beendet. Das Auto ist gerade nicht erreichbar; Ladecockpit stellt das Limit zurück, sobald es sich wieder meldet.':
      'Trip ended. The car cannot be reached right now; Ladecockpit sets the limit back as soon as it is back.',
  'Reise beendet, Ladelimit wieder {0} %':
      'Trip ended, charge limit back to {0} %',
  'Der Server kennt den Reise-Knopf noch nicht. Bitte Ladecockpit aktualisieren.':
      'The server does not know the trip button yet. Please update Ladecockpit.',
  'Home Assistant hat keine Ladelimit-Entität der Tesla-Integration.':
      'Home Assistant has no charge limit entity of the Tesla integration.',
  'Reise: hat nicht geklappt (HTTP {0}).':
      'Trip: did not work (HTTP {0}).',
  'Starten':
      'Start',
};
