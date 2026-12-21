"""Workspace: adds a release to Bench's Sparkle feed, newest first.

`dev release` calls it with the feed it downloaded (or a path that doesn't exist yet,
for the first release). An entry with the same build number is replaced, so a rebuilt
release doesn't appear twice.
"""

import argparse
import email.utils
import os
import xml.etree.ElementTree as ET

SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SPARKLE)


def tag(name: str) -> str:
    return f"{{{SPARKLE}}}{name}"


def empty_feed() -> ET.ElementTree:
    rss = ET.Element("rss", {"version": "2.0"})
    channel = ET.SubElement(rss, "channel")
    ET.SubElement(channel, "title").text = "Bench"
    ET.SubElement(channel, "link").text = "https://benchmux.com"
    return ET.ElementTree(rss)


def add_release(feed: ET.ElementTree, args: argparse.Namespace, date: str) -> None:
    channel = feed.getroot().find("channel")
    for item in channel.findall("item"):
        if item.findtext(tag("version")) == args.build:
            channel.remove(item)

    item = ET.Element("item")
    ET.SubElement(item, "title").text = f"Bench {args.version}"
    ET.SubElement(item, "pubDate").text = date
    ET.SubElement(item, tag("version")).text = args.build
    ET.SubElement(item, tag("shortVersionString")).text = args.version
    ET.SubElement(item, tag("minimumSystemVersion")).text = args.minimum
    ET.SubElement(item, tag("fullReleaseNotesLink")).text = args.notes
    ET.SubElement(item, "enclosure", {
        "url": args.url,
        "length": args.length,
        "type": "application/octet-stream",
        tag("edSignature"): args.signature,
    })

    # Items sit after the channel's own fields, newest first.
    fields = [child for child in channel if child.tag != "item"]
    channel.insert(len(fields), item)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("feed")
    for name in ("version", "build", "url", "length", "signature", "minimum", "notes"):
        parser.add_argument(f"--{name}", required=True)
    args = parser.parse_args()

    feed = ET.parse(args.feed) if os.path.exists(args.feed) else empty_feed()
    add_release(feed, args, email.utils.formatdate(usegmt=True))
    ET.indent(feed, space="  ")
    feed.write(args.feed, encoding="utf-8", xml_declaration=True)


if __name__ == "__main__":
    main()
