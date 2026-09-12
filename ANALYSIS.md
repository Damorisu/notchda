# Notchda 미디어 전용 제품·기술 분석

## 1. 제품 상태

Notchda는 현재 미디어 기능만 남긴 두 상태 애플리케이션입니다.

1. 유휴/닫힘: 16인치 M5의 실제 노치와 같은 185×32pt 검정 셸만 보입니다.
2. 재생 중/닫힘: 중심은 고정되고 왼쪽 앨범과 오른쪽 파형 영역이 각각 35pt씩 동시에 열립니다.
3. 호버/확장: 실제 노치 상단 경계에서 양옆과 아래로 400×156pt 미디어 카드가 펼쳐집니다.
4. 호버 해제: 동일한 패널 프레임 경로를 역으로 따라 노치로 축소됩니다.

집중 타이머, 파일 선반, 캘린더, 드롭 타깃과 섹션 탭은 구현 대기 기능으로 판단해 소스·권한·메뉴·테스트에서 모두 제거했습니다. AppState는 패널 표시와 미디어 오류 안내만 담당합니다.

## 2. 화면 구조

- AppKit `NSPanel`이 실제 프레임의 유일한 애니메이션 시계입니다.
- SwiftUI는 현재 panel bounds만 읽으므로 목표 폭이 오른쪽에 먼저 생겼다가 중앙으로 이동하지 않습니다.
- 컴팩트 크기는 유휴 185×32pt, 재생 255×32pt입니다.
- 확장 크기는 400×156pt이며 앨범 아트는 104pt입니다.
- 상단 어깨는 수평·수직 직선에서 곡률이 급변하지 않는 5차 베지어 오목 필렛입니다.
- 셸은 단색 검정이며 미세한 테두리 반사와 두 단계 그림자만 사용합니다.

## 3. 미디어 데이터 경로

    MediaRemoteAdapter event stream
        ↓ diff/full payload 병합
    NowPlayingService raw transport state
        ├── 재생/일시정지/탐색 명령의 즉시 대상
        └── MediaPresentationCoordinator
                ↓ 0.22s quiet / 최대 0.48s
            안정화된 presentation track
                ├── compact album + waveform
                └── expanded artwork + 단일 metadata layer + controls

브라우저 플레이어는 새 곡에서 title, artist, artwork를 별도 알림으로 보낼 수 있습니다. 같은 pipe read의 마지막 줄만 고르는 것으로는 부족하므로 presentation coordinator가 시각 필드 변경 뒤 quiet window를 다시 시작하고 최대 대기 시간을 둡니다. content ID를 큐 전체에서 재사용하는 플레이어를 위해 곡 경계는 source + content ID + title로 구성하고 artist·album은 같은 곡의 보정값으로 취급합니다.

새 full snapshot이 artwork를 생략하면 이전 이미지는 `artworkIsInherited`로 표시합니다. 실제 artwork가 도착하기 전에는 화면에 commit하지 않으며 최대 대기 시점에도 상속 이미지를 제거해 이전 곡 커버가 새 곡에 굳지 않게 합니다.

## 4. 곡 교체 애니메이션

- 앨범은 제자리에서 0.32초 opacity/blur와 0.982→1.0의 미세 scale로 교체합니다.
- 제목·아티스트는 두 레이어를 동시에 그리지 않습니다.
- 기존 텍스트를 0.09초 동안 opacity 1→0, blur 0→1.2로 지웁니다.
- 완전히 보이지 않는 midpoint에서 가장 최신 metadata 하나로 교체합니다.
- 새 텍스트를 0.15초 동안 opacity 0→1, blur 1.4→0으로 표시합니다.
- artwork나 album만 보정되면 텍스트 key(source + title + artist)는 변하지 않아 문자가 다시 깜빡이지 않습니다.
- 빠른 다음/이전 입력 중 pending metadata는 마지막 값으로 교체하며 타이머를 겹쳐 만들지 않습니다.
- Reduce Motion에서는 중간 모션 없이 즉시 최신 상태로 맞춥니다.

## 5. 제어

MediaRemote Adapter의 play, pause, previous, next, seek를 사용합니다. 화면에 보이는 곡과 raw 제어 대상의 logical ID가 다르면 seek를 잠가 이전 곡 UI가 다음 곡 명령을 보내지 않게 합니다.

진행바는 외부 높이를 고정하고 내부 capsule만 3→5pt, thumb는 0.55→1.0으로 확대합니다. hover 위치의 시각적 시간은 기존 왼쪽 timestamp 자리에서 표시해 버튼이나 앨범 레이아웃을 밀지 않습니다. drag 중에는 로컬 목표 진행률을 유지하고 MediaRemote 확인 또는 1.2초 경계 뒤 해제해 release 직후 과거 위치로 되튀는 현상을 막습니다.

미디어 컨트롤(이전, 재생/일시정지, 다음)은 미니멀한 단일 행 중앙에 정렬 배치하여 군더더기 없는 레이아웃을 유지합니다.

## 6. 재생 앱으로 바로가기 (MediaAppActivator)

확장 미디어 카드의 104pt 앨범 커버를 클릭하면 `MediaAppActivator`가 현재 미디어를 재생 중인 앱 또는 브라우저 탭으로 즉시 전환합니다:

- **YouTube Music**:
  1. 실행 중인 YouTube Music PWA(`com.google.Chrome.app...`, `com.google.youtube.music` 등) 창을 찾아 화면 맨 앞으로 활성화합니다.
  2. PWA가 아닌 Google Chrome 탭에서 재생 중인 경우, AppleScript로 Chrome 창들을 탐색하여 `music.youtube.com`이 열린 탭을 활성 탭으로 지정하고 해당 브라우저 창을 전면으로 가져옵니다.
  3. 실행 중인 브라우저가 식별되지 않는 경우 `https://music.youtube.com` 기본 브라우저 열기로 안전하게 fallback합니다.
- **Spotify / Apple Music 등**:
  - `MediaSourceIconResolver`로 선호 번들 ID를 조회하여 실행 중인 앱을 맨 앞으로 활성화하거나, 앱 URL / URL 스킴(`spotify:`, `music:`)을 통해 실행합니다.
- **보안 및 개인정보**:
  - 오직 창/탭의 포커스 전환만 수행하며, 웹 콘텐츠 내의 스크립트 주입이나 쿠키, OAuth, 토큰, 계정 정보 수집은 전혀 발생하지 않습니다.

## 7. 성능과 안전

- polling 대신 event stream을 사용하고 비정상 종료 시 최대 15초 지수 백오프로 재연결합니다.
- JSON, base64, ImageIO 처리는 utility queue에서 수행합니다.
- 앨범 입력은 8MB로 제한하고 표시 이미지는 512px, 대표색은 sRGB 24×24로 축소합니다.
- 대표색은 SHA-256 기준 64개 캐시에 실패 결과까지 저장하며, 해시 생성 시 무할당 16진수 룩업 테이블을 사용합니다.
- 파형은 실제 노출(가시 상태) 중에만 24Hz Canvas를 그리며, 아일랜드가 닫혀 있거나 확장 뷰에 가려진 파형은 `TimelineView`를 완전히 일시 정지(paused)합니다.
- 시스템 전역 마우스 클릭 모니터(`addGlobalMonitorForEvents`)는 카드가 확장되어 있거나 활성 디스플레이 추적 시에만 동적으로 활성화하고, 기본 노치 상태에서는 완전히 해제하여 전역 인터셉트 오버헤드를 0으로 유지합니다.
- 스트림 파서는 개행마다 반복 `removeSubrange`를 호출하는 O(N²) 메모리 복사를 제거하고, 단일 슬라이스 순회 후 1회 일괄 축소(O(N))로 최적화했습니다.
- 앨범 아트 캐시는 동일 아이템에 대해 매 스트림 패킷마다 반복되던 ICU 유니코드 정규화(`String.folding`)를 Fast-Path(O(1))로 건너뜁니다.
- 소스 아이콘 조회는 빠른 복합 키를 우선 캐시 조회하여 불필요한 배열 할당과 중복 필터링을 방지합니다.
- 디스플레이 절전(`screensDidSleep`) 알림 시 패널을 `orderOut`하여 불필요한 화면 합성을 방지하고, 화면 기상(`screensDidWake`) 시 복구합니다.
- 진행률은 재생 중 0.5초 주기이며 seek 명령은 drag 종료 시 한 번만 전송합니다.
- 화면 최대 주사율을 따르는 panel frame clock은 common RunLoop mode에서 동작합니다.
- hover 자체와 셸 토글에는 햅틱을 전혀 사용하지 않습니다.
- 앱 종료 시 stream process를 명시적으로 중단합니다.

## 8. 현재 소스 경계

    AppDelegate / main
    AppState / AppSettings
    Models / NotchPanelController
    IslandView
    NowPlayingService
    MediaPresentationCoordinator
    MediaAppActivator
    StatusItemController / SettingsView
    Diagnostics / SelfCheck
    Vendor/MediaRemoteAdapter

EventKit, 파일 bookmark 저장소, 집중 타이머 모델과 UI는 남아 있지 않습니다.

## 9. 검증

- `./scripts/check.sh`: SwiftPM build + self-check
- `--media-check`: 번들된 universal MediaRemote Adapter stream 확인
- `--screen-info`: 1728×1117pt 내장 화면, safe top 32pt, 노치 185×32pt 확인
- `--animation-demo`: 세 곡과 대표색을 반복해 단일 텍스트 전환, 앨범 crossfade, 컴팩트/확장 중앙 정렬, 진행바 hover 확인
- self-check: 좌우 35pt 대칭, source parsing, diff null, 대표색, reused content ID/title boundary, inherited artwork 제거, fragmented metadata 단일 commit
- codesign: 앱과 중첩 universal framework의 deep/strict 검증

Command Line Tools 환경에는 XCTest 모듈이 없을 수 있으므로 실행 가능한 self-check를 번들에도 포함했습니다. Xcode 툴체인에서는 Tests/NotchdaTests의 동일 회귀 테스트를 추가로 실행할 수 있습니다.

## 10. 배포 주의

MediaRemote 자체는 Apple 비공개 프레임워크입니다. 현재 구조는 직접 배포와 Developer ID 서명을 전제로 하며 Mac App Store용 공개 API 설계가 아닙니다. macOS나 YouTube Music DOM이 변경되면 어댑터 키와 제한된 feedback selector를 각각 검증해야 합니다.
