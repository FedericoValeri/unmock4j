#!/usr/bin/env bash
#
# check-participant.sh - checks a participant's unmock-<UnitTest>.zip (made by pack-gen.sh):
# copies its modified/*.java into the cloned target project, compiles them and runs the tests.
# It is a thin wrapper around "check-gen.sh --run-tests"; undo the copy with
# "check-gen.sh --repo <dir> --clean".
#
# Compatible with the bash 3.2 that ships with macOS.

set -eo pipefail

usage() {
    cat <<'EOF'
Usage: check-participant.sh --zip <unmock-<UnitTest>.zip> --repo <dir> [--unit-test <UNIT.txt>]
                            [--module <relative path>] [--java-home <dir>] [--dry-run]

--unit-test defaults to src/main/resources/prompts/readyToUse/human/*-<UnitTest>/UNIT.txt.

Example:
  ./scripts/check-participant.sh --zip ~/Downloads/unmock-LoginControllerTest.zip --repo ~/repos/dolphinscheduler
EOF
    exit "${1:-0}"
}

die() { echo "error: $*" >&2; exit 1; }

ZIP=""; REPO=""; UNIT_TEST=""; pass=()
while [ $# -gt 0 ]; do
    case "$1" in
        --zip)       ZIP="${2:?--zip needs a value}"; shift 2 ;;
        --repo)      REPO="${2:?--repo needs a value}"; shift 2 ;;
        --unit-test) UNIT_TEST="${2:?--unit-test needs a value}"; shift 2 ;;
        --module|--java-home) pass+=("$1" "${2:?$1 needs a value}"); shift 2 ;;
        --dry-run)   pass+=("$1"); shift ;;
        -h|--help)   usage 0 ;;
        *)           echo "Unknown option: $1" >&2; usage 1 ;;
    esac
done
[ -n "$ZIP" ] && [ -n "$REPO" ] || { echo "--zip and --repo are required" >&2; usage 1; }
[ -f "$ZIP" ] || die "Zip not found: $ZIP"

ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
if [ -z "$UNIT_TEST" ]; then
    test_class="$(basename "$ZIP" .zip)"; test_class="${test_class#unmock-}"
    for f in "$ROOT"/src/main/resources/prompts/readyToUse/human/*-"$test_class"/UNIT.txt; do
        [ -f "$f" ] && UNIT_TEST="$f"
    done
    [ -n "$UNIT_TEST" ] || die "No readyToUse input for $test_class. Pass --unit-test <UNIT.txt>."
fi

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
unzip -q "$ZIP" 'modified/*' -d "$stage" || die "$ZIP has no modified/ folder."
first="$(find "$stage/modified" -name '*.java' | head -n 1)"
[ -n "$first" ] || die "$ZIP has no .java file in modified/."

# check-gen expects <gen-dir>/<package path>/*.java
pkg="$(sed -n 's/^[[:space:]]*package[[:space:]]*\([[:alnum:]_.]*\)[[:space:]]*;.*/\1/p' "$first" | head -n 1)"
[ -n "$pkg" ] || die "No package declaration in $first"
gen="$stage/gen/$(printf '%s' "$pkg" | tr . /)"
mkdir -p "$gen"
find "$stage/modified" -name '*.java' -exec cp {} "$gen/" \;

bash "$ROOT/scripts/check-gen.sh" --repo "$REPO" --unit-test "$UNIT_TEST" --gen-dir "$stage/gen" \
    --run-tests ${pass[@]+"${pass[@]}"}
