#!/usr/bin/env bash
# Measure unit coverage of scripts/lib.sh under kcov and enforce a gate.
#
# We run kcov over the plain-bash coverage-exercise.sh, NOT over bats — bats
# under kcov is pathologically slow. kcov emits Cobertura; we convert to lcov
# (CONTRIBUTING requires lcov) and fail closed below COVERAGE_GATE (default 90).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
OUT="$REPO/reports/coverage"
GATE="${COVERAGE_GATE:-90}"

command -v kcov >/dev/null || { echo "kcov not found — run 'make deps-dev'" >&2; exit 1; }

mkdir -p "$OUT"
kcov --clean --include-path="$REPO/scripts/lib.sh" "$OUT" "$REPO/scripts/coverage-exercise.sh"

COBERTURA="$(find "$OUT" -name 'cobertura.xml' -print -quit)"
[ -n "$COBERTURA" ] || { echo "no cobertura.xml produced by kcov" >&2; exit 1; }

python3 - "$COBERTURA" "$OUT/coverage.lcov" "$GATE" <<'PY'
import sys, xml.etree.ElementTree as ET
cobertura, lcov_path, gate = sys.argv[1], sys.argv[2], int(sys.argv[3])
root = ET.parse(cobertura).getroot()
total = hit = 0
with open(lcov_path, "w") as out:
    for cls in root.iter("class"):
        fn = cls.get("filename")
        out.write(f"SF:{fn}\n")
        lf = lh = 0
        for line in cls.iter("line"):
            n = line.get("number"); h = int(line.get("hits", "0"))
            out.write(f"DA:{n},{h}\n")
            lf += 1
            if h > 0: lh += 1
        out.write(f"LF:{lf}\nLH:{lh}\nend_of_record\n")
        total += lf; hit += lh
pct = (hit * 100.0 / total) if total else 0.0
print(f"coverage: {hit}/{total} lines = {pct:.1f}% (gate {gate}%)")
if pct + 1e-9 < gate:
    print("FAIL: coverage below gate"); sys.exit(1)
print("PASS")
PY
