"""Generate one flat APT feed for each firmware build."""

import argparse
import bz2
from email.utils import formatdate
import gzip
import hashlib
import io
from html import escape
import os
from pathlib import Path
import re
import shutil
import subprocess
from string import Template
import tarfile
from urllib.parse import quote, urlsplit

PROJECT_URL = "https://github.com/fabiSwDevBeg/LegacyCam"
PAGES_URL = "https://fabiswdevbeg.github.io/LegacyCam"
SITE_SOURCE = Path(__file__).resolve().parents[1] / "repo"
ICONS = ("CydiaIcon.png", "CydiaIcon@2x.png")
HA_RELEASES = {
    "legacycam.zip": ("LegacyCam integration (.zip)", f"{PROJECT_URL}_HACS/releases"),
    "legacycam-card.js": ("LegacyCam dashboard card (.js)", f"{PROJECT_URL}_HACS_Card/releases"),
}

VARIANTS = {
    "ios6": ("ios6-armv7", "iOS 6.1.3", "6.1.3", "7.0"),
    "ios7": ("ios7-armv7", "iOS 7.1.2", "7.1.2", "8.0"),
    "ios11-12": ("ios11-12-arm64", "iOS 11 and 12 (arm64)", "11.0", "13.0"),
}


def checksum(path, algorithm):
    return hashlib.new(algorithm, path.read_bytes()).hexdigest()


def build_feed(artifacts, output, feed, version, variant, source_url):
    suffix, label, minimum, maximum = variant
    name = f"com.fabiswdevbeg.legacycam_{version}_iphoneos-arm_{suffix}.deb"
    dest = output / feed
    pool = dest / "debs"
    pool.mkdir(parents=True, exist_ok=True)
    package = pool / name
    shutil.copyfile(artifacts / name, package)
    for icon in ICONS:
        shutil.copyfile(SITE_SOURCE / icon, dest / icon)
    control_tar = subprocess.check_output(["ar", "-p", package, "control.tar.gz"])
    with tarfile.open(fileobj=io.BytesIO(control_tar), mode="r:gz") as archive:
        control = archive.extractfile("./control").read().decode("utf-8").strip()
    for field in (
        f"Version: {version}",
        "Architecture: iphoneos-arm",
        f"firmware (>= {minimum}), firmware (<< {maximum})",
    ):
        if field not in control:
            raise ValueError(f"{name} is missing {field}")

    metadata = (
        f"{control}\nFilename: ./debs/{name}\nSize: {package.stat().st_size}\n"
        f"Icon: {source_url}CydiaIcon.png\n"
    )
    for field, algorithm in (("MD5sum", "md5"), ("SHA1", "sha1"), ("SHA256", "sha256")):
        metadata += f"{field}: {checksum(package, algorithm)}\n"
    index = (metadata + "\n").encode()
    files = ("Packages", "Packages.gz", "Packages.bz2")
    for filename, data in zip(files, (index, gzip.compress(index, mtime=0), bz2.compress(index))):
        (dest / filename).write_bytes(data)

    release = (
        f"Origin: LegacyCam\nLabel: LegacyCam {label}\nSuite: stable\nCodename: {feed}\n"
        f"Architectures: iphoneos-arm\nDate: {formatdate(usegmt=True)}\n"
        "Description: LegacyCam for rootful iOS jailbreaks\n"
    )
    for field, algorithm in (("MD5Sum", "md5"), ("SHA1", "sha1"), ("SHA256", "sha256")):
        release += field + ":\n"
        for filename in files:
            path = dest / filename
            release += f" {checksum(path, algorithm)} {path.stat().st_size} {filename}\n"
    (dest / "Release").write_text(release, encoding="utf-8")

    if os.environ.get("APT_SIGNING_KEY"):
        for output_name, mode in (("Release.gpg", "--detach-sign"), ("InRelease", "--clearsign")):
            subprocess.run(
                ["gpg", "--batch", "--armor", "--output", output_name, mode, "Release"],
                cwd=dest,
                check=True,
            )

    return package


def feed_card(label, source, package_url):
    cydia_url = f"cydia://url/https://cydia.saurik.com/api/share#?source={quote(source, safe='')}"
    sileo_url = f"sileo://source/{source}"
    add_links = (
        f'<a href="{escape(cydia_url)}">Add to Cydia</a>'
        f'<a href="{escape(sileo_url)}">Add to Sileo</a>'
    )
    return Template((SITE_SOURCE / "feed.html").read_text(encoding="utf-8")).substitute(
        label=escape(label), source=escape(source), add_links=add_links, package_url=escape(package_url)
    )


def render_page(output, version, cards, assets_base, ha_links):
    html = Template((SITE_SOURCE / "index.html").read_text(encoding="utf-8")).substitute(
        assets_base=assets_base, version=escape(version), feeds="\n".join(cards),
        ha_links=ha_links, project_url=PROJECT_URL,
    )
    (output / "index.html").write_text(html, encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("artifacts", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("tag")
    parser.add_argument("--base-url", default=PAGES_URL, help="Public URL of the Pages site or local mirror")
    args = parser.parse_args()
    if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", args.tag):
        parser.error("Use a release tag in the form v1.1.0")
    url = urlsplit(args.base_url)
    if url.scheme not in ("http", "https") or not url.netloc or url.query or url.fragment:
        parser.error("--base-url must be an HTTP(S) URL without a query string or fragment")

    artifacts, output = args.artifacts.resolve(), args.output.resolve()
    version = args.tag[1:]
    ha_links = []
    for filename, (label, releases) in HA_RELEASES.items():
        local = f"ha/{filename}"
        if (output / local).is_file():
            ha_links.append(f'<li><a href="{local}">{label}</a></li>')
        else:
            ha_links.append(f'<li><a href="{releases}">{label} on GitHub Releases</a></li>')
    ha_section = "<ul>" + "".join(ha_links) + "</ul>"

    cards = []
    checksums = []
    for feed, variant in VARIANTS.items():
        source = f"{args.base_url.rstrip('/')}/{feed}/"
        package = build_feed(artifacts, output, feed, version, variant, source)
        package_url = package.relative_to(output).as_posix()
        card = feed_card(variant[1], source, package_url)
        cards.append(card)
        checksums.append(f"{checksum(package, 'sha256')}  {package_url}\n")
        render_page(output / feed, version, [card], "../", ha_section)

    for icon in ICONS:
        shutil.copyfile(SITE_SOURCE / icon, output / icon)
    (output / ".nojekyll").touch()
    (output / "SHA256SUMS").write_text("".join(checksums), encoding="utf-8")
    render_page(output, version, cards, "./", ha_section)


if __name__ == "__main__":
    main()
