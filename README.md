![MacDict Community](docs/cover.svg)

<p align="center">
  <a href="#한국어"><strong>한국어</strong></a>　·　<a href="SETUP.md#한국어">설치 안내</a>　·　<a href="#start-here"><strong>English</strong></a>　·　<a href="SETUP.md">Setup guide</a>
</p>

Look up **take**, follow **take off** to the meaning you need, and turn it into a study card. MacDict Community brings your Mac’s English and Korean dictionaries together in one offline reader.

**take**를 찾다가 **take off**가 궁금해지면 같은 화면에서 뜻을 확인하고 복습 카드로 남겨 보세요. Mac에 내려받은 영영·영한·국어사전을 인터넷 없이 함께 볼 수 있습니다.

| Setup · 설치 방법 | English | 한국어 |
| --- | --- | --- |
| **Finder** | [Download ZIP](https://github.com/lminsl/macdict-community/archive/refs/heads/main.zip) → [Open Setup.command](#with-finder) | [ZIP 다운로드](https://github.com/lminsl/macdict-community/archive/refs/heads/main.zip) → [설치 메뉴 열기](#시작하기) |
| **AI agent** | [Copy the setup prompt](#with-an-ai-coding-agent) | [설치 요청문 복사하기](#ai-에이전트로-설치하기) |
| **Terminal** | [Build a preview](#with-terminal) | [터미널 명령어 보기](SETUP.md#빌드와-설치) |

## Start here

You’ll need **macOS 14 or later**, [Swift 6](SETUP.md#requirements) and at least one supported dictionary. The download contains source code. Your Mac builds the app locally.

Open **Dictionary → Settings** (⌘,), choose your dictionaries and let them finish downloading.

| To read | Enable in Dictionary | Try |
| --- | --- | --- |
| English definitions | New Oxford American Dictionary | **take** |
| Korean translations of English words | Korean–English New Ace | **attend** |
| Korean definitions | Korean New Ace | **학교** |

### With Finder

1. Unzip the [source from GitHub](https://github.com/lminsl/macdict-community), review the scripts and double-click **Setup.command**.
2. Choose **1** to preview, **2** to install in your Applications folder, or **0** to cancel.
3. Type **y** to launch. If macOS blocks the script, keep security protections on and use [Terminal](#with-terminal).

### With an AI coding agent

Paste this into a coding agent running on your Mac. The [agent guide](AGENTS.md) covers setup without enabling AI inside the app.

```text
Help me set up https://github.com/lminsl/macdict-community on this Mac.
Read AGENTS.md and SETUP.md. Check my Mac and dictionaries.
Explain anything missing, then ask whether to build a preview or install
in my Applications folder. Verify a local lookup for “take” or “학교”.
Leave AI, online searches and Anki off. Never ask for credentials in chat.
```

### With Terminal

Clone the source, review the [check](scripts/doctor.sh) and [build](scripts/setup.sh) scripts, then run them to open a preview.

```sh
git clone https://github.com/lminsl/macdict-community.git
cd macdict-community
./scripts/doctor.sh
./scripts/setup.sh
open build/MacDict.app
```

[Install and verify](SETUP.md#install-and-verify) · [Troubleshooting](SETUP.md#troubleshooting)

### Your first lookup

Press **⌘K**, enter **take** and press **Return**. Choose **English** for Oxford or **Korean–English** for New Ace. Follow a phrase, add a note, or hide the meaning to test yourself. Revisit words in History and send selected cards to Anki if you choose.

**Optional connections.** Naver and Merriam-Webster receive the search term when you choose their tabs. AI providers and automatic rewriting start off. Enabling a provider can start background requests for difficulty ratings and related words. You can also ask questions or use **Refine** to compare reorganized meanings and bilingual examples with the original. Refine sends dictionary excerpts to the provider. [See what leaves your Mac](SETUP.md#optional-features).

## 한국어

### 시작하기

**macOS 14 이상**, [Swift 6](SETUP.md#준비), 지원 사전 한 종류 이상이 필요합니다. 이 저장소에는 소스 코드가 들어 있고, 설치할 때 내 Mac에서 앱을 빌드합니다.

**사전 → 설정**(⌘,)에서 필요한 사전을 켜고 다운로드가 끝날 때까지 기다리세요. 영어 풀이는 **New Oxford American Dictionary**, 영어 단어의 한국어 뜻은 **뉴에이스 영한사전**, 한국어 풀이는 **뉴에이스 국어사전**에서 볼 수 있습니다.

1. [ZIP 파일](https://github.com/lminsl/macdict-community/archive/refs/heads/main.zip)의 압축을 풀고 스크립트를 확인한 뒤 **Setup.command**를 두 번 클릭하세요.
2. **1**은 미리 보기, **2**는 내 응용 프로그램 폴더에 설치, **0**은 취소입니다.
3. 앱을 열려면 **네**를 입력하세요. 실행이 차단되면 보안 설정을 그대로 두고 [터미널 설치 방법](SETUP.md#빌드와-설치)을 따라 하세요.

### AI 에이전트로 설치하기

Mac에서 실행 중인 코딩 에이전트에 아래 문장을 붙여 넣으세요. [에이전트용 안내](AGENTS.md#한국어)에 따라 설치하며, 앱의 AI 기능은 켜지 않아도 됩니다.

```text
https://github.com/lminsl/macdict-community 를 이 Mac에 설치하도록 도와줘.
AGENTS.md와 SETUP.md를 먼저 읽고 Mac과 사전 설정을 확인해 줘.
부족한 조건을 설명한 뒤 미리 보기만 할지 내 응용 프로그램 폴더에 설치할지 물어봐 줘.
로컬 사전에서 take 또는 학교가 검색되는지 확인해 줘.
AI, 온라인 검색, Anki는 켜지 말고 채팅에 인증 정보를 요청하지 마.
```

### 처음 검색해 보기

**⌘K**를 누르고 **take**를 입력한 뒤 **Return**을 누르세요. **English**를 선택하면 영영사전이, **Korean–English**를 선택하면 영한사전이 열립니다. 구동사를 찾아 메모하거나 뜻을 가리고 복습해 보세요. 검색 기록에서 단어를 다시 열고 원하는 카드만 Anki로 보낼 수도 있습니다.

**선택 기능과 개인정보**

Naver나 Merriam-Webster 탭을 선택하면 검색어가 해당 사이트로 전송됩니다. AI와 자동 재작성은 기본적으로 꺼져 있습니다. AI 제공자를 켜면 난이도 표시와 관련 단어 추천을 위해 백그라운드 요청이 시작될 수 있습니다. **Refine**은 사전 본문 일부를 AI 제공자에게 보내 뜻과 한영 예문을 정리합니다. 결과를 원문과 나란히 비교할 수 있습니다.

[개인정보 안내](SETUP.md#선택-기능과-개인정보) · [문제가 생겼을 때](SETUP.md#문제가-생겼을-때)

## License / 라이선스

[MIT License](LICENSE) applies to the code. Dictionary data and third-party content belong to their respective owners. No dictionaries, AI subscriptions or API keys are bundled.

이 저장소의 코드에는 [MIT 라이선스](LICENSE)가 적용됩니다. 사전과 외부 콘텐츠의 권리는 각 권리자에게 있으며, 사전 데이터·AI 구독·API 키는 포함되지 않습니다.
