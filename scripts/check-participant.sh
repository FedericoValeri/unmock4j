#!/usr/bin/env bash
#
# check-participant.sh - checks a participant's unmock-<UnitTest>.zip (made by pack-gen.sh):
# copies its modified/*.java into the cloned target project, compiles them, runs the tests and
# adds a row to the report. Bash port of check-participant.ps1.
# It is a thin wrapper around "check-gen.sh --run-tests"; undo the copy with
# "check-gen.sh --repo <dir> --clean".
# The result (compiles / runs / passes, first error) is read from the module's surefire XML
# reports. "Runs = No" means a test ended with an exception (surefire error), "Passes = No" also
# covers assertion failures. The row goes into the Submissions sheet of --report through
# add-submission.ps1 when powershell.exe and Excel are available (Git Bash on Windows); otherwise
# it is printed tab-separated, ready to paste.
#
# Compatible with the bash 3.2 that ships with macOS.

set -eo pipefail

usage() {
    cat <<'EOF'
Usage: check-participant.sh --zip <unmock-<UnitTest>.zip> --repo <dir> [--participant <id>]
                            [--unit-test <UNIT.txt>] [--module <relative path>] [--java-home <dir>]
                            [--report <xlsx>] [--no-report] [--dry-run]

--unit-test defaults to src/main/resources/prompts/readyToUse/human/*-<UnitTest>/UNIT.txt.
--report defaults to docs/unmockRunModifications.xlsx.

Example:
  ./scripts/check-participant.sh --zip ~/Downloads/unmock-LoginControllerTest.zip --repo ~/repos/dolphinscheduler --participant P03
EOF
    exit "${1:-0}"
}

die() { echo "error: $*" >&2; exit 1; }

ZIP=""; REPO=""; UNIT_TEST=""; PARTICIPANT=""; REPORT=""; NO_REPORT=0; DRY_RUN=0; pass=()
while [ $# -gt 0 ]; do
    case "$1" in
        --zip)         ZIP="${2:?--zip needs a value}"; shift 2 ;;
        --repo)        REPO="${2:?--repo needs a value}"; shift 2 ;;
        --participant) PARTICIPANT="${2:?--participant needs a value}"; shift 2 ;;
        --unit-test)   UNIT_TEST="${2:?--unit-test needs a value}"; shift 2 ;;
        --report)      REPORT="${2:?--report needs a value}"; shift 2 ;;
        --module|--java-home) pass+=("$1" "${2:?$1 needs a value}"); shift 2 ;;
        --no-report)   NO_REPORT=1; shift ;;
        --dry-run)     DRY_RUN=1; pass+=("$1"); shift ;;
        -h|--help)     usage 0 ;;
        *)             echo "Unknown option: $1" >&2; usage 1 ;;
    esac
done
[ -n "$ZIP" ] && [ -n "$REPO" ] || { echo "--zip and --repo are required" >&2; usage 1; }
[ -f "$ZIP" ] || die "Zip not found: $ZIP"

ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
[ -n "$REPORT" ] || REPORT="$ROOT/docs/unmockRunModifications.xlsx"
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

touch "$stage/start"   # surefire reports older than this come from an earlier build
set +e
bash "$ROOT/scripts/check-gen.sh" --repo "$REPO" --unit-test "$UNIT_TEST" --gen-dir "$stage/gen" \
    --run-tests ${pass[@]+"${pass[@]}"} 2>&1 | tee "$stage/out.log"
exit_code=${PIPESTATUS[0]}
set -e
if [ "$DRY_RUN" -eq 1 ] || [ "$NO_REPORT" -eq 1 ]; then exit "$exit_code"; fi

# --- Result for the report -----------------------------------------------------------------
field() { sed -n "s/^$1 *: //p" "$stage/out.log" | head -n 1; }
module_dir="$(field Target | sed 's#/src/test/java/.*##')"
tests_list=""
for f in "$gen"/*.java; do
    n="$(basename "$f" .java)"
    case "$n" in *_Proxy|*_EmptyProxy) ;; *) tests_list="${tests_list:+$tests_list, }$n" ;; esac
done

attr() { printf '%s' "$2" | sed -n "s/.* $1=\"\\([^\"]*\\)\".*/\\1/p"; }
unxml() { sed 's/&lt;/</g; s/&gt;/>/g; s/&quot;/"/g; s/&apos;/'"'"'/g; s/&#10;/ /g; s/&amp;/\&/g'; }

compiles=""; runs=""; passes=""; first_error=""; notes=""
if grep -qx 'Compile errors in generated files:' "$stage/out.log"; then
    compiles=No; runs=n/a; passes=n/a
    first_error="$(grep -F '[ERROR]' "$stage/out.log" | head -n 1 | sed 's/^[[:space:]]*//')"
else
    tests=0; errors=0; failures=0; found=0
    old_ifs="$IFS"; IFS=','
    for n in $tests_list; do
        n="${n# }"
        xml="$module_dir/target/surefire-reports/TEST-$pkg.$n.xml"
        [ -f "$xml" ] && [ -n "$(find "$xml" -newer "$stage/start")" ] || continue
        found=1
        suite="$(grep -o '<testsuite [^>]*>' "$xml" | head -n 1)"
        t="$(attr tests "$suite")"; e="$(attr errors "$suite")"; fl="$(attr failures "$suite")"
        tests=$((tests + ${t:-0})); errors=$((errors + ${e:-0})); failures=$((failures + ${fl:-0}))
        if [ -z "$first_error" ]; then
            bad="$(grep -o '<\(error\|failure\) [^>]*>' "$xml" | head -n 1)"
            [ -n "$bad" ] && first_error="$(attr type "$bad"): $(attr message "$bad" | unxml)"
        fi
    done
    IFS="$old_ifs"
    if [ "$found" -eq 0 ]; then
        notes="No surefire report: the build failed before the tests ran (mvn exit $exit_code), see the console."
    else
        compiles=Yes
        if [ "$errors" -eq 0 ]; then runs=Yes; else runs=No; fi
        if [ "$tests" -gt 0 ] && [ $((errors + failures)) -eq 0 ]; then passes=Yes; else passes=No; fi
        notes="Tests run: $tests, Failures: $failures, Errors: $errors"
    fi
fi
[ "${#first_error}" -le 300 ] || first_error="${first_error:0:300}..."

module="$(field Module)"; [ "$module" != "(root)" ] || module=""
clean() { printf '%s' "$1" | tr '\t\r\n' '   '; }
row=""
for v in "$PARTICIPANT" "$(basename "$REPO")" "$(field 'Unit test')" "$(basename "$ZIP")" "$module" \
         "$tests_list" "$compiles" "$runs" "$passes" "$first_error" "" "" "" "$notes"; do
    row="$row$(clean "$v")	"
done
row="${row%	}"
printf '%s\n' "$row" > "$stage/row.tsv"

echo
if [ -f "$REPORT" ] && command -v powershell.exe >/dev/null 2>&1 &&
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$ROOT/scripts/add-submission.ps1" -Xlsx "$REPORT" -Row "$stage/row.tsv"; then
    :
else
    echo "Row to paste into Submissions of $REPORT:"
    printf '%s\n' "$row"
fi
exit "$exit_code"
