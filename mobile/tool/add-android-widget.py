#!/usr/bin/env python3
"""Das Homescreen-Widget in das von `flutter create` erzeugte Android-Projekt einbauen.

Die CI erzeugt mobile/android bei jedem Lauf neu. Dieses Skript (aus mobile/ aufgerufen, nach dem Schritt
für die App-Sperre) kopiert android_widget/ hinein: MainActivity mit dem Kanal ladecockpit/widget, die
Klasse LadecockpitWidget, Layout, Hintergrund, Widget-Beschreibung und Texte, und meldet den Empfänger im
Manifest an.
"""
from __future__ import annotations

import shutil
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
SOURCE = HERE / "android_widget"
MAIN = HERE / "android" / "app" / "src" / "main"
ANDROID = "http://schemas.android.com/apk/res/android"


def main() -> None:
    activities = list(MAIN.rglob("MainActivity.kt"))
    if len(activities) != 1:
        sys.exit(f"expected one MainActivity.kt, found {len(activities)}")
    activity = activities[0]
    if "package io.github.uekala.ladecockpit" not in activity.read_text(encoding="utf-8"):
        sys.exit(f"{activity} is not in package io.github.uekala.ladecockpit")
    if "FlutterFragmentActivity" not in activity.read_text(encoding="utf-8"):
        sys.exit("run the app lock step first: MainActivity must extend FlutterFragmentActivity")
    shutil.copyfile(SOURCE / "MainActivity.kt", activity)
    shutil.copyfile(SOURCE / "LadecockpitWidget.kt", activity.with_name("LadecockpitWidget.kt"))
    for path in (SOURCE / "res").rglob("*.xml"):
        target = MAIN / "res" / path.relative_to(SOURCE / "res")
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(path, target)

    ET.register_namespace("android", ANDROID)
    manifest = MAIN / "AndroidManifest.xml"
    tree = ET.parse(manifest)
    application = tree.getroot().find("application")
    if application is None:
        sys.exit("AndroidManifest.xml has no application element")
    name = f"{{{ANDROID}}}name"
    if not any(r.get(name) == ".LadecockpitWidget" for r in application.findall("receiver")):
        receiver = ET.SubElement(application, "receiver", {name: ".LadecockpitWidget", f"{{{ANDROID}}}exported": "false"})
        intent = ET.SubElement(receiver, "intent-filter")
        ET.SubElement(intent, "action", {name: "android.appwidget.action.APPWIDGET_UPDATE"})
        ET.SubElement(receiver, "meta-data", {name: "android.appwidget.provider",
                                              f"{{{ANDROID}}}resource": "@xml/ladecockpit_widget_info"})
    tree.write(manifest, encoding="utf-8", xml_declaration=True)
    print("Home screen widget added (LadecockpitWidget, channel ladecockpit/widget)")


if __name__ == "__main__":
    main()
