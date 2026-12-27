# Wane Finance v0.1.0

개인 아이폰용 자동 카드 가계부. App Store에 등록하지 않으며, 기존 알림 백업 단축어와 연동합니다. iPhone 16 Pro의 다이내믹 아일랜드 및 잠금 화면에서 최근 결제와 누적 지출을 표시합니다.

**현재 상태 (2026-12-27):** GitHub Actions의 [서버 테스트 및 Docker 구동 검증](https://github.com/wane442/finance/actions/runs/52088246470)와 [iOS 앱·Widget Extension 빌드](https://github.com/wane442/finance/actions/runs/52088394552)를 통과했습니다. Actions 아티팩트 WaneFinance-ipa에는 서명되지 않은 IPA와 SHA-256 체크섬이 들어 있습니다. SideStore에서 개인 서명 후 설치해야 합니다. Xcode의 Siri 학습 데이터 생성 과정에 비치명적 오류가 있었으므로 단축어 동작, 잠금 상태 Live Activity 및 무료 서명 갱신은 실기기에서 검증해야 합니다.

## 1. 구조

- 기존 단축어: 알림에서 원본 UUID, 발생 시각, 앱 이름, 제목, 부제목, 본문을 가져옵니다.
- 기존 iCloud/서버/Telegram 백업은 변경하지 않습니다.
- Wane Finance API: 동일 JSON을 추가 수신하고 SQLite에 기록합니다.
- iOS App Intent: API 응답에서 이번 결제와 월간 총액을 받아 Live Activity를 시작/갱신합니다.
- 앱과 웹: 월별 순지출, 카드별·카테고리별·일별 지출, 예산, 거래 수정/제외, 외화/모호한 알림 검토.
- 기존 백업 서버의 JSON 아카이브에서 누락분을 재처리할 수 있습니다. 원래 UUID를 사용하므로 같은 UUID는 중복 합산하지 않습니다.
- Tailscale Serve 또는 WireGuard 내부 HTTPS를 통해 아이폰이 서버에 접속합니다. API는 기본적으로 루프백 포트 8788만 노출합니다.
- GitHub Actions macOS에서 서명되지 않은 IPA를 빌드한 뒤 SideStore에서 개인 계정으로 서명합니다.

## 2. 서버 설치 (Proxmox Docker VM 또는 LXC)

Docker Engine/Compose v2와 Python 3가 설치된 Debian/Ubuntu를 전제로 합니다. Proxmox 호스트 자체에는 설치하지 않는 편을 권장합니다. 2 vCPU·2GB RAM·20GB 디스크면 개인용 서버의 시작 사양으로 충분합니다. 기본 데이터베이스는 단일 사용자에게 적합한 SQLite이며 별도 PostgreSQL은 필요하지 않습니다.

```bash
cd WaneFinance
bash scripts/setup.sh
docker compose ps
curl -fsS http://127.0.0.1:8788/healthz
```

`.env`에 서로 다른 랜덤 키 두 개를 생성합니다. 기존 파일이 있으면 유지합니다.
- ADMIN_TOKEN: 앱 설정 및 웹 로그인, 조회·수정 권한
- INGEST_TOKEN: 단축어 및 백업 재처리. 수집 결과와 해당 월의 요약을 볼 수 있으므로 비밀로 관리합니다.
- DEFAULT_BUDGET: 기본 월 예산 1,200,000원 (변경 가능)
- CARD_ALIASES: 앱 이름이 내장 별칭과 다른 경우 지정. 예: `{"디지로카 앱":"롯데카드"}`

API 키는 .env 또는 아이폰 Keychain에만 저장하고 GitHub에 올리거나 단축어 공유 링크에 담지 마세요. 실제 알림 원문을 요청 로그에 남기지 마세요. 웹은 인증키를 현재 탭의 sessionStorage에 저장합니다. 신뢰할 수 있는 개인 브라우저에서만 사용하세요.

### Tailscale (권장)

Docker 호스트에 Tailscale가 이미 설치/인증되어 있고 기존 Serve 설정과 포트가 충돌하지 않는지 먼저 확인합니다.

```bash
tailscale serve status
sudo tailscale serve --bg 8788
tailscale serve status
```

표시된 `https://<호스트>.<tailnet>.ts.net` 주소를 앱과 단축어에서 사용합니다. HTTPS 인증서 사용 설정 동의가 필요할 수 있습니다. 해당 기기에 대한 tailnet ACL/grant를 본인 계정으로 제한하세요. Funnel로 공개하지 않습니다. WireGuard만 사용하는 경우 기존 OpenResty 내부 HTTPS 프록시를 활용하며 아이폰에서 인증서가 신뢰되는 도메인을 사용합니다. 평문 HTTP는 서버 로컬 진단용일 뿐, 아이폰에서 입력할 수 없습니다.

업데이트 시 기존 서버에서 소스 파일을 교체한 뒤 `docker compose up -d --build`. `docker compose down -v`는 실제 DB 볼륨을 삭제하므로 사용하지 않습니다. 백업: `bash scripts/backup-db.sh /안전한/백업폴더`. 이 파일에는 결제정보가 있어 접근을 제한해야 합니다. PBS/NAS에도 백업할 수 있습니다.

## 3. 단축어 연동

[docs/SHORTCUTS_ko.md](docs/SHORTCUTS_ko.md)를 따라 기존 알림 단축어 복사본을 수정하세요. 원래 자동화와 Telegram은 유지합니다. 기존 알림 백업 문서의 `event_id`, `device_id`, `occurred_at`, `app`, `sender`, `title`, `subtitle`, `body` 형식과 호환됩니다. 기존 단축어 실물 파일은 제공받지 못했으므로 자동으로 변경한 것이 아닙니다.

[docs/INSTALL_IOS_ko.md](docs/INSTALL_IOS_ko.md)는 최초 설치, SideStore 갱신, GitHub Actions, IPA 배포 및 기기 시험 절차입니다.

## 4. 회계 규칙 및 주의 사항

- 대한민국 시간의 알림 발생 시각으로 월을 나누며 승인 금액 전체를 해당 월 지출로 계산합니다. 취소/환불은 수신된 취소 날짜의 월 순지출에서 차감합니다. 카드 명세서 청구월·할부 월별 청구액·혜택 실적과는 다릅니다.
- 원화 금액 후보가 정확히 하나인 조건에서만 자동 기록합니다. 누적/잔액/한도/적립 등이 있는 줄은 제외하며 모호한 형식, 외화는 검토함에 보냅니다. 가맹점은 명시된 '가맹점: ...', '이용처: ...' 등으로 추출하고 확인할 수 없으면 미분류로 표기합니다.
- 기본 별칭: 롯데, 신한, IBK기업은행, 하나, KB, 현대, 삼성, 우리, NH. 실제 카드 앱의 알림 예문으로 보정할 필요가 있습니다. 가맹점과 자동 분류는 언제든 수정할 수 있습니다. 카드사별 합산이며 동일 카드사 내 여러 실물 카드의 구분은 아직 지원하지 않습니다.
- 동일 UUID 중복 및 내용 충돌을 감지합니다. 서로 다른 UUID로 동일 결제를 두 번 받은 경우는 자동으로 제거하지 않습니다(동일 금액 연속 정상결제와 구별할 수 없기 때문). 수동 제외 기능 이용.
- 승인 취소·환불을 지출에서 차감하지만 원승인번호와의 자동 연결, 외화/할부/부분취소 정산은 추후 확장 대상입니다.
- OTP/인증 문구 및 비결제 알림은 되도록 집계하지 않으며 원문을 저장하지 않습니다. 필터가 완벽하지 않으므로 카드 결제 알림만 Finance로 전달하는 것을 권장합니다. 미분류 검토함에는 원문이 남으므로 서버 접근 및 백업을 제한하세요.
- 가계부 앱이 만료되면 단축어의 API 기록 및 웹은 계속 쓸 수 있으며 Live Activity만 제한됩니다. VPN 연결이 끊겨 전송 자체가 실패하면 기존 로컬 Pending 및 아카이브 재처리로 보완해야 합니다.
- 서버가 최신 원본이고 앱은 최근 읽은 월별 요약/거래를 로컬에 보존합니다. 오프라인에서는 읽기만 가능하며 원문 검토·편집은 온라인에서만 사용합니다. 앱 재설치 후 서버에 다시 연결합니다.
- Live Activity 목표 지속 시간은 300초입니다. iOS가 앱의 백그라운드 실행을 중지하면 타이머 종료 요청이 실행되지 않을 수 있습니다. staleDate 이후 만료 상태 표시, 다음 실행 시 자동 정리, 수동 종료를 적용했습니다. 정확한 제거가 필수라면 APNs 기반 별도 유료 개발자 계정 경로를 개발해야 하며 전달 지연은 여전히 존재합니다.

## 5. 파일 구성

```
server/                 FastAPI, SQLite, 웹 UI, Dockerfile 및 테스트
ios/App/                SwiftUI 앱, API, Keychain, App Intents
ios/Widget/             WidgetKit ActivityConfiguration, Dynamic Island
ios/Shared/             ActivityAttributes
ios/project.yml         XcodeGen 프로젝트 설정
.github/workflows/      서버 검증 및 unsigned IPA 빌드
scripts/                서버 설치, IPA 빌드/수신, 백업 재처리, DB 백업
docs/                   단축어/설치/검증 안내
```

검증: `python -m unittest discover -s server/tests -v`. 개발환경에서는 먼저 `pip install -r server/requirements.txt httpx`가 필요합니다. GitHub 호스팅 러너에서 Docker 빌드·구동 및 Xcode 빌드를 확인했습니다. 사용자 Proxmox 서버나 iPhone에는 아직 배포하지 않았습니다.
