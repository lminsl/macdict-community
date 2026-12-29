# Set up MacDict Community

[한국어](#한국어) · [Overview](README.md) · [Agent instructions](AGENTS.md)

These steps build the app on your Mac. No AI account, Anki installation or administrator access is needed to run the app. Installing Apple’s developer tools may require administrator approval.

## Requirements

Use **macOS 14 or later** and **Swift 6**. Check your Mac in Terminal.

```sh
sw_vers -productVersion
xcode-select -p
swift --version
```

If the developer tools are missing, run `xcode-select --install`, complete Apple’s installer and repeat those checks. If Swift is older than 6, update Xcode or its Command Line Tools. A browser or a Linux development environment cannot provide the macOS dictionary service.

1. Open **Dictionary** in Spotlight. Choose **Dictionary → Settings** (⌘,).
2. Enable at least one source from the table below. Names may vary with the macOS language. Wait for downloads to finish.
3. Verify that the sample word opens in Dictionary itself. If you want Refine, enable **both** Korean–English New Ace and New Oxford American Dictionary.

| What you want | Source in Dictionary | MacDict label | Try |
| --- | --- | --- | --- |
| English explanations | New Oxford American Dictionary | English | take |
| Korean translations of English words | Korean–English New Ace | Korean–English | attend |
| Definitions in Korean | Korean New Ace | Korean | 학교 |

MacDict uses the macOS DictionaryServices record interface, including undocumented functions. Availability and entry layout can change between system releases. The app does not install dictionaries.

## Install and verify

For a guided menu in Finder, review and double-click `Setup.command` from the extracted project. Choose **1** for a preview, **2** to install, or **0** to cancel. A blank answer cancels. The menu asks separately before launching. If Finder blocks the downloaded command, use the Terminal workflow below from a fresh clone.

If you already have a Git checkout, open its root directory in Terminal and skip the clone. Otherwise run the following commands.

```sh
git clone https://github.com/lminsl/macdict-community.git
cd macdict-community
```

Review `scripts/doctor.sh` and `scripts/setup.sh`. The doctor checks local tools and dictionary availability. It reports optional CLI tools without signing in. A successful check can still list a missing dictionary.

```sh
./scripts/doctor.sh
```

Choose **one** path. Both build a locally signed app. Neither launches it automatically.

**Preview in this checkout**

```sh
./scripts/setup.sh
app="build/MacDict.app"
```

**Install for this macOS user** — quit any running copy first. The installer keeps backups of prior compatible installations in `~/Library/Application Support/MacDict Community/Backups/`.

```sh
./scripts/setup.sh --install
app="$HOME/Applications/MacDict Community.app"
```

In the same Terminal window, after the chosen command succeeds, verify the signature and open the app.

```sh
codesign --verify --deep --strict "$app"
open "$app"
```

A valid local signature checks bundle integrity. It does not mean Apple has notarized the build. If verification fails, stop and inspect the build error. Do not disable Gatekeeper.

**First lookup.** Press **⌘K**, type **take**, press **Return** and select a local result. Look for **take off** among the phrasal verbs. If you enabled only the Korean dictionary, try **학교** instead. Press **⌘Y** to revisit searches. Use **Settings → Pause history** to stop recording new lookups.

## Optional features

**AI.** Providers and automatic rewriting start disabled. Open **Settings** (⌘,) → **AI reference**. Choose only providers you trust. Sign in to Codex CLI or Claude Code separately, or fill in **Anthropic model ID** with a model available to your account and save your API key to Keychain in the app. If set in the app’s environment, `MACDICT_COMMUNITY_ANTHROPIC_MODEL` takes precedence. Never put keys in an issue or chat. **Test** makes a real request. Providers can charge for use or consume a subscription quota. If more than one provider is enabled, an unsuccessful request can go to the next one.

| Feature | What can leave the Mac |
| --- | --- |
| Difficulty dots and related-word ranking | Background requests can include the headword, dictionary, sense identifiers, phrase headings, register labels and related words. |
| AI reference | The word, question and any included selection. |
| Refine | Local English and Korean–English dictionary excerpts for the word. Enabling automatic rewriting lets a lookup trigger this in the background. |
| Naver and Merriam-Webster | Selecting the site tab sends the submitted query to that service. Naver tries the first matching dictionary entry and may show search results. |
| Search web | Your selected text opens in Google Search in the default browser. An offline request can open after reconnection. |
| Anki | Cards you choose to send go to AnkiConnect on your Mac. Your Anki sync settings govern further syncing. |

To try **Refine**, open **attend** in Korean–English, open **Your page → Refined**, then choose **Rewrite this word**. The rules are included with the app. Use **Compare** to check the AI result against the original. Treat difficulty levels, glosses and examples as estimates. Leave **Rewrite new words automatically** off if you prefer to request each rewrite yourself.

**Anki.** Install AnkiConnect in desktop Anki, restart Anki and leave it open. MacDict uses `127.0.0.1:8765`. In MacDict Settings, confirm the deck and choose **Check Anki** before sending anything. The default mapping expects the **Default** deck and **Basic** note type with **Front** and **Back** fields. If your note type or fields have localized names, adjust `modelName`, `frontField` and `backField` in `anki.json` in the data folder below. Cards can stay queued while Anki is closed and send when it becomes available.

**Local files.** The default data folder is `~/Library/Application Support/MacDict Community/`. It can contain lookup history, notes, cards, generated entries and caches. Quit the app before copying this folder as a backup. Keep it out of source control and support reports.

## Troubleshooting

Run these from the checkout. The probe runs a local dictionary lookup without launching the app. Use a sample term and keep raw entry text private.

```sh
swift run macdict-probe dicts
swift run macdict-probe lookup take
swift run macdict-probe lookup 학교
```

- **No match.** Check for an actual result group, then try the same word in Dictionary. Finish the download, quit and reopen MacDict, and run the doctor again.
- **Build failed.** Check the first compiler error, the Swift version and `xcrun --sdk macosx --show-sdk-path`. For a development check run `swift build --product MacDict` and `swift test`.
- **Install stopped.** Quit the running copy normally. If another bundle already occupies the destination, keep it and use the preview instead.
- **AI unavailable.** Check the provider toggle, login and executable path in Settings. A CLI found on PATH may still need authentication. Skip live tests unless you intend to send a request.
- **Reporting an issue.** Include the macOS and Swift versions, affected source, a reproducible sample word and a short redacted error. Omit credentials, personal paths, history, full dictionary entries and raw logs.

## 한국어

### 준비

**macOS 14 이상**과 **Swift 6**이 필요합니다. 터미널에서 `sw_vers -productVersion`, `xcode-select -p`, `swift --version`으로 확인하세요. 개발 도구가 없다면 `xcode-select --install`을 실행해 Apple 설치 절차를 마칩니다. Swift가 6보다 낮으면 개발 도구를 업데이트하세요.

Spotlight에서 **사전**을 열고 **사전 → 설정**(⌘,)에서 원하는 사전을 켜세요. 다운로드가 끝난 뒤 사전 앱에서 직접 검색해 보세요.

| 원하는 기능 | 켤 사전 | MacDict 표시 | 예시 |
| --- | --- | --- | --- |
| 영어 풀이 | New Oxford American Dictionary | English | take |
| 영어 단어의 한국어 뜻 | 뉴에이스 영한사전 | Korean–English | attend |
| 한국어 풀이 | 뉴에이스 국어사전 | Korean | 학교 |

Refine을 쓰려면 영한사전과 영영사전을 모두 켜세요. MacDict는 macOS의 비공개 사전 인터페이스도 사용하므로 운영체제 버전에 따라 표시 방식이나 지원 여부가 달라질 수 있습니다.

### 빌드와 설치

Finder에서 압축을 푼 프로젝트의 `Setup.command`를 확인한 뒤 두 번 클릭해도 됩니다. 미리 보기는 **1**, 설치는 **2**, 취소는 **0** 또는 빈 입력입니다. 실행 여부는 마지막에 따로 묻습니다. Finder에서 차단되면 보안 설정을 바꾸지 말고 아래처럼 터미널에서 새로 복제하세요.

이미 Git으로 복제한 저장소가 있다면 해당 폴더로 이동하고 처음 두 줄은 건너뛰세요. 실행 전에 스크립트를 읽어 보세요.

```sh
git clone https://github.com/lminsl/macdict-community.git
cd macdict-community
./scripts/doctor.sh
```

진단 결과에서 사전 활성화 여부를 확인하세요. AI 도구나 Anki는 없어도 됩니다. 아래 두 방법 중 하나만 선택하세요.

**미리 보기**

```sh
./scripts/setup.sh
app="build/MacDict.app"
```

**내 응용 프로그램 폴더에 설치** — 실행 중인 앱은 먼저 정상 종료하세요. 설치 프로그램은 기존 호환 버전을 `~/Library/Application Support/MacDict Community/Backups/`에 백업합니다.

```sh
./scripts/setup.sh --install
app="$HOME/Applications/MacDict Community.app"
```

빌드가 성공하면 같은 터미널 창에서 서명을 확인하고 앱을 엽니다. 로컬 서명과 Apple 공증은 다릅니다. 확인이 실패하면 오류를 점검하고 macOS 보안 설정을 끄지 마세요.

```sh
codesign --verify --deep --strict "$app"
open "$app"
```

**첫 검색** — **⌘K**를 누르고 **take**를 입력한 뒤 **Return**을 누르세요. **English**에서 구동사 **take off**를 찾아보세요. 국어사전만 켰다면 **학교**를 검색하세요. 검색 기록은 **⌘Y**로 열고 **Settings → Pause history**에서 새 기록 저장을 멈출 수 있습니다.

### 선택 기능과 개인정보

- **AI** — 처음에는 제공자와 자동 재작성이 꺼져 있습니다. **Settings**(⌘,) → **AI reference**에서 원하는 제공자만 켜세요. Codex CLI와 Claude Code는 해당 도구에서 직접 로그인하세요. Anthropic API를 사용하려면 **Anthropic model ID**에 계정에서 쓸 수 있는 모델 이름을 입력하고 키는 앱 안에서 키체인에 저장하세요. **Test**는 실제 요청이며 요금이나 사용량이 발생할 수 있습니다. 제공자를 여러 개 켜면 실패한 요청이 다음 제공자로 넘어갈 수 있습니다.
- **난이도와 관련 단어** — AI를 켜면 검색어, 사전 이름, 뜻 번호, 구문 표제어, 사용역 표시, 관련 단어가 백그라운드로 전송될 수 있습니다. AI에 질문하면 질문과 단어, 포함한 선택 영역도 전송됩니다.
- **Refine** — 영한사전에서 **attend**를 연 뒤 **Your page → Refined → Rewrite this word**를 선택하세요. 규칙은 앱에 포함되어 있습니다. 영한·영영사전 본문 일부가 AI 제공자에게 전송됩니다. **Compare**에서 원문과 결과를 대조하세요. 직접 요청할 때만 전송하려면 **Rewrite new words automatically**를 꺼 두세요.
- **온라인 사전** — Naver나 Merriam-Webster 탭을 선택하면 검색어를 해당 사이트로 보냅니다. Naver에서 첫 사전 항목을 찾지 못하면 검색 결과가 표시될 수 있습니다. **Search web**을 누르면 선택한 문구를 기본 브라우저에서 Google로 검색합니다. 오프라인에서 요청한 검색은 재연결 후 열릴 수 있습니다.
- **Anki** — 데스크톱 Anki에 AnkiConnect를 설치하고 재시작하세요. MacDict 설정에서 **Check Anki**로 연결을 확인하세요. 기본 설정은 **Default** 덱과 **Basic** 노트 유형의 **Front**, **Back** 필드입니다. 노트 유형이나 필드 이름이 다르면 아래 데이터 폴더의 `anki.json`에서 `modelName`, `frontField`, `backField`를 수정하세요. 전송을 선택한 카드만 로컬 AnkiConnect로 보내며, 대기 중인 카드는 Anki를 다시 열 때 전송될 수 있습니다.
- **로컬 데이터** — 검색 기록, 메모, 카드, AI 결과와 캐시는 기본적으로 `~/Library/Application Support/MacDict Community/`에 저장됩니다. 백업할 때는 앱을 먼저 종료하세요. 이 폴더나 인증 정보를 공개하지 마세요.

### 문제가 생겼을 때

`swift run macdict-probe dicts`로 사전 목록을, `swift run macdict-probe lookup take`로 실제 검색 결과를 확인하세요. 결과가 없으면 사전 앱의 다운로드가 끝났는지 확인한 뒤 MacDict를 다시 여세요. 빌드가 실패하면 첫 오류와 Swift 버전을 확인하세요. 설치 경로에 다른 앱이 있다면 덮어쓰지 말고 미리 보기를 사용하세요. 문의할 때는 macOS와 Swift 버전, 사전 이름, 예시 검색어, 민감한 내용을 지운 짧은 오류만 공유하세요.
