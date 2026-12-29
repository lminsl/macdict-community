# MacDict Community

[한국어](#한국어) · [Setup / 설치 안내](SETUP.md) · [AI agent guide / AI 에이전트 안내](AGENTS.md)

A native macOS dictionary for people studying English and Korean. Look up **take**, jump to **take off**, and keep a note or practice a meaning without leaving the entry.

MacDict reads the dictionaries you enable in Apple’s Dictionary app. It supports New Oxford American Dictionary, Korean–English New Ace and Korean New Ace. Local lookup works offline once the dictionaries are downloaded. The project includes app source, not dictionary data or a prebuilt app.

- **Read** an entry, follow phrases, compare meanings and revisit your history.
- **Study** with local notes, cards and self-tests. Export selected cards to Anki if you use it.
- **Look online** by choosing Naver or Merriam-Webster for the submitted search.
- **Use AI optionally** for difficulty estimates, questions and Refine. Refine reorganizes New Ace meanings and bilingual examples. You can compare the result with the original.

## Start here

You need **macOS 14 or later**, **Swift 6** and at least one supported dictionary. Open **Dictionary → Settings** (⌘,) and enable the dictionaries you want. Wait for their downloads to finish. For English explanations and Korean translations together, enable both New Oxford American Dictionary and Korean–English New Ace.

### With Finder

Choose **Code → Download ZIP** on [GitHub](https://github.com/lminsl/macdict-community), unzip it and review the setup scripts. Double-click **Setup.command**. Choose **1** to build a preview, **2** to install for your account, or **0** to cancel. Type **y** to open the app when asked. If Finder blocks the script, use the [Terminal steps](#with-terminal) from a fresh clone. Keep macOS security protections enabled.

### With an AI coding agent

Give an agent running on your Mac this prompt. The agent helps install the app. It does not need access to an AI provider inside MacDict.

> Help me set up MacDict Community from https://github.com/lminsl/macdict-community. Read AGENTS.md and SETUP.md first. Check my Mac and dictionaries, explain anything missing, then ask whether I want a local build or an installation in my Applications folder. Verify a local lookup for “take”. Leave AI, online lookups and Anki alone unless I opt in. Never ask me to paste credentials.

### With Terminal

If `git` or `swift` is missing, follow [the toolchain steps](SETUP.md#requirements) first. Review the scripts before running them.

```sh
git clone https://github.com/lminsl/macdict-community.git
cd macdict-community
./scripts/doctor.sh
./scripts/setup.sh
open build/MacDict.app
```

Press **⌘K**, type **take**, then press **Return**. Select **English** for Oxford or **Korean–English** for New Ace. Try **학교** for Korean. To install a copy in your own Applications folder, quit the preview and follow [Install and verify](SETUP.md#install-and-verify).

**Privacy.** AI providers and automatic rewriting start off. Enabling a provider can start background requests. Refine sends dictionary excerpts to the enabled provider. Online tabs send the submitted term to the selected site. See [what leaves your Mac](SETUP.md#optional-features) before opting in.

## 한국어

MacDict Community는 영어와 한국어를 공부할 때 쓰는 macOS 사전 앱입니다. **take**를 검색해 **take off**의 뜻을 찾아보고, 같은 화면에서 메모를 남기거나 뜻을 가리고 복습할 수 있습니다.

macOS 사전 앱에서 활성화한 **New Oxford American Dictionary**, **뉴에이스 영한·한영사전**, **뉴에이스 국어사전**을 읽습니다. 사전 다운로드가 끝나면 인터넷 없이도 검색할 수 있습니다. 이 저장소는 소스 코드를 제공합니다. 사전 원문과 설치용 앱은 포함하지 않습니다.

- **읽기** — 구문과 구동사를 찾아보고 검색 기록에서 단어를 다시 엽니다.
- **복습** — 메모와 카드를 만들고 뜻을 가려 연습합니다. 원하는 카드는 Anki로 보낼 수 있습니다.
- **온라인 사전** — 검색한 뒤 Naver 또는 Merriam-Webster 탭을 선택해 해당 사이트에서 같은 단어를 봅니다.
- **AI 기능** — 필요할 때 난이도 표시, 질문, Refine을 사용할 수 있습니다. Refine으로 정리한 뉴에이스의 뜻과 한영 예문을 원문과 대조할 수 있습니다.

### 시작하기

**macOS 14 이상**, **Swift 6**, 지원 사전 한 종류 이상이 필요합니다. **사전 → 설정**(⌘,)에서 원하는 사전을 켜고 다운로드가 끝날 때까지 기다리세요. 영어 풀이와 한국어 뜻을 함께 보려면 옥스퍼드 영영사전과 뉴에이스 영한사전을 모두 켜세요.

**Finder에서 설치하려면** [GitHub](https://github.com/lminsl/macdict-community)에서 **Code → Download ZIP**을 선택하세요. 압축을 풀고 설치 스크립트를 확인한 뒤 **Setup.command**를 두 번 클릭하세요. **1**은 미리 보기, **2**는 내 계정에 설치, **0**은 취소입니다. 설치 후 앱을 열려면 **네**를 입력하세요. Finder가 실행을 막으면 보안 설정을 바꾸지 말고 아래 터미널 방법을 사용하세요.

**AI 코딩 에이전트로 설치하려면** Mac에서 실행 중인 에이전트에 아래 문장을 보내세요. 앱 안의 AI 기능을 켤 필요는 없습니다.

> https://github.com/lminsl/macdict-community 에서 MacDict Community 설치를 도와줘. 먼저 AGENTS.md와 SETUP.md를 읽고 내 Mac과 사전 설정을 확인해 줘. 부족한 조건을 설명한 뒤 빌드만 할지 내 응용 프로그램 폴더에 설치할지 물어봐 줘. 로컬 사전에서 take가 검색되는지 확인해 줘. 내가 원한다고 할 때만 AI, 온라인 검색, Anki를 사용해 줘. 인증 정보는 채팅에 요구하지 마.

**터미널로 직접 설치하려면** 위의 [Terminal 명령](#with-terminal)을 순서대로 실행하세요. 앱에서 **⌘K**를 누르고 **take**를 입력한 뒤 **Return**을 누릅니다. **English**를 선택하면 옥스퍼드 영영사전이, **Korean–English**를 선택하면 뉴에이스 영한사전이 열립니다. 국어사전에서는 **학교**를 검색해 보세요.

**개인정보** — AI 제공자와 자동 재작성은 처음에는 꺼져 있습니다. 제공자를 켜면 백그라운드 요청이 시작될 수 있습니다. Refine은 사전 본문 일부를 AI 제공자에게 보내며, 온라인 사전 탭은 검색어를 해당 사이트에 전송합니다. [한국어 설치 및 개인정보 안내](SETUP.md#한국어)를 확인하세요.

## License / 라이선스

The [MIT License](LICENSE) covers the code in this repository. Apple’s dictionaries and third-party content stay with their respective owners. No dictionary databases, AI subscriptions or API keys are included.

이 저장소의 코드는 [MIT 라이선스](LICENSE)로 배포합니다. 사전 데이터와 외부 서비스의 콘텐츠는 각 권리자에게 속합니다. 사전 데이터베이스, AI 서비스 구독, API 키는 포함되어 있지 않습니다.
