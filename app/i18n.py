"""Kleine Übersetzungshilfe für Texte, die das Backend erzeugt (Hinweise, Prognose, HA-Event)."""
from __future__ import annotations

MONTHS = {
    "de": ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli",
           "August", "September", "Oktober", "November", "Dezember"],
    "en": ["January", "February", "March", "April", "May", "June", "July",
           "August", "September", "October", "November", "December"],
}
WEEKDAYS = {
    "de": ["Mo.", "Di.", "Mi.", "Do.", "Fr.", "Sa.", "So."],
    "en": ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"],
}
CURRENCY_SYMBOLS = {"EUR": "€", "USD": "$", "GBP": "£", "CAD": "CA$", "AUD": "A$", "JPY": "¥"}

# Zeitfenster für das Preis-Radar (Startzeit einer Ladung, Ortszeit)
SLOTS = {
    "de": [("Nachts", "0–6 Uhr"), ("Morgens", "6–11 Uhr"), ("Mittags", "11–16 Uhr"),
           ("Nachmittags", "16–20 Uhr"), ("Abends", "20–24 Uhr")],
    "en": [("Night", "0–6 h"), ("Morning", "6–11 h"), ("Midday", "11–16 h"),
           ("Afternoon", "16–20 h"), ("Evening", "20–24 h")],
}

