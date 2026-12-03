"""Add the development-only diagnostic scripts to a built manifest."""
import json, sys
p = sys.argv[1]; m = json.load(open(p))
hosts = ["https://github.com/*", "https://www.instagram.com/*"]
m["content_scripts"].insert(0, {"matches": hosts, "js": ["rules/errors.js"], "run_at": "document_start"})
m["content_scripts"].append({"matches": hosts, "js": ["rules/layout.js"], "run_at": "document_idle"})
m["web_accessible_resources"].append({"resources": ["rules/errors-page.js"], "matches": hosts})
m["background"] = {"scripts": ["rules/background.js"], "persistent": False}
m["name"] = "ZIRCON Safari (diagnostics)"
json.dump(m, open(p, "w"), indent=2)
