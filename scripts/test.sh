#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
port="${TWITCHY_TEST_PORT:-18181}"
swift_bin="${TWITCHY_SWIFT:-swift}"
mock_failed=0
python3 MockServer/server.py --port "$port" &
mock_pid=$!
cleanup_mock() {
    local original_status=$?
    kill "$mock_pid" 2>/dev/null || true
    wait "$mock_pid" 2>/dev/null || true
    exit "$original_status"
}
trap cleanup_mock EXIT
healthy=false
for attempt in {1..30}; do
    if curl --fail --silent --output /dev/null "http://localhost:$port/v1/health"; then healthy=true; break; fi
    if ! kill -0 "$mock_pid" 2>/dev/null; then
        echo "::error::Mock server process exited during startup"
        mock_failed=1
        break
    fi
    sleep 0.2
done
if [ "$healthy" != true ] && [ "$mock_failed" -eq 0 ]; then
    echo "::error::Mock server did not become healthy on port $port"
    mock_failed=1
fi
set +e
if [ "$mock_failed" -eq 0 ]; then
    TWITCHY_MOCK_URL="http://localhost:$port" "$swift_bin" test --package-path Packages/TwitchyKit
else
    echo "Mock server unavailable: mock-dependent tests will be reported skipped/disabled; running unrelated tests"
    "$swift_bin" test --package-path Packages/TwitchyKit
fi
test_status=$?
contract_status=0
if [ "${TWITCHY_SKIP_CONTRACT:-}" != "1" ]; then
    python3 scripts/check_contract.py
    contract_status=$?
fi
if [ "$mock_failed" -ne 0 ]; then
    echo "::error::Mock server failure: package-test stage failed even if executed tests passed"
fi
[ "$mock_failed" -eq 0 ] && [ "$test_status" -eq 0 ] && [ "$contract_status" -eq 0 ]
