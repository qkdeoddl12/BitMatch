<p align="center">
  <img src="docs/icon.png" width="128" alt="BitMatch 아이콘">
</p>

<h1 align="center">BitMatch</h1>

<p align="center">
  지금 재생 중인 소리의 샘플레이트에 DAC를 자동으로 맞춰 줍니다.<br>
  Apple Music, Spotify, 그리고 Mac의 다른 앱들을 위한 작은 메뉴 막대 앱.
</p>

<p align="center">
  <a href="https://github.com/qkdeoddl12/BitMatch/releases/latest"><b>다운로드</b></a>
  ·
  <a href="README.md">English</a>
</p>

<p align="center">
  <a href="https://github.com/qkdeoddl12/BitMatch/releases/latest"><img src="https://img.shields.io/github/v/release/qkdeoddl12/BitMatch?label=release&color=3ad29f" alt="최신 릴리스"></a>
  <a href="https://github.com/qkdeoddl12/BitMatch/releases"><img src="https://img.shields.io/github/downloads/qkdeoddl12/BitMatch/total?color=3a9eff" alt="다운로드 수"></a>
  <img src="https://img.shields.io/badge/macOS-14.2%2B-lightgrey" alt="macOS 14.2 이상">
  <img src="https://img.shields.io/badge/Apple%20silicon-native-lightgrey" alt="Apple silicon">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/qkdeoddl12/BitMatch?color=lightgrey" alt="MIT 라이선스"></a>
</p>

<p align="center">
  <img src="docs/screenshot.png" width="760" alt="다크 모드에서 Apple Music을, 라이트 모드에서 Spotify를 따라가는 BitMatch">
</p>

## 왜 필요한가요

44.1 kHz 앨범을 듣다가 96 kHz 고해상도 음원으로 넘어갈 때마다 오디오 MIDI 설정을 열 필요가 없습니다.
BitMatch는 현재 재생 중인 앱을 감지해 Mac의 기본 출력 장치를 해당 샘플레이트에 맞춥니다.

도움이 됐다면 스타를 눌러 주세요. 다른 사람들이 찾는 데 도움이 됩니다.

## 0.3.0 장치 프로필

<p align="center">
  <img src="docs/profile-ko.png" width="380" alt="스마트 비트뎁스와 30초 복구를 선택한 장치 프로필">
</p>

macOS에서 출력 장치를 선택하고 메뉴 막대의 BitMatch를 열어 **장치 프로필**을 누르세요.
출력 방식, 비트뎁스, 복구 시간, 앱별 규칙이 장치마다 Mac에 저장됩니다.
Core Audio의 고유 식별자를 사용하므로 이름이 같은 장치도 구별하고, 다시 연결하면 이전 설정을 불러옵니다.

- **앱 따라가기**는 아래 표의 앱별 규칙을 적용합니다. USB DAC의 기본값입니다.
- **고정 출력**은 따라가는 앱이 재생 중일 때 선택한 샘플레이트를 적용합니다. 장치가 해당 값을 더 이상 지원하지 않으면 다른 값을 고르세요.
- **표시만**은 장치 설정을 유지하면서 재생 정보를 보여 줍니다. 내장 스피커, HDMI, DisplayPort, Bluetooth, AirPlay, 통합 장치와 가상 장치의 기본값입니다.
- **전체 자동 전환**을 끄면 모든 장치의 자동 전환과 복구가 중단됩니다.

**스마트**는 16비트와 24비트 곡 모두 24비트 출력을 우선합니다. 같은 샘플레이트의 곡이 이어질 때 불필요한 전환을 줄입니다.
더 높은 비트뎁스를 감지하면 장치가 지원하는 범위에서 유지합니다. 16비트만 지원하는 장치에서는 16비트 음원을 그대로 재생할 수 있습니다.
**원본**은 감지한 비트뎁스를 요청하고 **유지**는 현재 출력 비트뎁스를 유지합니다.
0.2에서 비트뎁스 설정을 직접 바꿨다면 해당 선택을 원본 또는 유지로 이어받습니다. 앱별 규칙도 장치마다 수정하기 전까지 이전 값을 씁니다.

