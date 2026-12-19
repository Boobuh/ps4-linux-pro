---
type: "query"
date: "2026-12-19T03:09:51.970646+00:00"
question: "Does forcing shellcheck -s sh work on this repo?"
contributor: "graphify"
outcome: "corrected"
correction: "shellcheck -S error without forcing -s sh except *.snippet"
source_nodes: ["lint-all.sh"]
---

# Q: Does forcing shellcheck -s sh work on this repo?

## Answer

No. Forcing -s sh on bash scripts caused false failures. Honor shebang; use -s sh only for ash snippets.

## Outcome

- Signal: corrected
- Correction: shellcheck -S error without forcing -s sh except *.snippet

## Source Nodes

- lint-all.sh