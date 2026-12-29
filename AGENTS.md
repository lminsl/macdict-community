# MacDict Community agent guide

[한국어](#한국어) · [Setup instructions](SETUP.md)

## Guided setup

Work on the user’s Mac, in the repository root. Reply in their language. Offer one short choice at a time and skip questions already answered. Installation and enabling an AI provider are independent decisions.

1. **Check the environment.** If the project is absent, clone `https://github.com/lminsl/macdict-community.git` to an unused directory. In an existing checkout, inspect `git status --short --branch`. Preserve edits. Read `SETUP.md` and inspect the scripts before running `./scripts/doctor.sh`. Summarize macOS, Swift, available dictionaries and any blocker. Missing AI tools or Anki do not block local reading.
2. **Choose dictionaries.** Ask whether the user wants English definitions, Korean translations or both. For Korean-only lookup, suggest Korean New Ace. If required sources are missing, guide them through Dictionary → Settings (⌘,) and wait for downloads. Recheck with `./scripts/doctor.sh`. Do not copy dictionary files, change preferences silently or claim success based only on a checked box.
3. **Choose a destination.** Ask “Build a preview here, or install it in your Applications folder?” For a preview run `./scripts/setup.sh`. For a requested install run `./scripts/setup.sh --install`. Run only the chosen command. Report a running app or unexpected existing bundle and preserve it. Never force-quit, replace an unrelated app or weaken macOS security.
4. **Verify.** For a preview set `app="build/MacDict.app"`. For an installation set `app="$HOME/Applications/MacDict Community.app"`. Run `codesign --verify --deep --strict "$app"`. Run `swift run macdict-probe lookup take` or `swift run macdict-probe lookup 학교` and check for a matching dictionary group. Summarize only source names and row counts. A successful process exit alone does not prove a lookup succeeded. Offer to launch with `open "$app"` and guide the first search. Distinguish command-line verification from a confirmed window result.
5. **Offer optional features after local lookup works.** Explain the data sent, potential provider charges and background activity before enabling any feature. Do not run live model tests, online queries, Anki exports or sign-ins without the user’s choice. Let the user enter secrets in trusted app or provider interfaces. Never request keys, tokens, keychain dumps or full logs in chat.
6. **Finish with evidence.** Report the bundle path, available dictionaries, verified test word, any remaining issue, and how to launch. If blocked, give the first failing step and a targeted remedy. Never claim to have installed the app if you only built a preview.

## Development

Keep local reading usable without external services. Use synthetic data and isolated test stores. Run `swift build --product MacDict` and the relevant tests listed in `SETUP.md`. Keep credentials, lookup histories, learned words, real decks, generated bundles, app support data and third-party dictionary contents out of commits and issue reports. A setup request does not authorize publishing, pushing changes or opening a pull request.

## 한국어

1. 사용자의 언어로 안내하고 이미 답한 질문은 되풀이하지 마세요. 저장소 최상위에서 `SETUP.md`와 스크립트를 읽고 `./scripts/doctor.sh`로 macOS, Swift, 사전 상태를 확인하세요. 기존 작업은 보존하세요.
2. 영영사전, 영한사전, 국어사전 중 필요한 사전을 확인하세요. 빠진 사전은 **사전 → 설정**에서 사용자가 직접 켜도록 안내하고 다운로드 후 다시 확인하세요. AI나 Anki가 없어도 사전은 사용할 수 있습니다.
3. 미리 보기만 할지 사용자 응용 프로그램 폴더에 설치할지 물어보세요. 미리 보기는 `./scripts/setup.sh`, 설치는 `./scripts/setup.sh --install` 중 하나만 실행하세요. 실행 중인 앱을 강제로 종료하거나 다른 앱을 덮어쓰지 마세요.
4. 위 **Verify** 절차에 따라 서명과 실제 검색 결과를 확인하세요. 검색어는 `take` 또는 `학교`를 사용하고 사전 이름과 결과 수만 알려 주세요. 사용자가 원하면 앱을 열고 첫 검색을 안내하세요.
5. 외부 전송 내용, 비용과 백그라운드 동작을 먼저 설명하세요. 사용자가 선택하지 않은 AI 호출, 온라인 검색, Anki 전송은 실행하지 마세요. 채팅으로 인증 정보를 받지 마세요.
6. 빌드와 설치를 구분해 앱 위치, 실제 확인한 사전과 검색어, 실행 방법, 남은 문제를 알려 주세요. 설치 요청만으로 GitHub에 변경 사항을 올리거나 개인 데이터와 사전 원문을 공개하지 마세요.