**재생 종료 후 원래 포맷 복구**는 BitMatch가 처음 변경한 직전의 샘플레이트와 비트뎁스로 돌아갑니다.
끔, 10초, 30초(기본), 60초 중에서 선택하세요. 다른 앱이 출력을 사용하면 대기 시간을 다시 셉니다.
사용자가 중간에 포맷을 바꾸거나, 장치를 교체하거나, 자동 전환을 끄면 복구하지 않습니다.
복구하려면 BitMatch가 실행 중이고 같은 장치가 연결돼 있어야 합니다.
소리가 들리지 않아도 다른 앱이 출력 장치를 계속 사용하면 복구가 지연될 수 있습니다.

## 무엇을 맞추나요

| 재생 앱 | 앱 따라가기의 기본 동작 |
| --- | --- |
| **Apple Music** | 곡의 샘플레이트와 장치 프로필에서 선택한 비트뎁스 정책 적용 |
| **Spotify** | 44.1 kHz 지정 값 |
| **웹 브라우저** | 48 kHz 지정 값. 자동을 고르면 Safari 등에서 감지한 값 우선 |
| **벅스, 멜론, 지니, FLO, VIBE, Deezer** | 감지한 값, 없으면 44.1 kHz |
| **TIDAL, Qobuz, Amazon Music, QuickTime Player** | 샘플레이트 정보가 들어올 때까지 대기 |
| **TV** | 감지한 값, 없으면 48 kHz |
| **그 밖의 앱** | 직접 자동이나 고정값을 고르기 전까지 꺼짐 |

**재생 앱**에서 현재 장치의 앱별 규칙을 바꿀 수 있습니다. **자동**은 미디어 엔진이 제공하는 샘플레이트를 우선합니다.
**지정 값**은 출력 장치에 적용할 설정입니다. 음원의 실제 샘플레이트와 다를 수 있습니다.

## 기능

- **재생 중인 앱을 따라갑니다.** Spotify를 틀면 DAC가 44.1 kHz로, Apple Music에서 고해상도
  앨범으로 돌아가면 96 kHz로 바뀝니다.
- **안전한 전환.** 새 곡의 포맷을 기다리고 재생이 멈춘 브라우저의 신호를 무시합니다.
  설정한 샘플레이트와 장치가 보고한 실제 출력 포맷을 함께 확인합니다.
- **한눈에 보이는 상태.** 소스와 출력 포맷을 나란히 보여 주고, 일치/불일치를 배지로 표시하며,
  문제가 있으면 이유를 설명합니다.
- **장치 지원 범위 인식.** 지정 값은 DAC가 지원하는 샘플레이트만 보여 줍니다. 곡의 샘플레이트를
  지원하지 않으면 가장 가까운 정수배를 고르고 알려 줍니다.
- **음악이 우선.** 음악 앱이 브라우저 탭보다 우선하고 짧은 소리는 무시합니다. 뒤에서 영상이
  자동 재생돼도 듣고 있는 앨범에서 DAC를 빼앗지 않습니다.
- **스스로 복구.** 출력 장치를 바꿔도 따라가고, 잠자기에서 깨어나도 복구되며, 로그 리더가
  멈추면 알아서 다시 시작합니다.
- **방해하지 않는 UI.** 메뉴 막대에 아이콘, 현재 샘플레이트, 또는 둘 다 표시합니다. Dock 아이콘도,
  창도, 계정도, 네트워크 접속도 없습니다.
- **네이티브.** SwiftUI와 Core Audio로 만들었습니다. 라이트/다크 모드, 한국어/영어 지원.

## 설치

