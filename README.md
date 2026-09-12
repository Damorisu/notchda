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

