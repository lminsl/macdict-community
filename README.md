> the limits of my language are the limits of my world
>
> — Paraphrased from Ludwig Wittgenstein, [*Tractatus Logico-Philosophicus* §5.6](https://people.umass.edu/klement/tlp/tlp-hyperlinked.html#p5.6OGD)

![MacDict Community](docs/cover.svg)

<p align="center">
  <a href="#한국어"><strong>한국어</strong></a>　·　<a href="SETUP.md#한국어">설치 안내</a>　·　<a href="#read--keep"><strong>English</strong></a>　·　<a href="SETUP.md">Setup guide</a>
</p>

I use MacDict to read English through Korean and decide which meanings are worth keeping. The dictionaries on your Mac work offline.

저는 영어를 읽다 궁금한 표현이 나오면 한국어로 먼저 감을 잡고, 다시 쓰고 싶은 뜻만 남깁니다. Mac에 내려받은 사전은 오프라인에서도 쓸 수 있어요.

| Setup · 설치 방법 | English | 한국어 |
| --- | --- | --- |
| **Finder** | [Download ZIP](https://github.com/lminsl/macdict-community/archive/refs/heads/main.zip) → [Open Setup.command](#with-finder) | [ZIP 다운로드](https://github.com/lminsl/macdict-community/archive/refs/heads/main.zip) → [설치 메뉴 열기](#시작하기) |
| **AI agent** | [Copy the setup prompt](#with-an-ai-coding-agent) | [설치 요청문 복사하기](#ai-에이전트로-설치하기) |
| **Terminal** | [Build a preview](#with-terminal) | [터미널 명령어 보기](SETUP.md#빌드와-설치) |

## Read · Keep

Wittgenstein asks how the limits of what we can meaningfully say relate to the limits of the world we can describe. When I read in English, I ask myself a more practical question. *How precisely can I explain this sentence?* The diagram shows what I aim for with MacDict.

![High-resolution vocabulary + perfect grammar → perfect understanding of a phrase → perfect understanding of a sentence](docs/meaning-tree.svg)

> The plane took off at noon.
>
> Her bakery took off after a local review.

**Read.** I start with a short Korean gloss. *이륙하다* fits the plane. *갑자기 인기를 얻다* gives me a foothold for the bakery. I keep the gloss short so I can return to the sentence before I lose the thread.

Then I check the English definition. Could I say the bakery *took off* the day it opened, even if nobody came in? Opening the doors alone wouldn’t do it. Here, *take off* means to start doing well very quickly. That’s what I mean by **high-resolution vocabulary** — being able to tell similar meanings apart.

Now I read the whole sentence again. *Took* is the past tense of *take* in the phrasal verb *take off*. *After* tells me the review came first. Did it cause the bakery’s success? The sentence leaves that open.

**Keep.** I ask myself, *Will I want to use this meaning again?* If so, I put the bakery sentence on one card, look away from the entry and explain that one use in my own words. Writing the card is the part that helps me learn. If I’m unsure, I can compare an AI explanation with the original before I try again.

[Try it yourself](SETUP.md#first-lookup) · [한국어로 읽기](#한국어)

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
After setup, offer one short practice round. If I agree, give me a fresh
sentence with “take off” and wait for my interpretation before giving a hint.
Let me decide whether to write a card. Leave the wording to me.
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

### Read · Keep — 읽고, 내 말로 남기기

비트겐슈타인은 우리가 의미 있게 말할 수 있는 범위와 우리가 묘사할 수 있는 세계의 범위가 어떻게 맞닿아 있는지 묻습니다. 저는 영어를 읽을 때 조금 더 작은 질문을 던져요. *이 문장을 내 말로 얼마나 정확하게 설명할 수 있을까?* 아래 그림은 제가 MacDict로 공부할 때 지향하는 목표입니다.

![정교한 어휘력 + 완벽한 문법 지식 → 구의 의미를 온전히 이해하기 → 문장의 의미를 온전히 이해하기](docs/meaning-tree.svg)

> The plane took off at noon.
>
> Her bakery took off after a local review.

**읽기.** 저는 영한사전에서 짧은 풀이를 먼저 봅니다. 비행기라면 *이륙하다*, 빵집이라면 *갑자기 인기를 얻다* 정도로 감을 잡아요. 짧게 보는 이유는 문장에서 무엇이 궁금했는지 잊기 전에 다시 그 문장으로 돌아가고 싶어서예요.

그다음엔 영영사전으로 뜻의 경계를 확인합니다. 빵집이 문을 연 날 손님이 한 명도 없었어도 *took off*라고 할 수 있을까요? 문을 열었다는 사실만으로는 부족해요. 여기서는 장사가 갑자기 잘되기 시작했다는 뜻이니까요. 제가 말하는 **정교한 어휘력**은 이렇게 비슷한 뜻의 차이를 구별하는 힘이에요.

이제 문장 전체를 다시 읽어 봅니다. *took*은 구동사 *take off*에서 *take*가 과거형으로 바뀐 거예요. *after*를 보면 후기가 먼저 나왔다는 걸 알 수 있어요. 그 후기 덕분에 장사가 잘됐을까요? 이 문장만으로는 알 수 없습니다.

**남기기.** ‘이 뜻을 다시 써 볼 일이 있을까?’ 하고 스스로에게 물어봅니다. 그럴 것 같으면 카드 한 장을 만들어요. 앞면에 빵집 문장을 적고, 사전에서 눈을 뗀 뒤 뒷면에 이 문장에서의 뜻 하나만 제 말로 풀어 써요. 제게는 이렇게 직접 써 보는 시간이 곧 공부입니다. 헷갈리면 AI의 설명을 원문과 대조해 보고 다시 제 말로 써 봅니다.

[직접 연습해 보기](SETUP.md#첫-검색) · [설치 안내](SETUP.md#한국어)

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
설치가 끝나면 짧게 연습해 볼지 물어봐 줘. 내가 원하면 take off가 들어간
새 문장 하나를 보여 주고, 내가 뜻을 설명할 때까지 힌트나 정답을 말하지 마.
카드를 만들지는 내가 정하고, 문구도 직접 쓸게.
```

### 처음 검색해 보기

**⌘K**를 누르고 **take**를 입력한 뒤 **Return**을 누르세요. **English**를 선택하면 영영사전이, **Korean–English**를 선택하면 영한사전이 열립니다. 구동사를 찾아 메모하거나 뜻을 가리고 복습해 보세요. 검색 기록에서 단어를 다시 열고 원하는 카드만 Anki로 보낼 수도 있습니다.

**선택 기능과 개인정보**

Naver나 Merriam-Webster 탭을 선택하면 검색어가 해당 사이트로 전송됩니다. AI와 자동 재작성은 기본적으로 꺼져 있습니다. AI 제공자를 켜면 난이도 표시와 관련 단어 추천을 위해 백그라운드 요청이 시작될 수 있습니다. **Refine**은 사전 본문 일부를 AI 제공자에게 보내 뜻과 한영 예문을 정리합니다. 결과를 원문과 나란히 비교할 수 있습니다.

[개인정보 안내](SETUP.md#선택-기능과-개인정보) · [문제가 생겼을 때](SETUP.md#문제가-생겼을-때)

## License / 라이선스

[MIT License](LICENSE) applies to the code. Dictionary data and third-party content belong to their respective owners. No dictionaries, AI subscriptions or API keys are bundled.

이 저장소의 코드에는 [MIT 라이선스](LICENSE)가 적용됩니다. 사전과 외부 콘텐츠의 권리는 각 권리자에게 있으며, 사전 데이터·AI 구독·API 키는 포함되지 않습니다.
