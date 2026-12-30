![MacDict Community · Setup / 설치 안내](docs/setup.svg)

<p align="center">
  <a href="#set-up-macdict-community"><b>English</b></a>　·　<a href="#한국어"><b>한국어</b></a>　·　<a href="README.md">Overview / 소개</a>　·　<a href="AGENTS.md">AI agent / 에이전트</a>
</p>

# Set up MacDict Community

**[1 · Prepare your Mac](#requirements)　→　[2 · Install](#install-and-verify)　→　[3 · Look up a word](#first-lookup)**

MacDict builds on your Mac and reads the dictionaries you choose in Apple’s Dictionary app. Once they finish downloading, you can look up words offline. You can skip AI and Anki entirely.

## Requirements

**macOS 14 or later**　·　**Swift 6**　·　**One or more local dictionaries**

Open **Dictionary** from Spotlight. Press <kbd>⌘</kbd> <kbd>,</kbd> to open Settings. Enable the sources you want, wait for downloads to finish, then try a sample word in Dictionary.

| To see… | Enable in Dictionary | Select in MacDict | Try |
| --- | --- | --- | --- |
| English definitions | New Oxford American Dictionary | English | **take** |
| Korean translations | Korean–English New Ace | Korean–English | **attend** |
| Korean definitions | Korean New Ace | Korean | **학교** |

For **Refine**, enable the first two sources. Dictionary names can vary with your Mac’s language. MacDict uses some undocumented DictionaryServices functions, so availability and formatting may change with macOS.

<details>
<summary><strong>Check or install Apple’s developer tools</strong></summary>

In Terminal, check the macOS version, selected developer directory and Swift version.

```sh
sw_vers -productVersion
xcode-select -p
swift --version
```

If the tools are missing, run `xcode-select --install`, finish Apple’s installer and repeat the checks. If Swift is older than 6, update Xcode or its Command Line Tools. Apple’s installer may require administrator approval. MacDict itself runs under your own account.

</details>

## Install and verify

Choose **one** route. Both build from source and verify the local signature. Quit any running copy before updating.

### Finder

1. On [GitHub](https://github.com/lminsl/macdict-community), choose **Code → Download ZIP** and unzip the project.
2. Review [Setup.command](Setup.command) and the [setup script](scripts/setup.sh). Double-click **Setup.command** to open its menu in Terminal.
3. Enter a number below. After a successful build, type <kbd>y</kbd> to open the app.

| Key | What happens | Where to find the app |
| :---: | --- | --- |
| <kbd>1</kbd> | Build a preview in the project | `build/MacDict.app` |
| <kbd>2</kbd> | Install for your account | `~/Applications/MacDict Community.app` |
| <kbd>0</kbd> or <kbd>Return</kbd> | Cancel | No build or installation |

If Finder blocks the downloaded command, keep macOS security protections enabled and follow the Terminal route from a fresh clone.

<details>
<summary><strong>Terminal · clone, check, build and open</strong></summary>

If you already have a Git checkout, open its root directory and skip the first two lines. Review [doctor.sh](scripts/doctor.sh) and [setup.sh](scripts/setup.sh) before running them.

```sh
git clone https://github.com/lminsl/macdict-community.git
cd macdict-community
./scripts/doctor.sh
```

Look for **active** next to the desired source. The check can succeed with missing dictionaries. Optional CLI detection does not verify sign-in.

Choose one command pair. Neither launches the app automatically.

**Preview in this checkout**

```sh
./scripts/setup.sh
app="build/MacDict.app"
```

**Install in your Applications folder**

```sh
./scripts/setup.sh --install
app="$HOME/Applications/MacDict Community.app"
```

After a successful build, use the same Terminal window to check the signature and launch.

```sh
codesign --verify --deep --strict "$app" && open "$app"
```

</details>

> [!NOTE]
> The app is signed locally. Apple has not notarized this build. If verification fails, stop and check the error. When updating an installed copy, the installer keeps the previous compatible app in `~/Library/Application Support/MacDict Community/Backups/`.

## First lookup

Press <kbd>⌘</kbd> <kbd>K</kbd>, type **take**, then press <kbd>Return</kbd>. Select **English** and find **take off** under phrasal verbs. If you enabled only Korean–English, try **attend**. For Korean, try **학교**.

**You’re ready when a local definition appears.** Press <kbd>⌘</kbd> <kbd>Y</kbd> to revisit searches. Choose **Settings → Pause history** to stop recording new ones.

In the right sidebar, open **Today’s vocab** to review today’s recorded lookups, newest first. **Copy list** puts each word or phrase on its own line, with duplicates removed. The list hides while you edit a card.

### Try one meaning of *take off* · optional

> The plane took off at noon.
>
> Her bakery took off after a local review.

What happened to the bakery? One dictionary is enough for this exercise. You can leave AI off.

1. **Get a feel for it in Korean.** Try *갑자기 인기를 얻다*. If you have an English dictionary, check the nuance. Here the bakery **started doing well very quickly**.
2. **Look away and explain it.** How would you tell a friend what changed after the review? Use your own words.
3. **Would you use this meaning again?** If so, choose **+ Card** in MacDict and write your own card for just this meaning. Put the bakery sentence in **Context** and your explanation in **Your definition**. Later, read the sentence and recall the meaning before checking your answer.

**Try it in a new sentence.** *Her podcast took off last summer.* What changed?

## Optional features

[AI and Refine](#ai-and-refine)　·　[Anki](#anki)　·　[Troubleshooting](#troubleshooting)

Providers and automatic rewriting start **off**. Before enabling a feature, check what it can share.

| Action | Data and destination |
| --- | --- |
| Enable AI | Background difficulty estimates and related-word ranking can send headwords, dictionary names, sense IDs, parts of speech, phrase headings, usage labels and related words to an enabled provider. |
| Ask AI | The provider receives the word, question and any included selection. |
| Use Refine | The provider receives dictionary excerpts for the word. Automatic rewriting lets a lookup trigger this in the background. |
| Choose Naver, Merriam-Webster, Oxford Learner’s, Britannica or Collins | The site receives your submitted query. Oxford and Collins keep separate temporary site data until quit. |
| Enable Preload Naver on search in Settings | Off by default. Naver receives submitted searches, selected words, dictionary links and service lookups in the background. Typing, opening History and reopening the last word do not trigger a request. |
| Choose Search web | The selection opens in Google Search in your default browser. An offline request can open after reconnection. |
| Send to Anki | The selected cards go to local AnkiConnect. Anki’s sync settings govern further syncing. |

### AI and Refine

1. Open **Settings → AI reference**. Enable only providers you trust. They are tried in order, so a failed request can pass to the next enabled provider.
2. Sign in to **Codex CLI** or **Claude Code** separately. For the **Anthropic API**, enter an available **Anthropic model ID** and save the API key to Keychain in the app. If set in the app’s environment, `MACDICT_COMMUNITY_ANTHROPIC_MODEL` takes precedence.
3. **Test** sends a real request. Model calls may cost money or use subscription quota. Never paste credentials into an issue or chat.
4. Look up **attend** in Korean–English. Choose **Your page → Refined → Rewrite this word**. The rules are built in. Check glosses and examples against the original with **Compare**. Difficulty levels are estimates.

Keep **Rewrite new words automatically** off to request each rewrite manually. Other enabled AI features can still run in the background.

### Anki

Install **AnkiConnect** in desktop Anki, restart Anki and leave it open. In MacDict Settings, confirm the deck and choose **Check Anki**. The default endpoint is `127.0.0.1:8765`. Cards you send while Anki is closed can wait and send when it reopens.

| Deck | Note type | Fields |
| --- | --- | --- |
| Default | Basic | Front · Back |

If your field or note type names differ, edit `modelName`, `frontField` and `backField` in `anki.json` in the data folder below.

**Local data** lives in `~/Library/Application Support/MacDict Community/` by default. Quit the app before backing up this folder. Keep your history, notes, cards, generated entries and caches private.

## Troubleshooting

| Symptom | First check |
| --- | --- |
| No results | Try the word in Dictionary. Finish the download, reopen MacDict and run `./scripts/doctor.sh`. |
| Build failed | Check the first compiler error, `swift --version` and `xcrun --sdk macosx --show-sdk-path`. |
| Installation stopped | Quit the running copy normally. If another app occupies the destination, preserve it and use the preview. |
| AI unavailable | Check the provider toggle, login and executable path. Finding the CLI does not confirm authentication. |

<details>
<summary><strong>Run local diagnostics or report a problem</strong></summary>

From the project directory, inspect the dictionary list and look for result groups matching the enabled sources.

```sh
swift run macdict-probe dicts
swift run macdict-probe lookup take
swift run macdict-probe lookup 학교
```

For a development check, run `swift build --product MacDict` and `swift test`. Report the macOS and Swift versions, affected source, a sample word and a short redacted error. Exclude credentials, private paths, history, dictionary text and raw logs.

</details>

[Back to setup](#set-up-macdict-community)　·　[한국어로 읽기 ↓](#한국어)

---

## 한국어

**[1 · 준비](#준비)　→　[2 · 설치](#빌드와-설치)　→　[3 · 첫 검색](#첫-검색)**

MacDict는 내 Mac에서 소스 코드를 빌드하고 Apple 사전 앱에 설치된 사전을 읽습니다. 사전 다운로드가 끝나면 인터넷 없이도 검색할 수 있습니다. AI와 Anki는 필요할 때만 설정하세요.

### 준비

**macOS 14 이상**　·　**Swift 6**　·　**지원 사전 한 종류 이상**

Spotlight에서 **사전**을 열고 <kbd>⌘</kbd> <kbd>,</kbd>를 눌러 설정을 엽니다. 원하는 사전을 켜고 다운로드가 끝나면 사전 앱에서 예시 단어를 검색해 보세요.

| 원하는 기능 | 켤 사전 | MacDict 표시 | 예시 |
| --- | --- | --- | --- |
| 영어 풀이 | New Oxford American Dictionary | English | **take** |
| 영어 단어의 한국어 뜻 | 뉴에이스 영한사전 | Korean–English | **attend** |
| 한국어 풀이 | 뉴에이스 국어사전 | Korean | **학교** |

**Refine**을 쓰려면 위의 영영사전과 영한사전을 모두 켜세요. 사전 이름은 Mac의 언어 설정에 따라 다를 수 있습니다. MacDict는 일부 비공개 DictionaryServices 함수를 사용하므로 macOS 버전에 따라 지원 여부나 표시 방식이 달라질 수 있습니다.

<details>
<summary><strong>Apple 개발 도구 확인 및 설치</strong></summary>

터미널에서 macOS 버전, 개발 도구 경로, Swift 버전을 확인하세요.

```sh
sw_vers -productVersion
xcode-select -p
swift --version
```

개발 도구가 없으면 `xcode-select --install`을 실행해 Apple 설치 절차를 마친 뒤 다시 확인하세요. Swift가 6보다 낮으면 Xcode 또는 Command Line Tools를 업데이트하세요. 개발 도구를 설치할 때는 관리자 승인이 필요할 수 있습니다. MacDict 자체는 사용자 계정에서 실행됩니다.

</details>

### 빌드와 설치

아래 방법 중 **하나만** 선택하세요. 두 방법 모두 소스 코드로 앱을 빌드하고 로컬 서명을 확인합니다. 업데이트 전에 실행 중인 앱을 종료하세요.

#### Finder에서 설치하기

1. [GitHub](https://github.com/lminsl/macdict-community)에서 **Code → Download ZIP**을 선택한 뒤 압축을 풉니다.
2. [Setup.command](Setup.command)와 [설치 스크립트](scripts/setup.sh)를 확인하세요. **Setup.command**를 두 번 클릭하면 터미널에 메뉴가 열립니다.
3. 아래에서 원하는 번호를 입력하세요. 빌드 후 실행 여부를 물으면 **네**를 입력합니다.

| 입력 | 동작 | 앱 위치 |
| :---: | --- | --- |
| <kbd>1</kbd> | 프로젝트 안에 미리 보기 빌드 | `build/MacDict.app` |
| <kbd>2</kbd> | 내 계정에 설치 | `~/Applications/MacDict Community.app` |
| <kbd>0</kbd> 또는 <kbd>Return</kbd> | 취소 | 빌드하거나 설치하지 않음 |

Finder가 다운로드한 파일의 실행을 막으면 보안 설정을 그대로 두고 아래 터미널 방법으로 새로 복제하세요.

<details>
<summary><strong>터미널에서 복제, 확인, 빌드하고 실행하기</strong></summary>

Git으로 이미 복제했다면 프로젝트 폴더로 이동하고 처음 두 줄은 건너뛰세요. 실행 전에 [doctor.sh](scripts/doctor.sh)와 [setup.sh](scripts/setup.sh)를 읽어 보세요.

```sh
git clone https://github.com/lminsl/macdict-community.git
cd macdict-community
./scripts/doctor.sh
```

원하는 사전 옆에 **active**가 표시되는지 확인하세요. 사전이 없어도 진단은 성공할 수 있습니다. AI 도구가 감지되어도 로그인 상태까지 확인한 것은 아닙니다.

아래에서 한 가지 방법을 선택하세요. 두 방법 모두 앱을 자동 실행하지 않습니다.

**프로젝트 안에 미리 보기 빌드**

```sh
./scripts/setup.sh
app="build/MacDict.app"
```

**내 응용 프로그램 폴더에 설치**

```sh
./scripts/setup.sh --install
app="$HOME/Applications/MacDict Community.app"
```

빌드가 성공하면 같은 터미널 창에서 서명을 확인하고 앱을 여세요.

```sh
codesign --verify --deep --strict "$app" && open "$app"
```

</details>

> [!NOTE]
> 이 앱은 내 Mac에서 서명하며 Apple 공증은 받지 않았습니다. 서명 확인이 실패하면 멈추고 오류를 확인하세요. 설치된 앱을 업데이트하면 기존 호환 버전이 `~/Library/Application Support/MacDict Community/Backups/`에 백업됩니다.

### 첫 검색

<kbd>⌘</kbd> <kbd>K</kbd>를 누르고 **take**를 입력한 뒤 <kbd>Return</kbd>을 누르세요. **English**를 선택해 구동사 **take off**를 찾아보세요. 영한사전만 켰다면 **attend**, 국어사전만 켰다면 **학교**를 검색하세요.

**로컬 사전의 뜻풀이가 보이면 준비가 끝났습니다.** <kbd>⌘</kbd> <kbd>Y</kbd>로 검색 기록을 열 수 있습니다. 새 기록 저장을 멈추려면 **Settings → Pause history**를 선택하세요.

오른쪽 사이드바에서 **Today’s vocab**을 열면 오늘 검색 기록에 남은 단어를 최근 순으로 볼 수 있습니다. **Copy list**를 누르면 중복을 뺀 단어와 구문이 한 줄에 하나씩 복사됩니다. 카드를 편집하는 동안에는 목록이 잠시 숨겨집니다.

#### 가볍게 연습해 보기 · *take off*의 한 가지 뜻

> The plane took off at noon.
>
> Her bakery took off after a local review.

두 번째 문장에서 빵집에 무슨 일이 생겼을까요? 사전 하나로도 충분하고 AI는 켜지 않아도 됩니다.

1. **한국어로 감을 잡아 보세요.** *갑자기 인기를 얻다* 정도면 충분해요. 영영사전이 있다면 뜻을 더 살펴보세요. 여기서는 빵집이 **짧은 시간에 잘되기 시작했다**는 뉘앙스가 있어요.
2. **사전을 덮고 내 말로 풀어 보세요.** 후기가 나온 뒤 빵집이 어떻게 달라졌는지 친구에게 말한다면 어떻게 설명할까요?
3. **이 뜻을 다시 쓸 일이 있을까요?** 그렇다면 MacDict에서 **+ Card**를 눌러 이 뜻만 담은 카드를 직접 만들어 보세요. **Context**에는 빵집 문장을, **Your definition**에는 내 말로 풀어 쓴 뜻을 적어요. 나중에 문장만 읽고 뜻을 떠올린 뒤 답을 확인하세요.

**다른 문장에서도 생각해 보세요.** *Her podcast took off last summer.* 지난여름에 어떤 변화가 있었을까요?

### 선택 기능과 개인정보

[AI와 Refine](#ai와-refine)　·　[Anki 설정](#anki-설정)　·　[문제 해결](#문제가-생겼을-때)

처음에는 AI 제공자와 자동 재작성이 **꺼져 있습니다**. 기능을 켜기 전에 어떤 정보가 전송되는지 확인하세요.

| 동작 | 전송하는 정보와 대상 |
| --- | --- |
| AI 켜기 | 난이도 추정과 관련 단어 정렬을 위해 검색어, 사전 이름, 뜻 번호, 품사, 구문 표제어, 사용역 표시, 관련 단어가 백그라운드에서 AI 제공자에게 전송될 수 있습니다. |
| AI에 질문하기 | 단어, 질문, 질문에 포함한 선택 영역을 AI 제공자에게 보냅니다. |
| Refine 사용 | 해당 단어의 사전 본문 일부를 AI 제공자에게 보냅니다. 자동 재작성을 켜면 검색만 해도 백그라운드에서 전송될 수 있습니다. |
| 네이버, Merriam-Webster, Oxford Learner’s, Britannica 또는 Collins 선택 | 해당 사이트에 검색어를 보냅니다. Oxford와 Collins는 앱 종료 시까지 사이트 데이터를 따로 보관합니다. |
| 설정에서 Preload Naver on search 켜기 | 기본값은 꺼짐입니다. 검색 실행, 선택한 단어 조회, 사전 링크 또는 서비스로 조회할 때 네이버로 검색어를 미리 보냅니다. 입력 중이거나 기록이나 마지막 단어를 다시 열 때는 보내지 않습니다. |
| Search web 선택 | 기본 브라우저에서 선택한 문구를 Google로 검색합니다. 오프라인에서 요청한 검색은 재연결 후 열릴 수 있습니다. |
| Anki로 보내기 | 선택한 카드를 로컬 AnkiConnect로 보냅니다. 이후 동기화는 Anki 설정을 따릅니다. |

#### AI와 Refine

1. **Settings → AI reference**에서 신뢰하는 제공자만 켜세요. 요청에 실패하면 순서에 따라 다음 제공자에게 요청할 수 있습니다.
2. **Codex CLI** 또는 **Claude Code**는 해당 도구에서 직접 로그인하세요. **Anthropic API**를 쓰려면 **Anthropic model ID**에 계정에서 사용할 수 있는 모델 이름을 입력하고 키는 앱에서 키체인에 저장하세요. 앱 실행 환경에 `MACDICT_COMMUNITY_ANTHROPIC_MODEL`이 설정되어 있으면 이 값이 우선합니다.
3. **Test**는 실제 요청입니다. 모델을 호출하면 비용이 들거나 구독 한도가 차감될 수 있습니다. 채팅이나 이슈에 인증 정보를 올리지 마세요.
4. 영한사전에서 **attend**를 열고 **Your page → Refined → Rewrite this word**를 선택하세요. 규칙은 앱에 포함되어 있습니다. **Compare**에서 뜻풀이와 예문을 원문과 대조하세요. 난이도는 추정치입니다.

직접 요청할 때만 재작성하려면 **Rewrite new words automatically**를 꺼 두세요. 다른 AI 기능을 켜면 해당 기능은 백그라운드에서 실행될 수 있습니다.

#### Anki 설정

데스크톱 Anki에 **AnkiConnect**를 설치하고 Anki를 다시 연 상태로 두세요. MacDict 설정에서 덱을 확인하고 **Check Anki**를 누르세요. 기본 연결 주소는 `127.0.0.1:8765`입니다. Anki가 닫혀 있을 때 보낸 카드는 대기하다가 Anki를 다시 열면 전송될 수 있습니다.

| 덱 | 노트 유형 | 필드 |
| --- | --- | --- |
| Default | Basic | Front · Back |

노트 유형이나 필드 이름이 다르면 아래 데이터 폴더의 `anki.json`에서 `modelName`, `frontField`, `backField`를 수정하세요.

**로컬 데이터**의 기본 위치는 `~/Library/Application Support/MacDict Community/`입니다. 백업할 때는 앱을 먼저 종료하세요. 검색 기록, 메모, 카드, AI 결과와 캐시를 공개하지 마세요.

### 문제가 생겼을 때

| 증상 | 먼저 확인할 사항 |
| --- | --- |
| 검색 결과가 없음 | 사전 앱에서 같은 단어를 검색하세요. 다운로드가 끝나면 MacDict를 다시 열고 `./scripts/doctor.sh`를 실행하세요. |
| 빌드 실패 | 첫 컴파일 오류, `swift --version`, `xcrun --sdk macosx --show-sdk-path`를 확인하세요. |
| 설치 중단 | 실행 중인 앱을 정상 종료하세요. 설치 경로에 다른 앱이 있으면 그대로 두고 미리 보기를 사용하세요. |
| AI 사용 불가 | 제공자 설정, 로그인 여부와 실행 파일 경로를 확인하세요. 도구 감지 여부와 로그인 상태는 다릅니다. |

<details>
<summary><strong>로컬 진단 또는 문제 보고</strong></summary>

프로젝트 폴더에서 사전 목록을 확인하고 검색 결과에 활성화한 사전이 나오는지 살펴보세요.

```sh
swift run macdict-probe dicts
swift run macdict-probe lookup take
swift run macdict-probe lookup 학교
```

개발 환경을 확인할 때는 `swift build --product MacDict`와 `swift test`를 실행하세요. 문의할 때는 macOS와 Swift 버전, 사전 이름, 예시 검색어, 민감한 내용을 지운 짧은 오류만 공유하세요. 인증 정보, 개인 경로, 검색 기록, 사전 원문과 전체 로그는 제외하세요.

</details>

[한국어 처음으로 ↑](#한국어)　·　[English ↑](#set-up-macdict-community)　·　[한국어 소개](README-ko.md)