TEXTS = {
    "de": {
        "fc_no_soc": "Kein Akkustand aus Home Assistant – Prognose nicht möglich.",
        "fc_too_little": "Noch zu wenig Akku-Verlauf für eine Prognose.",
        "fc_flat": "Der Akku sinkt gerade kaum – kein Ladestopp in Sicht.",
        "fc_today": "Heute laden – der Akku erreicht bald {floor} %.",
        "fc_tomorrow": "Morgen laden einplanen.",
        "fc_latest": "Spätestens {date} laden – in etwa {days} Tagen.",
        "in_slot_best": "{label} ({range}) lädst du am günstigsten: Ø {price}/kWh, {diff}/kWh unter deinem Schnitt.",
        "in_slot_best_few": "{label} ({range}) war bisher am günstigsten: Ø {price}/kWh, {diff}/kWh unter deinem Schnitt – allerdings erst {n}× geladen.",
        "in_slot_flat": "Die Uhrzeit macht bei deinen Ladungen bisher kaum einen Unterschied.",
        "in_tariff": "In {site} kostet nachts und früh (Nebenzeit) {off}/kWh, tagsüber {peak}/kWh. Hättest du deine {kwh} kWh aus der Hauptzeit an solchen Standorten nachts geladen, wären es {saving} weniger gewesen.",
        "in_slot_wait": "Nach ein paar weiteren Ladungen zeigt der Preis-Radar, welche Uhrzeit für dich am günstigsten ist.",
        "in_site": "Am günstigsten warst du in {lo} (Ø {lo_price}/kWh), am teuersten in {hi} (Ø {hi_price}/kWh).",
        "in_price_change": "Neuer Preis in {site}: Seit {since} kostet die kWh {now} statt {before} ({sign}{diff}/kWh). Ältere Ladungen dort fließen noch zum alten Preis in den Ø ein.",
        "in_network": "MultiPass-Ladungen ({n}) kosten dich im Schnitt {mp}/kWh, am Supercharger sind es {sc}/kWh.",
        "in_credit": "Tesla-Gutschriften haben bisher {amount} übernommen. Gezahlt hast du Ø {paid}/kWh, der Listenpreis lag bei Ø {listed}/kWh – Preisvergleiche nutzen den Listenpreis.",
        "in_idle_one": "Blockiergebühren bisher: {amount} bei 1 Ladung – rechtzeitig abstecken spart Geld.",
        "in_idle_many": "Blockiergebühren bisher: {amount} bei {n} Ladungen – rechtzeitig abstecken spart Geld.",
        "in_reference": "Mit dem Referenzpreis von {ref}/kWh wären es diesen Monat {ref_cost} gewesen – laut Rechnungen sind es {actual} ({sign}{delta}).",
        "in_reference_day": "Nachts und früh zu laden hat dir diesen Monat {saving} gespart: Zum Tagespreis deiner Ladeorte (Ø {ref}/kWh) wären es {ref_cost} gewesen statt {actual} – {kwh} kWh hast du in der Nebenzeit geladen.",
        "in_fuel": "Die {dist} {unit} diesen Monat hätten mit dem Verbrenner ({consumption} L/100 km, {price}/L) etwa {fuel} gekostet – gespart: {saved}.",
        "in_fuel_daily": "Die {dist} {unit} diesen Monat hätten mit dem Verbrenner ({consumption} L/100 km, Tagesdurchschnitt im Mittel {price}/L) etwa {fuel} gekostet – gespart: {saved}.",
        "plan": "Tipp: {when} in {site} laden – dort hast du bisher Ø {best}/kWh gezahlt statt {avg}/kWh, rund {saving} weniger bei {kwh} kWh.",
        "today": "heute",
        "tomorrow": "morgen",
        "report_title": "Ladecockpit · {month}",
        "report_text": "{sessions} Ladungen, {kwh} kWh, {cost} (Ø {price}/kWh).",
        "report_distance": "{dist} {unit} gefahren, {per100} pro 100 {unit}.",
        "report_fuel": "Mit dem Verbrenner wären es etwa {fuel} gewesen – gespart: {saved}.",
        "report_multipass": "Davon MultiPass: {cost}.",
        "report_home": "Zu Hause geladen: {kwh} kWh für {cost}.",
        "report_home_kwh": "Zu Hause geladen: {kwh} kWh.",
        "report_idle": "Blockiergebühren: {cost}.",
        "in_season_more": "In der Winterzeit braucht dein Tesla {w_kwh} kWh und kostet {w_cost} pro 100 {unit}, in der Sommerzeit {s_kwh} kWh und {s_cost} – rund {pct} % mehr Strom im Winter.",
        "in_season_less": "In der Winterzeit braucht dein Tesla {w_kwh} kWh und kostet {w_cost} pro 100 {unit}, in der Sommerzeit {s_kwh} kWh und {s_cost} – rund {pct} % weniger Strom im Winter.",
        "alert_standby_title": "Ladecockpit: hoher Akku-Verlust im Stand",
        "in_tomorrow": "Morgen fährst du meist {km} {unit}. Das braucht etwa {pct} % – du kämest mit {end} % an, unter deiner Untergrenze von {floor} %. Heute noch laden?",
        "in_tomorrow_temp": "Morgen fährst du meist {km} {unit}, bei etwa {temp} °C. Das braucht rund {pct} % – du kämest mit {end} % an, unter deiner Untergrenze von {floor} %. Heute noch laden?",
        "tomorrow_notice_title": "Ladecockpit: Akku reicht morgen knapp",
        "low_notice_title": "Ladecockpit: Akku niedrig",
        "low_notice": "Akku {soc} %, deine Untergrenze ist {floor} %.",
        "low_notice_range": "Akku {soc} % · etwa {range} {unit} Reichweite, deine Untergrenze ist {floor} %.",
        "low_notice_nearby": "Frei in der Nähe: {sites}.",
        "cal_low": "Termin „{title}“ {when} in {place}: hin und zurück etwa {km} {unit}, das braucht rund {pct} %. Bis dahin hast du voraussichtlich {soc} % – lade vorher auf mindestens {need} %.",
        "cal_stop": "Termin „{title}“ {when} in {place}: hin und zurück etwa {km} {unit}, das braucht rund {pct} % – mehr als eine volle Ladung samt Untergrenze. Plane unterwegs einen Ladestopp ein.",
        "cal_notice_title": "Ladecockpit: Akku für deinen Termin",
        "year_saved": "Dein Tesla-Jahr {year}: {km} {unit}, {n} Ladungen für {cost} – {saved} günstiger als mit dem Verbrenner.",
        "year_plain": "Dein Tesla-Jahr {year}: {km} {unit} und {n} Ladungen für {cost}.",
        "year_favorite": "Am häufigsten warst du in {site} ({n}-mal).",
        "year_notice_title": "Ladecockpit: Dein Tesla-Jahr {year}",
        "budget_warn": "Im {month} hast du bisher {spent} von {amount} Budget fürs Laden ausgegeben. Lädst du weiter wie in den letzten 30 Tagen, kommst du auf etwa {projected} – {more} über dem Budget.",
        "budget_over": "Budget überschritten: Im {month} hat Laden schon {spent} gekostet, {more} mehr als dein Budget von {amount}.",
        "budget_title_warn": "Ladecockpit: Ladebudget wird knapp",
        "budget_title_over": "Ladecockpit: Ladebudget überschritten",
        "tomorrow_notice": "{day} fährst du meist {km} km. Das braucht etwa {pct} %: von {soc} auf {end} %, unter deiner Untergrenze von {floor} %.",
        "tomorrow_notice_temp": "{day} fährst du meist {km} km, bei etwa {temp} °C. Das braucht rund {pct} %: von {soc} auf {end} %, unter deiner Untergrenze von {floor} %.",
        "in_drift": "Dein Tesla braucht seit {days} Tagen {more} % mehr, als die Außentemperatur (im Schnitt {temp} °C) erklärt. Häufige Gründe: zu wenig Reifendruck, Winterreifen, ein Dachträger, mehr Autobahn oder Heizen.",
        "in_drift_cost": "Dein Tesla braucht seit {days} Tagen {more} % mehr, als die Außentemperatur (im Schnitt {temp} °C) erklärt – etwa {cost} mehr pro 100 {unit}. Häufige Gründe: zu wenig Reifendruck, Winterreifen, ein Dachträger, mehr Autobahn oder Heizen.",
        "in_preheat_worth": "Vorheizen lohnt sich: Bei Kälte lud dein Tesla mit vorgeheiztem Akku bis 50 % in {w} min pro 10 % statt {n} min – eine Ladung von 20 auf 70 % ist etwa {min} min schneller. Das Heizen kostete im Schnitt {kwh} kWh ({cost}).",
        "in_preheat_none": "Vorheizen brachte bisher kaum etwas: mit vorgeheiztem Akku {w} min pro 10 % bis 50 %, ohne {n} min. Das Heizen kostete im Schnitt {kwh} kWh ({cost}).",
        "in_unplug_before": "Ab {knee} % wird es langsam: bis dahin noch {min} min (gegen {at}), danach dauern 10 % je etwa {per10} min.",
        "in_unplug_past": "Über {knee} % lädt dein Tesla langsam: 10 % dauern jetzt etwa {per10} min. Reicht der Akku, lohnt sich das Abstecken.",
        "in_unplug_need": "Für {dest} reichen {need} % (Ankunft mit deiner Untergrenze und etwas Reserve) – erreicht gegen {at}.",
        "in_unplug_enough": "Für {dest} reicht der Akku schon mit deiner Untergrenze und etwas Reserve. Du kannst abstecken.",
        "in_unplug_review": "Bei {over} von {n} Schnellladungen hast du über {knee} % hinaus geladen, im Schnitt {min} min für {pct} %. Im schnellen Bereich hätten {pct} % nur {fast} min gedauert.",
        "unplug_notice_title": "Ladecockpit: Abstecken lohnt sich",
        "unplug_notice_route": "Für {dest} reicht der Akku jetzt ({soc} %).",
        "unplug_notice_knee": "Ab {knee} % wird es langsam: 10 % mehr dauern jetzt etwa {per10} min.",
        "unplug_notice_rest": "Bis zum Ladelimit {target} % wären es noch etwa {min} min.",
        "alert_standby": "Beim letzten Parken hat dein Tesla {pct} % Akku in {h} Stunden verloren – {day} % am Tag.",
        "alert_wakes": "Es ist dabei {n}-mal aufgewacht.",
        "alert_cause_sentry": "Etwa {share} % davon gingen auf den Wächter-Modus.",
        "alert_cause_climate": "Etwa {share} % davon gingen auf Klima oder Vorklimatisieren.",
        "alert_cause_cop": "Etwa {share} % davon gingen auf den Überhitzungsschutz der Kabine.",
        "alert_cause_heater": "Etwa {share} % davon gingen auf die Akkuheizung.",
        "alert_cause_awake": "Etwa {share} % davon war das Auto ohne erkennbaren Grund wach – meist Apps, die es wecken.",
        "in_standby": "Im Stand verliert dein Tesla rund {pct} % Akku am Tag. Wächter-Modus, Kabinenschutz und Apps, die das Auto wecken, kosten Strom.",
        "in_standby_cost": "Im Stand verliert dein Tesla rund {pct} % Akku am Tag – etwa {kwh} kWh und {cost} im Monat. Wächter-Modus, Kabinenschutz und Apps, die das Auto wecken, kosten Strom.",
        "in_nearby": "Freie Plätze an Superchargern in der Nähe: {sites}.",
        "nearby_entry": "{site} {free} von {total} ({km} km)",
        "in_route_cheaper": "Du kommst gegen {at} Uhr an. Spätestens ab {time} Uhr war es dort zuletzt günstiger: {price} statt {peak} pro kWh.",
        "in_route_cheaper_now": "Warten kann sich lohnen: Spätestens ab {time} Uhr war es dort zuletzt günstiger, {price} statt {peak} pro kWh.",
        "in_route_stalls": "Dort sind gerade {free} von {total} Plätzen frei.",
        "in_route_low": "Unterwegs nach {dest} kommst du mit {soc} % an – unter deiner Untergrenze von {floor} %. Plane einen Ladestopp ein.",
        "in_route_site": "Am Ziel {dest} kennst du den Supercharger {site}: Ø {price} pro kWh bei {n} Ladungen.",
        "in_route_site_slot": "Am Ziel {dest} kennst du den Supercharger {site}: Ø {price} pro kWh, am günstigsten {slot} ({range}, {slot_price}).",
        "in_tires": "Reifendruck zu niedrig: {wheels}. Zu wenig Druck erhöht den Verbrauch und den Verschleiß – Reifen bei nächster Gelegenheit aufpumpen.",
        "wheel_fl": "vorne links", "wheel_fr": "vorne rechts", "wheel_rl": "hinten links", "wheel_rr": "hinten rechts",
        "in_drain_sentry": "Im Stand verliert dein Tesla rund {pct} % Akku am Tag – etwa {share} % davon gehen auf den Wächter-Modus ({h} h am Tag an). Zu Hause oder an sicheren Orten kannst du ihn in der Tesla-App ausschließen.",
        "in_drain_awake": "Im Stand verliert dein Tesla rund {pct} % Akku am Tag – etwa {share} % davon, weil das Auto wach ist, ohne dass Wächter oder Klima laufen ({h} h am Tag, {wakes}× am Tag geweckt). Meist wecken Apps oder Dienste das Auto – prüfe, welche das Auto abfragen.",
        "in_drain_climate": "Im Stand verliert dein Tesla rund {pct} % Akku am Tag – etwa {share} % davon gehen auf Klima und Vorklimatisieren ({h} h am Tag). Am Ladekabel vorklimatisiert kostet es keinen Akku.",
        "in_drain_cop": "Im Stand verliert dein Tesla rund {pct} % Akku am Tag – etwa {share} % davon gehen auf den Überhitzungsschutz der Kabine ({h} h am Tag aktiv). Mit „Nur Lüfter“ oder einer höheren Grenztemperatur sinkt der Verbrauch.",
        "in_drain_heater": "Im Stand verliert dein Tesla rund {pct} % Akku am Tag – etwa {share} % davon gehen auf die Akkuheizung ({h} h am Tag). Sie läuft bei Kälte, meist beim Vorklimatisieren oder vor einer geplanten Abfahrt.",
        "in_record_cheapest": "Neuer Bestwert: Deine letzte Ladung in {site} war mit {value}/kWh die günstigste bisher.",
        "in_record_fastest": "Neuer Bestwert: Deine letzte Ladung in {site} war mit Ø {value} kW die schnellste bisher.",
        "in_record_biggest": "Neuer Bestwert: Deine letzte Ladung in {site} war mit {value} kWh die größte bisher.",
        "in_climate": "Bei {cold} braucht dein Tesla rund {more} % mehr Akku pro 100 {unit} als bei {warm}.",
        "in_slow_one": "Am {day} in {site} hast du nur mit Ø {kw} kW geladen, sonst bekommst du dort rund {typical} kW. "
                       "Häufige Gründe: ein kalter Akku (den Supercharger vorher als Navi-Ziel eingeben, dann heizt das Auto vor) "
                       "oder eine geteilte oder gedrosselte Säule.",
        "in_slow_many": "{n} Ladungen der letzten 45 Tage waren deutlich langsamer als sonst an der Station, zuletzt am {day} "
                        "in {site} mit Ø {kw} statt rund {typical} kW. Häufige Gründe: ein kalter Akku (den Supercharger "
                        "vorher als Navi-Ziel eingeben, dann heizt das Auto vor) oder eine geteilte oder gedrosselte Säule.",
        "band_below": "unter {hi} °C",
        "band_above": "über {lo} °C",
        "band_range": "{lo} bis {hi} °C",
        "fuel_default": "Sprit diesen Monat",
        "unknown_site": "Unbekannter Supercharger",
        "problem_title": "Ladecockpit",
        "notice_invoice": "Neue Rechnung: {site}",
        "problem_auth": "Die Tesla-Anmeldung ist abgelaufen. Öffne Ladecockpit und verbinde dich neu mit Tesla, sonst werden keine Rechnungen mehr gebucht.",
        "problem_sync": "Der Abgleich mit Tesla schlägt seit mehreren Versuchen fehl: {detail}",
        "problem_budget": "Das Monatsbudget für Tesla-Abfragen ist erreicht. Bis Monatsende werden keine Rechnungen mehr geholt.",
        "problem_not_connected": "Ladecockpit ist noch nicht mit Tesla verbunden.",
        "problem_entities": "Diese Entitäten gibt es in Home Assistant nicht: {entities}",
        "problem_car_stale": "Das Auto meldet sich seit {since} nicht (Akku, Reichweite und Kilometerstand sind in Home Assistant „unbekannt“). Steht es ohne Empfang, etwa in einer Tiefgarage, ist nichts zu tun: Ladecockpit macht weiter, sobald es sich meldet. Sonst hängt meist die Tesla-Integration: In Home Assistant unter Einstellungen → Geräte & Dienste → Tesla die Integration neu laden. Bis dahin fehlen Messwerte für Standverlust, Strecke und Prognose.",
        "in_car_stale": "Das Auto meldet sich seit {since} nicht. Steht es ohne Empfang (Tiefgarage), ist nichts zu tun; sonst hängt meist die Tesla-Integration: in Home Assistant neu laden.",
        "in_car_offline": "Das Auto ist seit {since} nicht erreichbar, vermutlich steht es ohne Empfang (z. B. Tiefgarage). Ladecockpit zeigt den letzten Stand und macht weiter, sobald es sich meldet; Ladungen und Rechnungen kommen weiter von Tesla.",
        "in_car_offline_estimate": "Zuletzt {soc} %, bei deinem üblichen Standverlust von {pct} % am Tag jetzt etwa {est} %.",
        "in_car_offline_low": "Damit dürfte es unter deiner Untergrenze von {floor} % sein: bald laden.",
        "in_limit_winter": "Im Auto steht das Ladelimit auf {car} %, für den Winter sind {season} % eingestellt. In der Tesla-App umstellen, wenn du magst.",
        "in_limit_summer": "Im Auto steht das Ladelimit auf {car} %, für den Sommer sind {season} % eingestellt. In der Tesla-App umstellen, wenn du magst.",
        "in_trip_pending": "Reise: Ladecockpit stellt das Ladelimit auf {target} %, sobald das Auto erreichbar ist – steht es ohne Empfang (Tiefgarage), sobald es sich wieder meldet.",
        "in_trip_charging": "Reise: Ladelimit {target} %. Nach dem Laden und der Abfahrt stellt Ladecockpit es wieder auf {back} % – fährst du bis {until} nicht los, auch dann.",
        "in_trip_ready": "Reise: Akku voll, Ladelimit {target} %. Sobald du losfährst, stellt Ladecockpit es wieder auf {back} % – fährst du bis {until} nicht los, auch dann.",
        "in_trip_ending": "Reise vorbei: Ladecockpit stellt das Ladelimit wieder auf {back} %, sobald das Auto erreichbar ist.",
        "in_limit_pending": "Im Auto steht das Ladelimit auf {car} %, eingestellt sind {season} %. Ladecockpit stellt es um, sobald das Auto erreichbar ist – steht es ohne Empfang (Tiefgarage), sobald es sich wieder meldet.",
        "ent_next_charge": "Nächste Ladung",
        "ent_battery": "Akku",
        "ent_month_cost": "Ladekosten Monat",
        "ent_month_energy": "Lademenge Monat",
        "ent_last_charge": "Letzte Ladung",
        "ent_price_tip": "Preistipp",
        "ent_problem": "Problem",
        "ent_range_at_100": "Reichweite bei 100 %",
        "ent_consumption": "Verbrauch",
        "ent_car": "Fahrzeug",
        "ent_multipass": "MultiPass-Stationen",
        "mp_summary_one": "MultiPass hat bisher an 1 Station funktioniert{ops}.",
        "mp_summary_many": "MultiPass hat bisher an {n} Stationen funktioniert{ops}.",
        "mp_operators": " – Anbieter: {names}",
        "mp_none": "Noch keine MultiPass-Ladung in deinen Rechnungen.",
        "unknown_station": "Unbekannte Station",
        "ent_consumption_note": "Abgerechnete kWh pro 100 km in den letzten 30 Tagen, inklusive Ladeverlusten (der laufende Monat steht in month_kwh_per_100).",
        "season_winter": "Winterzeit",
        "season_summer": "Sommerzeit",
        "quarter_winter": "Winter",
        "quarter_spring": "Frühling",
        "quarter_summer": "Sommer",
        "quarter_autumn": "Herbst",
        "logbook_header": "Datum;Abfahrt;Ankunft;Kilometerstand Abfahrt ({unit});Kilometerstand Ankunft ({unit});Strecke ({unit});Ziel;Zweck;Notiz",
        "logbook_total": "Summe",
        "csv_header": "Datum;Start;Ende;Standort;kWh;Preis pro kWh;Ladekosten;Blockiergebühr;Summe;Währung;Ø kW;Ladung-ID;Netz;Listenpreis pro kWh;Gutschrift;Netto;Betreiber;Adresse",
    },
    "en": {
        "fc_no_soc": "No battery level from Home Assistant – no forecast possible.",
        "fc_too_little": "Not enough battery history for a forecast yet.",
        "fc_flat": "The battery is barely dropping – no charging stop in sight.",
        "fc_today": "Charge today – the battery will reach {floor} % soon.",
        "fc_tomorrow": "Plan to charge tomorrow.",
        "fc_latest": "Charge by {date} – in about {days} days.",
        "in_slot_best": "{label} ({range}) is your cheapest time: avg {price}/kWh, {diff}/kWh below your average.",
        "in_slot_best_few": "{label} ({range}) has been your cheapest time so far: avg {price}/kWh, {diff}/kWh below your average – but you have only charged {n}× then.",
        "in_slot_flat": "Time of day hardly makes a difference for your sessions so far.",
        "in_tariff": "In {site} a kWh costs {off} at night and early in the morning (off-peak) and {peak} during the day. Had you charged your {kwh} peak-time kWh at such sites at night, it would have been {saving} less.",
        "in_slot_wait": "After a few more sessions the price radar shows which time of day is cheapest for you.",
        "in_site": "Cheapest so far: {lo} (avg {lo_price}/kWh). Most expensive: {hi} (avg {hi_price}/kWh).",
        "in_price_change": "New price in {site}: since {since} a kWh costs {now} instead of {before} ({sign}{diff}/kWh). Older sessions there still count at the old price in the averages.",
        "in_network": "MultiPass sessions ({n}) cost you avg {mp}/kWh, Superchargers {sc}/kWh.",
        "in_credit": "Tesla credits covered {amount} so far. You paid avg {paid}/kWh, the list price was avg {listed}/kWh – price comparisons use the list price.",
        "in_idle_one": "Idle fees so far: {amount} in 1 session – unplugging on time saves money.",
        "in_idle_many": "Idle fees so far: {amount} in {n} sessions – unplugging on time saves money.",
        "in_reference": "At your reference price of {ref}/kWh this month would have cost {ref_cost} – the invoices say {actual} ({sign}{delta}).",
        "in_reference_day": "Charging at night and early in the morning saved you {saving} this month: at the day price of your sites (avg {ref}/kWh) it would have been {ref_cost} instead of {actual} – {kwh} kWh were off-peak.",
        "in_fuel": "This month's {dist} {unit} would have cost about {fuel} with a combustion car ({consumption} L/100 km, {price}/L) – saved: {saved}.",
        "in_fuel_daily": "This month's {dist} {unit} would have cost about {fuel} with a combustion car ({consumption} L/100 km, daily average {price}/L on the whole) – saved: {saved}.",
        "plan": "Tip: charge {when} at {site} – you paid avg {best}/kWh there instead of {avg}/kWh, about {saving} less for {kwh} kWh.",
        "today": "today",
        "tomorrow": "tomorrow",
        "report_title": "Ladecockpit · {month}",
        "report_text": "{sessions} sessions, {kwh} kWh, {cost} (avg {price}/kWh).",
        "report_distance": "{dist} {unit} driven, {per100} per 100 {unit}.",
        "report_fuel": "A combustion car would have cost about {fuel} – saved: {saved}.",
        "report_multipass": "Of which MultiPass: {cost}.",
        "report_home": "Charged at home: {kwh} kWh for {cost}.",
        "report_home_kwh": "Charged at home: {kwh} kWh.",
        "report_idle": "Idle fees: {cost}.",
        "in_season_more": "In winter time your Tesla uses {w_kwh} kWh and {w_cost} per 100 {unit}, in summer time {s_kwh} kWh and {s_cost} – about {pct} % more energy in winter.",
        "in_season_less": "In winter time your Tesla uses {w_kwh} kWh and {w_cost} per 100 {unit}, in summer time {s_kwh} kWh and {s_cost} – about {pct} % less energy in winter.",
        "alert_standby_title": "Ladecockpit: high battery loss while parked",
        "in_tomorrow": "Tomorrow you usually drive {km} {unit}. That takes about {pct} % – you would end at {end} %, below your minimum of {floor} %. Charge today?",
        "in_tomorrow_temp": "Tomorrow you usually drive {km} {unit}, at about {temp} °C. That takes about {pct} % – you would end at {end} %, below your minimum of {floor} %. Charge today?",
        "tomorrow_notice_title": "Ladecockpit: battery is tight tomorrow",
        "low_notice_title": "Ladecockpit: battery low",
        "low_notice": "Battery {soc} %, your minimum is {floor} %.",
        "low_notice_range": "Battery {soc} % · about {range} {unit} range, your minimum is {floor} %.",
        "low_notice_nearby": "Free nearby: {sites}.",
        "cal_low": "Appointment “{title}” {when} in {place}: about {km} {unit} there and back, which takes around {pct} %. By then you will have about {soc} % – charge to at least {need} % before you go.",
        "cal_stop": "Appointment “{title}” {when} in {place}: about {km} {unit} there and back, which takes around {pct} % – more than a full charge plus your minimum. Plan a charging stop on the way.",
        "cal_notice_title": "Ladecockpit: battery for your appointment",
        "year_saved": "Your Tesla year {year}: {km} {unit}, {n} charges for {cost} – {saved} less than with a combustion car.",
        "year_plain": "Your Tesla year {year}: {km} {unit} and {n} charges for {cost}.",
        "year_favorite": "You charged most often at {site} ({n} times).",
        "year_notice_title": "Ladecockpit: your Tesla year {year}",
        "budget_warn": "In {month} you have spent {spent} of your {amount} charging budget so far. If you keep charging like in the last 30 days, you will end at about {projected} – {more} over budget.",
        "budget_over": "Budget exceeded: charging in {month} has already cost {spent}, {more} more than your budget of {amount}.",
        "budget_title_warn": "Ladecockpit: charging budget is getting tight",
        "budget_title_over": "Ladecockpit: charging budget exceeded",
        "tomorrow_notice": "On {day} you usually drive {km} km. That takes about {pct} %: from {soc} to {end} %, below your minimum of {floor} %.",
        "tomorrow_notice_temp": "On {day} you usually drive {km} km, at about {temp} °C. That takes about {pct} %: from {soc} to {end} %, below your minimum of {floor} %.",
        "in_drift": "For {days} days your Tesla has used {more} % more than the outside temperature (on average {temp} °C) explains. Common reasons: low tyre pressure, winter tyres, a roof rack, more motorway or heating.",
        "in_drift_cost": "For {days} days your Tesla has used {more} % more than the outside temperature (on average {temp} °C) explains – about {cost} more per 100 {unit}. Common reasons: low tyre pressure, winter tyres, a roof rack, more motorway or heating.",
        "in_preheat_worth": "Preheating pays off: in the cold your Tesla charged up to 50 % at {w} min per 10 % with a preheated battery instead of {n} min – a charge from 20 to 70 % is about {min} min faster. Heating cost {kwh} kWh ({cost}) on average.",
        "in_preheat_none": "Preheating has hardly helped so far: {w} min per 10 % up to 50 % with a preheated battery, {n} min without. Heating cost {kwh} kWh ({cost}) on average.",
        "in_unplug_before": "Above {knee} % it gets slow: {min} min until then (around {at}), after that 10 % take about {per10} min each.",
        "in_unplug_past": "Above {knee} % your Tesla charges slowly: 10 % now take about {per10} min. If the battery is enough, unplugging pays off.",
        "in_unplug_need": "For {dest} {need} % are enough (arriving at your minimum plus a little reserve) – reached around {at}.",
        "in_unplug_enough": "For {dest} the battery is already enough, with your minimum and a little reserve. You can unplug.",
        "in_unplug_review": "In {over} of {n} fast charges you charged past {knee} %, on average {min} min for {pct} %. In the fast range {pct} % would have taken only {fast} min.",
        "unplug_notice_title": "Ladecockpit: time to unplug",
        "unplug_notice_route": "The battery is now enough for {dest} ({soc} %).",
        "unplug_notice_knee": "Above {knee} % it gets slow: 10 % more now take about {per10} min.",
        "unplug_notice_rest": "Reaching the charge limit of {target} % would take about {min} more min.",
        "alert_standby": "The last time it was parked, your Tesla lost {pct} % battery in {h} hours – {day} % a day.",
        "alert_wakes": "It woke up {n} times.",
        "alert_cause_sentry": "About {share} % of it went to Sentry Mode.",
        "alert_cause_climate": "About {share} % of it went to climate or preconditioning.",
        "alert_cause_cop": "About {share} % of it went to Cabin Overheat Protection.",
        "alert_cause_heater": "About {share} % of it went to battery heating.",
        "alert_cause_awake": "About {share} % of it the car was awake for no visible reason – usually apps that wake it.",
        "in_standby": "Parked, your Tesla loses about {pct} % battery a day. Sentry Mode, Cabin Overheat Protection and apps that wake the car use energy.",
        "in_standby_cost": "Parked, your Tesla loses about {pct} % battery a day – roughly {kwh} kWh and {cost} a month. Sentry Mode, Cabin Overheat Protection and apps that wake the car use energy.",
        "in_nearby": "Free stalls at Superchargers nearby: {sites}.",
        "nearby_entry": "{site} {free} of {total} ({km} km)",
        "in_route_cheaper": "You arrive around {at}. From {time} at the latest it was cheaper there recently: {price} instead of {peak} per kWh.",
        "in_route_cheaper_now": "Waiting may pay off: from {time} at the latest it was cheaper there recently, {price} instead of {peak} per kWh.",
        "in_route_stalls": "Right now {free} of {total} stalls are free there.",
        "in_route_low": "On the way to {dest} you will arrive with {soc} % – below your minimum of {floor} %. Plan a charging stop.",
        "in_route_site": "At your destination {dest} you know the Supercharger {site}: avg {price} per kWh over {n} sessions.",
        "in_route_site_slot": "At your destination {dest} you know the Supercharger {site}: avg {price} per kWh, cheapest in the {slot} ({range}, {slot_price}).",
        "in_tires": "Tyre pressure low: {wheels}. Too little pressure raises consumption and wear – inflate the tyres soon.",
        "wheel_fl": "front left", "wheel_fr": "front right", "wheel_rl": "rear left", "wheel_rr": "rear right",
        "in_drain_sentry": "Parked, your Tesla loses about {pct} % battery a day – roughly {share} % of it goes to Sentry Mode (on {h} h a day). You can exclude home or other safe places in the Tesla app.",
        "in_drain_awake": "Parked, your Tesla loses about {pct} % battery a day – roughly {share} % of it because the car is awake without Sentry or climate ({h} h a day, woken {wakes}× a day). Usually apps or services wake the car – check which ones poll it.",
        "in_drain_climate": "Parked, your Tesla loses about {pct} % battery a day – roughly {share} % of it goes to climate and preconditioning ({h} h a day). Preconditioning while plugged in costs no battery.",
        "in_drain_cop": "Parked, your Tesla loses about {pct} % battery a day – roughly {share} % of it goes to Cabin Overheat Protection (active {h} h a day). \"Fan only\" or a higher temperature limit uses less.",
        "in_drain_heater": "Parked, your Tesla loses about {pct} % battery a day – roughly {share} % of it goes to the battery heater ({h} h a day). It runs in the cold, mostly while preconditioning or before a scheduled departure.",
        "in_record_cheapest": "New best: your last charge in {site} was the cheapest so far at {value}/kWh.",
        "in_record_fastest": "New best: your last charge in {site} was the fastest so far at {value} kW on average.",
        "in_record_biggest": "New best: your last charge in {site} was the biggest so far at {value} kWh.",
        "in_climate": "At {cold} your Tesla uses about {more} % more battery per 100 {unit} than at {warm}.",
        "in_slow_one": "On {day} at {site} you only charged at {kw} kW on average, where you usually get about {typical} kW. "
                       "Common reasons: a cold battery (set the Supercharger as navigation destination so the car "
                       "preconditions) or a shared or throttled stall.",
        "in_slow_many": "{n} sessions in the last 45 days were much slower than usual at that site, most recently on {day} "
                        "at {site} with {kw} instead of about {typical} kW. Common reasons: a cold battery (set the "
                        "Supercharger as navigation destination so the car preconditions) or a shared or throttled stall.",
        "band_below": "below {hi} °C",
        "band_above": "above {lo} °C",
        "band_range": "{lo} to {hi} °C",
        "fuel_default": "Fuel this month",
        "unknown_site": "Unknown Supercharger",
        "problem_title": "Ladecockpit",
        "notice_invoice": "New invoice: {site}",
        "problem_auth": "The Tesla sign-in expired. Open Ladecockpit and connect to Tesla again, otherwise no invoices are booked.",
        "problem_sync": "Syncing with Tesla has failed several times in a row: {detail}",
        "problem_budget": "The monthly budget for Tesla requests is used up. No invoices are fetched until next month.",
        "problem_not_connected": "Ladecockpit is not connected to Tesla yet.",
        "problem_entities": "These entities do not exist in Home Assistant: {entities}",
        "problem_car_stale": "The car has not reported since {since} (battery, range and odometer are “unknown” in Home Assistant). If it is parked without reception, for example in an underground garage, there is nothing to do: Ladecockpit carries on as soon as it reports again. Otherwise the Tesla integration is usually stuck: reload it in Home Assistant under Settings → Devices & services → Tesla. Until then readings for standby loss, distance and forecast are missing.",
        "in_car_stale": "The car has not reported since {since}. If it is parked without reception (underground garage), there is nothing to do; otherwise the Tesla integration is usually stuck: reload it in Home Assistant.",
        "in_car_offline": "The car has been out of reach since {since}, probably parked without reception (e.g. an underground garage). Ladecockpit shows the last known state and carries on as soon as it reports again; charges and invoices keep coming from Tesla.",
        "in_car_offline_estimate": "Last {soc} %, with your usual standby loss of {pct} % a day now about {est} %.",
        "in_car_offline_low": "That is probably below your lower bound of {floor} %: charge soon.",
        "in_limit_winter": "The car's charge limit is {car} %, your winter setting is {season} %. Change it in the Tesla app if you like.",
        "in_limit_summer": "The car's charge limit is {car} %, your summer setting is {season} %. Change it in the Tesla app if you like.",
        "in_trip_pending": "Trip: Ladecockpit sets the charge limit to {target} % as soon as the car can be reached.",
        "in_trip_charging": "Trip: charge limit {target} %. After charging and setting off Ladecockpit sets it back to {back} % – also if you have not left by {until}.",
        "in_trip_ready": "Trip: battery full, charge limit {target} %. As soon as you set off Ladecockpit sets it back to {back} % – also if you have not left by {until}.",
        "in_trip_ending": "Trip over: Ladecockpit sets the charge limit back to {back} % as soon as the car can be reached.",
        "in_limit_pending": "The car's charge limit is {car} %, your setting is {season} %. Ladecockpit changes it as soon as the car can be reached.",
        "ent_next_charge": "Next charge",
        "ent_battery": "Battery",
        "ent_month_cost": "Charging cost this month",
        "ent_month_energy": "Energy charged this month",
        "ent_last_charge": "Last charge",
        "ent_price_tip": "Price tip",
        "ent_problem": "Problem",
        "ent_range_at_100": "Range at 100 %",
        "ent_consumption": "Consumption",
        "ent_car": "Car",
        "ent_multipass": "MultiPass stations",
        "mp_summary_one": "MultiPass has worked at 1 station so far{ops}.",
        "mp_summary_many": "MultiPass has worked at {n} stations so far{ops}.",
        "mp_operators": " – operators: {names}",
        "mp_none": "No MultiPass session in your invoices yet.",
        "unknown_station": "Unknown station",
        "ent_consumption_note": "Billed kWh per 100 km/mi over the last 30 days, including charging losses (the current month is in month_kwh_per_100).",
        "season_winter": "Winter time",
        "season_summer": "Summer time",
        "quarter_winter": "Winter",
        "quarter_spring": "Spring",
        "quarter_summer": "Summer",
        "quarter_autumn": "Autumn",
        "logbook_header": "Date,Departure,Arrival,Odometer at departure ({unit}),Odometer at arrival ({unit}),Distance ({unit}),Destination,Purpose,Note",
        "logbook_total": "Total",
        "csv_header": "Date,Start,End,Site,kWh,Price per kWh,Charging cost,Idle fee,Total,Currency,Avg kW,Session ID,Network,List price per kWh,Credit,Net,Operator,Address",
    },
}


