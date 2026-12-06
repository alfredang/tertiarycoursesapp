#!/bin/bash
# App Store screenshots (6.9", 1320x2868) of the real app, signed in as the
# App Review sample account. Needs a DEBUG simulator build in build/sim and
# APP_REVIEW_EMAIL / APP_REVIEW_PASSWORD in .env.   scripts/screenshots.sh <out-dir> <sim-udid>
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=${1:?out dir}; U=${2:?simulator udid}
mkdir -p "$OUT"
BUNDLE=$(sed -n 's/.*PRODUCT_BUNDLE_IDENTIFIER: //p' project.yml | head -1)
APP=$(ls -d build/sim/Build/Products/Debug-iphonesimulator/*.app | head -1)
PW=$(grep '^APP_REVIEW_PASSWORD=' "${ENV_FILE:-.env}" | cut -d= -f2)
# Fresh boot: an app left open (e.g. another TC LMS country) shows a "< App" back-link.
xcrun simctl shutdown "$U" 2>/dev/null || true
xcrun simctl boot "$U"
xcrun simctl bootstatus "$U" -b >/dev/null
xcrun simctl ui "$U" appearance light
xcrun simctl status_bar "$U" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl install "$U" "$APP"
shot() {  # name, then KEY=VALUE env pairs
  local name=$1; shift
  xcrun simctl terminate "$U" "$BUNDLE" 2>/dev/null || true
  env "$@" xcrun simctl launch "$U" "$BUNDLE" >/dev/null
  sleep "${WAIT:-10}"
  xcrun simctl io "$U" screenshot "$OUT/$name.png" >/dev/null 2>&1
  echo "$name"
}
EMAIL=$(grep '^APP_REVIEW_EMAIL=' "${ENV_FILE:-.env}" | cut -d= -f2)
SIGN="SIMCTL_CHILD_UITEST_SIGNIN=$EMAIL|$PW"
# Warm-up launch: the first sign-in loads the course list and would show a spinner.
WAIT=30 shot 00-warmup "$SIGN" SIMCTL_CHILD_VIEW_AS=learner SIMCTL_CHILD_START_TAB=6 >/dev/null
rm -f "$OUT/00-warmup.png"
# Learner view first (the tab bar: My Classes, Calendar, Certificates, Browse, Support),
# then the trainer screens. VIEW_AS is needed on every launch: the sign-in resets the view.
L="SIMCTL_CHILD_VIEW_AS=learner"; T="SIMCTL_CHILD_VIEW_AS=trainer"
shot 01-classes "$SIGN" $L SIMCTL_CHILD_START_TAB=0
shot 02-browse "$SIGN" $L SIMCTL_CHILD_START_TAB=6
shot 03-class-detail "$SIGN" $L SIMCTL_CHILD_OPEN_RUN_ID=900001
shot 04-feedback "$SIGN" $L SIMCTL_CHILD_OPEN_RUN_ID=900001 SIMCTL_CHILD_OPEN_SURVEY=1
shot 05-calendar "$SIGN" $L SIMCTL_CHILD_START_TAB=1
shot 06-certificates "$SIGN" $L SIMCTL_CHILD_START_TAB=2
shot 07-profile "$SIGN" $L SIMCTL_CHILD_START_TAB=0 SIMCTL_CHILD_OPEN_PROFILE=1
shot 08-trainer-class "$SIGN" $T SIMCTL_CHILD_OPEN_RUN_ID=900005
shot 09-sign "$SIGN" $T SIMCTL_CHILD_OPEN_RUN_ID=900005 SIMCTL_CHILD_OPEN_SIGN=1
# Signed out: clear the saved session first.
xcrun simctl terminate "$U" "$BUNDLE" 2>/dev/null || true
xcrun simctl keychain "$U" reset
shot 10-sign-in SIMCTL_CHILD_START_TAB=0
