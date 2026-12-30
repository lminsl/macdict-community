> The limits of my language mean the limits of my world.
>
> — Ludwig Wittgenstein, [*Tractatus Logico-Philosophicus* §5.6](https://people.umass.edu/klement/tlp/tlp-hyperlinked.html#p5.6OGD)

<p align="center">
  <a href="README.md">English</a>　·　<strong>한국어</strong>　·　<a href="#시작하기">시작하기</a>　·　<a href="SETUP.md#한국어">설치 안내</a>
</p>

![MacDict Community](docs/cover.svg)

MacDict Community는 Mac에 내려받은 영영사전과 영한사전, 국어사전을 한곳에서 볼 수 있는 macOS 앱입니다. 인터넷 없이도 구동사의 뜻을 찾아보고, 내 말로 메모를 남기고, 뜻을 가려 가며 복습할 수 있습니다.

[소스 코드 다운로드](https://github.com/lminsl/macdict-community/archive/refs/heads/main.zip)　·　[AI 에이전트로 설치하기](#ai-에이전트로-설치하기)　·　[터미널에서 빌드하기](#터미널에서-빌드하기)

## 읽고, 내 말로 남기기

비트겐슈타인은 우리가 의미 있게 말할 수 있는 범위와 우리가 묘사할 수 있는 세계의 범위가 어떻게 맞닿아 있는지 묻습니다. 저는 영어를 읽을 때 조금 더 구체적인 질문을 던져요. *이 문장을 내 말로 얼마나 정확하게 설명할 수 있을까?* 아래 그림은 제가 MacDict로 공부할 때 지향하는 목표입니다.

![정교한 어휘력 + 완벽한 문법 지식 → 구의 의미를 온전히 이해하기 → 문장의 의미를 온전히 이해하기](docs/meaning-tree.svg)

> The plane took off at noon.
>
> Her bakery took off after a local review.

**읽기.** 저는 영한사전에서 짧은 풀이를 먼저 봅니다. 비행기라면 *이륙하다*, 빵집이라면 *갑자기 인기를 얻다* 정도로 감을 잡아요. 그래야 문장에서 무엇이 궁금했는지 잊기 전에 다시 그 문장으로 돌아갈 수 있거든요.

그다음엔 영영사전으로 뜻의 경계를 확인합니다. 빵집이 문을 연 날 손님이 한 명도 없었어도 *took off*라고 할 수 있을까요? 문을 열었다는 사실만으로는 부족해요. 여기서는 장사가 갑자기 잘되기 시작했다는 뜻이니까요. 제가 말하는 **정교한 어휘력**은 이렇게 비슷한 뜻의 차이를 구별하는 힘이에요.

이제 문장 전체를 다시 읽어 봅니다. *took*은 구동사 *take off*에서 *take*가 과거형으로 바뀐 거예요. *after*를 보면 후기가 먼저 나왔다는 걸 알 수 있어요. 그 후기 덕분에 장사가 잘됐을까요? 이 문장만으로는 알 수 없습니다.

**남기기.** ‘이 뜻을 다시 써 볼 일이 있을까?’ 하고 스스로에게 물어봅니다. 그럴 것 같으면 카드 한 장을 만들어요. 빵집 문장을 적고 사전에서 눈을 뗀 뒤, 이 문장에서 쓰인 뜻 하나만 제 말로 풀어 써요. 제게는 이렇게 직접 써 보는 시간이 곧 공부입니다. 헷갈리면 AI의 설명을 원문과 대조해 보고 다시 제 말로 써 봅니다.

[직접 연습해 보기](SETUP.md#첫-검색)

## 시작하기

**macOS 14 이상**, [Swift 6](SETUP.md#준비), 지원 사전 한 종류 이상이 필요합니다. 내려받은 소스 코드로 내 Mac에서 앱을 빌드합니다.

**사전 → 설정**(<kbd>⌘</kbd> <kbd>,</kbd>)에서 원하는 사전을 켜고 다운로드가 끝날 때까지 기다리세요.

| 원하는 기능 | 켤 사전 | 예시 |
| --- | --- | --- |
| 영어 풀이 | New Oxford American Dictionary | **take** |
| 영어 단어의 한국어 뜻 | 뉴에이스 영한사전 | **attend** |
| 한국어 풀이 | 뉴에이스 국어사전 | **학교** |

아래 세 가지 방법 중 하나만 선택하세요.

### Finder에서 설치하기

1. [ZIP 파일](https://github.com/lminsl/macdict-community/archive/refs/heads/main.zip)을 내려받아 압축을 풀고 스크립트를 확인한 뒤 **Setup.command**를 두 번 클릭하세요.
2. **1**은 미리 보기, **2**는 내 응용 프로그램 폴더에 설치, **0**은 취소입니다.
3. 앱을 열려면 **네**를 입력하세요. macOS가 실행을 차단하면 보안 설정은 그대로 두고 [터미널에서 빌드하기](#터미널에서-빌드하기)를 따라 하세요.

### AI 에이전트로 설치하기

Mac에서 실행 중인 코딩 에이전트에 아래 문장을 붙여 넣으세요. 에이전트가 [설치 절차](AGENTS.md#한국어)를 안내합니다. MacDict 안의 AI 기능은 켜지 않아도 됩니다.

```text
이 Mac에 MacDict Community를 설치하도록 도와줘.
https://github.com/lminsl/macdict-community
AGENTS.md와 SETUP.md를 먼저 읽고 Mac과 사전 설정을 확인해 줘.
부족한 조건을 설명한 뒤 미리 보기만 할지 내 응용 프로그램 폴더에 설치할지 물어봐 줘.
로컬 사전에서 take 또는 학교가 검색되는지 확인해 줘.
AI, 온라인 검색, Anki는 켜지 말고 채팅에 인증 정보를 요청하지 마.
설치가 끝나면 짧게 연습해 볼지 물어봐 줘. 내가 원하면 take off가 들어간
새 문장 하나를 보여 주고, 내가 뜻을 설명할 때까지 힌트나 정답을 말하지 마.
카드를 만들지는 내가 정하고, 문구도 직접 쓸게.
```

### 터미널에서 빌드하기

[진단 스크립트](scripts/doctor.sh)와 [빌드 스크립트](scripts/setup.sh)를 확인한 뒤 터미널에서 다음 명령을 순서대로 실행하세요. 빌드가 끝나면 미리 보기 앱이 열립니다.

```sh
git clone https://github.com/lminsl/macdict-community.git
cd macdict-community
./scripts/doctor.sh
./scripts/setup.sh
open build/MacDict.app
```

앱을 설치하려면 미리 보기를 종료한 뒤 `./scripts/setup.sh --install`을 실행하세요. 설치 위치는 `~/Applications/MacDict Community.app`입니다.

[설치 및 확인 방법](SETUP.md#빌드와-설치)　·　[문제가 생겼을 때](SETUP.md#문제가-생겼을-때)

### 처음 검색해 보기

<kbd>⌘K</kbd>를 누르고 **take**를 입력한 뒤 <kbd>Return</kbd>을 누르세요. **English**를 선택하면 영영사전이, **Korean–English**를 선택하면 영한사전이 열립니다. **take off**를 찾아 메모를 남기거나 뜻을 가리고 복습해 보세요. <kbd>⌘Y</kbd>를 누르면 검색 기록이 열립니다.

오른쪽 사이드바에서 **Today’s vocab**을 열면 오늘 검색 기록에 남은 단어를 최근 순으로 볼 수 있습니다. **Copy list**를 누르면 중복을 뺀 단어와 구문이 한 줄에 하나씩 복사됩니다. 카드를 편집하는 동안에는 목록이 잠시 숨겨집니다.

## 선택 기능과 개인정보

- **네이버, Merriam-Webster, Oxford Learner’s, Britannica, Collins** 탭을 선택하면 해당 사이트에 검색어를 보냅니다. Oxford와 Collins는 쿠키 동의를 요청할 수 있으며 앱을 종료할 때까지 사이트별로 임시 데이터를 보관합니다.
- **Settings → Preload Naver on search**는 기본적으로 꺼져 있습니다. 켜면 검색을 실행하거나 선택한 단어를 조회할 때 네이버 탭을 열기 전에 검색어를 보냅니다. 입력 중에는 전송하지 않습니다.
- **AI 제공자와 자동 재작성**은 기본적으로 꺼져 있습니다. 제공자를 켜면 난이도 추정과 관련 단어 추천을 위한 요청이 백그라운드에서 시작될 수 있습니다. 직접 질문을 보낼 수도 있습니다. 사용량에 따라 요금이 발생하거나 구독 한도가 차감될 수 있습니다.
- **Refine**은 사전 본문 일부를 활성화한 AI 제공자에게 보내 뜻과 한영 예문을 정리합니다. **Compare**에서 결과와 원문을 나란히 대조할 수 있습니다.
- **Anki**는 선택 사항입니다. AnkiConnect를 통해 원하는 카드만 보낼 수 있습니다.

[외부로 전송되는 정보 확인하기](SETUP.md#선택-기능과-개인정보)

## 라이선스

이 저장소의 코드는 [MIT 라이선스](LICENSE)로 배포합니다. 사전 데이터와 외부 서비스의 콘텐츠는 각 권리자에게 속합니다. 사전 데이터베이스, AI 서비스 구독, API 키는 포함되어 있지 않습니다.
