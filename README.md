# SecondDock

macOS 멀티모니터 환경에서 기본 Dock을 1:1로 복제해 원하는 모니터 가장자리에 자석처럼 붙여 쓰는 경량 메뉴바 앱입니다. (macOS 14.0 Sonoma+)

## 주요 기능
- **단독 화면 자동 숨김:** 모니터가 2대 이상 연결될 때만 나타나며, 맥북 단독 사용 시에는 창·파일 감시기·아이콘 캐시를 모두 비우고 숨김 상태로 대기합니다.
- **전 모니터 4방향 드래그 & 자석 스냅:** 위·아래·왼쪽·오른쪽 어느 가장자리로든 드래그해 붙일 수 있고, 기존 macOS 기본 Dock이 놓인 위치(모니터 + 방향)는 자동으로 제외합니다.
- **기본 Dock 실시간 동기화 + 휴지통:** `CFPreferences`와 `com.apple.dock.plist` 변경 감시로 고정 앱, 실행 중 앱(점 표시), 고정 폴더·URL, 휴지통을 실시간 동기화합니다.
- **안쪽 테두리 드래그 크기 조절 (`22pt ~ 64pt`):** Dock의 안쪽 테두리에 마우스를 올려 위아래/좌우로 끌면 실시간으로 크기를 조절할 수 있습니다.
- **창 최대화 시 Dock 가림 방지:** 손쉬운 사용(`Accessibility`) 권한을 켜면 Rectangle 등 창 최대화·분할 시에도 SecondDock 영역을 침범하지 않도록 창 크기를 맞춰줍니다.
- **빈 공간 우클릭 & 메뉴바 제어:** Dock 빈 공간 우클릭 또는 메뉴바 아이콘에서 동기화, 위치 초기화, 로그인 시 자동 실행, 종료를 바로 실행할 수 있습니다.

## 테스트 · 빌드 · 설치

```bash
# 단위 테스트 실행
swift test

# 앱 번들 빌드 (build/SecondDock.app)
./scripts/build-app.sh release

# /Applications/SecondDock.app 설치 및 Spotlight 등록
./scripts/install.sh
```
