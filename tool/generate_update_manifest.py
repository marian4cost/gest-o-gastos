"""Generate the public metadata asset for a signed Android release."""
import argparse
import hashlib
import json
from pathlib import Path
import re

ASSET_NAME = "gestao-gastos-update.json"
APK_NAME = "gestao-gastos-android.apk"
MAX_APK_SIZE = 200 * 1024 * 1024


def manifest_bytes(tag, apk, notes):
    if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", tag):
        raise ValueError("Use uma tag estável no formato vX.Y.Z.")
    if len(notes) > 16_000:
        raise ValueError("As notas da versão ultrapassam o limite.")
    size = apk.stat().st_size
    if not 0 < size <= MAX_APK_SIZE:
        raise ValueError("O APK ultrapassa os limites aceitos pelo atualizador.")
    with apk.open("rb") as source:
        digest = hashlib.file_digest(source, "sha256").hexdigest()
    payload = {
        "format": "gestao-gastos-update",
        "version": 1,
        "tag": tag,
        "releaseNotes": notes,
        "apkName": APK_NAME,
        "apkSize": size,
        "apkSha256": digest,
    }
    return json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tag")
    parser.add_argument("apk", type=Path)
    parser.add_argument("--notes", default="")
    parser.add_argument("--output", type=Path, default=Path(ASSET_NAME))
    args = parser.parse_args()
    try:
        args.output.write_bytes(manifest_bytes(args.tag, args.apk, args.notes))
    except (ValueError, OSError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
