#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Adds a release to Salad's Sparkle appcast (PLAN.md §7.1). Standard library only.

Usage: appcast.py --appcast appcast.xml --version 1.0.0 --build 123 --url https://... \
                  --signature "<sparkle:edSignature value>" --length 12345 --notes-url https://...
"""

import argparse
import datetime
import xml.etree.ElementTree as ET
from pathlib import Path

SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SPARKLE)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--appcast", type=Path, required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--build", required=True)
    parser.add_argument("--url", required=True)
    parser.add_argument("--signature", required=True)
    parser.add_argument("--length", required=True)
    parser.add_argument("--notes-url", required=True)
    parser.add_argument("--minimum-system", default="14.0")
    args = parser.parse_args()

    if args.appcast.exists():
        tree = ET.parse(args.appcast)
        channel = tree.getroot().find("channel")
    else:
        root = ET.Element("rss", {"version": "2.0"})
        channel = ET.SubElement(root, "channel")
        ET.SubElement(channel, "title").text = "Salad"
        ET.SubElement(channel, "link").text = "https://github.com/AriaTofighi/salad"
        ET.SubElement(channel, "description").text = "Salad updates"
        tree = ET.ElementTree(root)

    # Replace an earlier entry for the same build, so a re-run doesn't duplicate it.
    for old in channel.findall("item"):
        if old.findtext(f"{{{SPARKLE}}}version") == args.build:
            channel.remove(old)

    item = ET.Element("item")
    ET.SubElement(item, "title").text = f"Salad {args.version}"
    ET.SubElement(item, "pubDate").text = datetime.datetime.now(datetime.timezone.utc).strftime(
        "%a, %d %b %Y %H:%M:%S +0000"
    )
    ET.SubElement(item, f"{{{SPARKLE}}}version").text = args.build
    ET.SubElement(item, f"{{{SPARKLE}}}shortVersionString").text = args.version
    ET.SubElement(item, f"{{{SPARKLE}}}minimumSystemVersion").text = args.minimum_system
    ET.SubElement(item, f"{{{SPARKLE}}}releaseNotesLink").text = args.notes_url
    ET.SubElement(
        item,
        "enclosure",
        {
            "url": args.url,
            f"{{{SPARKLE}}}edSignature": args.signature,
            "length": args.length,
            "type": "application/octet-stream",
        },
    )
    # Newest first, after the channel's own elements.
    position = len([child for child in channel if child.tag != "item"])
    channel.insert(position, item)
    ET.indent(tree)
    tree.write(args.appcast, encoding="utf-8", xml_declaration=True)


if __name__ == "__main__":
    main()
