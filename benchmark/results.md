# proofd compared with LanguageTool and Harper

|  | Errors fixed | Correct sentences left alone |
| --- | --- | --- |
| proofd, Claude Sonnet | 37 of 40 | 20 of 20 |
| proofd, Qwen3 4B (local) | 35 of 40 | 20 of 20 |
| LanguageTool | 26 of 40 | 20 of 20 |
| Harper 3.2.0 | 17 of 40 | 16 of 20 |

## Errors

All four fixed 17 of the 40. They differed on the rest:

| Sentence | proofd, Claude Sonnet | proofd, Qwen3 4B (local) | LanguageTool | Harper 3.2.0 |
| --- | --- | --- | --- | --- |
| The new training program should loose its unnecessary sections. | ✓ | ✓ | ✓ | missed |
| We need to finish the budget before lunch, than review the forecast. | ✓ | ✓ | ✓ | missed |
| Honesty is an important principal in our business. | ✓ | ✓ | ✓ | missed |
| Your feedback was a wonderful complement to the presentation. | missed | missed | missed | missed |
| I bought some envelopes and stationary for the office. | ✓ | missed | missed | missed |
| Please let me know weather you can attend tomorrow. | ✓ | ✓ | ✓ | missed |
| The courier arrived an hour passed the scheduled delivery time. | ✓ | ✓ | missed | missed |
| The database stores each item as a discreet record. | ✓ | ✓ | missed | missed |
| The installation team arrived at the construction cite early. | ✓ | ✓ | missed | missed |
| The final versions was uploaded yesterday. | The final version was uploaded yesterday. | The final version was uploaded yesterday. | missed | missed |
| Our department have three new employees. | ✓ | ✓ | missed | missed |
| Each of the reports were checked by the manager. | ✓ | ✓ | missed | missed |
| The meeting have already started. | ✓ | ✓ | missed | missed |
| The findings suggests that further testing is necessary. | ✓ | ✓ | ✓ | missed |
| She has been married with a software engineer for years. | ✓ | ✓ | ✓ | missed |
| Could you explain me the procedure before we begin? | Could you explain to me the procedure before we begin? | missed | Could you explain to me the procedure before we begin? | missed |
| Our next planning session is scheduled in Monday. | ✓ | ✓ | ✓ | missed |
| Please send me the signed document until Friday. | ✓ | ✓ | missed | missed |
| I am working here since 2020. | ✓ | ✓ | missed | missed |
| We look forward to meet your colleagues next week. | ✓ | ✓ | ✓ | missed |
| She entered to the room without knocking. | ✓ | ✓ | missed | missed |
| My brother has 30 years old today. | ✓ | My brother has turned 30 today. | ✓ | missed |
| Please inform to me about any changes to the schedule. | ✓ | ✓ | missed | missed |

## Correct sentences

All four left 16 of the 20 alone. They differed on the rest:

| Sentence | proofd, Claude Sonnet | proofd, Qwen3 4B (local) | LanguageTool | Harper 3.2.0 |
| --- | --- | --- | --- | --- |
| Please send the API documentation to Dr. Adebayo before noon. | ✓ | ✓ | ✓ | Please send the API documentation to Dr. Adela's before noon. |
| Nginx handles the reverse proxy configuration on this server. | ✓ | ✓ | ✓ | Nine handles the reverse proxy configuration on this server. |
| Saoirse will coordinate the workshop with the external consultants. | ✓ | ✓ | ✓ | Satire will coordinate the workshop with the external consultants. |
| The report is due tomorrow, not that anyone seems concerned. | ✓ | ✓ | ✓ | flagged, no suggestion |

## Method

- One run on 2026-12-26. Model replies can vary between runs.
- ChatGPT wrote the [60 English sentences](sentences.txt). Seven were corrected before the first run.
- An error counts as fixed if any suggestion for it gives an accepted sentence.
- Harper and LanguageTool ran with default settings, LanguageTool through its free public API.
  Its picky mode scored the same. Premium wasn't tested.

To repeat it, sign in to `claude`, serve `qwen/qwen3-4b-2507` from LM Studio, and run:

```sh
cargo build --release && cd benchmark && npm install && node run.mjs
```
