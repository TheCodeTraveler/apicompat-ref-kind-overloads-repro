#!/usr/bin/env bash
# Packs TwinLib 1.0.0 and several 2.0.0 variants with package validation against 1.0.0,
# then asserts each leg. Exit 0 only if every bug leg shows the bug and every control is clean.
set -uo pipefail
R="$(cd "$(dirname "$0")" && pwd)"
cd "$R"
export DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1 MSBUILDDISABLENODEREUSE=1
export NUGET_PACKAGES="$R/.nuget-packages"
rm -rf out logs results; mkdir -p out logs results
dotnet --version | tee logs/sdk-version.txt

FAILED=0
SUMMARY="results/summary.md"
printf '| Leg | Role | Expected | Observed | Result |\n|---|---|---|---|---|\n' > "$SUMMARY"
echo '[]' > results/results.json

record() { # leg role expected observed ok(0/1)
  local verdict="PASS"; [ "$5" -eq 0 ] || { verdict="FAIL"; FAILED=1; }
  printf '| %s | %s | %s | %s | %s |\n' "$1" "$2" "$3" "$4" "$verdict" >> "$SUMMARY"
  printf '%s | %s | expected: %s | observed: %s | %s\n' "$1" "$2" "$3" "$4" "$verdict"
  python3 - "$1" "$2" "$3" "$4" "$verdict" <<'PY'
import json,sys
p='results/results.json'; d=json.load(open(p))
d.append(dict(zip(['leg','role','expected','observed','result'],sys.argv[1:])))
json.dump(d,open(p,'w'),indent=1)
PY
}

pack() { # label variant extra-args...; sets PACK_EXIT and PACK_LOG
  local label="$1" variant="$2"; shift 2
  rm -rf TwinLib/bin TwinLib/obj
  PACK_LOG="logs/pack-$label.log"
  dotnet pack TwinLib -c Release -p:Variant="$variant" -p:PackageVersion="$label" -o "out/$label" -nodeReuse:false -v:n "$@" > "$PACK_LOG" 2>&1
  PACK_EXIT=$?
}

SUCCESS_MARKER='APICompat ran successfully without finding any breaking changes.'

pack 1.0.0 ""
if [ "$PACK_EXIT" -ne 0 ] || [ ! -f out/1.0.0/TwinLib.1.0.0.nupkg ]; then
  echo "baseline pack failed (exit $PACK_EXIT)"; tail -20 "$PACK_LOG"; exit 2
fi
BASE="$R/out/1.0.0/TwinLib.1.0.0.nupkg"
VALIDATE=(-p:EnablePackageValidation=true -p:PackageValidationBaselinePath="$BASE")

# bug_leg label variant description extra-args...: validation must pass although an API was removed or changed
bug_leg() {
  local label="$1" variant="$2" what="$3"; shift 3
  pack "$label" "$variant" "${VALIDATE[@]}" "$@"
  if [ "$PACK_EXIT" -eq 0 ] && grep -qF "$SUCCESS_MARKER" "$PACK_LOG" && ! grep -qE '(error|warning) CP[0-9]+' "$PACK_LOG"; then
    record "$label" "bug" "$what is NOT reported (exit 0, no CP diagnostic)" "exit 0, no CP diagnostic ($SUCCESS_MARKER)" 0
  else
    record "$label" "bug" "$what is NOT reported (exit 0, no CP diagnostic)" "exit $PACK_EXIT: $(grep -oE '(error|warning) CP[0-9]+: .*' "$PACK_LOG" | head -1 | cut -c1-150)" 1
  fi
}

# control_leg label variant code description extra-args...: validation must report the given diagnostic
control_leg() {
  local label="$1" variant="$2" code="$3" what="$4"; shift 4
  pack "$label" "$variant" "${VALIDATE[@]}" "$@"
  if [ "$PACK_EXIT" -ne 0 ] && grep -qE "error $code:" "$PACK_LOG"; then
    record "$label" "control" "$what is reported as $code (exit 1)" "exit $PACK_EXIT, $code reported" 0
  else
    record "$label" "control" "$what is reported as $code (exit 1)" "exit $PACK_EXIT, $code missing" 1
  fi
}

