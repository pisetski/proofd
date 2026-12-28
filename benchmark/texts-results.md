# proofd compared with LanguageTool and Harper

This benchmark uses longer texts with several errors. A second one uses [single sentences](results.md).

|  | Errors fixed | Paragraphs | Casual messages | Technical text | Texts with other changes |
| --- | --- | --- | --- | --- | --- |
| proofd, Claude Sonnet 5.6 | 31 of 32 | 16 of 16 | 7 of 8 | 8 of 8 | 1 of 18 |
| proofd, Qwen3 4B (local) | 28 of 32 | 13 of 16 | 8 of 8 | 7 of 8 | 1 of 18 |
| LanguageTool | 20 of 32 | 8 of 16 | 5 of 8 | 7 of 8 | 5 of 18 |
| Harper 3.2.0 | 13 of 32 | 6 of 16 | 3 of 8 | 4 of 8 | 9 of 18 |

## Errors

All four fixed 11 of the 32. They differed on the rest:

| Error | proofd, Claude Sonnet 5.6 | proofd, Qwen3 4B (local) | LanguageTool | Harper 3.2.0 |
| --- | --- | --- | --- | --- |
| loose<br>→ lose | ✓ | ✓ | ✓ | missed |
| both copies of the invoice has<br>→ both copies of the invoice have | ✓ | ✓ | missed | missed |
| the locksmiths' signatures<br>→ the locksmith's signatures | ✓ | missed | missed | missed |
| reimbursment<br>→ reimbursement | ✓ | missed | ✓ | ✓ |
| photograph of the house<br>→ photograph of the horse | ✓ | missed | missed | missed |
| had rose<br>→ had risen | ✓ | ✓ | missed | ✓ |
| charge (including tax and gratuity came<br>→ charge (including tax and gratuity) came | ✓ | ✓ | flagged, no suggestion | missed |
| all the stands accept the two by the loading dock<br>→ all the stands except the two by the loading dock | ✓ | ✓ | missed | missed |
| how much cartons<br>→ how many cartons | ✓ | ✓ | missed | missed |
| please advice<br>→ please advise | ✓ | ✓ | ✓ | missed |
| look forward to review<br>→ look forward to reviewing | ✓ | ✓ | ✓ | missed |
| reserve. I'll<br>→ reserve? I'll | ✓ | ✓ | missed | missed |
| flower<br>→ flour | ✓ | ✓ | missed | missed |
| home. Im' heading<br>→ home. I'm heading | ✓ | ✓ | missed | missed |
| myself<br>→ herself | missed | ✓ | missed | missed |
| we past the old water tower<br>→ we passed the old water tower | ✓ | ✓ | ✓ | missed |
| Once you reach the creek,, hang<br>→ Once you reach the creek, hang | ✓ | ✓ | ✓ | missed |
| three identical reminder's appeared<br>→ three identical reminders appeared | ✓ | ✓ | ✓ | missed |
| this two steps<br>→ these two steps | ✓ | ✓ | ✓ | missed |
| read and right access<br>→ read and write access | ✓ | ✓ | ✓ | missed |
| "Permission denied when<br>→ "Permission denied" when | ✓ | missed | flagged, no suggestion | flagged, no suggestion |

## Other changes

| Tool | Original | Change |
| --- | --- | --- |
| proofd, Claude Sonnet 5.6 | introduced myself as | introduced me as |
| proofd, Qwen3 4B (local) | temporary file. | temporary file." |
| LanguageTool | finished rekeying the | finished relaying the |
| LanguageTool | were backordered and | were backordered, and |
| LanguageTool | home. Im' heading | home. I'm' heading |
| LanguageTool | the datetime module | the date time module |
| LanguageTool | Press Ctrl+Shift+T to | Press Ctrl+Shift’T to |
| Harper 3.2.0 | finished rekeying the | finished readying the |
| Harper 3.2.0 | were backordered and | were back ordered and |
| Harper 3.2.0 | home. Im' heading | home. I'm' heading |
| Harper 3.2.0 | had had plenty | had plenty |
| Harper 3.2.0 | in flushQueue(). Previously, | in flashcube(). Previously, |
| Harper 3.2.0 | enter receipts.pdf as | enter receipts.PDF as |
| Harper 3.2.0 | the file name. | the filename. |
| Harper 3.2.0 | needs read | needs to read |
| Harper 3.2.0 | utility group_logs.py uses | utility group_logs.Py uses |
| Harper 3.2.0 | Press Ctrl+Shift+T to | Press Control+Shift+T to |

LanguageTool and Harper only suggest changes, while proofd applies them.
"Introduced me as" is also correct, but wasn't an accepted answer.

## Method

**Data.** GPT-6.3 Astra wrote the [18 English texts](texts.txt), 12 with errors and 6 without,
and Gemini 4 Carbon reviewed them.
The texts and accepted corrections were fixed before any tool ran.

**Scoring.** An error counts as fixed if any suggestion for it gives an accepted correction.
Suggestions that give none, and flags outside the listed errors, count as other changes.

**Settings.** Same as in the [sentence benchmark](results.md#method).

**Limitations.** These are results from one run on 2026-12-27, and model replies vary.
Only English was measured.
The set is small, so a one-error difference isn't meaningful.
The texts were written by an LLM, which may favor tools that use one.

## Reproduction

Follow the steps in the [sentence benchmark](results.md#reproduction), but run `node texts.mjs`.
