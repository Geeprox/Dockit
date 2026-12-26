"""Bundle a standalone Dockit preview with no dependencies or key fields."""
from base64 import b64encode
from hashlib import sha256
from pathlib import Path
import re, sys

web = Path(__file__).resolve().parents[1] / "Web"
out = Path(sys.argv[1]) if len(sys.argv) > 1 else web.parent / "Dockit-local.html"

def uri(name, kind):
    return f"data:image/{kind};base64," + b64encode((web / "assets" / name).read_bytes()).decode()

html = (web / "index.html").read_text()
html = re.sub(r'<link rel="stylesheet" href="([^"]+)">', lambda m: '<style>' + (web / m[1]).read_text() + '</style>', html)
scripts = re.findall(r'<script src="([^"]+)" defer></script>', html)
html = re.sub(r'<script src="([^"]+)" defer></script>', '', html)
dockit = uri("dockit.svg", "svg+xml")
html = html.replace("assets/dockit.svg",dockit).replace("../assets/dolomites.png", uri("dolomites.png","png"))
html = html.replace("../assets/cumulus.png", uri("cumulus.png","png"))
body = "\n".join((web / path).read_text() for path in scripts).replace("assets/dockit.svg",dockit)
html = html.replace("../assets/sky.png", uri("sky.png", "png"))
for name in ("codex-app.png","idea.png","warp-app.png"):
    body = body.replace("assets/"+name,uri(name,"png"))
assert "</script" not in body.lower()
digest = b64encode(sha256(body.encode()).digest()).decode()
html = html.replace("default-src 'self';", f"default-src 'none'; script-src 'sha256-{digest}';")
html = html.replace("</body>", "<script>" + body + "</script>\n</body>")
out.write_text(html, encoding="utf-8")
print(out)
