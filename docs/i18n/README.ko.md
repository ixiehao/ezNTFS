# ezNTFS

[English](../../README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-TW.md) · [Français](README.fr.md) · [Русский](README.ru.md) · [Español](README.es.md) · [日本語](README.ja.md) · 한국어

**Mac에서 외장 NTFS 디스크의 파일은 열리는데 새 파일을 복사할 수 없나요?** Finder에서 디스크를 선택하고 Command-I(⌘I)를 눌러 포맷을 확인하세요. [Apple의 외장 디스크 문제 해결 안내](https://support.apple.com/en-us/101830)도 참고할 수 있습니다.

디스크가 NTFS 형식이라면 ezNTFS를 사용해 다시 포맷하지 않고 Finder에서 파일을 복사하고 편집하거나 저장할 수 있습니다. Mac과 Windows 사이에서 파일을 옮길 때도 같은 외장 디스크를 계속 사용할 수 있습니다. ezNTFS는 NTFS-3G와 macFUSE를 사용하는 무료 오픈 소스 앱입니다.

## 안정 버전 1.0.1 다운로드

**Developer ID 서명과 Apple 공증을 받았습니다. 앱과 명령줄 간 안전한 추출 상태가 동기화됩니다.** 설치 도우미, 앱 본체, 마운트 서비스 및 설치 패키지가 서명되어 있습니다.

**Apple 메뉴 → 이 Mac에 관하여**에서 칩 또는 프로세서를 확인하고 해당 Mac용 Setup ZIP을 다운로드하세요.

| Mac | 최소 시스템 | 설치 프로그램 |
| --- | --- | --- |
| Apple Silicon | macOS 14 이상 | [Apple Silicon용 ZIP](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-AppleSilicon-Setup.zip) |
| Intel Mac | macOS 12.7 Monterey 이상 | [Intel용 ZIP](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-Intel-Monterey-Setup.zip) |

[릴리스 노트 및 체크섬](https://github.com/ixiehao/ezNTFS/releases/tag/v1.0.1) · [ezNTFS 공식 웹사이트](https://ixiehao.github.io/ezNTFS/ko/)

릴리스 페이지에서는 독립 실행형 PKG 설치 프로그램과 [SHA-256 체크섬](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/SHA256SUMS.txt)도 제공합니다.

<p align="center"><img src="../promotion/ezntfs-overview-ko.webp" width="790" alt="ezNTFS — Mac에서 NTFS 디스크에 쓰세요. 디스크 마운트, 복사 검증, 안전하게 추출."></p>

## 복사 및 검증

사진, 대용량 동영상 또는 업무 파일을 한꺼번에 전달할 때 복사본의 내용이 원본과 같은지 확인하고 싶나요? NTFS 디스크를 읽기·쓰기 모드로 마운트하고 ezNTFS에서 **복사 및 검증…**을 선택하세요. 앱은 전체 파일의 쓰기 내용을 디스크에 동기화한 다음 복사본을 하나씩 다시 읽고 원본과 SHA-256을 대조합니다. 모든 파일이 검증을 통과하면 복사본이 새 폴더에 나타납니다.

<img src="../../website/assets/ezntfs-ko.webp" width="660" alt="데모 NTFS 디스크 3개의 마운트 상태와 자동 마운트, 복사, 추출 기능을 보여 주는 ezNTFS 창">

## 설치

설치하거나 업그레이드하기 전에 외장 디스크의 파일을 닫고 디스크를 안전하게 추출한 다음, 실행 중인 ezNTFS를 종료하세요.

ZIP의 압축을 풀고 **Install ezNTFS**를 열어 화면의 안내를 따르십시오. 설치 도구에서 macFUSE 5.5.0이 있는지 확인합니다. 필요한 경우 공식 설치 프로그램을 다운로드하고 검증한 뒤 엽니다. macOS에서 권한, 확장 프로그램 허용 또는 재시동을 요청하면 안내를 따르십시오. [Intel Mac 설치 안내(영어)](../INSTALL-INTEL.md)

누락된 구성 요소가 있으면 **종속 구성 요소 설치 또는 복구**를 선택하세요.

<img src="../../website/assets/guide/setup-ko.webp" width="510" alt="누락된 구성 요소와 «종속 구성 요소 설치 또는 복구» 버튼이 표시된 ezNTFS 설치 화면">

Apple Silicon Mac에서 macFUSE를 처음 사용한다면 [타사 커널 확장 프로그램 활성화에 관한 macFUSE 공식 안내](https://github.com/macfuse/macfuse/wiki/Getting-Started#enabling-support-for-third-party-kernel-extensions-apple-silicon-macs)에 따라 설정하세요. ezNTFS를 설치할 때 Gatekeeper를 켠 상태로 유지하고 macOS의 요청에 따라 관리자 인증, 확장 프로그램 승인 및 마운트 서비스의 전체 디스크 접근 권한을 처리하세요.

별도 PKG를 사용하는 경우 필요하면 macFUSE 5.5.0을 설치한 뒤 ezNTFS PKG를 열고 설치를 승인하십시오. 자동 다운로드가 실패하면 macFUSE를 수동으로 설치한 후 Install ezNTFS를 다시 여십시오. [공식 macFUSE 다운로드](https://github.com/macfuse/macfuse/releases/tag/macfuse-5.5.0)

설치를 마친 뒤 ezNTFS를 열고 환경 확인에서 필요한 권한과 구성 요소를 설정하세요. NTFS 디스크를 연결하고 **읽기 및 쓰기로 마운트**한 뒤 읽기 및 쓰기 상태가 되면 Finder에서 열 수 있습니다.

0.5.x에서 업그레이드하는 경우 전체 1.0.1 설치 프로그램을 실행해 모든 구성 요소를 업데이트하세요. 마운트 서비스의 서명 ID가 변경되었으므로 macOS에서 Service.app에 전체 디스크 접근 권한을 다시 부여해야 할 수 있습니다. [권한 설정 안내(영어)](../PRIVACY.md#add-the-mount-service-to-full-disk-access)를 따르세요.

### Homebrew로 설치

다음 명령으로 공식 설치 도우미를 받을 수 있습니다.

```sh
brew tap ixiehao/ezntfs https://github.com/ixiehao/ezNTFS.git
brew install --cask ixiehao/ezntfs/ezntfs-setup
open -a "Install ezNTFS"
```

Homebrew는 Mac에 맞는 서명된 ZIP을 선택하고 SHA-256을 검증합니다. 설치 도우미에서 macFUSE와 ezNTFS 설치 및 macOS 권한 설정을 완료하세요. Cask 업데이트 후에는 설치 도우미를 다시 열어 주세요. Cask를 제거하면 설치 도우미만 삭제됩니다.

## 사용 방법

- Mac의 파일을 디스크에 복사하거나 저장하려면 **읽기 및 쓰기로 마운트**를 선택하고 Finder에서 디스크를 여세요. 디스크가 다른 NTFS 드라이버로 마운트되어 있다면 먼저 마운트를 해제하세요.
- 같은 디스크를 자주 연결한다면 설정에서 **연결 시 마운트**와 **이 디스크 자동 마운트**를 켜세요. 안정적인 식별자가 없는 디스크는 수동으로 마운트할 수 있습니다.

  <img src="../../website/assets/guide/auto-mount-ko.webp" width="330" alt="ezNTFS 설정에서 데모 디스크의 자동 마운트 옵션 두 개가 켜져 있는 화면">

- **복사 및 검증**은 일반 파일과 폴더를 지원하며, 빈 파일과 폴더도 처리합니다. 날짜와 확장 속성의 보존 여부는 드라이버에 따라 다릅니다. macOS 권한 전체와 하드 링크 관계, 특수 파일은 처리 범위에 포함되지 않습니다.

  <img src="../../website/assets/guide/copy-ko.webp" width="550" alt="읽기 및 쓰기 상태, Finder와 복사 버튼, 검증 결과 예시">

- 읽기 및 쓰기 블록 크기는 1 MiB, 4 MiB(기본값), 8 MiB 중에서 선택할 수 있습니다. 파일을 닫고 디스크를 안전하게 추출한 뒤 다시 연결하면 변경 사항이 적용됩니다.
- 디스크를 분리하기 전에 파일을 닫고 **안전하게 추출**을 선택하십시오. 전체 디스크와 모든 볼륨이 추출됩니다. 사용 중이면 디스크를 사용하는 창이나 앱을 닫고 다시 시도하십시오.

창을 닫아도 ezNTFS는 메뉴 막대에서 계속 사용할 수 있습니다. **ezNTFS 열기**를 선택하면 창이 다시 열립니다.

<details>
<summary>대용량 파일 쓰기 테스트</summary>

Apple 칩이 탑재된 Mac에서 ezNTFS 0.5.6 Build 43을 테스트한 결과 Seagate 4 TB HDD는 약 101 MB/s(세 번의 중앙값), 외장 SSD는 한 번의 테스트에서 320 MB/s를 기록했습니다. 매번 새 4 GiB 파일을 쓰고 마지막 디스크 동기화까지 측정했습니다. 실제 속도는 디스크와 작업 부하에 따라 달라집니다.

[검증 요약(중국어)](../QA.md#056-build-43-大文件写入)

</details>

## 앱 언어

1.0.1 Apple Silicon 및 Intel 버전은 영어, 중국어 간체, 중국어 번체, 프랑스어, 러시아어, 스페인어, 일본어, 한국어를 지원합니다. 앱은 기본적으로 시스템 언어를 따르며 **언어** 메뉴에서 직접 바꿀 수 있습니다.

## 도움말 및 개발

macOS가 디스크 접근을 막으면 ezNTFS에서 **전체 디스크 접근 열기**를 선택하세요. 목록에 Service.app이 없으면 **+**를 누르고 **Command + Shift + G**(⇧⌘G)를 눌러 `/Library/Application Support/ezNTFS/Service.app`을 입력한 후 추가하고 권한을 켜세요. 환경 확인으로 돌아가 **다시 확인**을 누르고 마운트에 실패했다면 **마운트 다시 시도**를 누르세요. **환경 확인**에서 구성 요소를 복구할 수 있으며 **도움말 → 업데이트 확인**에서 새 버전을 확인할 수 있습니다. [개인 정보 보호 및 권한](../PRIVACY.md) · [문제 보고](https://github.com/ixiehao/ezNTFS/issues)

[개발 문서](../README.md) · [기여 안내](../CONTRIBUTING.md) · [MIT 라이선스](../../LICENSE) · [타사 구성 요소](../THIRD_PARTY.md)

## 같은 개발자의 다른 앱

[Afdian에서 개발 후원하기](https://ifdian.net/a/ixiehao)

<p align="center"><a href="https://ixiehao.github.io/SingYourWayUp/ko/"><img src="../../website/assets/apps/singyourwayup-card-ko.webp" width="660" alt="Sing Your Way Up —— 한 줄씩, 노래를 배워요. 내 노래와 가사를 불러와 Mac에서 정렬하고, 한 줄씩 반복하며 속도와 키를 바꿔요."></a></p>

- [Sing Your Way Up](https://ixiehao.github.io/SingYourWayUp/ko/) — 직접 준비한 음원과 가사를 불러와 한 줄씩 반복·느리게·조옮김하며 노래를 익히세요. Apple Silicon과 macOS 14 이상이 필요합니다.
- [ShotMap](https://ixiehao.github.io/ShotMap/ko/) — 동영상을 한 장의 이미지로 만들어 원하는 장면을 빠르게 찾으세요.
- [LumaView](https://ixiehao.github.io/LumaView/ko/) — Mac의 폴더에서 사진과 이미지를 편하게 둘러보세요.
- [MP4Flow](https://ixiehao.github.io/MP4Flow/ko/) — Mac에서 동영상을 변환하고 자르고 합치세요.
- [Any2WebP](https://ixiehao.github.io/Any2WebP/) — 이미지와 짧은 영상을 WebP 또는 GIF로 일괄 변환하세요.
- [Video Locator](https://ixiehao.github.io/VideoLocator/) — 로컬 동영상에서 장면을 찾아 해당 시점으로 이동하세요.
- [Yomigoyomi](https://ixiehao.github.io/Yomigoyomi/) — 후리가나와 음성으로 일본어 읽기를 연습하세요.
