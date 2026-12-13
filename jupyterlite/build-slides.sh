#!/usr/bin/env bash
# Build the static reveal.js deck into the JupyterLite site as dist/slides.html.
#
# nbconvert's slides template loads reveal.js from unpkg by default, which means
# the talk would depend on conference wifi. This vendors reveal.js into the site
# instead, pinned to the version nbconvert itself references, and points the
# deck at the local copy.
#
# Run it after `jupyter lite build`, from the repository root:
#   ./jupyterlite/build-slides.sh [output-dir]      (default: dist)
set -euo pipefail

REVEAL_VERSION=4.0.2   # keep in step with nbconvert's slides template
OUT=${1:-dist}
REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
NOTEBOOK="$REPO_ROOT/src/lorenz-odeint-demo.ipynb"

mkdir -p "$OUT"

if [ ! -f "$OUT/reveal.js/dist/reveal.js" ]; then
    echo "fetching reveal.js $REVEAL_VERSION"
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    curl -fsSL "https://github.com/hakimel/reveal.js/archive/refs/tags/$REVEAL_VERSION.tar.gz" \
        | tar -xz -C "$tmp"
    mkdir -p "$OUT/reveal.js"
    cp -a "$tmp/reveal.js-$REVEAL_VERSION/dist" "$tmp/reveal.js-$REVEAL_VERSION/plugin" "$OUT/reveal.js/"
fi

jupyter nbconvert --to slides \
    --SlidesExporter.reveal_url_prefix=reveal.js \
    --output-dir "$OUT" --output slides \
    "$NOTEBOOK"

# nbconvert writes <output>.slides.html; the site links to slides.html.
mv "$OUT/slides.slides.html" "$OUT/slides.html"

# Inline the presentation sizing. Inlined rather than linked so the deck stays
# a single self-contained file you can open from a USB stick.
python3 - "$OUT/slides.html" "$REPO_ROOT/jupyterlite/slides.css" "$REPO_ROOT/jupyterlite/slides-fit.js" <<'PY'
import sys
html_path, css_path, js_path = sys.argv[1], sys.argv[2], sys.argv[3]
html = open(html_path, encoding="utf-8").read()
css = open(css_path, encoding="utf-8").read()
js = open(js_path, encoding="utf-8").read()
if "</head>" not in html or "</body>" not in html:
    sys.exit("no </head> or </body> in the generated deck; nbconvert template changed?")
html = html.replace(
    "</head>",
    '<style type="text/css">\n/* jupyterlite/slides.css */\n' + css + "</style>\n</head>", 1)
html = html.replace(
    "</body>",
    '<script type="text/javascript">\n/* jupyterlite/slides-fit.js */\n' + js + "</script>\n</body>", 1)
open(html_path, "w", encoding="utf-8").write(html)
print("inlined slides.css and slides-fit.js")
PY

echo "wrote $OUT/slides.html"
