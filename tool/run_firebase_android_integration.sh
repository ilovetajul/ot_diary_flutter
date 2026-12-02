#!/usr/bin/env bash
set -euo pipefail

for port in 9099 9000; do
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

flutter test integration_test/database_service_emulator_test.dart -d emulator-5554 --reporter expanded
