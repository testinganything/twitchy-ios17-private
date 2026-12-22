#!/bin/bash
# Shared iOS validation for GitHub Actions and Codemagic.
# Runs every independent stage, records PASS/FAIL/BLOCKED per stage in
# stage-summary.txt, and exits non-zero unless every required stage passed.
# Deliberately no `set -e`: a failed stage must not stop later stages.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

SUMMARY=stage-summary.txt
overall=0

if ! : > "$SUMMARY"; then
    echo "::error::Could not create $SUMMARY"
    overall=1
fi

record() {
    # $1 = stage name, $2 = PASS|FAIL|BLOCKED, $3 = detail
    if ! echo "$1 $2 $3" >> "$SUMMARY"; then
        echo "::error::Could not write stage result for $1 to $SUMMARY"
        overall=1
    fi
    [ "$2" = "PASS" ] || overall=1
}

run_stage() {
    local name=$1 log=$2
    shift 2
    echo "=== STAGE: $name ==="
    "$@" 2>&1 | tee "$log"
    local codes=("${PIPESTATUS[@]}")
    if [ "${codes[0]}" -ne 0 ]; then
        record "$name" FAIL "(exit ${codes[0]})"
    elif [ "${codes[1]}" -ne 0 ]; then
        record "$name" FAIL "(command passed but tee exit ${codes[1]}; log not reliably written)"
    else
        record "$name" PASS "(exit 0)"
    fi
}

# --- Environment / toolchain gate -------------------------------------------
# Effective developer directory: DEVELOPER_DIR (set by the GitHub workflow)
# overrides the system selection; Codemagic's `xcode: 27.1` selects its
# Xcode 27.1 installation as the active developer directory. Either way the
# assertions below verify the toolchain actually in effect, not the mechanism.
effective_dev_dir="${DEVELOPER_DIR:-$(xcode-select -p 2>/dev/null)}"
xcode_version_output=$(xcodebuild -version 2>/dev/null); xcode_status=$?
xcode_line=$(printf '%s\n' "$xcode_version_output" | sed -n '1p')
build_line=$(printf '%s\n' "$xcode_version_output" | sed -n '2p')
device_sdk=$(xcrun --sdk iphoneos --show-sdk-version 2>/dev/null); device_sdk_status=$?
sim_sdk=$(xcrun --sdk iphonesimulator --show-sdk-version 2>/dev/null); sim_sdk_status=$?
swift_path_raw=$(xcrun --find swift 2>/dev/null); swift_find_status=$?
# Canonicalize without GNU readlink -f (absent on macOS): python3 is present
# on both runners and already required by the contract check.
canonical() { python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$1" 2>/dev/null; }
canonical_dev_dir=""
canonical_swift=""
[ -n "$effective_dev_dir" ] && canonical_dev_dir=$(canonical "$effective_dev_dir")
[ -n "$swift_path_raw" ] && canonical_swift=$(canonical "$swift_path_raw")
swift_path="$swift_path_raw"
swift_version=""; swift_version_status=1
if [ -n "$swift_path" ] && [ -x "$swift_path" ]; then
    swift_version_output=$("$swift_path" --version 2>/dev/null); swift_version_status=$?
    swift_version=$(printf '%s\n' "$swift_version_output" | head -n 1)
fi
simctl_output=$(xcrun simctl list runtimes 2>&1)
simctl_status=$?

print_environment() {
    echo "Effective developer directory: ${effective_dev_dir:-unknown}"
    echo "Canonical developer directory: ${canonical_dev_dir:-unresolved}"
    echo "Canonical Swift executable: ${canonical_swift:-unresolved}"
    echo "DEVELOPER_DIR: ${DEVELOPER_DIR:-<unset>}"
    sw_vers 2>/dev/null || echo "WARNING (diagnostic only): sw_vers failed"
    echo "Architecture: $(uname -m)"
    xcodebuild -version 2>/dev/null || echo "xcodebuild -version failed"
    echo "Swift executable: ${swift_path:-not-found}"
    echo "Swift version: ${swift_version:-unknown}"
    echo "iPhoneOS SDK: ${device_sdk:-unknown}"
    echo "iPhoneSimulator SDK: ${sim_sdk:-unknown}"
    if [ "$simctl_status" -ne 0 ]; then
        echo "simctl FAILED (exit $simctl_status):"
        echo "$simctl_output"
    elif echo "$simctl_output" | grep -qi 'ios'; then
        echo "iOS simulator runtimes:"
        echo "$simctl_output" | grep -i 'ios'
    else
        echo "No iOS simulator runtimes installed (diagnostic only; build-for-testing needs the simulator SDK, checked above)"
    fi
    df -h . || echo "WARNING (diagnostic only): df failed"
}

print_environment 2>&1 | tee environment.log
env_codes=("${PIPESTATUS[@]}")
env_log_ok=1
if [ "${env_codes[0]}" -ne 0 ] || [ "${env_codes[1]}" -ne 0 ]; then
    env_log_ok=0
    echo "::error::Environment report failed (report exit ${env_codes[0]}, tee exit ${env_codes[1]}); environment.log may be incomplete"
fi

toolchain_ok=1
[ "$xcode_status" -eq 0 ] || toolchain_ok=0
[ "$device_sdk_status" -eq 0 ] || toolchain_ok=0
[ "$sim_sdk_status" -eq 0 ] || toolchain_ok=0
[ "$swift_find_status" -eq 0 ] || toolchain_ok=0
[ "$swift_version_status" -eq 0 ] || toolchain_ok=0
[ -n "$canonical_dev_dir" ] && [ -d "$canonical_dev_dir" ] || toolchain_ok=0
[ "$xcode_line" = "Xcode 27.1" ] || toolchain_ok=0
[ "$build_line" = "Build version 27A9275" ] || toolchain_ok=0
[ "$device_sdk" = "27.1" ] || toolchain_ok=0
[ "$sim_sdk" = "27.1" ] || toolchain_ok=0
case "$swift_version" in
    "Apple Swift version 6.4"|"Apple Swift version 6.4 "*) ;;
    *) toolchain_ok=0 ;;
