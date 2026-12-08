"""Generate GitHub release assets from the built IPA and its changelog."""

import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import re
from zipfile import ZipFile


def prepare_release(tag: str, output: Path, changelog: Path) -> None:
    package = output / "Harvest-unsigned.ipa"
    with ZipFile(package) as archive:
        info = plistlib.loads(archive.read("Payload/Harvest.app/Info.plist"))
    version = info["CFBundleShortVersionString"]
    build = info["CFBundleVersion"]
    if info["CFBundleIdentifier"] != "com.ptools.harvest":
        raise ValueError("IPA 的 Bundle ID 与 Harvest iOS 不一致")
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version) or not re.fullmatch(r"[0-9]+", build) or int(build) <= 0:
        raise ValueError("IPA 内的版本号或构建号格式无效")
    build_int = int(build)
    if tag not in (f"v{version}", f"v{version}+{build}", f"v{version}+{build_int}"):
        raise ValueError(f"标签 {tag} 与 IPA 的版本 {version}+{build} 不一致")

    checksum = (output / f"{package.name}.sha256").read_text(encoding="utf-8").split()[0].lower()
    with package.open("rb") as data:
        if hashlib.file_digest(data, "sha256").hexdigest() != checksum:
            raise ValueError("IPA 的 SHA-256 与校验文件不一致")

    notes = []
    headings = (f"## {version} ({build})", f"## {version} ({build_int})")
    for section in re.split(r"(?m)(?=^## )", changelog.read_text(encoding="utf-8")):
        title, _, content = section.partition("\n")
        if any(title == h or title.startswith(h + " · ") for h in headings):
            notes.extend(line for line in content.splitlines() if line.lstrip().startswith("- "))
    notes = list(dict.fromkeys(notes))
    body = "\n".join([f"<!-- harvest-ios-build: {build} -->", "", *notes])
    (output / "release-notes.md").write_text(body + "\n", encoding="utf-8")
    manifest = {"version": version, "build": build_int, "file": package.name, "sha256": checksum}
    (output / "update.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("tag")
    parser.add_argument("--output", type=Path, default=Path("output"))
    parser.add_argument("--changelog", type=Path, default=Path("CHANGELOG.md"))
    args = parser.parse_args()
    prepare_release(args.tag, args.output, args.changelog)
