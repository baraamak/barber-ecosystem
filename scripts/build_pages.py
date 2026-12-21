"""Build the public beta without publishing repository source or migration files."""
from pathlib import Path
from shutil import copy2, rmtree
import json

root = Path(__file__).resolve().parents[1]
source = root / "preview"
output = root / "_site"
assets = ["growth.js", "growth.css", "pricing.js", "pricing.css", "revenue.js", "visit-reviews.js", "walkin.js", "career.js", "hiring.js", "hiring.css", "admin.html", "admin.js", "admin.css", "auth.html", "index.html", "theme.css", "role-workspace.js", "rewards.js", "salon.html", "salon-public.js", "salon-directory.js", "salon-shared.js", "branch-presence.js", "marketing.js", "targeted-offers.js", "commerce.js", "branch-operations.js", "overview.html", "overview.js", "operations.css", "suppliers.html", "suppliers-public.js", "salon.css", "qr-local.js", "supabase.js", "manifest.webmanifest", "sw.js", "sw-register.js", "icons/barber-192.png", "icons/barber-512.png"]
manifest = json.loads((source / "manifest.webmanifest").read_text())
assert manifest["start_url"] == "./auth.html"
for icon in manifest["icons"]:
    data = (source / icon["src"]).read_bytes()
    size = int(icon["sizes"].split("x")[0])
    assert data[:8] == b"\x89PNG\r\n\x1a\n" and int.from_bytes(data[16:20], "big") == size and int.from_bytes(data[20:24], "big") == size
for asset in assets:
    assert (source / asset).read_bytes() == (root / asset).read_bytes(), f'Legacy root is out of sync: {asset}'
if output.exists():
    rmtree(output)
for target in (output, output / "preview"):
    for asset in assets:
        dest = target / asset
        dest.parent.mkdir(parents=True, exist_ok=True)
        copy2(source / asset, dest)
(output / ".nojekyll").touch()
for asset in assets:
    assert (output / asset).read_bytes() == (output / "preview" / asset).read_bytes()
print("Verified public beta and legacy preview routes; manifest and icons valid.")

