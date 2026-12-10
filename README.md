# Notchda

MacBook 노치와 화면 상단을 유기적인 다이나믹 아일랜드로 활용하는 네이티브 macOS 앱입니다.  
미디어 제어, 오늘의 날씨 및 캘린더 일정, 그리고 파일 드롭 보관함을 제공합니다.

---

## 주요 기능

- **미디어 제어**: 음악 재생 시 앨범 커버와 실시간 파형 표시. 앨범 클릭 시 소스 앱(YouTube Music, Spotify, Apple Music 등)으로 즉시 이동 및 트랙 탐색 지원.
- **홈 (날씨 & 캘린더)**: 현재 위치의 실시간 날씨/기온과 오늘 및 주간 캘린더 일정을 한눈에 확인.
- **보관함 (드롭 셸프)**: 파일이나 폴더를 드래그하는 순간 노치가 부드럽게 열리며, 파일을 임시 보관하거나 다른 앱으로 즉시 드래그 앤 드롭.
- **노치 일체형 디자인**: 순수 검정 셸과 유기적인 스프링 모션으로 물리 노치와 완벽하게 일체화. (노치 없는 Mac에서는 상단 캡슐 형태로 지원)

---

## 설치 및 실행 방법

### 1. DMG로 설치
1. **[GitHub Releases에서 최신 Notchda.dmg 다운로드](https://github.com/jiyongma-1/notchda/releases/latest)**를 받습니다.
2. 다운로드한 `Notchda.dmg`를 열고 `Notchda.app`을 `Applications` 폴더로 드래그합니다.
3. 앱을 실행합니다.

> **최초 실행 시 "확인되지 않은 개발자" 경고가 뜨는 경우:**  
> `Notchda.app`을 **우클릭 ➔ [열기] ➔ [열기]**를 누르면 이후 더블클릭으로 정상 실행됩니다.  
> (또는 터미널에서 `xattr -cr /Applications/Notchda.app` 실행)

### 2. 소스코드 직접 빌드

```bash
# 앱 빌드 및 실행
./scripts/build-app.sh
open build/Notchda.app

# 배포용 DMG 생성
./scripts/build-dmg.sh
```

---

## 요구 사항

- macOS 14 Sonoma 이상
- Apple Silicon 또는 Intel Mac

## 개발 검증

`./scripts/check.sh`로 빌드와 결정적 회귀 검사를 실행합니다. 패키징 후
`build/Notchda.app/Contents/MacOS/Notchda --spaces-check`는 화면에 창을 띄우지 않고
실제 WindowServer에서 노치 패널의 독립 공간 배치와 크기 변경 후 유지를 확인합니다.

음악 재생 중 `build/Notchda.app/Contents/MacOS/Notchda --performance-check`를 실행하면
실제 서비스를 유지한 채 닫힌 노치와 펼친 미디어의 CPU를 각각 8초간 측정합니다.
파형 애니메이션 수, GPU 프레임 수, 이미지 복사 횟수도 출력하고 자동 종료합니다.
다른 Notchda 인스턴스를 종료한 뒤 검사하고, 완료 후 `open build/Notchda.app`으로
일반 모드를 실행합니다.

노치 패널은 데스크탑 전환 중 복제되어 이동하지 않도록 SkyLight 비공개 API를
동적으로 불러와 앱 전용 공간에 배치합니다. 다른 앱의 창이나 사용자 데스크탑은
변경하지 않으며 새 권한을 요청하지 않습니다. 필요한 API가 없으면 기존 AppKit
배치로 동작합니다. macOS 업데이트 후에는 `--spaces-check`와 실제 Spaces 전환을
함께 확인해야 합니다.

