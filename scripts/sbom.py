#!/usr/bin/env python3
"""SPDX 2.3 SBOM of an lesewerk release (JSON).

lesewerk links no Swift packages; its only third-party code is the vendored
parser of swift-markdownkit, described by vendor/markdownkit/UPSTREAM. The
system frameworks (SwiftUI, AppKit, Foundation) are part of macOS and not
listed. SOURCE_DATE_EPOCH sets the creation time (the release workflow
passes the tag commit's time), so the same commit gives the same SBOM.

    scripts/sbom.py VERSION -o dist/lesewerk-VERSION.spdx.json
"""
import argparse
import datetime
import hashlib
import json
import os
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent


def upstream():
    values = {}
    for line in (ROOT / "vendor/markdownkit/UPSTREAM").read_text().splitlines():
        if "=" in line and not line.startswith("#"):
            key, value = line.split("=", 1)
            values[key] = value
    return values


def vendored_digest():
    """SHA-256 over the vendored sources (path and content, sorted)."""
    h = hashlib.sha256()
    base = ROOT / "Sources/MarkdownKit"
    for path in sorted(p for p in base.rglob("*.swift")):
        h.update(str(path.relative_to(base)).encode() + b"\0" + path.read_bytes() + b"\0")
    return h.hexdigest()


def build(version):
    up = upstream()
    epoch = int(os.environ.get("SOURCE_DATE_EPOCH", "0")) or int(datetime.datetime.now().timestamp())
    created = datetime.datetime.fromtimestamp(epoch, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    namespace_seed = f"lesewerk-{version}-{up['commit']}-{vendored_digest()}"
    return {
        "spdxVersion": "SPDX-2.3",
        "dataLicense": "CC0-1.0",
        "SPDXID": "SPDXRef-DOCUMENT",
        "name": f"lesewerk-{version}",
        "documentNamespace": "https://github.com/thomas-schreck/lesewerk/sbom/"
        + hashlib.sha256(namespace_seed.encode()).hexdigest(),
        "creationInfo": {"created": created, "creators": ["Tool: lesewerk scripts/sbom.py"]},
        "packages": [
            {
                "SPDXID": "SPDXRef-lesewerk",
                "name": "lesewerk",
                "versionInfo": version,
                "supplier": "Person: Thomas Schreck",
                "downloadLocation": "https://github.com/thomas-schreck/lesewerk",
                "licenseConcluded": "MIT",
                "licenseDeclared": "MIT",
                "copyrightText": "Copyright (c) 2026 Thomas Schreck",
                "filesAnalyzed": False,
                "primaryPackagePurpose": "APPLICATION",
                "externalRefs": [
                    {
                        "referenceCategory": "PACKAGE-MANAGER",
                        "referenceType": "purl",
                        "referenceLocator": f"pkg:github/thomas-schreck/lesewerk@v{version}",
                    }
                ],
            },
            {
                "SPDXID": "SPDXRef-swift-markdownkit",
                "name": "swift-markdownkit",
                "versionInfo": up["tag"],
                "supplier": "Organization: objecthub",
                "downloadLocation": f"git+{up['repository']}@{up['commit']}",
                "licenseConcluded": "Apache-2.0",
                "licenseDeclared": "Apache-2.0",
                "copyrightText": "Copyright 2019-2021 Google LLC; Copyright 2026 Matthias Zenger",
                "filesAnalyzed": False,
                "checksums": [{"algorithm": "SHA256", "checksumValue": vendored_digest()}],
                "comment": "Parser only, vendored as Sources/MarkdownKit with vendor/markdownkit/markdownkit.patch; "
                "the checksum covers the vendored sources.",
                "primaryPackagePurpose": "LIBRARY",
                "externalRefs": [
                    {
                        "referenceCategory": "PACKAGE-MANAGER",
                        "referenceType": "purl",
                        "referenceLocator": f"pkg:github/objecthub/swift-markdownkit@{up['tag']}",
                    }
                ],
            },
        ],
        "relationships": [
            {"spdxElementId": "SPDXRef-DOCUMENT", "relationshipType": "DESCRIBES", "relatedSpdxElement": "SPDXRef-lesewerk"},
            {
                "spdxElementId": "SPDXRef-lesewerk",
                "relationshipType": "CONTAINS",
                "relatedSpdxElement": "SPDXRef-swift-markdownkit",
            },
        ],
    }


def validate(doc):
    ids = {p["SPDXID"] for p in doc["packages"]} | {doc["SPDXID"]}
    for rel in doc["relationships"]:
        assert rel["spdxElementId"] in ids and rel["relatedSpdxElement"] in ids, rel
    for p in doc["packages"]:
        for key in ("name", "versionInfo", "downloadLocation", "licenseConcluded"):
            assert p.get(key), f"{p['SPDXID']}: {key} missing"


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("version")
    parser.add_argument("-o", "--output", required=True)
    args = parser.parse_args()
    doc = build(args.version)
    validate(doc)
    pathlib.Path(args.output).write_text(json.dumps(doc, indent=2) + "\n")
    print(f"→ {args.output}", file=sys.stderr)


if __name__ == "__main__":
    main()
