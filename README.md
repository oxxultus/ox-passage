<img src="assets/icon.png" width="80" height="80" alt="">

# Passage

Passage는 WireGuard 프로필, macOS의 L2TP/IPsec VPN과 Tailscale을 한 창에서 관리하는 macOS 앱입니다. Apple Silicon Mac에서 macOS 14 이상을 지원합니다. macOS 26 이상에서는 주요 버튼에 시스템 Liquid Glass를 사용합니다.

**[Mac용 Passage 다운로드](https://github.com/oxxultus/ox-passage/releases/latest/download/Passage-macOS-arm64.zip)** · [릴리스 노트](https://github.com/oxxultus/ox-passage/releases/latest)

ZIP 파일을 풀고 `Passage.app`을 **응용 프로그램** 폴더로 옮긴 뒤 실행하세요. 배포 파일은 Developer ID로 서명하고 Apple 공증을 받았습니다. 각 버전의 릴리스에서 SHA-256 체크섬을 확인할 수 있습니다.

## 사용하기

1. **홈**(⌘1)에서는 프로필과 연결 상태를 확인합니다. 사이드바는 창 왼쪽 위 버튼이나 ⌃⌘S로 접고 펼칩니다.
2. 맨 위 **프로필 추가**(⌘O)에서 유형을 선택합니다. WireGuard는 설정 파일을 가져오거나 창에 놓은 뒤 서버, 허용 IP와 DNS를 검토하고 저장합니다. 첫 실행 시 **Passage 시작하기 → 확장 허용 요청**을 누릅니다. macOS 15 이상에서는 **시스템 설정 → 일반 → 로그인 항목 및 확장 프로그램 → 네트워크 확장 프로그램 ⓘ**에서 Passage를 켭니다. 설정만으로 연결되지는 않으며 첫 연결 때 VPN 구성 추가를 허용합니다. 이미 확장을 허용한 Mac에서는 안내를 건너뜁니다. **설정 → 초기 설정**에서 다시 열 수 있습니다.
3. **L2TP/IPsec**은 서버와 인증 정보를 입력한 후 **시스템 설정 → 일반 → 기기 관리**에서 프로필 설치를 승인합니다. 추가만으로 연결되지는 않습니다. 현재 네트워크 위치의 각 서비스는 별도 프로필로 표시됩니다. 연결, 연결 취소 또는 연결 해제 시 대상을 확인하세요.
4. **Tailscale**은 하나의 프로필입니다. 기기 이름이나 IP를 검색하고 온라인 기기의 주소를 복사할 수 있습니다. 설치와 로그인은 공식 앱에서 합니다. 프로필을 우클릭하면 즐겨찾기를 변경할 수 있습니다.
5. **대역 비교**에서 전체 또는 연결된 프로필 간 IPv4와 IPv6 주소의 겹치는 구간을 확인합니다. WireGuard 허용 IP, Tailscale 기본 대역과 확인 가능한 피어 경로, macOS가 제공하는 L2TP/IPsec 경로를 사용합니다. 확인되지 않은 대역은 비교에서 제외합니다. 겹침만으로 실제 통신 장애를 판단할 수는 없습니다.

### 프로필 관리

시스템 설정의 **Passage** 항목은 WireGuard 전용입니다. WireGuard는 앱에서 프로필을 선택해 연결합니다. 시스템 설정에서 직접 시작하면 키체인의 구성이 전달되지 않습니다. L2TP/IPsec은 macOS VPN 목록에서 설치한 프로필 이름을 선택하거나 Passage에서 해당 프로필의 **연결**을 누릅니다.

L2TP/IPsec 화면의 마지막 실패 사유는 macOS가 제공하는 상태를 사용합니다. 서버 응답이 없다면 서버가 L2TP/IPsec을 지원하는지, 현재 네트워크와 서버에서 IPsec 협상이 가능한지 관리자에게 확인하세요. IPsec 없이 동작하는 L2TP 연결은 지원하지 않습니다.

- 사이드바에서 프로필을 우클릭해 **아이콘 변경**을 선택하거나 상세 화면의 이름 옆 아이콘을 누릅니다. 아이콘과 색상, 이모지 또는 이니셜을 선택하고 저장합니다. 기본값으로 복원할 수도 있습니다. Lucide 아이콘과 라이선스는 앱에 포함되어 있습니다.
- WireGuard 연결을 해제한 뒤 상세 화면의 **⋯ → 설정 편집**에서 가져온 .conf 내용을 수정합니다. 기존 개인 키와 사전 공유 키는 가려집니다. 표시된 자리표시자를 유지하면 해당 키가 보존됩니다. 새로 입력한 키는 화면에 표시됩니다. **변경 내용 확인 → 저장**을 누르면 키체인에 반영되고 다음 연결부터 적용됩니다. 원본 파일은 변경하지 않습니다.
- 연결을 해제한 L2TP/IPsec 프로필의 **⋯ → 프로필 삭제 → 이 Mac에서 삭제**로 Passage에서 만든 사용자 구성을 제거합니다. 다른 앱에서도 해당 VPN 구성을 사용할 수 없게 됩니다. 구성을 식별하지 못하면 **기기 관리 열기**에서 확인합니다. 시스템이나 조직이 관리하는 구성은 이 기능의 대상에서 제외됩니다.

Passage의 WireGuard 프로필은 한 번에 하나만 연결합니다. 다른 VPN의 경로와 허용 IP를 자동으로 변경하지 않습니다. macOS VPN과 Tailscale 연결은 앱을 닫아도 유지될 수 있습니다. 해제하면 같은 경로를 이용하는 다른 앱의 통신도 끊길 수 있습니다.

### 지원 범위

- 64KiB 이하의 단일 피어 설정을 읽습니다. Address, PrivateKey, DNS IP, MTU, PublicKey, PresharedKey, Endpoint, AllowedIPs, PersistentKeepalive를 지원합니다. 실행 훅, 다중 피어, 미지원 옵션은 거부합니다.
- DNS 서버가 허용 IP 밖에 있어도 파일을 그대로 가져올 수 있습니다. **파일 DNS 사용**이 기본값이며, 해당 서버로 가는 DNS 요청은 이 VPN을 거치지 않을 수 있습니다. **Mac DNS 유지**를 선택하면 파일에 적힌 모든 DNS 서버 대신 Mac의 기존 DNS 설정을 사용합니다. 연결을 해제한 뒤 프로필의 **라우팅 → 네트워크 설정**에서 선택을 바꿀 수 있습니다. 어느 쪽도 원본 파일이나 허용 IP를 변경하지 않습니다.
- IPv4 기본 경로만 있는 프로필은 IPv6 전체를 터널링하지 않습니다. 킬 스위치와 시스템 설정에서의 독립적인 자동 연결은 제공하지 않습니다.
- L2TP/IPsec 인증은 macOS에서 처리합니다. 새 프로필을 만들 때 공유 키와 입력한 암호가 암호화되지 않은 임시 구성 파일에 포함됩니다. Passage는 소유자 전용 권한으로 생성한 파일을 macOS에 전달하고 30초 후 삭제합니다. 전달 실패나 정상 종료 시 즉시 정리하며 강제 종료 후 남은 파일은 다음 실행 시 정리합니다. 사용량과 라우팅 상세 정보는 WireGuard 전용입니다.
- WireGuard 원본 설정은 이 Mac의 데이터 보호 키체인에 저장합니다. 사용자가 선택한 원본 파일은 그대로 남습니다. 연결 기록은 메모리에 최대 150건, 트래픽은 최대 5분간 유지됩니다.
- [구조와 검증 범위](docs/architecture.md)를 참고하세요.

## 빌드 및 검증

Apple Silicon Mac, Xcode 26 이상, XcodeGen, Rust 2024 에디션을 지원하는 stable 툴체인, Python 3이 필요합니다. 외장 볼륨의 저장소 루트에서 실행합니다.

```sh
./scripts/test --screenshots
./scripts/build --unsigned
```

서명할 때는 팀과 번들 ID에 맞는 Developer ID Application 인증서와 두 배포 프로파일이 필요합니다. 앱 프로파일은 `.work/signing/Passage_Developer_ID.provisionprofile`, 확장 프로파일은 `.work/signing/Passage_Tunnel_Developer_ID.provisionprofile`에 둡니다. 인증서, 개인 키, 프로파일은 커밋하지 않습니다.

```sh
./scripts/build --distribute
# 서명 결과와 첨부 파일을 확인한 후 Apple에 제출합니다.
NOTARY_PROFILE="<키체인에 저장한 공증 프로파일 이름>" ./scripts/notarize
```

서명 결과는 `dist/DeveloperID/Passage.app`입니다. 공증 후에는 티켓을 첨부하고 Gatekeeper 검사를 통과한 앱을 `dist/Passage-macOS-arm64.zip`으로 묶습니다. 빌드나 테스트 명령은 VPN을 활성화하지 않습니다.

## 디자인 검토

[홈과 대역 비교 시안](design/Passage-Overview.fig)은 OpenPencil에서 편집할 수 있습니다. [기존 시안](design/Passage.fig)에서 연결 개요, 라우팅, 프로필 추가, 연결 기록, 다크 모드, 앱 아이콘, Tailscale 연결·해제, 시작 화면을 편집할 수 있습니다. [로컬 미리보기](design/index.html)를 브라우저에서 열고 상단 탭이나 좌우 방향키로 화면을 전환하세요. 시안에 표시된 주소와 통신량은 예시이며 실제 네트워크 설정을 변경하지 않습니다.

![Passage 홈](design/Dashboard.png)

![Passage 대역 비교](design/Overlap.png)

## 외장 SSD에서 작업하기

저장소 루트에서 아래 명령을 실행합니다. Node.js 22.12 이상과 Noto Sans KR 글꼴을 사용합니다.

```sh
./scripts/ssd npm ci --prefix design --ignore-scripts --no-audit --no-fund
./scripts/ssd node design/preview.mjs
```

[실시간 미리보기](http://127.0.0.1:53219/)는 이 Mac에서만 열립니다. OpenPencil에서 원본을 저장하면 페이지별 PNG를 갱신합니다. 일괄 내보내기는 `./scripts/ssd design/render.sh`로 실행합니다. 내보내기에는 두 파일의 총 열한 페이지 이름을 사용합니다.

`./scripts/ssd`는 명령을 실행하는 동안 임시 파일, 패키지 캐시와 도구 데이터를 저장소의 `.work/`에 두고 Cargo 빌드 결과를 `target/`에 둡니다. 원본 시안을 코드로 다시 생성하려면 `./scripts/ssd sh -c 'cd design && node passage.mjs'`를 사용하세요. 결과는 `.work/Passage-generated.fig`에 저장되며 편집한 원본은 유지됩니다. 홈과 대역 비교 시안은 `./scripts/ssd sh -c 'cd design && node passage.mjs ../.work/Overview-generated.fig --dashboard'`로 재생성합니다.

## 아이콘

[벡터 원본](assets/icon.svg) · [1024px PNG](assets/icon.png) · [macOS ICNS](assets/Passage.icns) · [메뉴 막대 심볼](assets/menubar.svg)

앱의 영문과 숫자에는 [Inter](assets/Inter-LICENSE.txt), 한국어에는 macOS 시스템 글꼴을 사용합니다. 시안의 화면 조작 아이콘은 [Lucide](design/LUCIDE-LICENSE)를 사용했습니다.
