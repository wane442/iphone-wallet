# v0.1.0 verification

- PASS: FastAPI TestClient eight tests: authorization, UUID idempotency/conflict, card/refund aggregation, sensitive alerts ignored, foreign/multi-amount review, correction/exclusion/budget/CSV, manual transaction and KST month boundary, request validation and static assets, KRW formats.
- PASS: HTTP API smoke test using Uvicorn and three synthetic card notifications.
- PASS: Existing JSON archive replay over real Uvicorn HTTP server, identical re-run does not duplicate spending.
- PASS: JavaScript syntax via node --check; YAML parses and both plist files load; shell script bash -n.
- PASS: GitHub Actions [server job](https://github.com/wane442/finance/actions/runs/52088246470), all eight Python tests, Docker Compose configuration, image build, running container health endpoint returned {"status":"ok"}.
- PASS: GitHub Actions [iOS job](https://github.com/wane442/finance/actions/runs/52088394552), Xcode 16.4 iPhoneOS 18.5 SDK Release build, embedded FinanceWidget.appex, nonempty Metadata.appintents directory, IPA ZIP integrity, and artifact upload (unsigned).
- NOTE: Xcode AppIntents SSU training emitted "Unable to parse extract.actionsdata" and "Could not archive SSU artifacts"; build succeeded and metadata was generated. Siri phrase training and real-device Shortcuts discovery/execution are not verified.
- NOT VERIFIED: browser rendering and interaction; actual iPhone installation; Live Activity appearance/background start/timing; SideStore signing and refresh on iOS 27; existing production server and actual card notification formats.
- No real card notification, token, Apple ID, server account, or production transaction was used.
