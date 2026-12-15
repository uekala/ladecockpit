#!/usr/bin/env python3
"""Eigene Benachrichtigungen in das von `flutter create` erzeugte Android-Projekt einbauen.

Läuft in der CI aus mobile/ nach add-android-widget.py, dessen MainActivity den Kanal ladecockpit/mitteilungen
verbindet. Das Skript kopiert Mitteilungen.kt (fragt den Server im Hintergrund, ohne fremden Dienst und ohne
Plugin), legt das Symbol an und trägt Berechtigungen und Auftrag ins Manifest ein.
"""
from __future__ import annotations

import shutil
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
MAIN = HERE / "android" / "app" / "src" / "main"
ANDROID = "http://schemas.android.com/apk/res/android"
NAME = f"{{{ANDROID}}}name"
PERMISSIONS = (
    "android.permission.POST_NOTIFICATIONS",
    # Der Auftrag wartet auf ein Netz und überlebt einen Neustart des Handys.
    "android.permission.ACCESS_NETWORK_STATE",
    "android.permission.RECEIVE_BOOT_COMPLETED",
)
ICON = """<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp"
    android:height="24dp"
    android:viewportWidth="24"
    android:viewportHeight="24">
    <path
        android:fillColor="#FFFFFF"
        android:pathData="M13.5,2 L5,13.5 H11 L10,22 L19,10 H12.8 Z" />
</vector>
"""


def main() -> None:
    activities = list(MAIN.rglob("MainActivity.kt"))
    if len(activities) != 1:
        sys.exit(f"expected one MainActivity.kt, found {len(activities)}")
    if "Mitteilungen.attach" not in activities[0].read_text(encoding="utf-8"):
        sys.exit("run add-android-widget.py first: MainActivity does not connect the notices")
    shutil.copyfile(HERE / "android_notices" / "Mitteilungen.kt", activities[0].with_name("Mitteilungen.kt"))
    drawable = MAIN / "res" / "drawable"
    drawable.mkdir(parents=True, exist_ok=True)
    (drawable / "ic_mitteilung.xml").write_text(ICON, encoding="utf-8")

    ET.register_namespace("android", ANDROID)
    manifest = MAIN / "AndroidManifest.xml"
    tree = ET.parse(manifest)
    root = tree.getroot()
    application = root.find("application")
    if application is None:
        sys.exit("AndroidManifest.xml has no application element")
    present = {p.get(NAME) for p in root.findall("uses-permission")}
    for permission in PERMISSIONS:
        if permission not in present:
            root.insert(0, ET.Element("uses-permission", {NAME: permission}))
    if not any(s.get(NAME) == ".MitteilungenJob" for s in application.findall("service")):
        ET.SubElement(application, "service", {
            NAME: ".MitteilungenJob", f"{{{ANDROID}}}exported": "false",
            f"{{{ANDROID}}}permission": "android.permission.BIND_JOB_SERVICE"})
    tree.write(manifest, encoding="utf-8", xml_declaration=True)
    print("Notices added (Mitteilungen, channel ladecockpit/mitteilungen)")


if __name__ == "__main__":
    main()
