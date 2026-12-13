# Writing

These rules apply to commit messages, PR bodies, code comments, issues, and docs. The pages of `docs/docs/` also follow `docs/STYLE.md`.

Say what changed and why. Leave out summaries of the work, reflection on it, and statements of its significance.

## Avoid these constructions

- Reversals: "Pinned, not changed." State the thing and drop the contrast.
- Dramatic negatives: "And ran nothing."
- Aphorisms and figures of speech.
- Fragments for emphasis. Write the full sentence.
- Personified subjects: "The fix buys us."
- Filler verbs: carries, takes, brings, lands, sits. Use has, is, or goes in.
- Editorial asides: "Worth noting."
- Lists of three built for rhythm.
- Human verbs for code. Code does not know, say, want, decide, or refuse. Name the mechanism.

## Voice

Use US English. Use present tense for what the code does and past tense for what it did. Keep sentences short and active, with one idea in each. Do not use em dashes. Do not join two clauses with a semicolon for effect.

## Names

Use one name for one thing.

| Name | Meaning |
|---|---|
| core | The Zig library in `src/`: rendering, camera, state, and the C API of `include/lookout.h`. |
| shell | The program of one platform around the core: SwiftUI, GTK4, Android, Windows, or ztk. |
| the ztk shell | The shell in `ztk/`, a ztk app in Tcl and Zig. |
| chart | One S-57 or S-101 cell, or a raster chart, as the core draws it. |
| plugin | A wasm module in `plugins/` that the plugin host in `src/plugin/` runs. |
| overlay | What a plugin draws on the chart. |
| chrome | The controls that a shell draws over the chart. |
| palette token | The name of a colour of the S-52 palette. The core gives its RGB for a scheme. |
| scheme | Day, dusk, or night. |
| the implementer | The agent or person that writes the code of a task. |
| the reviewer | The agent or person that checks the work. |

Do not name an AI model or an AI vendor in the repository.

## Units

Units are SI in code and on each boundary: metres, metres per second, and degrees true. Text that a mariner reads uses the units of the settings, such as knots and nautical miles. Write the unit after each number in a doc.

## Commit messages

Keep the subject under 72 characters. A commit message is a subject line with no body. Give what changed. Add no attribution trailers or session links, and no references to ignored paths.

## PR bodies

Do not hard wrap. Put one paragraph on each line. State what ran and what did not run.

## Before you publish

Search for these strings. Justify or remove each hit: `—`, `, not `, `nothing`, `would`, `carries`, `takes`, `worth`, `which is`.

## Scope

Do what the task asks. Ask before you fix an adjacent problem.

## Claims

Write only facts that you checked. If you cannot check a fact, say so in the sentence. Give each number with the command that measured it. A number of five or more digits, and a round number such as 1,000, uses commas between groups of three digits (37,413), never spaces.
