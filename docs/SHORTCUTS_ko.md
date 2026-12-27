# 기존 알림 단축어 연동

기존 '알림 기록 저장' 단축어를 복제하고 원본을 백업합니다. 기존 iCloud 저장, Telegram/서버 POST, Pending 처리 등을 유지합니다. Telegram 봇이 보내는 알림을 다시 트리거로 설정하지 않습니다.

## 1. 알림 입력 확인

iOS 27의 알림 자동화가 해당 카드 앱에서 실행되는지 테스트합니다. 알림 본문/제목 및 발생 시간을 단축어에서 변수로 받을 수 있는지는 앱과 기기 상태에 따라 다릅니다. 자동 실행, 잠금 중 실행 허용 여부를 확인합니다. 예전에 구현한 단축어가 이미 알림 JSON을 저장한다면 새로 만들 필요 없이 그 사전을 재사용합니다.

```json
{
  "event_id": "b65eae7a-7cd7-49b3-ac0b-ae7ae26705ed",
  "device_id": "iphone-main",
  "occurred_at": "2026-12-27T17:10:00+09:00",
  "app": "롯데카드",
  "sender": "",
  "title": "카드 결제 승인",
  "subtitle": "",
  "body": "12,500원\n가맹점: 스타벅스\n누적 486,300원"
}
```

예시는 테스트용입니다. 실제 알림의 앱 이름/금액/가맹점 형태가 다르면 CARD_ALIASES와 파서를 조정하거나 웹 검토함에서 수정하세요. event_id와 원래 occurred_at은 재전송할 때 절대 새로 만들지 않습니다.

## 2. 기존 백업 이후 가계부 API 추가

1. 기존 원본 로컬 저장, iCloud 저장 및 기존 서버 전송을 유지합니다. 기존 JSON 변수를 준비합니다.
2. 카드 앱의 이름으로 필터링합니다. 카드 앱이 아니면 가계부만 건너뜁니다. 기존 백업은 그대로 실행합니다.
3. **URL 콘텐츠 가져오기** 액션을 추가합니다. URL: `https://<Tailscale Serve 주소>/v1/events`. POST, 헤더 Authorization: Bearer <INGEST_TOKEN>, Content-Type: application/json, 본문은 원본 JSON 파일 또는 JSON 사전입니다.
4. 응답 사전을 받아 `status` 값이 stored/duplicate이고 event_id가 동일한지 확인합니다. 기존 Pending 로직은 기존 서버의 전송 성공 여부 기준을 그대로 사용합니다. 가계부 누락분은 별도 Finance Pending 파일 또는 이전 백업 아카이브 재처리로 보완합니다.
5. `show_activity`가 참이고 `entry_status`가 booked일 때만 다음 단계를 수행합니다. 검토 대상은 웹/앱에서 처리합니다.
6. 설치 후 단축어 액션 목록에서 Wane Finance → **결제 실시간 현황 표시**를 추가합니다. 다음 값을 변수로 연결합니다.

| 액션 매개변수 | 응답 사전 키 |
|---|---|
| 결제 금액 | transaction → amount |
| 이번 달 누적 지출 | summary → total |
| 월간 예산 | summary → budget |
| 가맹점 | transaction → merchant |
| 카드사 | transaction → card |
| 취소·환불 여부 | transaction → kind가 refund인지 조건문 |
| 표시 시간(초) | 300 |

숫자는 단축어에서 숫자 유형으로 전달합니다. 사전 값 가져오기를 각각 사용하세요. kind가 approval이면 거짓, refund이면 참. 테스트할 때 앱 설정의 "테스트 표시" 버튼을 먼저 눌러 봅니다. 앱 만료 등의 이유로 실시간 현황 액션이 실패하더라도 API DB에는 기록이 먼저 들어갑니다.

## 3. 실시간 현황 종료

앱은 staleDate를 5분 후로 설정하고 실제 종료 요청도 시도합니다. 배경 실행 중 iOS가 프로세스를 중지하면 정확히 5분 후 제거되지 않을 수 있습니다. 새 결제가 5분 안에 들어오면 기존 Live Activity를 업데이트하고 만료 시각을 갱신합니다. 수동 종료용 단축어에 Wane Finance → **결제 실시간 현황 종료** 액션을 넣어 필요할 때 실행하세요. 300초 대기 단축어를 여러 번 겹쳐 실행하지 않습니다.

## 4. 기존 알림 기록 누락분 재처리

이전 알림 서버의 아카이브 파일이 실제로 존재하는 경우에만 사용하세요. 예전 프로젝트의 기본 경로는 /opt/iphone-alert-backup/data/archive/YYYY/MM/DD/UUID.json 입니다. 서버 내부에서 실행하며 원본 파일을 수정하지 않습니다. 원본 백업에 없는 알림은 복구할 수 없습니다.

```bash
cd WaneFinance
# 쉘에 INGEST_TOKEN 값을 안전하게 설정한 후:
python3 scripts/import-alerts.py /opt/iphone-alert-backup/data/archive \
  --since 2026-12-01 --state ./import-state.db \
  --url http://127.0.0.1:8788 \
  --apps '롯데카드,신한카드,기업은행,하나카드,디지로카,KB Pay'
```

서버가 다르면 URL은 내부 HTTPS 주소로 사용합니다. import-state.db에는 성공한 UUID 목록이 저장됩니다. 상태 파일과 .env를 공개하지 마세요. 이 스크립트를 5분 간격 systemd timer 또는 cron으로 실행할 수 있습니다. 기존 단축어의 Live Activity 처리가 먼저 수행될 수 있도록 최근 5분 이내의 파일은 건너뜁니다. 금융 앱의 실제 이름과 원본 아카이브 경로를 먼저 확인하세요. 최초부터 모든 알림을 새 서비스로 전송하지 않습니다.

## 5. 기기 검증

- 화면이 잠겨 있을 때 카드 앱 알림이 입력으로 들어오는지(본문과 시간 포함).
- LTE에서 Tailscale 연결 후 API가 200 응답하는지.
- 앱을 강제 종료한 상태에서도 LiveActivityIntent를 실행할 수 있는지.
- 동일 UUID 재전송 시 누적 금액이 변하지 않는지.
- 취소 알림이 마이너스 기록으로 들어가는지.
- 처음과 다음 결제에서 Live Activity를 재사용하는지, 5분 후 실제 제거 여부.
- VPN 전환 중 원래 알림 백업이 유지되는지.
