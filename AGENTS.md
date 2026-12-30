# MacDict Community agent guide

[한국어](#한국어) · [Setup instructions](SETUP.md)

## Guided setup

Work on the user’s Mac, in the repository root. Reply in their language. Offer one short choice at a time and skip questions already answered. Installation and enabling an AI provider are independent decisions.

1. **Check the environment.** If the project is absent, clone `https://github.com/lminsl/macdict-community.git` to an unused directory. In an existing checkout, inspect `git status --short --branch`. Preserve edits. Read `SETUP.md` and inspect the scripts before running `./scripts/doctor.sh`. Summarize macOS, Swift, available dictionaries and any blocker. Missing AI tools or Anki do not block local reading.
2. **Choose dictionaries.** Ask whether the user wants English definitions, Korean translations or both. For Korean-only lookup, suggest Korean New Ace. If required sources are missing, guide them through Dictionary → Settings (⌘,) and wait for downloads. Recheck with `./scripts/doctor.sh`. Do not copy dictionary files, change preferences silently or claim success based only on a checked box.
3. **Choose a destination.** Ask “Build a preview here, or install it in your Applications folder?” For a preview run `./scripts/setup.sh`. For a requested install run `./scripts/setup.sh --install`. Run only the chosen command. Report a running app or unexpected existing bundle and preserve it. Never force-quit, replace an unrelated app or weaken macOS security.
4. **Verify.** For a preview set `app="build/MacDict.app"`. For an installation set `app="$HOME/Applications/MacDict Community.app"`. Run `codesign --verify --deep --strict "$app"`. Run `swift run macdict-probe lookup take` or `swift run macdict-probe lookup 학교` and check for a matching dictionary group. Summarize only source names and row counts. A successful process exit alone does not prove a lookup succeeded. Offer to launch with `open "$app"` and guide the first search. Distinguish command-line verification from a confirmed window result.
5. **Offer optional features after local lookup works.** Leave **Preload Naver on search** off unless the user chooses to send submitted searches to Naver in the background. Explain the data sent, potential provider charges and background activity before enabling any feature. Do not run live model tests, online queries, Anki exports or sign-ins without the user’s choice. Let the user enter secrets in trusted app or provider interfaces. Never request keys, tokens, keychain dumps or full logs in chat.
6. **Finish with evidence.** Report the bundle path, available dictionaries, verified test word, any remaining issue, and how to launch. If blocked, give the first failing step and a targeted remedy. Never claim to have installed the app if you only built a preview.

## Read · Keep (optional)

After a successful local lookup, ask “Want to try one phrase in two sentences?” Wait for each reply before asking the next question. If the learner declines or wants to stop, return to setup. Use only the dictionaries already available.

> His song took off after the concert.
>
> The plane took off at noon.

1. **Read.** Ask “What changes when the subject is *the plane* instead of *his song*?” Let the learner look up **take off** under **take**. Start with the Korean translation in Korean–English, then check the English definition if available. If neither source is available, use a sentence from the learner’s first lookup instead.
2. **Say it back.** Ask “How would you say the first sentence in your own words without *took off*?” If they get stuck, point to *after the concert*. Leave the answer for them to find.
3. **Keep.** Ask “Would remembering this use help you next time?” If yes, invite them to draft a card in their own words with a sentence that cues just this meaning and a short paraphrase on the back. Otherwise, finish there.

Never write the card for them, save anything, change settings or send anything to Anki during this exercise.

To check **Today’s vocab**, use synthetic lookups in an isolated history. Verify that **Copy list** includes each headword once, one per line. Keep personal clipboard contents private.

## Development

Keep local reading usable without external services. Use synthetic data and isolated test stores. Run `swift build --product MacDict` and the relevant tests listed in `SETUP.md`. Keep credentials, lookup histories, learned words, real decks, generated bundles, app support data and third-party dictionary contents out of commits and issue reports. A setup request does not authorize publishing, pushing changes or opening a pull request.

## 한국어

1. 사용자의 언어로 안내하고 이미 답한 질문은 되풀이하지 마세요. 저장소 최상위에서 `SETUP.md`와 스크립트를 읽고 `./scripts/doctor.sh`로 macOS, Swift, 사전 상태를 확인하세요. 기존 작업은 보존하세요.
2. 영영사전, 영한사전, 국어사전 중 필요한 사전을 확인하세요. 빠진 사전은 **사전 → 설정**에서 사용자가 직접 켜도록 안내하고 다운로드 후 다시 확인하세요. AI나 Anki가 없어도 사전은 사용할 수 있습니다.
3. 미리 보기만 할지 사용자 응용 프로그램 폴더에 설치할지 물어보세요. 미리 보기는 `./scripts/setup.sh`, 설치는 `./scripts/setup.sh --install` 중 하나만 실행하세요. 실행 중인 앱을 강제로 종료하거나 다른 앱을 덮어쓰지 마세요.
4. 위 **Verify** 절차에 따라 서명과 실제 검색 결과를 확인하세요. 검색어는 `take` 또는 `학교`를 사용하고 사전 이름과 결과 수만 알려 주세요. 사용자가 원하면 앱을 열고 첫 검색을 안내하세요.
5. 사용자가 검색 실행 시 네이버로 검색어를 미리 보내는 기능을 선택한 경우에만 **Preload Naver on search**를 켜세요. 외부 전송 내용, 비용과 백그라운드 동작을 먼저 설명하세요. 사용자가 선택하지 않은 AI 호출, 온라인 검색, Anki 전송은 실행하지 마세요. 채팅으로 인증 정보를 받지 마세요.
6. 빌드와 설치를 구분해 앱 위치, 실제 확인한 사전과 검색어, 실행 방법, 남은 문제를 알려 주세요. 설치 요청만으로 GitHub에 변경 사항을 올리거나 개인 데이터와 사전 원문을 공개하지 마세요.

### Read · Keep — 읽고 남기기 (선택)

사전 검색이 잘 되면 “두 문장에서 같은 표현이 어떻게 쓰였는지 볼까요?”라고 물어보세요. 한 번에 한 가지만 묻고 답을 기다리세요. 원하지 않거나 도중에 그만두면 바로 설치 안내로 돌아가세요. 이미 켜 둔 사전만 사용하세요.

> His song took off after the concert.
>
> The plane took off at noon.

1. **읽기.** “주어가 *his song*에서 *the plane*으로 바뀌면 어떤 점이 달라지나요?”라고 물어보세요. **take** 항목에서 **take off**를 찾도록 안내하세요. 영한사전에서 한국어 뜻을 먼저 읽고, 영영사전도 있다면 영어 풀이와 대조해 보세요. 둘 다 없다면 처음 검색한 단어가 들어간 문장으로 진행하세요.
2. **내 말로 풀기.** “첫 문장을 *took off* 없이 자기 말로 풀어 볼까요?”라고 물어보세요. 막히면 *after the concert*에 주목하도록 도와주고, 정답은 미리 알려 주지 마세요.
3. **남기기.** “다음에 이 뜻을 기억해 두면 도움이 될까요?”라고 물어보세요. 그렇다면 앞면에는 이 뜻 하나만 떠올릴 수 있는 문장을, 뒷면에는 짧은 풀이를 직접 써 보도록 권하세요. 필요 없다면 여기서 마치세요.

이 연습에서는 카드를 대신 쓰거나 내용을 저장하지 마세요. 설정을 바꾸거나 Anki로 보내지도 마세요.

**Today’s vocab**은 별도의 테스트 기록에 예시 단어를 넣어 확인하세요. **Copy list**로 각 표제어가 중복 없이 한 줄씩 복사되는지 확인하고 개인 클립보드 내용은 공개하지 마세요.
