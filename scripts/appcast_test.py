import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

SCRIPT = Path(__file__).with_name("appcast.py")
SPARKLE = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"


def publish(path, channel, version, build):
    subprocess.run(
        [sys.executable, SCRIPT, path, channel, version, build, f"https://x/{version}.zip", "10", "sig", "https://n", "26.0"],
        check=True,
    )


def items(path):
    return {
        (i.findtext(f"{SPARKLE}channel") or "stable"): (i.findtext(f"{SPARKLE}shortVersionString"), i.findtext(f"{SPARKLE}version"))
        for i in ET.parse(path).getroot().iter("item")
    }


class AppcastTest(unittest.TestCase):
    def test_one_item_per_channel_newest_wins(self):
        with tempfile.TemporaryDirectory() as d:
            path = str(Path(d) / "appcast.xml")
            publish(path, "prerelease", "0.2.0-prerelease.4", "4")
            publish(path, "stable", "0.2.0", "5")
            publish(path, "prerelease", "0.2.1-prerelease.6", "6")
            self.assertEqual(items(path), {"stable": ("0.2.0", "5"), "prerelease": ("0.2.1-prerelease.6", "6")})

    def test_an_older_build_finishing_last_changes_nothing(self):
        with tempfile.TemporaryDirectory() as d:
            path = str(Path(d) / "appcast.xml")
            publish(path, "stable", "0.2.1", "10")
            publish(path, "stable", "0.2.0", "9")
            self.assertEqual(items(path), {"stable": ("0.2.1", "10")})

    def test_enclosure_carries_signature_and_length(self):
        with tempfile.TemporaryDirectory() as d:
            path = str(Path(d) / "appcast.xml")
            publish(path, "stable", "1.0.0", "9")
            enclosure = ET.parse(path).getroot().find("channel/item/enclosure")
            self.assertEqual(enclosure.get(f"{SPARKLE}edSignature"), "sig")
            self.assertEqual(enclosure.get("length"), "10")

    def test_rejects_unknown_channel(self):
        with tempfile.TemporaryDirectory() as d, self.assertRaises(subprocess.CalledProcessError):
            publish(str(Path(d) / "a.xml"), "beta", "1.0.0", "1")


if __name__ == "__main__":
    unittest.main()
