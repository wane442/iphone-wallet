# 최초 USB 한 번 이후 온라인 배포·갱신

## 전제

- iPhone 16 Pro, 사용자 소유의 비공개 앱, App Store 미등록.
- Xcode 빌드는 macOS 호스트 또는 GitHub Actions macOS 러너에서 수행합니다. Proxmox Linux는 IPA 파일 저장 및 API 운영만 담당합니다.
- 가입형 개발자 계정을 기본 전제로 삼지 않고 SideStore로 IPA를 서명합니다. 최신 공식 지침 기준 SideStore는 갱신 시 **인터넷이 되는 Wi-Fi와 LocalDevVPN이 필요**합니다. LTE/5G만으로 서명 갱신 가능한 것으로 간주하지 않습니다. 집과 같은 Wi-Fi일 필요는 없지만 외부 Wi-Fi(또는 다른 기기 핫스팟의 Wi-Fi)에서 실제 시험해야 합니다.
- SideStore의 LocalDevVPN과 Tailscale/WireGuard는 동시 활성화가 안 될 수 있으므로 전환합니다. Tailscale은 API/IPA 파일 수신용이고 LocalDevVPN은 SideStore용입니다.
- 무료 계정은 보통 7일마다 갱신 및 앱 수/ID 제한이 있으며 Widget Extension이 포함된 앱의 서명 가능 여부는 반드시 실기기 검증해야 합니다. SideStore 자체 서명이나 페어링이 끊기고 복구가 불가능하면 USB 재연결이 필요할 수 있습니다. 무료 계정은 정확한 5분 종료를 위한 APNs 원격 종료를 지원하는 설계가 아닙니다.

## A. 최초 빌드 (PC 연결 전)

