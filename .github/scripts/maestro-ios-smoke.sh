#!/usr/bin/env bash
# CI의 테스트 전용 시뮬레이터 앱을 로컬 Auth·Firestore와 검증한다.
set -euo pipefail
cd "$(dirname "$0")/../.."
: "${IOS_SIMULATOR_UDID:?테스트할 시뮬레이터 UDID가 필요합니다.}"
output=build/maestro/ios
mkdir -p "$output"

if [[ "${1:-}" == --flows ]]; then
  collect_before_emulator_shutdown() {
    result=$?
    trap - EXIT
    python3 .github/scripts/collect_ios_diagnostics.py --udid "$IOS_SIMULATOR_UDID" \
      --app-id com.ahn.SharedLedger --process Runner --output "$output/diagnostics" \
      --started "$output/diagnostics-started" || true
    exit "$result"
  }
  trap collect_before_emulator_shutdown EXIT
  # CLI를 두 번 띄우면 워밍업 드라이버 종료와 새 XCTest 세션이 겹칠 수 있다.
  status=0
  bash scripts/maestro-smoke.sh --run ios "$IOS_SIMULATOR_UDID" || status=$?
  if (( status == 0 )); then
    exit 0
  fi
  # 에뮬레이터가 다시 연결된 요청을 가끔 깨뜨려 Flow 하나가 실패한다(docs/maestro.md의 '실패한 Flow 다시 돌리기').
  # 실패가 하나일 때만 그 Flow를 한 번 더 돌리고, 첫 결과는 그대로 둔다.
  rerun=()
  while IFS= read -r flow; do
    rerun+=("$flow")
  done < <(python3 .github/scripts/maestro_failed_flows.py "$output/results.xml" .maestro/flows || true)
  if (( ${#rerun[@]} == 0 )); then
    exit "$status"
  fi
  echo "::warning::iOS Maestro Flow가 실패해 한 번 더 실행합니다: ${rerun[*]}"
  # 앞 CLI의 XCTest 드라이버가 내려갈 시간을 둔다. 스크립트 테스트만 줄인다.
  sleep "${MAESTRO_RERUN_PAUSE_SECONDS:-15}"
  MAESTRO_RESULT_DIR="$output/rerun" bash scripts/maestro-smoke.sh --run ios "$IOS_SIMULATOR_UDID" "${rerun[@]}"
  exit
fi

rm -f "$output/diagnostics/summary.json"
touch "$output/diagnostics-started"
xcrun simctl spawn "$IOS_SIMULATOR_UDID" log stream --style compact \
  --predicate 'process == "Runner"' > "$output/app.log" 2>&1 &
log_pid=$!
cleanup() {
  result=$?
  trap - EXIT
  kill "$log_pid" 2>/dev/null || true
  if [[ ! -f "$output/diagnostics/summary.json" ]]; then
    python3 .github/scripts/collect_ios_diagnostics.py --udid "$IOS_SIMULATOR_UDID" \
      --app-id com.ahn.SharedLedger --process Runner --output "$output/diagnostics" \
      --started "$output/diagnostics-started" || true
  fi
  exit "$result"
}
trap cleanup EXIT
xcrun simctl install "$IOS_SIMULATOR_UDID" build/ios/iphonesimulator/Runner.app
firebase emulators:exec --config firebase.maestro.json \
  --project demo-shared-ledger --only auth,firestore \
  'bash .github/scripts/maestro-ios-smoke.sh --flows'
