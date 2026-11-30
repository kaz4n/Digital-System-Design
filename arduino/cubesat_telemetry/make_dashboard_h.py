"""Turn dashboard.html into dashboard.h for the Arduino sketch.

Run this after editing dashboard.html:
    python3 make_dashboard_h.py
"""
from pathlib import Path

here = Path(__file__).parent
html = (here / "dashboard.html").read_text(encoding="utf-8")
assert ")==DASH==" not in html
(here / "dashboard.h").write_text(
    "// GENERATED from dashboard.html by make_dashboard_h.py - edit the .html, not this file.\n"
    "#pragma once\n"
    "#include <pgmspace.h>\n"
    'const char DASHBOARD_HTML[] PROGMEM = R"==DASH==(' + html + ')==DASH==";\n',
    encoding="utf-8",
)
print("wrote dashboard.h,", len(html), "bytes of HTML")