esac
if [ -z "$swift_path" ] || [ ! -x "$swift_path" ]; then
    toolchain_ok=0
else
    case "$canonical_swift" in
        "$canonical_dev_dir"/*) ;;
        *) toolchain_ok=0 ;;
    esac
fi

if [ "$toolchain_ok" -eq 1 ] && [ "$env_log_ok" -eq 1 ]; then
    record environment PASS "($xcode_line, $build_line, SDKs $device_sdk/$sim_sdk, $swift_version at $swift_path)"
elif [ "$toolchain_ok" -eq 1 ]; then
    record environment FAIL "(toolchain correct but environment.log could not be written reliably)"
else
    record environment FAIL "(detected '$xcode_line' '$build_line', SDKs '$device_sdk'/'$sim_sdk', Swift '$swift_version' at '${swift_path:-not-found}', dev dir '${effective_dev_dir:-unknown}'; required Xcode 27.1 build 27A9275, SDKs 27.1/27.1, Apple Swift 6.4 from the selected Xcode)"
fi

# --- Stages ------------------------------------------------------------------
# Contract check is pure Python: always runs, exactly once in CI.
run_stage contract contract.log python3 scripts/check_contract.py

if [ "$toolchain_ok" -eq 1 ]; then
    run_stage package-tests package-tests.log \
        env TWITCHY_SKIP_CONTRACT=1 TWITCHY_SWIFT="$swift_path" bash ./scripts/test.sh
    run_stage ios-archive ios-archive.log \
        xcodebuild archive -project Twitchy.xcodeproj -scheme Twitchy-iOS \
            -archivePath build-archive/Twitchy.xcarchive \
            -sdk iphoneos -arch arm64 -configuration Release \
            CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
    if grep -q '^ios-archive PASS' "$SUMMARY"; then
        run_stage ipa-package ipa-package.log bash -c '
            set -euo pipefail
            APP=build-archive/Twitchy.xcarchive/Products/Applications/Twitchy.app
            test -d "$APP"
            BUNDLE_ID=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$APP/Info.plist")
            echo "CFBundleIdentifier: $BUNDLE_ID"
            ARCHS=$(lipo -archs "$APP/Twitchy"); echo "Architectures: $ARCHS"
            [ "$ARCHS" = "arm64" ]
            test ! -e "$APP/embedded.mobileprovision"
            rm -rf Payload Twitchy-unsigned.ipa
            mkdir Payload; cp -R "$APP" Payload/
            zip -qry Twitchy-unsigned.ipa Payload
            unzip -tq Twitchy-unsigned.ipa
            unzip -l Twitchy-unsigned.ipa | grep -q "Payload/Twitchy.app/Info.plist"
            shasum -a 256 Twitchy-unsigned.ipa | tee Twitchy-unsigned.ipa.sha256
            ls -lh Twitchy-unsigned.ipa'
    else
        record ipa-package BLOCKED "(archive failed)"
    fi
else
    record package-tests BLOCKED "(toolchain gate; not compiled with the wrong Swift)"
    record ios-archive BLOCKED "(toolchain gate)"
    record ipa-package BLOCKED "(toolchain gate)"
fi

echo "=== VALIDATION SUMMARY ==="
if ! cat "$SUMMARY"; then
    echo "::error::Could not read $SUMMARY"
    overall=1
fi
if [ "$overall" -eq 0 ]; then
    echo "OVERALL: PASS"
else
    echo "OVERALL: FAIL"
fi
exit "$overall"
