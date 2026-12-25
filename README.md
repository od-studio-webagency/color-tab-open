# ColorTab

⌘Tab 창 전환기. 칸마다 앱·창별 색 테두리를 둘러, 비슷한 아이콘 사이에서도 가려는 창을 색으로 바로 찾는다. AltTab 대체용 개인 앱.

- 설치: `scripts/make-cert.sh`(처음 한 번) → `scripts/bundle.sh && ditto build/ColorTab.app /Applications/ColorTab.app`
- 권한: 시스템 설정 → 개인정보 보호 및 보안 → 손쉬운 사용에서 ColorTab 켜기. 켜면 재실행 없이 바로 동작한다.
- 서명: `make-cert.sh`가 전용 키체인(`~/Library/Keychains/colortab-signing.keychain-db`)에 "ColorTab Local Signing" 인증서를 만든다. 매번 같은 인증서로 서명하므로 다시 빌드해도 손쉬운 사용 권한이 유지된다.
- 테스트: `scripts/test.sh` (CLT 환경, `--build-system native`)
- 화면 확인: `.build/debug/ColorTab --snapshot /tmp/s.png` → `/tmp/s-switcher-icon-light.png`, `-switcher-thumb-dark.png`, `-settings-*`, `-permission-*`. 창 목록 확인: `--dump-windows`(손쉬운 사용 권한이 있는 터미널에서). 설정 창만 띄우기: `--open-settings`.
- 설정 파일: `~/Library/Application Support/ColorTab/config.json` (직접 고쳐도 바로 반영, 깨지면 `config.broken.json`으로 옮기고 새로 시작)

## 동작

- ⌘ 누른 채 Tab: 직전 창이 선택된 채로 시작, Tab/⇧Tab/방향키로 이동, ⌘ 떼면 이동, Esc 또는 패널 바깥 클릭으로 취소, 마우스 클릭 또는 ⌘ 누른 채 숫자(1~9, 0=10번째, 칸 왼쪽 위 번호)로 바로 이동.
- 칸 정리: ⌘ 누른 채 W 창 닫기, M 최소화, H 앱 숨기기, Q 앱 종료(칸에 마우스를 올리면 버튼도 나옴). P 위치 고정(핀), ⌥←→ 핀 순서 옮기기, C 이 창 색·⇧C 앱 색 팔레트. 칸을 끌어다 놓아도 핀 순서가 바뀐다(설정 창 "고정한 칸"에서도).
- 설정: 앱별로 "창마다 다른 색 자동 지정", "전환 화면에서 숨기기".
- 맨 아래 줄 오른쪽에 시스템 상태(CPU·GPU·메모리·저장·열·배터리·네트워크). ⌘Tab 화면이 떠 있는 동안만 1초마다 잰다. 확인용: `.build/debug/ColorTab --dump-system`.
- 창 없는 앱이 메모리를 많이 쓰면(기본 300MB 이상, 보조 프로세스 포함) 작은 칸에 "412M" 배지. 기준은 설정 창 아래쪽. 0.15초 안에 ⌘을 떼면 패널 없이 직전 창으로.
- 칸 = 창 하나(현재 Space, 최소화·숨김 포함). 창이 없는 앱은 "창 없음" 칸 하나.
- 색 결정: 창 제목 규칙(같은 앱 규칙 중 위에서부터 첫 일치, 대소문자 무시) > 앱 색 > 자동 색.
- 자동 색: 16색 팔레트(`Sources/SwitcherCore/Palette.swift`) 중 지금 가장 적게 쓰인 색. 처음 보는 앱에 배정하고 저장한다.
- 실행 중에는 macOS 기본 ⌘Tab 전환기를 끄고(`CGSSetSymbolicHotKeyEnabled`), 종료하면 다시 켠다.

## 되돌리기

메뉴 막대 아이콘 → ColorTab 종료, AltTab 실행.

## 알려진 한계

- 암호 입력란이나 터미널의 "보안 키보드 입력"이 켜져 있는 동안에는 macOS가 키 감시를 막아 ⌘Tab이 동작하지 않는다(AltTab도 같음). 입력란에서 벗어나면 다시 된다.
- 현재 Space의 창만 보여 준다. 전체 화면 앱(별도 Space)은 목록에 나오지 않는다.
- 창 전환에 macOS 비공개 API를 쓰므로 App Store에 올릴 수 없고, macOS 업데이트 뒤에 동작하지 않을 수 있다.

## 개인 설정

- 번들 ID 기본값은 `dev.colortab.ColorTab`이다. 바꾸려면 `scripts/local.env`(git에 올라가지 않음)에 `COLORTAB_BUNDLE_ID=...`를 적는다. 번들 ID를 바꾸면 macOS가 다른 앱으로 보므로 손쉬운 사용·화면 기록 권한을 다시 줘야 한다.
- 서명 키체인 비밀번호는 `make-cert.sh`가 무작위로 만들어 `~/Library/Application Support/ColorTab/signing-keychain.pass`(권한 600)에만 둔다.

## 라이선스

MIT
