> The limits of my language mean the limits of my world.
>
> — Ludwig Wittgenstein, [*Tractatus Logico-Philosophicus* §5.6](https://people.umass.edu/klement/tlp/tlp-hyperlinked.html#p5.6OGD)

<p align="center">
  <strong>English</strong>　·　<a href="README-ko.md">한국어</a>　·　<a href="#start-here">Get started</a>　·　<a href="SETUP.md">Setup guide</a>
</p>

![MacDict Community](docs/cover-en.svg)

MacDict Community is a dictionary and study app for macOS. It brings the English and Korean dictionaries on your Mac into one place, so you can look up a phrase, make a note and test yourself offline.

[Download the source](https://github.com/lminsl/macdict-community/archive/refs/heads/main.zip)　·　[Set up with an AI agent](#with-an-ai-coding-agent)　·　[Build in Terminal](#with-terminal)

## Read · Keep

Wittgenstein asks how the limits of what we can meaningfully say relate to the limits of the world we can describe. When I read in English, I ask myself a more practical question. *How precisely can I explain this sentence?* This is the ideal I work toward with MacDict.

![High-resolution vocabulary + perfect grammar → perfect understanding of a phrase → perfect understanding of a sentence](docs/meaning-tree-en.svg)

> The plane took off at noon.
>
> Her bakery took off after a local review.

**Read.** I start with a short Korean gloss. For the plane, *이륙하다* captures the idea of leaving the ground. For the bakery, *갑자기 인기를 얻다* suggests a sudden rise in popularity. A few words are enough to get me back to the sentence before I lose the thread.

Then I check the English definition. Could I say the bakery *took off* the day it opened, even if nobody came in? Opening the doors alone wouldn’t do it. Here, *take off* means to start doing well very quickly. That’s what I mean by **high-resolution vocabulary** — the ability to tell similar meanings apart.

I read the sentence again. *Took* is the past tense of *take* in the phrasal verb *take off*. *After* tells me the review came first. Did it cause the bakery’s success? The sentence leaves that open.

**Keep.** I ask myself, *Will I want to use this meaning again?* If so, I put the bakery sentence on one card, look away from the entry and explain that one use in my own words. Writing the card is what helps me learn. If I’m unsure, I can compare an AI explanation with the original and try again.

[Try it yourself](SETUP.md#first-lookup)

## Start here

You’ll need **macOS 14 or later**, [Swift 6](SETUP.md#requirements) and at least one supported dictionary. The download contains source code. Your Mac builds the app locally.

Open **Dictionary → Settings** (<kbd>⌘</kbd> <kbd>,</kbd>), choose your dictionaries and let them finish downloading.

| To read | Enable in Dictionary | Try |
| --- | --- | --- |
| English definitions | New Oxford American Dictionary | **take** |
| Korean translations of English words | Korean–English New Ace | **attend** |
| Korean definitions | Korean New Ace | **학교** |

Choose one of the three setup methods below.

### With Finder

1. [Download the ZIP](https://github.com/lminsl/macdict-community/archive/refs/heads/main.zip), unzip it, review the scripts and double-click **Setup.command**.
2. Choose **1** to build a preview, **2** to install in your Applications folder or **0** to cancel.
3. Type **y** to open the app. If macOS blocks the script, keep security protections enabled and use [Terminal](#with-terminal).

### With an AI coding agent

Paste this prompt into a coding agent running on your Mac. The [agent guide](AGENTS.md) walks it through setup. You can leave MacDict’s own AI features off.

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

Review the [diagnostic](scripts/doctor.sh) and [build](scripts/setup.sh) scripts, then run these commands to open a preview.

```sh
git clone https://github.com/lminsl/macdict-community.git
cd macdict-community
./scripts/doctor.sh
./scripts/setup.sh
open build/MacDict.app
```

To install a copy, quit the preview and run `./scripts/setup.sh --install`. The app goes in `~/Applications/MacDict Community.app`.

[Install and verify](SETUP.md#install-and-verify)　·　[Troubleshooting](SETUP.md#troubleshooting)

### Your first lookup

Press <kbd>⌘K</kbd>, type **take** and press <kbd>Return</kbd>. Choose **English** for Oxford or **Korean–English** for New Ace. Find **take off**, add a note or hide a meaning to test yourself. Press <kbd>⌘Y</kbd> to revisit your history.

In the right sidebar, open **Today’s vocab** to review today’s recorded lookups, newest first. **Copy list** puts each word or phrase on its own line, with duplicates removed. The list hides while you edit a card.

## Optional features and privacy

- **Naver, Merriam-Webster, Oxford Learner’s, Britannica and Collins** receive the submitted term when you choose their tabs. Oxford and Collins may ask for consent. Each keeps its own temporary browsing data until quit.
- **Settings → Preload Naver on search** is off by default. Enable it to send submitted searches and selected lookups to Naver while you read locally. Typing alone sends nothing.
- **AI providers and automatic rewriting** are off by default. Enabling a provider can start background requests for difficulty estimates and related words. You can also ask questions. Calls may use subscription quota or incur charges.
- **Refine** sends dictionary excerpts to an enabled provider to organize meanings and bilingual examples. Use **Compare** to check the result against the original.
- **Anki** is optional. Choose which cards to send through AnkiConnect.

[See what leaves your Mac](SETUP.md#optional-features)

## License

The [MIT License](LICENSE) covers the code. Dictionary data and third-party content belong to their respective rights holders. The project includes no dictionaries, AI subscriptions or API keys.
