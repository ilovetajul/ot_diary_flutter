#!/usr/bin/env bash
set -euo pipefail

DIAGNOSTICS_DIR="$RUNNER_TEMP/ot-diary-integration-diagnostics"
mkdir -p "$DIAGNOSTICS_DIR"

for port in 9099 9000 9199; do
  echo "Checking Firebase emulator port $port..."
  for attempt in $(seq 1 30); do
    if timeout 1 bash -c "</dev/tcp/127.0.0.1/$port" 2>/dev/null; then
      break
    fi
    sleep 1
  done
  timeout 1 bash -c "</dev/tcp/127.0.0.1/$port" 2>/dev/null || {
    echo "Firebase emulator port $port is not reachable"
    exit 1
  }
done

# Capture only logs useful for diagnosing app startup / VM-service failures.
# Clear stale emulator messages so the report belongs to this test attempt.
adb logcat -c || true

set +e
flutter drive --no-pub --driver=test_driver/integration_test.dart \
  --target=integration_test/database_service_emulator_test.dart \
  --use-application-binary=build/app/outputs/flutter-apk/app-debug.apk \
  -d emulator-5554 --verbose 2>&1 \
  | tee "$DIAGNOSTICS_DIR/flutter-test.log"
test_status=$?
set -e

if [[ "$test_status" -ne 0 ]]; then
  echo "Android integration test failed (exit $test_status); collecting diagnostics."
  adb devices -l > "$DIAGNOSTICS_DIR/adb-devices.txt" 2>&1 || true
  adb shell getprop > "$DIAGNOSTICS_DIR/android-properties.txt" 2>&1 || true
  adb shell pidof com.otdiary.app > "$DIAGNOSTICS_DIR/app-pid.txt" 2>&1 || true
  adb shell dumpsys activity activities \
    > "$DIAGNOSTICS_DIR/activity.txt" 2>&1 || true
  adb shell dumpsys meminfo \
    > "$DIAGNOSTICS_DIR/memory.txt" 2>&1 || true
  adb logcat -d -v threadtime \
    | grep -Ei \
      'FATAL EXCEPTION|AndroidRuntime|E/flutter|I/flutter|Dart VM|VM Service|Could not start Dart VM|SocketException|Permission denied|com\.otdiary\.app|lowmemorykiller|Killing|ANR|crash|MissingPlugin|FirebaseAuth|FirebaseDatabase' \
    | tail -n 700 \
    > "$DIAGNOSTICS_DIR/relevant-logcat.txt" || true
  echo "----- app PID -----"
  cat "$DIAGNOSTICS_DIR/app-pid.txt" || true
  echo "----- relevant Android logcat -----"
  cat "$DIAGNOSTICS_DIR/relevant-logcat.txt" || true
  echo "----- Flutter test tail -----"
  tail -n 160 "$DIAGNOSTICS_DIR/flutter-test.log" || true
fi

printf 'integration_exit_code=%s\n' "$test_status" \
  > "$DIAGNOSTICS_DIR/result.txt"
exit "$test_status"
