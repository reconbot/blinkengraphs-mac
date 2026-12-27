#!/usr/bin/env python3
"""Puts one release into the Sparkle appcast, replacing its channel's item unless that is newer (docs/adr/0005).

The appcast holds at most two items: the newest release, and the newest prerelease on Sparkle's
`prerelease` channel, which only copies that opted in read. Sparkle offers the highest
sparkle:version among the items it may see, so a release published after a prerelease wins.

Usage: appcast.py <appcast.xml> <stable|prerelease> <version> <build> <zip url> <length>
                  <edSignature> <release notes url> <minimum macOS>
The appcast file is created if missing and rewritten in place.
"""

import sys
import xml.etree.ElementTree as ET
from email.utils import formatdate

SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SPARKLE)


def q(name: str) -> str:
    return f"{{{SPARKLE}}}{name}"


def main() -> None:
    path, channel, version, build, url, length, signature, notes, min_os = sys.argv[1:10]
    if channel not in ("stable", "prerelease"):
        sys.exit(f"channel must be stable or prerelease, not {channel}")
    try:
        tree = ET.parse(path)
        rss = tree.getroot()
    except FileNotFoundError:
        rss = ET.Element("rss", {"version": "2.0"})
        ET.SubElement(ET.SubElement(rss, "channel"), "title").text = "blinkengraphs for macOS"
        tree = ET.ElementTree(rss)
    feed = rss.find("channel")

    for item in feed.findall("item"):
        tag = item.find(q("channel"))
        if (tag.text if tag is not None else "stable") == channel:
            if int(item.findtext(q("version"))) > int(build):
                print(f"{channel} already offers a newer build than {build}; left as it is.")
                return
            feed.remove(item)

    item = ET.SubElement(feed, "item")
    ET.SubElement(item, "title").text = version
    ET.SubElement(item, "pubDate").text = formatdate(usegmt=True)
    ET.SubElement(item, q("version")).text = build
    ET.SubElement(item, q("shortVersionString")).text = version
    ET.SubElement(item, q("minimumSystemVersion")).text = min_os
    ET.SubElement(item, q("releaseNotesLink")).text = notes
    if channel == "prerelease":
        ET.SubElement(item, q("channel")).text = "prerelease"
    ET.SubElement(
        item,
        "enclosure",
        {"url": url, "length": length, "type": "application/octet-stream", q("edSignature"): signature},
    )

    ET.indent(tree)
    tree.write(path, encoding="utf-8", xml_declaration=True)


if __name__ == "__main__":
    main()