1. [최신 릴리스](https://github.com/qkdeoddl12/BitMatch/releases/latest)에서 `BitMatch.zip`을 받습니다.
2. 압축을 풀고 **BitMatch**를 응용 프로그램 폴더로 옮깁니다.
3. 실행합니다. Apple 공증을 받지 않은 앱이라 처음 실행은 차단됩니다.
   **시스템 설정 › 개인정보 보호 및 보안**에서 아래로 내려 **그래도 열기**를 누르세요.
   또는 터미널에서 격리 속성을 직접 지울 수 있습니다.

   ```bash
   xattr -dr com.apple.quarantine /Applications/BitMatch.app
   ```

릴리스 빌드는 Apple silicon Mac용입니다.

### 소스에서 빌드

Xcode Command Line Tools만 있으면 됩니다(`xcode-select --install`). Xcode 전체는 필요 없습니다.

```bash
git clone https://github.com/qkdeoddl12/BitMatch.git
cd BitMatch
./build.sh
open BitMatch.app
```

어떤 앱을 따라갈지 정하는 로직은 오디오 장치를 건드리지 않고 점검할 수 있습니다.

```bash
.build/release/BitMatch --selftest
```

## 요구 사항

- macOS 14.2 이상. **macOS 27.2**에서 개발하고 테스트했습니다. [제한 사항](#제한-사항)을 참고하세요.
- 관리자 계정. macOS는 관리자에게만 시스템 로그 읽기를 허용하는데, BitMatch는 여기서
  재생 중인 음원의 포맷을 알아냅니다.
- Apple Music은 **Music › 설정 › 오디오 품질**에서 무손실 오디오를 켜 두어야 합니다.

## 동작 원리

두 가지를 알아내야 합니다. 누가 재생 중인지, 그리고 어떤 포맷인지.

**누가 재생 중인지.** Core Audio는 출력 스트림을 열어 둔 프로세스 목록을 관리합니다. BitMatch는
이 목록을 2초마다 확인합니다. Apple Music과 Spotify는 재생/일시정지를 직접 알려 주기 때문에
즉시 반영됩니다. Safari와, 앱 안에 웹 화면을 띄우는 앱은 모두 같은 종류의 시스템 보조 프로세스로
소리를 내기 때문에, BitMatch는 그 프로세스의 주인 앱을 찾아봅니다. 그래서 메신저 안에서 튼 영상을
브라우저로 착각하지 않습니다.

**어떤 포맷인지.** Apple은 재생 중인 곡의 포맷을 알려 주는 API를 제공하지 않습니다. 대신 Music 앱은
곡이 시작될 때마다 시스템 로그에 포맷이 담긴 줄을 남깁니다.

```
[Rendition Lossless] [SampleRate 96000] [BitDepth 24]
```

BitMatch는 로그에서 이 줄을 지켜봅니다. 다른 앱에는 더 단순한 줄이 하나 더 있습니다. macOS
미디어 엔진을 쓰는 앱이 스트림을 시작하면, 엔진이 지금 여는 코덱과 샘플레이트를 로그에 남깁니다.

```
Creating AudioQueue with format:'aac ', framesPerPacket:1024, sampleRate:44100
```

이 줄에는 비트뎁스가 없어서 스마트 설정에서는 24비트 출력을 우선합니다.
다른 오디오 엔진에서는 샘플레이트를 감지하지 못할 수 있습니다. 이 경우 앱별 기본 설정을 따릅니다.

어느 쪽이든 그다음에는 Core Audio에 기본 출력 장치를 해당 물리 포맷으로 바꾸도록 요청합니다.
어떤 데이터도 Mac 밖으로 나가지 않고, 오디오 신호 자체는 건드리지 않습니다.

## 진짜 비트퍼펙트 재생을 위해

포맷을 맞추는 것은 필요조건일 뿐입니다. Apple Music에서는 아래도 확인하세요.

- **Music › 설정 › 재생:** 음량 자동 조절, 사운드 향상, 크로스페이드 끄기.
- **Music › 윈도우 › 이퀄라이저:** 끄기.
- **음량:** Music의 음량 슬라이더는 100%. 음량은 DAC나 앰프에서 조절하세요.

## 자주 묻는 질문

**BitMatch가 소리를 바꾸나요?**
BitMatch는 오디오 데이터를 가공하지 않고 장치의 출력 설정만 변경합니다. 일치 표시는 요청한 출력 포맷을 확인한 결과입니다.
믹서, 음장 효과, 음량 조절까지 포함한 비트퍼펙트 재생을 보장하지는 않습니다.

**어딘가로 데이터를 보내나요?**
아니요. 앱에 네트워크 코드가 없고, 분석 도구도 계정도 없습니다. 소스는 전부 여기 있습니다.

**열 때 macOS가 왜 경고하나요?**
공증에 필요한 Apple 개발자 계정이 유료인데, 이건 무료 프로젝트입니다. 받은 파일을 믿기
어렵다면 소스에서 직접 빌드하세요. 명령 한 줄이면 됩니다.

**특별한 권한이 필요한가요?**
화면 기록, 손쉬운 사용, 마이크 권한은 필요 없습니다. 관리자 계정만 있으면 됩니다. macOS가
시스템 로그를 읽는 데 관리자 계정을 요구하기 때문입니다.

**전환될 때 소리가 끊기나요?**
포맷이 실제로 바뀔 때만, DAC가 다시 동기화되는 아주 짧은 무음이 있습니다. 같은 포맷의 곡이
이어지면 끊김 없이 재생됩니다.

**디스플레이가 있는 외장 DAC를 씁니다. 표시도 따라 바뀌나요?**
네. BitMatch는 장치의 물리 포맷을 바꾸고, DAC는 그 값을 표시합니다.

**제가 쓰는 스트리밍 앱에서도 되나요?**
위 표에 있으면 이미 설정돼 있습니다. 없으면 그 앱에서 아무거나 재생해 보세요. 팝오버에 앱이
나타나면 **자동**을 골라 앱이 알려 주는 값을 따르게 하거나, 고정 값을 고르면 됩니다. 아무것도
알려 주지 않는 앱은 고른 값 그대로 유지됩니다.

## 제한 사항

- 곡별 샘플레이트와 비트뎁스를 모두 알려 주는 앱은 Apple Music뿐입니다. 다른 앱은 잘해야
  샘플레이트만 알려 주고, 지정 값만 쓰는 앱도 많습니다. 브라우저는 장치 설정과 상관없이 내부에서
  한 번 리샘플링합니다. 이런 앱에서 샘플레이트를 맞추는 것은 변환이 한 번 더 일어나는 것을 막아
  줄 뿐, 비트퍼펙트가 되는 것은 아닙니다.
- Apple Music, Spotify, Safari, 그리고 macOS 미디어 엔진으로 만든 테스트용 플레이어로
  확인했습니다. 표에 있는 나머지 앱은 앱 ID로 인식만 하고 실제 앱으로 시험해 보지는 못했습니다.
  이상하게 동작하면 [이슈를 남겨 주세요](https://github.com/qkdeoddl12/BitMatch/issues).
- 스트리밍으로 재생하는 Apple Music 곡으로 검증했습니다. 다운로드한 곡이나 보관함의 로컬 파일은
  테스트하지 못했고, 감지되지 않을 수 있습니다.
- 장치의 샘플레이트가 바뀔 때 소리가 아주 잠깐 끊깁니다. 하드웨어가 다시 동기화되는 과정이며,
  포맷이 실제로 바뀔 때만 생깁니다.
- Tidal, Qobuz, Roon, Audirvana는 DAC를 독점해서 직접 전환할 수 있습니다. 앱에 그 기능이 있으면
  그쪽을 쓰는 것이 더 좋습니다. BitMatch는 방해하지 않습니다. 모르는 앱은 건드리지 않고, TIDAL과
  Qobuz는 앱이 값을 알려 줄 때만 움직입니다.
- 브라우저와 앱 안의 웹 화면을 구분하는 데는 공개 SDK에 없는 macOS 함수를 씁니다. 나중에 macOS에서
  이 함수가 없어지면 BitMatch는 웹 오디오를 다시 전부 브라우저로 취급합니다.
- Apple Music 감지는 문서화되지 않은 로그 줄을 읽는 방식이라 macOS 업데이트로 형식이 바뀔 수 있고,
  이전 macOS 버전에서는 문구가 다를 수 있습니다. Apple Music이 재생 중인데 "재생 대기 중"으로
  표시되면 macOS 버전과 함께 [이슈를 남겨 주세요](https://github.com/qkdeoddl12/BitMatch/issues).
- 무선 출력은 포맷 전환에 제약이 있을 수 있습니다. 기본 설정은 표시만입니다.

## 크레딧

시스템 로그에서 포맷을 읽는 방식을 처음 선보인 [LosslessSwitcher](https://github.com/vincentneo/LosslessSwitcher)에서
영감을 받았습니다. BitMatch는 처음부터 새로 작성한 독립 구현입니다.

BitMatch는 Apple, Spotify, Google과 관련이 없습니다. Apple Music, Spotify, YouTube는 각 소유자의 상표입니다.

## 라이선스

[MIT](LICENSE)
