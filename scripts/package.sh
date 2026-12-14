#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist
git diff --quiet HEAD -- || { echo "Commit tracked changes before packaging" >&2; exit 1; }
if git ls-tree -r --name-only HEAD | grep -E '^(web|dist|output|\.build)/|\.(jks|keystore|p12|pem|key|lineage)$'; then
  echo "Unexpected private files in source tree" >&2; exit 1
fi
git archive --format=zip --prefix=QuotaRing/ -o dist/QuotaRing-Source.zip HEAD
cp 使用说明.md dist/使用说明.md
python3 - <<'PY'
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
import hashlib
root=Path("dist")
with ZipFile(root/"QuotaRing-Windows.zip","w",ZIP_DEFLATED) as out:
    for entry in ["QuotaRing-Windows.exe","go-qrcode-LICENSE.txt","使用说明.md"]:
        out.write(root/entry,entry)
    out.write("LICENSE","LICENSE")
files=["QuotaRing-Mac.zip","QuotaRing-Android.apk","QuotaRing-Windows.zip","QuotaRing-Source.zip"]
with (root/"SHA256SUMS").open("w") as f:
    for name in files:
        target=root/name
        with ZipFile(target) as pkg:
            assert pkg.testzip() is None
            assert all(b"/Users/" not in pkg.read(x) for x in pkg.namelist() if "/Contents/MacOS/" in x)
            assert all(not set(Path(x).parts).intersection({"web","identity.json","QuotaRing-test.png",".build"}) for x in pkg.namelist())
        print(hashlib.sha256(target.read_bytes()).hexdigest(),"  ",name,file=f,sep="")
PY
(cd dist && shasum -a 256 -c SHA256SUMS)