def t(lang: str, key: str, **kw) -> str:
    table = TEXTS.get(lang) or TEXTS["en"]
    return table.get(key, TEXTS["en"].get(key, key)).format(**kw)


def num(lang: str, value: float, digits: int = 1) -> str:
    s = f"{value:,.{digits}f}"
    if lang == "de":
        s = s.replace(",", "X").replace(".", ",").replace("X", ".")
    return s


def symbol(currency: str | None) -> str:
    code = (currency or "EUR").upper()
    return CURRENCY_SYMBOLS.get(code, code)


def money(lang: str, value: float, currency: str | None, digits: int = 2) -> str:
    sym = symbol(currency)
    amount = num(lang, abs(value), digits)
    sign = "−" if value < 0 else ""
    if lang == "de" or len(sym) > 2:
        return f"{sign}{amount} {sym}"
    return f"{sign}{sym}{amount}"


def month_label(lang: str, key: str, with_year: bool = True) -> str:
    y, m = key.split("-")
    name = (MONTHS.get(lang) or MONTHS["en"])[int(m) - 1]
    return f"{name} {y}" if with_year else name


def weekday(lang: str, index: int) -> str:
    return (WEEKDAYS.get(lang) or WEEKDAYS["en"])[index]


def date_label(lang: str, dt) -> str:
    wd = weekday(lang, dt.weekday())
    if lang == "de":
        return f"{wd}, {dt:%d.%m.}"
    return f"{wd}, {dt:%b} {dt.day}"


def day_label(lang: str, dt) -> str:
    """A date with year: "20.10.2026" / "Oct 20, 2026"."""
    return f"{dt:%d.%m.%Y}" if lang == "de" else f"{dt:%b} {dt.day}, {dt.year}"


def temp_band(lang: str, lo: float | None, hi: float | None) -> str:
    if lo is None:
        return t(lang, "band_below", hi=f"{hi:g}")
    if hi is None:
        return t(lang, "band_above", lo=f"{lo:g}")
    return t(lang, "band_range", lo=f"{lo:g}", hi=f"{hi:g}")