bug_leg    2.0.0-remove-byvalue         REMOVE_BYVALUE_TWIN      "Removing Twin(int) while Twin(in int) remains"
bug_leg    2.0.0-remove-in              REMOVE_IN_TWIN           "Removing Twin(in int) while Twin(int) remains"
bug_leg    2.0.0-remove-byvalue-ref     REMOVE_BYVALUE_REF_TWIN  "Removing Pair(int) while Pair(ref int) remains"
bug_leg    2.0.0-remove-byvalue-strict  REMOVE_BYVALUE_TWIN      "Removing Twin(int) in strict mode" -p:ApiCompatStrictMode=true -p:EnableStrictModeForBaselineValidation=true
bug_leg    2.0.0-rename-byvalue-param   RENAME_BYVALUE_PARAM     "Renaming the parameter of Twin(int)" -p:ApiCompatEnableRuleCannotChangeParameterName=true
control_leg 2.0.0-control-unique        REMOVE_UNIQUE            CP0002 "Removing Unique(int), which has no twin"
control_leg 2.0.0-control-rename-unique RENAME_UNIQUE_PARAM      CP0017 "Renaming the parameter of Unique(int)" -p:ApiCompatEnableRuleCannotChangeParameterName=true

# Control: an unchanged 2.0.0 is clean, so the bug legs are not failing validation setup.
pack 2.0.0-unchanged "" "${VALIDATE[@]}"
if [ "$PACK_EXIT" -eq 0 ] && grep -qF "$SUCCESS_MARKER" "$PACK_LOG"; then
  record 2.0.0-unchanged control "unchanged library passes validation" "exit 0, $SUCCESS_MARKER" 0
else
  record 2.0.0-unchanged control "unchanged library passes validation" "exit $PACK_EXIT" 1
fi

# Runtime proof: the removed overload really breaks a consumer compiled against 1.0.0.
mkdir -p out/v1lib out/v2lib
unzip -o -q -j "$BASE" 'lib/net11.0/TwinLib.dll' -d out/v1lib
unzip -o -q -j out/2.0.0-remove-byvalue/TwinLib.2.0.0-remove-byvalue.nupkg 'lib/net11.0/TwinLib.dll' -d out/v2lib
rm -rf Consumer/bin Consumer/obj
dotnet build Consumer -c Release -p:TwinLibPath="$R/out/v1lib/TwinLib.dll" -nodeReuse:false -v:q > logs/consumer-build.log 2>&1
APP=Consumer/bin/Release/net11.0
if [ ! -f "$APP/Consumer.dll" ]; then
  record runtime-against-1.0.0 control "consumer prints 'Twin(5) -> by-value'" "consumer build failed" 1
  record runtime-against-2.0.0-remove-byvalue bug "MissingMethodException for Twins.Twin(Int32)" "consumer build failed" 1
else
  dotnet "$APP/Consumer.dll" > logs/run-1.0.0.txt 2>&1; code=$?
  if [ "$code" -eq 0 ] && grep -qF 'Twin(5) -> by-value' logs/run-1.0.0.txt; then
    record runtime-against-1.0.0 control "consumer prints 'Twin(5) -> by-value'" "exit 0, marker present" 0
  else
    record runtime-against-1.0.0 control "consumer prints 'Twin(5) -> by-value'" "exit $code, marker missing" 1
  fi
  cp out/v2lib/TwinLib.dll "$APP/TwinLib.dll"
  dotnet "$APP/Consumer.dll" > logs/run-2.0.0-remove-byvalue.txt 2>&1; code=$?
  if [ "$code" -ne 0 ] && grep -qF "MissingMethodException: Method not found: 'System.String TwinLib.Twins.Twin(Int32)'" logs/run-2.0.0-remove-byvalue.txt; then
    record runtime-against-2.0.0-remove-byvalue bug "MissingMethodException for Twins.Twin(Int32)" "exit $code, MissingMethodException for Twins.Twin(Int32)" 0
  else
    record runtime-against-2.0.0-remove-byvalue bug "MissingMethodException for Twins.Twin(Int32)" "exit $code, exception missing" 1
  fi
fi

echo
cat "$SUMMARY"
if [ "$FAILED" -eq 0 ]; then echo "OVERALL: PASS (bug shown on every bug leg, every control clean)"; else echo "OVERALL: FAIL"; fi
exit "$FAILED"
