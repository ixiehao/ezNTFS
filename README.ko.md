# ezNTFS

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-TW.md) · [Français](README.fr.md) · [Русский](README.ru.md) · [Español](README.es.md) · [日本語](README.ja.md) · 한국어

Mac에서 Windows NTFS 디스크를 읽고 쓸 수 있는 무료 오픈 소스 도구입니다. 외장 NTFS 디스크를 연결하고 **읽기 및 쓰기로 마운트**를 선택하면 Finder에서 파일을 복사할 수 있습니다. 디스크의 기존 포맷과 파일은 유지됩니다.

자주 사용하는 디스크에는 자동 마운트를 켜 두세요. 중요한 파일은 **복사 및 검증**을 사용하면 각 복사본을 다시 읽어 SHA-256으로 확인한 뒤 저장합니다. ezNTFS는 NTFS-3G와 macFUSE를 사용합니다.

## 안정 버전 0.5.7 다운로드

| Mac | 최소 시스템 | 설치 프로그램 |
| --- | --- | --- |
| Apple Silicon | macOS 14 | [Apple Silicon용 ZIP](https://github.com/ixiehao/ezNTFS/releases/download/v0.5.7/ezNTFS-0.5.7-Mac-AppleSilicon-Setup.zip) |
| Intel Mac | macOS 12.7 Monterey | [Intel용 ZIP](https://github.com/ixiehao/ezNTFS/releases/download/v0.5.7/ezNTFS-0.5.7-Mac-Intel-Monterey-Setup.zip) |

[릴리스 노트 및 체크섬](https://github.com/ixiehao/ezNTFS/releases/tag/v0.5.7) · [ezNTFS 공식 웹사이트(영어)](https://ixiehao.github.io/ezNTFS/)

## 앱 언어

0.5.7 다운로드 버전에는 영어, 중국어 간체, 일본어가 포함됩니다. 현재 소스에서 빌드하면 중국어 번체, 프랑스어, 러시아어, 스페인어, 한국어도 사용할 수 있습니다. 앱은 기본적으로 시스템 언어를 따르며 **언어** 메뉴에서 직접 바꿀 수 있습니다.

## 설치

ZIP의 압축을 풀고 **Install ezNTFS**를 열어 화면의 안내를 따르십시오. 설치 도구에서 macFUSE 5.5.0이 있는지 확인합니다. 필요한 경우 공식 설치 프로그램을 다운로드하고 검증한 뒤 엽니다. macOS에서 권한, 확장 프로그램 허용 또는 재시동을 요청하면 안내를 따르십시오. [Intel Mac 설치 안내(영어)](docs/INSTALL-INTEL.md)

별도 PKG를 사용하는 경우 외장 디스크의 파일을 닫고 디스크를 안전하게 추출하십시오. 필요하면 macFUSE 5.5.0을 설치한 뒤 ezNTFS PKG를 열고 설치를 승인하십시오. 자동 다운로드가 실패하면 macFUSE를 수동으로 설치한 후 Install ezNTFS를 다시 여십시오. [공식 macFUSE 다운로드](https://github.com/macfuse/macfuse/releases/tag/macfuse-5.5.0)

앱과 실행 파일은 임시(ad hoc) 서명되며 PKG는 서명되지 않았고 Apple 공증을 받지 않았습니다.

## 사용 방법

- 디스크가 다른 NTFS 드라이버로 마운트되어 있다면 먼저 마운트를 해제한 후 **읽기 및 쓰기로 마운트**를 선택하십시오.
- 설정에서 **연결 시 마운트**를 켠 다음 해당 디스크의 **자동 마운트**를 켜십시오. 안정적인 식별자가 없는 디스크는 수동으로 마운트할 수 있습니다.
- **복사 및 검증**은 일반 파일과 폴더를 지원하며, 빈 폴더도 처리합니다. 검증이 끝나면 새 폴더에 복사본이 나타납니다. 날짜와 확장 속성의 보존 여부는 드라이버에 따라 다릅니다. macOS 권한 전체와 하드 링크 관계, 특수 파일은 처리 범위에 포함되지 않습니다.
- 읽기 및 쓰기 블록 크기는 1 MiB, 4 MiB(기본값), 8 MiB 중에서 선택할 수 있습니다. 파일을 닫고 디스크를 안전하게 추출한 뒤 다시 연결하면 변경 사항이 적용됩니다.
- 디스크를 분리하기 전에 파일을 닫고 **안전하게 추출**을 선택하십시오. 전체 디스크와 모든 볼륨이 추출됩니다. 사용 중이면 디스크를 사용하는 창이나 앱을 닫고 다시 시도하십시오.

창을 닫아도 ezNTFS는 메뉴 막대에서 계속 사용할 수 있습니다. **ezNTFS 열기**를 선택하면 창이 다시 열립니다.

## 도움말 및 개발

macOS가 디스크 접근을 막으면 **도움말 → 종속 구성 요소 확인**을 열고 `Service.app`에 **전체 디스크 접근**을 허용한 뒤 마운트를 다시 시도하십시오. **환경 확인**에서 구성 요소를 복구할 수 있으며 **도움말 → 업데이트 확인**에서 새 버전을 확인할 수 있습니다. [개인 정보 보호 및 권한](docs/PRIVACY.md) · [문제 보고](https://github.com/ixiehao/ezNTFS/issues)

[개발 문서](docs/README.md) · [기여 안내](CONTRIBUTING.md) · [MIT 라이선스](LICENSE) · [타사 구성 요소](docs/THIRD_PARTY.md)
