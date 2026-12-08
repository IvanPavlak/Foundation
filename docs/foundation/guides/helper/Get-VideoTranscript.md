# Get-VideoTranscript

Writes the transcript of a video as a Markdown file, or prints it (alias `transcript`): the captions yt-dlp fetches, joined into paragraphs by the settings of `transcript.conf`.

> [!NOTE]
> Every value on this page belongs in the `.local.conf` overlay of its file
> (`Unix/config/NAME.local.conf`), never in the base `NAME.conf` a generic clone ships. See
> [Base and overlay](../../configuration.md#base-and-overlay).

## Configuration Keys

| File | Line | Default (base) | What it controls |
| ---- | ---- | -------------- | ---------------- |
| [`transcript.conf`](../../configuration.md#transcriptconf) | `output-root PATH` | none: the Desktop | The folder the transcript file is written to: absolute, or relative to the Desktop; created when missing |
| [`transcript.conf`](../../configuration.md#transcriptconf) | `language CODE` | `en` | The caption language when `--language` is not given |
| [`transcript.conf`](../../configuration.md#transcriptconf) | `include-header true\|false` | `true` | Whether the transcript starts with the title, the channel and the link; `--no-header` leaves it out for one call |
| [`transcript.conf`](../../configuration.md#transcriptconf) | `paragraph-gap-seconds N` | `2` | A pause in speech this long starts a new paragraph: a number from 0 to 3600, 0 never does |
| [`transcript.conf`](../../configuration.md#transcriptconf) | `paragraph-max-words N` | `120` | A paragraph ends at the first sentence end after this many words: a whole number from 1 to 100000 |
| [`external-tools.conf`](../../configuration.md#external-toolsconf) | `mode ask\|never` | `ask` | Whether a missing `yt-dlp` or `jq` is offered for install (Enter means No) or only reported |
| [`external-tools.conf`](../../configuration.md#external-toolsconf) | `tool NAME brew\|cask PACKAGE` | `yt-dlp` and `jq` from Homebrew | The package a missing tool is installed with |
| [`transcript.conf`](../../configuration.md#transcriptconf) | `[Site]` section | an empty `[YouTube]` | The same lines for the videos of one site only, named as yt-dlp reports the site (case-insensitive) |

## Decisions

1. Where should the transcript files go?
    - Options: an absolute folder (`~/Documents/Transcripts`), a folder relative to the Desktop (`Transcripts`), or no line. `--print` writes no file at all.
    - Default: the Desktop.
    - More detail: [`transcript.conf`](../../configuration.md#transcriptconf)
2. Which caption language should be fetched when `--language` is not given?
    - Options: a language code as the site names it (`en`, `de`, `pt-BR`); `--language CODE` overrides it per call.
    - Default: `en`.
    - More detail: [`transcript.conf`](../../configuration.md#transcriptconf)
3. Should a transcript start with the title, the channel and the link?
    - Options: `true` or `false`; `--no-header` leaves the header out for one call whatever the line says.
    - Default: `true`.
    - More detail: [`transcript.conf`](../../configuration.md#transcriptconf)
4. How long a pause in speech should start a new paragraph, and how long may a paragraph grow?
    - Options: `paragraph-gap-seconds` from 0 to 3600 (0 turns the pause rule off, decimals allowed) and `paragraph-max-words` from 1 to 100000.
    - Default: 2 seconds and 120 words.
    - More detail: [`transcript.conf`](../../configuration.md#transcriptconf)
5. Does any site need values of its own?
    - Options: a `[Site]` section holding any of the lines above, one per site; no section.
    - Default: every site uses the lines before the first section (the base `[YouTube]` section is empty).
    - More detail: [`transcript.conf`](../../configuration.md#transcriptconf)

## Where to Put Values

`Unix/config/transcript.local.conf`, created when missing. Its lines before the first section are added after the base ones and the last line of a key wins, so an overlay line overrides the base line of the same name; a `[Site]` section replaces the base section of that name whole. An `@TYPE` prefix gives a machine type its own value. For each setting the command takes the line of the video's site section, then the line before the first section, then the built-in default. The caption track itself is not configurable: a manual track in the language is preferred, the automatic track is used only in the video's own language, and the site's machine translations never are.

## Steps Overview

1. Install yt-dlp
2. Set the output folder and the language
3. Tune the paragraphs
4. Give a site its own values
5. Check the configuration

## Step 1: Install yt-dlp

The command fetches the captions with yt-dlp, which the base `Unix/Brewfile` does not install, and reads them with `jq`, which it does. The first call that misses one of them asks whether to install it now ([`external-tools.conf`](../../configuration.md#external-toolsconf)), installs it with Homebrew on Yes and carries on. On No, without a terminal (a script, a pipe that feeds the input) or with `mode never`, the call stops with `yt-dlp is not installed => brew install yt-dlp`. To install it up front:

```bash
brew install yt-dlp
```

To have Bootstrap install it on every Mac of yours, add `brew "yt-dlp"` to `Unix/Brewfile.local`.

## Step 2: Set the output folder and the language

`output-root` is where the file `<title>_<yyyyMMdd>_<HHmmss>.md` lands. A relative path starts at the Desktop, `~` and `$VARIABLES` expand, and the folder is created when it does not exist. An existing file is never overwritten: a second file of the same name gets `_2`, then `_3`. `language` is the caption language a call without `--language` asks for.

```conf
output-root Transcripts
language en
include-header true
```

A language the video has no usable track for fails, naming the video's language and the languages that have manual captions; pick one of those with `--language`.

## Step 3: Tune the paragraphs

Captions come as a stream of short lines. The command joins them and starts a new paragraph where a chapter starts (under a `## <chapter>` heading), after a pause in speech of `paragraph-gap-seconds`, where the captions mark a change of speaker with `>>`, and at the first sentence end after `paragraph-max-words` words. Captions without punctuation never end a sentence, so a paragraph is cut at one and a half times the word limit at the latest.

```conf
paragraph-gap-seconds 1.5
paragraph-max-words 80
```

A value out of range stops the call and names the line (`transcript.conf: paragraph-max-words must be a whole number from 1 to 100000`).

## Step 4: Give a site its own values

A section named after the site, as yt-dlp reports it (`[YouTube]`; the name compares case-insensitively), holds any of the same lines and overrides them for videos of that site. A site without a section uses the lines before the first section. Any site yt-dlp supports works as long as it offers captions in the json3 format; another site fails with `only json3 captions can be read`.

```conf
[YouTube]
paragraph-gap-seconds 3
output-root Transcripts/YouTube
```

## Step 5: Check the configuration

```bash
transcript 'https://www.youtube.com/watch?v=VIDEO_ID' --print | head -n 20
```

`--print` prints the transcript and writes no file, so the paragraphs and the header can be judged without leaving anything behind. `Test-ConfigurationSchema` checks only the `@TYPE` prefixes of this file: a bad value shows up when the command runs.

## Verification

```bash
cat Unix/config/transcript.local.conf
command -v yt-dlp jq
cat Unix/config/external-tools.conf
transcript 'https://www.youtube.com/watch?v=VIDEO_ID' --print --no-header | head -n 20
```

## Complete Example

`Unix/config/transcript.local.conf`:

```conf
output-root Transcripts
@Work output-root ~/Documents/Transcripts
language en
include-header true
paragraph-gap-seconds 2
paragraph-max-words 100

[YouTube]
paragraph-gap-seconds 3
```

## Related

- [`Get-VideoTranscript` in the Helper module reference](../../modules/Helper.md#get-videotranscript)
- [Helper configuration guides](README.md)
- [FoundationConfigurator](../../foundation-configurator.md)
