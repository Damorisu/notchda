# Notchda

MacBook 노치에 재생 중인 미디어만 표시하는 네이티브 macOS 다이나믹 아일랜드입니다. 웹 플레이어를 앱에 연결하거나 임베드하지 않고 macOS Now Playing 정보를 사용합니다.

## 구현된 기능

- 16인치 M5의 185×32pt 노치를 포함한 실제 노치 자동 감지
- 그라데이션 없는 순수 검정 셸과 상단에서 이어지는 오목한 G2 어깨 곡선
- 재생 중에만 노치 왼쪽 앨범 이미지와 오른쪽 앨범 대표색 파형을 35pt씩 동시에 표시
- 노치 호버 시 400×156pt 카드로 확장하고 같은 경로로 부드럽게 축소
- **미디어 탭**: 104pt 앨범 이미지(클릭 시 해당 재생 앱/브라우저 탭으로 즉시 이동), 곡명·아티스트, 이전/재생·일시정지/다음, 정밀 탐색바
- **홈 탭**: 현재 위치 기반 실시간 날씨 및 기온, 오늘 및 주간 캘린더 일정 스포트라이트
- **보관함 탭 (드롭 셸프)**: 파일이나 폴더를 드래그하는 순간 노치가 부드럽게 열리며 파일 임시 보관 및 다른 앱으로 즉시 드래그 앤 드롭
- 미니멀 상단 세그먼트 탭 스위처 (`[ 홈 | 미디어 | 보관함 ]`) 및 유기적인 스프링 모션
- 진행바 호버 시 높이·글로우·thumb가 고정 레이아웃 안에서 확대되고, 왼쪽 시간에 탐색 위치를 미리 표시
- 곡 교체 시 title·artist·artwork 조각을 0.22초 quiet window와 최대 0.48초 경계 안에서 한 번으로 합침
- 텍스트는 겹쳐 그리지 않고 0.09초 fade-out 뒤 최신 문장 하나로 교체해 0.15초 fade-in
- 앨범 대표색을 파형·소스명·진행률·미세 글로우에 적용하고 곡 교체 중 자연스럽게 보간
- 빠른 연속 넘김은 마지막으로 안정화된 곡만 표시하며, 표시 곡과 실제 제어 대상이 다를 때 탐색을 잠시 잠금
- 노치 없는 Mac에서는 같은 기능을 화면 상단 캡슐로 제공
- 멀티 디스플레이, 움직임 줄이기, 자동 접기, 로그인 시 실행 설정

파형은 시스템 오디오를 녹음하지 않습니다. 재생 중에만 24Hz 단일 Canvas 경로를 그리므로 마이크나 화면 녹화 권한이 필요하지 않습니다.

## 재생 앱으로 바로가기

확장된 미디어 카드에서 104pt 앨범 커버를 클릭하면 현재 음악을 재생 중인 애플리케이션으로 즉시 이동합니다:

- **YouTube Music**: 설치된 PWA 창을 활성화하거나, Google Chrome에서 `music.youtube.com`이 열려 있는 탭/창을 찾아 전면으로 가져옵니다.
- **Spotify / Apple Music 등**: 해당 네이티브 플레이어 앱을 화면 맨 앞으로 전환합니다.

YouTube Music 브라우저 탭 전환은 AppleScript를 통해 창/탭 활성화만 수행하며 쿠키, OAuth, YouTube API, 계정 정보 등은 일체 접근하지 않습니다.

## 요구 사항

- macOS 14 Sonoma 이상
- Apple Silicon 또는 Intel
- 재생 앱이 macOS Now Playing 메타데이터를 제공해야 함
- 개발 시 Xcode 15 이상 권장

## 빌드 및 배포

### 1. 일반 빌드 및 실행

    ./scripts/build-app.sh
    open build/Notchda.app

### 2. 배포용 DMG 디스크 이미지 생성 (지인 공유용)

    ./scripts/build-dmg.sh

실행하면 `build/Notchda.dmg` 파일이 생성되며, 이를 AirDrop, 메신저, 클라우드 드라이브 등을 통해 공유할 수 있습니다.

> **지인이 앱을 열 때 "확인되지 않은 개발자" 경고가 뜨는 경우:**
>
> Apple 유료 개발자 계정으로 공증(Notarize)되지 않은 ad-hoc 빌드는 macOS Gatekeeper가 실행을 차단할 수 있습니다. 아래 방법 중 하나로 즉시 열 수 있습니다:
>
> 1. Finder에서 `Notchda.app`을 **우클릭 (Control+클릭) ➔ [열기] 선택 ➔ 팝업에서 [열기] 클릭** (최초 1회만 수행하면 이후 정상 실행).
> 2. 또는 터미널에서 격리 속성 제거:
>    ```bash
>    xattr -cr /Applications/Notchda.app
>    ```
> 3. 또는 **시스템 설정 ➔ 개인정보 보호 및 보안 ➔ 보안 섹션**에서 '확인 없이 열기' 클릭.

진단:

    build/Notchda.app/Contents/MacOS/Notchda --screen-info
    build/Notchda.app/Contents/MacOS/Notchda --media-check
    build/Notchda.app/Contents/MacOS/Notchda --now-playing-info
    build/Notchda.app/Contents/MacOS/Notchda --self-check
    build/Notchda.app/Contents/MacOS/Notchda --animation-demo

Developer ID 서명:

    CODESIGN_IDENTITY="Developer ID Application: 이름 (TEAMID)" ./scripts/build-app.sh

기본 빌드는 로컬 테스트용 ad-hoc 서명입니다. 배포 시 notarization을 추가해야 합니다.

## 검증

    ./scripts/check.sh

self-check는 노치 좌표·16인치 M5 대칭 폭, Now Playing 파싱과 diff 병합, 재사용되는 콘텐츠 ID, 오래된 앨범 아트 제거, 조각난 메타데이터 단일 commit을 검사합니다. XCTest가 포함된 Xcode 툴체인에서는 `swift test`도 사용할 수 있습니다.

## 개인정보와 배포

- Now Playing 메타데이터와 앨범 이미지는 로컬에서만 처리하며 저장하거나 외부로 전송하지 않습니다.
- YouTube Music 바로가기는 브라우저 창/탭 전환만 수행하며 네트워크 API나 계정 토큰을 사용하지 않습니다.
- MediaRemote Adapter는 BSD-3-Clause 소스를 함께 번들하며 네트워크를 사용하지 않습니다.
- MediaRemote는 Apple 비공개 프레임워크이므로 Mac App Store가 아닌 직접 배포와 Developer ID 서명을 전제로 합니다.

자세한 설계 판단은 [ANALYSIS.md](ANALYSIS.md), 어댑터 변경 고지는 [Vendor/MediaRemoteAdapter/UPSTREAM.md](Vendor/MediaRemoteAdapter/UPSTREAM.md)를 참고하세요.
