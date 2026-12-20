#!/usr/bin/env bash
# This file must be invoked as one command by android-emulator-runner.
# That action splits a multiline `script:` input into separate `sh -c` calls.
#
# Release bypass: if the emulator dies environmentally (mode-A, `adb: device
# offline` mid-suite), a commit tagged `[skip-ui-tests]` lets the build job
# publish while this suite is skipped; the next normal push runs it again.
set +e

SERIAL="${ANDROID_SERIAL:-emulator-${EMULATOR_PORT:-5554}}"
LOG_DIR="$PWD/ui-logs"
mkdir -p "$LOG_DIR"
: > /tmp/ui-setup.log
: > /tmp/ui-test.log
TEST_EXIT=0
ADB="$(command -v adb 2>/dev/null)"
printf 'cwd=%s serial=%s\n' "$PWD" "$SERIAL" >> /tmp/ui-setup.log

capture_diagnostics() {
  mkdir -p "$LOG_DIR"
  printf '%s\n' "$TEST_EXIT" > "$LOG_DIR/ui-test.exit"
  cp /tmp/ui-setup.log "$LOG_DIR/ui-setup.log" 2>/dev/null || true
  cp /tmp/ui-test.log "$LOG_DIR/ui-test.log" 2>/dev/null || true
  if [ -n "$ADB" ]; then
    timeout 30 "$ADB" devices -l > "$LOG_DIR/adb-devices.txt" 2>&1 || true
    timeout 20 "$ADB" -s "$SERIAL" shell getprop sys.boot_completed > "$LOG_DIR/boot-completed.txt" 2>&1 || true
    timeout 60 "$ADB" -s "$SERIAL" logcat -d -v threadtime -t 4000 > "$LOG_DIR/logcat.txt" 2>&1 || true
  else
    printf 'adb executable not found in PATH\n' > "$LOG_DIR/adb-devices.txt"
  fi
  # علت مرگ احتمالی شبیه‌ساز در سطح میزبان (مثلاً کشتن به خاطر کمبود حافظه)
  (sudo -n dmesg -T 2>/dev/null || dmesg -T 2>/dev/null || true) | tail -n 300 > "$LOG_DIR/dmesg.txt" || true
  df -h / > "$LOG_DIR/df.txt" 2>&1 || true
  free -h > "$LOG_DIR/memory.txt" 2>&1 || true
  ps -eo pid,comm,rss,args | grep -E '[e]mulator|[q]emu' > "$LOG_DIR/emulator-processes.txt" 2>&1 || true
}
trap capture_diagnostics EXIT

if [ -z "$ADB" ]; then
  TEST_EXIT=1
  printf 'adb executable not found in PATH\n' > /tmp/ui-test.log
else
  "$ADB" start-server >> /tmp/ui-setup.log 2>&1

  wait_for_emulator() {
    ATTEMPT=1
    while [ "$ATTEMPT" -le 60 ]; do
      DEVICE_STATE=$(timeout 10 "$ADB" -s "$SERIAL" get-state 2>/dev/null | tr -d '\r')
      BOOT_COMPLETE=$(timeout 10 "$ADB" -s "$SERIAL" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')
      PACKAGE_READY=$(timeout 10 "$ADB" -s "$SERIAL" shell pm path android 2>/dev/null)
      printf 'attempt=%s state=%s boot=%s package-manager=%s\n' \
        "$ATTEMPT" "$DEVICE_STATE" "$BOOT_COMPLETE" \
        "$([ -n "$PACKAGE_READY" ] && echo ready || echo pending)" >> /tmp/ui-setup.log
      if [ "$DEVICE_STATE" = 'device' ] && [ "$BOOT_COMPLETE" = '1' ] && [ -n "$PACKAGE_READY" ]; then
        return 0
      fi
      if timeout 10 "$ADB" devices 2>/dev/null | grep -F "$SERIAL" | grep -q offline; then
        "$ADB" reconnect offline >> /tmp/ui-setup.log 2>&1 || true
      fi
      sleep 2
      ATTEMPT=$((ATTEMPT + 1))
    done
    return 1
  }

  if ! wait_for_emulator; then
    echo 'Emulator did not become ready; restarting the ADB server once.' | tee -a /tmp/ui-setup.log
    "$ADB" kill-server >> /tmp/ui-setup.log 2>&1 || true
    sleep 2
    "$ADB" start-server >> /tmp/ui-setup.log 2>&1 || true
    "$ADB" reconnect offline >> /tmp/ui-setup.log 2>&1 || true
    if ! wait_for_emulator; then
      TEST_EXIT=1
      printf 'Emulator %s remained unavailable after bounded ADB recovery.\n' "$SERIAL" > /tmp/ui-test.log
    fi
  fi

  if [ "$TEST_EXIT" -eq 0 ]; then
    flutter devices > /tmp/ui-devices.log 2>&1
    DEVICE_EXIT=$?
    cat /tmp/ui-devices.log >> /tmp/ui-setup.log
    if [ "$DEVICE_EXIT" -ne 0 ] || ! grep -Fq "$SERIAL" /tmp/ui-devices.log; then
      TEST_EXIT=1
      printf 'Flutter did not detect the ready Android emulator %s.\n' "$SERIAL" > /tmp/ui-test.log
    fi
  fi

  if [ "$TEST_EXIT" -eq 0 ]; then
    if [ "$CHART_ONLY_TESTS" = 'true' ]; then
      echo 'Running isolated synthetic-data tree-chart emulator tests.' | tee /tmp/ui-test.log
      flutter test --verbose --no-pub --concurrency=1 --reporter expanded integration_test/tree_chart_test.dart \
        -d "$SERIAL" --timeout 600s >> /tmp/ui-test.log 2>&1
      TEST_EXIT=$?
    else
      flutter test --verbose --no-pub --concurrency=1 --reporter expanded integration_test \
        -d "$SERIAL" --timeout 600s >> /tmp/ui-test.log 2>&1
      TEST_EXIT=$?
    fi
  fi
fi

echo '== Flutter setup and emulator readiness =='
cat /tmp/ui-setup.log
echo "== Integration-test output (exit=$TEST_EXIT) =="
cat /tmp/ui-test.log
echo "### Android emulator integration tests (exit=$TEST_EXIT)" >> "$GITHUB_STEP_SUMMARY"
echo '```text' >> "$GITHUB_STEP_SUMMARY"
tail -n 200 /tmp/ui-test.log >> "$GITHUB_STEP_SUMMARY"
echo '```' >> "$GITHUB_STEP_SUMMARY"
exit "$TEST_EXIT"
