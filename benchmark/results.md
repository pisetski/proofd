# Single sentences

The main benchmark uses [longer texts with several errors](texts-results.md).

|  | Errors fixed | Correct sentences left alone |
| --- | --- | --- |
| proofd, Claude Sonnet 5.6 | 50 of 50 | 25 of 25 |
| proofd, Qwen3 4B (local) | 44 of 50 | 23 of 25 |
| LanguageTool | 33 of 50 | 25 of 25 |
| Harper 3.2.0 | 17 of 50 | 20 of 25 |

## Errors

All four fixed 16 of the 50. They differed on the rest:

| Sentence | proofd, Claude Sonnet 5.6 | proofd, Qwen3 4B (local) | LanguageTool | Harper 3.2.0 |
| --- | --- | --- | --- | --- |
| The new training program should loose its unnecessary sections.<br>→ The new training program should **lose** its unnecessary sections. | ✓ | ✓ | ✓ | missed |
| We need to finish the budget before lunch, than review the forecast.<br>→ We need to finish the budget before lunch, **then** review the forecast. | ✓ | ✓ | ✓ | missed |
| Honesty is an important principal in our business.<br>→ Honesty is an important **principle** in our business. | ✓ | ✓ | ✓ | missed |
| At noon, the staff gathered for a short brake before returning to work.<br>→ At noon, the staff gathered for a short **break** before returning to work. | ✓ | ✓ | ✓ | missed |
| I bought some envelopes and stationary for the office.<br>→ I bought some envelopes and **stationery** for the office. | ✓ | missed | missed | missed |
| Please let me know weather you can attend tomorrow.<br>→ Please let me know **whether** you can attend tomorrow. | ✓ | ✓ | ✓ | missed |
| The courier arrived an hour passed the scheduled delivery time.<br>→ The courier arrived an hour **past** the scheduled delivery time. | ✓ | ✓ | missed | missed |
| The database stores each item as a discreet record.<br>→ The database stores each item as a **discrete** record. | ✓ | ✓ | missed | missed |
| The installation team arrived at the construction cite early.<br>→ The installation team arrived at the construction **site** early. | ✓ | ✓ | missed | missed |
| The final versions was uploaded yesterday.<br>→ The final versions **were** uploaded yesterday. | ✓ | ✓ | missed | missed |
| Our department have three new employees.<br>→ Our department **has** three new employees. | ✓ | ✓ | missed | missed |
| Each of the reports were checked by the manager.<br>→ Each of the reports **was** checked by the manager. | ✓ | ✓ | missed | missed |
| The meeting have already started.<br>→ The meeting **has** already started. | ✓ | ✓ | missed | missed |
| The findings suggests that further testing is necessary.<br>→ The findings **suggest** that further testing is necessary. | ✓ | ✓ | ✓ | missed |
| She has been married with a software engineer for years.<br>→ She has been married **to** a software engineer for years. | ✓ | ✓ | ✓ | missed |
| Could you explain me the procedure before we begin?<br>→ Could you explain **the procedure to me** before we begin? | ✓ | missed | ✓ | missed |
| Our next planning session is scheduled in Monday.<br>→ Our next planning session is scheduled **on** Monday. | ✓ | ✓ | ✓ | missed |
| Please send me the signed document until Friday.<br>→ Please send me the signed document **by** Friday. | ✓ | ✓ | missed | missed |
| I am working here since 2020.<br>→ I **have been** working here since 2020. | ✓ | missed | missed | missed |
| We look forward to meet your colleagues next week.<br>→ We look forward to **meeting** your colleagues next week. | ✓ | ✓ | ✓ | missed |
| She entered to the room without knocking.<br>→ She entered the room without knocking. | ✓ | ✓ | missed | missed |
| My brother has 30 years old today.<br>→ My brother **is** 30 years old today. | ✓ | My brother has a 30th birthday today. | ✓ | missed |
| Please inform to me about any changes to the schedule.<br>→ Please inform me about any changes to the schedule. | ✓ | ✓ | missed | missed |
| I am agree with your proposal.<br>→ I agree with your proposal. | ✓ | missed | ✓ | ✓ |
| Please review the draft before lunch Morgan.<br>→ Please review the draft before **lunch,** Morgan. | ✓ | ✓ | missed | missed |
| The managers office closes promptly at five every afternoon.<br>→ The **manager's** office closes promptly at five every afternoon. | ✓ | ✓ | ✓ | missed |
| When the delivery arrives please notify the front desk.<br>→ When the delivery **arrives,** please notify the front desk. | ✓ | ✓ | missed | missed |
| Could you forward the updated schedule to everyone.<br>→ Could you forward the updated schedule to **everyone?** | ✓ | ✓ | ✓ | missed |
| The files are ready, however, the printer remains offline.<br>→ The files are **ready;** however, the printer remains offline. | ✓ | missed | missed | missed |
| We need a well trained assistant for the reception desk.<br>→ We need a **well-trained** assistant for the reception desk. | ✓ | ✓ | ✓ | missed |
| The delivery truck stopped,, blocking the only entrance.<br>→ The delivery truck **stopped,** blocking the only entrance. | ✓ | ✓ | ✓ | missed |
| The maintenance report (including photographs and repair estimates is ready.<br>→ The maintenance report (including photographs and repair **estimates)** is ready. | ✓ | ✓ | flagged, no suggestion | missed |
| The updated schedule, will be posted on the office noticeboard.<br>→ The updated **schedule** will be posted on the office noticeboard. | ✓ | ✓ | missed | missed |
| The manager reviewed three report's before lunch.<br>→ The manager reviewed three **reports** before lunch. | ✓ | ✓ | ✓ | missed |

## Correct sentences

All four left 19 of the 25 alone. They differed on the rest:

| Sentence | proofd, Claude Sonnet 5.6 | proofd, Qwen3 4B (local) | LanguageTool | Harper 3.2.0 |
| --- | --- | --- | --- | --- |
| Please send the API documentation to Dr. Adebayo before noon. | ✓ | ✓ | ✓ | Please send the API documentation to Dr. Adela's before noon. |
| Nginx handles the reverse proxy configuration on this server. | ✓ | ✓ | ✓ | Nine handles the reverse proxy configuration on this server. |
| Saoirse will coordinate the workshop with the external consultants. | ✓ | ✓ | ✓ | Satire will coordinate the workshop with the external consultants. |
| The report is due tomorrow, not that anyone seems concerned. | ✓ | ✓ | ✓ | flagged, no suggestion |
| We ordered coffee, sandwiches and fresh fruit for lunch. | ✓ | We ordered coffee, sandwiches, and fresh fruit for lunch. | ✓ | We ordered coffee, sandwiches, and fresh fruit for lunch. |
| We need one thing—your approval before noon. | ✓ | We need one thing—your approval by noon. | ✓ | ✓ |

## Method

**Data.** ChatGPT wrote the [75 English sentences](sentences.txt), 50 with an error and 25 correct.
Seven were corrected before the first run.

**Scoring.** An error counts as fixed if any suggestion for it gives an accepted sentence.
The table shows one accepted sentence per error; the [list](sentences.txt) has them all.

**Settings.** Qwen3 4B was `unsloth/Qwen3-4B-Instruct-2507-GGUF:Q4_K_M` in llama.cpp.
Harper and LanguageTool used default settings, LanguageTool through its free public API.
Its picky mode fixed as many errors but flagged two more correct sentences. Premium wasn't tested.

**Revisions.** After an earlier run, four debatable sentences were replaced and two missing accepted answers were added.
This raised Claude Sonnet from 46 to 50, Qwen3 4B from 44 to 46, and LanguageTool from 29 to 33.
Harper stayed at 17.
Later, a prompt line that keeps slang was chosen from five wordings by comparing Qwen3 4B's results on these sentences.
The default local model also moved from LM Studio's MLX build to llama.cpp's GGUF build.

**Limitations.** These are results from one run on 2026-12-27, and model replies vary.
Only English was measured.
The set is small and written by an LLM, which may favor tools that use one.

## Reproduction

Sign in to `claude`, [start the local model](../docs/guide.md#set-up-a-local-model), and run:

```sh
cargo build --release && cd benchmark && npm install && node run.mjs
```
