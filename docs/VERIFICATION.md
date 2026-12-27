# v0.1.0 verification

- PASS: FastAPI TestClient eight tests: authorization, UUID idempotency/conflict, card/refund aggregation, sensitive alerts ignored, foreign/multi-amount review, correction/exclusion/budget/CSV, manual transaction and KST month boundary, request validation and static assets, KRW formats.
- PASS: HTTP API smoke test using Uvicorn and three synthetic card notifications.
- PASS: Existing JSON archive replay over real Uvicorn HTTP server, identical re-run does not duplicate spending.
- PASS: JavaScript syntax via node --check; YAML parses and both plist files load; shell script bash -n.
- NOT VERIFIED: browser rendering and interaction (browser binary not installed on this execution host), actual Docker runtime (daemon unavailable), Apple SDK compilation and device installation (Linux host), Live Activity appearance/background start/timing, SideStore signing and refresh on iOS 27, GitHub Actions runs, existing production server and actual card notification formats.
- No real card notification, token, Apple ID, server account, or production transaction was used.