1. 비공개 저장소 [wane442/finance](https://github.com/wane442/finance)에 소스를 등록했습니다. [최신 확인된 iOS 빌드](https://github.com/wane442/finance/actions/runs/52088394552)의 Artifacts → WaneFinance-ipa에서 ZIP을 내려받을 수 있습니다. .env, 실제 데이터, IPA, 개인 인증자료는 .gitignore를 따릅니다.
2. Actions → "Server tests" 실행 결과를 확인하고 "iOS IPA" → Run workflow를 실행합니다. macOS-15 러너가 XcodeGen으로 프로젝트를 생성한 뒤 Xcode에서 iPhone용 앱 및 Widget Extension을 컴파일합니다. 경고/오류가 있으면 수정 후 재실행합니다.
3. 성공한 작업의 artifact WaneFinance-ipa ZIP을 내려받아 압축을 풉니다. WaneFinance.ipa는 **서명되지 않은** IPA입니다. App Store 제출이나 Safari 직접 설치용이 아닙니다.
4. Mac에서 직접 빌드하는 경우 `brew install xcodegen` → `bash scripts/build-ipa.sh`. 결과는 dist/에 생성됩니다.
5. 새 소스 버전은 ios/project.yml의 MARKETING_VERSION을 올립니다. CI에서는 GitHub run number를 빌드 번호로 사용합니다. 동일한 앱 번들 ID를 유지합니다.

## B. 최초 USB 연결 (Windows/macOS/Linux 및 최신 SideStore 지원 OS)

SideStore 설치 방법과 iOS 버전별 이슈가 변할 수 있으므로 공식 가이드의 현행 iloader 절차를 따릅니다.
- https://docs.sidestore.io/docs/installation/prerequisites
- https://docs.sidestore.io/docs/installation/install
- https://docs.sidestore.io/docs/troubleshooting/error-codes

1. LocalDevVPN을 App Store에서 설치합니다. PC에 SideStore 공식 설치 도구(현재 가이드는 iloader)를 설치하고 아이폰을 USB 연결한 뒤 신뢰 및 페어링을 진행합니다. 같은 Apple Account로 설치 및 SideStore 로그인합니다.
2. 필요하면 설정 → 일반 → VPN 및 기기 관리에서 개발자 앱을 신뢰하고 개인정보 보호 및 보안 → 개발자 모드를 활성화합니다. 재부팅할 수 있습니다.
3. LocalDevVPN 연결 및 Wi-Fi 인터넷 상태에서 SideStore의 My Apps에서 SideStore 자체 갱신을 수행합니다.
4. WaneFinance.ipa를 아이폰 파일 앱에 저장합니다. SideStore My Apps의 IPA 추가/가져오기 기능으로 불러옵니다. 앱 확장 기능 제거 옵션이 보이면 **FinanceWidget 확장을 반드시 유지**합니다. 위젯 확장을 제거하면 Live Activity는 표시되지 않습니다.
5. 설치된 앱 실행 → 설정에서 Tailscale Serve 서버 URL 및 ADMIN_TOKEN을 입력합니다. 앱 화면과 테스트 Live Activity를 확인합니다.
6. 기존 단축어에 SHORTCUTS_ko.md에 포함된 새 App Intent를 추가합니다. 단축어 앱 액션 검색에서 Wane Finance가 검색되는지 확인해야 합니다.

## C. USB 연결을 끝내기 전 필수 통과 조건

- Wi-Fi + LocalDevVPN으로 SideStore와 Finance 두 앱에 대한 수동 갱신 성공.
- USB 케이블을 분리한 상태로 위 갱신을 다시 실행.
- 단축어 앱에서 '결제 실시간 현황 표시' 액션을 찾아, 잠금 상태에서 자동화 실행 가능 여부 시험.
- iPhone 재부팅 후 동일 과정 성공.
- 다른 Wi-Fi 또는 핫스팟 환경에서 집 PC와 같은 네트워크 없이 서명 갱신 성공.
- 업데이트된 IPA를 동일한 Apple Account/번들 ID로 설치한 후 기존 서버 연동 가능 여부 확인.
- 무료 서명 Widget Extension 유지 및 시스템 설정 Live Activities 허용 상태 확인.

어느 하나 실패하면 실제 휴가 종료 전에 해결해야 합니다. USB 재연결이 불가능한 상황에서 무조건 지속적으로 무료 앱을 유지할 수 있다고 보장하지 않습니다.

## D. 원격 업데이트 배포

선택 1: 아이폰으로 GitHub private repo에 로그인, Actions 성공 결과의 artifact ZIP 다운로드 → 파일 앱에서 압축 해제 → IPA만 저장.

선택 2: Proxmox 서버에 GitHub CLI(gh)를 설치하고 최소 권한의 Actions 읽기 전용 fine-grained PAT로 인증합니다. 토큰은 서버에만 저장합니다.

```bash
REPO=wane442/finance DEST=/opt/wane-finance-ipa ./scripts/fetch-ipa.sh
sudo tailscale serve --bg --set-path=/ipa /opt/wane-finance-ipa
tailscale serve status
```

**공유할 디렉터리에는 IPA 및 체크섬만 둡니다.** Tailscale ACL로 본인 기기만 접근 가능하게 하고 Funnel을 사용하지 않습니다. 기존 Serve 설정이 있다면 경로 충돌도 점검합니다. 명령을 주기적으로 실행해 최신 성공 artifact를 가져오게 구성할 수 있습니다. GitHub 인증 및 다운로드는 홈서버에서 outbound HTTPS만 이용합니다.

아이폰에서는 Tailscale/WireGuard 연결 → IPA를 로컬 파일 앱에 다운로드 → Tailscale/WireGuard 종료 → Wi-Fi 및 LocalDevVPN 연결 → SideStore에서 IPA 업데이트 → 갱신 완료 → LocalDevVPN 종료 후 Tailscale 재연결. 동일 Apple Account와 동일 앱 ID로 기존 설치 위에 갱신하세요. 만료 직전까지 기다리지 말고 **3~4일 간격**으로 서명 상태를 확인합니다. SideStore가 자체적으로 만료된 경우 USB 복구가 필요할 수 있습니다.

## E. 선택적 안정화

무료 서명에 문제가 있거나 7일마다 갱신하기 어렵다면 Apple Developer Program 유료 가입과 등록 기기용 Ad Hoc 서명·HTTPS OTA 배포를 검토합니다. 정확한 5분 종료가 중요하면 ActivityKit push token 등록 및 서버 APNs 종료 작업도 별도 개발해야 합니다. 이 초기 버전에는 유료 서명과 원격 APNs 구현이 없습니다.

## 공식 근거

- Apple Activity: https://developer.apple.com/documentation/activitykit/activity
- LiveActivityIntent: https://developer.apple.com/documentation/appintents/liveactivityintent
- Shortcuts: https://support.apple.com/guide/shortcuts/add-automations-apdfbdbd7123/ios
- Tailscale Serve: https://tailscale.com/docs/features/tailscale-serve
- Tailscale CLI: https://tailscale.com/docs/reference/tailscale-cli/serve
