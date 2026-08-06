#!/usr/bin/env bash
# Generate a simple, professional reports/index.html linking the available test
# and coverage reports (CONTRIBUTING: optional HTML index).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
R="$REPO/reports"
mkdir -p "$R"

cov_items=""
[ -f "$R/coverage/index.html" ]    && cov_items="$cov_items"'<li><a href="coverage/index.html">Coverage (kcov, HTML)</a> — scripts/lib.sh line coverage</li>'
[ -f "$R/coverage/coverage.lcov" ] && cov_items="$cov_items"'<li><a href="coverage/coverage.lcov">Coverage (lcov)</a></li>'
[ -n "$cov_items" ] || cov_items='<li class="muted">no coverage yet — run <code>make coverage</code></li>'
test_items=""
if [ -d "$R/testing" ]; then
  for x in "$R"/testing/*.xml; do
    [ -f "$x" ] || continue
    b="$(basename "$x")"
    test_items="$test_items<li><a href=\"testing/$b\">$b</a> (JUnit XML)</li>"
  done
fi

cat > "$R/index.html" <<HTML
<!doctype html>
<meta charset="utf-8">
<title>k8s.ground-zero.eks — reports</title>
<style>
  body{font:15px/1.5 system-ui,sans-serif;max-width:52rem;margin:3rem auto;padding:0 1rem;color:#1a1a1a}
  h1{font-size:1.4rem} h2{font-size:1.05rem;margin-top:1.8rem;color:#333}
  ul{padding-left:1.2rem} a{color:#0b62d6}
  .muted{color:#666;font-size:.9rem}
</style>
<h1>k8s.ground-zero.eks — reports</h1>
<p class="muted">Generated build reports for the Floci-emulated EKS laboratory.</p>
<h2>Tests</h2>
<ul>${test_items:-<li class="muted">no test reports yet — run <code>make test</code></li>}</ul>
<h2>Coverage</h2>
<ul>${cov_items}</ul>
HTML
echo "wrote $R/index.html"
