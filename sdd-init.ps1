param([Parameter(Mandatory)][string]$Project)
$Validator = "F:/Users/ilaza/Python/AItool/tools/validate_tasks.py"   # EDIT if yours is elsewhere
$gh = "$Project/.github"; $pr = "$gh/prompts"
New-Item -ItemType Directory -Force $pr, "$Project/specs", "$Project/scripts" | Out-Null
if (Test-Path $Validator) { Copy-Item $Validator "$Project/scripts/" -Force }
else { Write-Host "validate_tasks.py not found at $Validator - add it to $Project/scripts later" -ForegroundColor Yellow }

Set-Content "$gh/copilot-instructions.md" -Encoding utf8 @'
# Project rules (spec-driven development)
- Source of truth: specs/<id>/spec.md, plan.md, tasks.md. Never invent requirements. If something is missing, stop and ask.
- Words starting with "~" or "!" (~local, ~mid, ~strong, ~top, ~spec, ~plan, ~tasks, ~impl, ~fix, ~review) are routing tags for a proxy. Ignore them.
- Work on ONE task at a time. Touch only the files in that task's `write` field.
- No preamble, no restating the request, no summaries of unchanged code.
- After changes, run the task's acceptance command and report PASS or FAIL with the last 20 lines of output.
- After 2 failed attempts, stop and report what failed. Do not keep guessing.
- Keep changes minimal: no refactors, renames or new dependencies unless the task says so.
'@

$p = @{}
$p["sdd-spec"] = @'
---
description: SDD 1 - write spec.md (strong tier)
---
~spec
Write specs/<NNN-short-name>/spec.md for the request below. Create the folder if needed. Use EXACTLY these sections in this order and nothing else:
# <Title>
## Goal (max 3 sentences)
## Users and scenarios (numbered list)
## Requirements (numbered R1, R2, ...; each one testable, one sentence)
## Non-goals
## Acceptance criteria (one per requirement, format "R1: <observable check>")
## Open questions (write "none" if none)
If anything is ambiguous, put it under Open questions instead of guessing. Do not write code.
'@
$p["sdd-plan"] = @'
---
description: SDD 2 - write plan.md (strong tier)
---
~plan
Read specs/<id>/spec.md and write specs/<id>/plan.md with EXACTLY these sections:
## Approach (max 8 lines)
## Files (table: path | create or edit | purpose)
## Interfaces (exact function and class signatures, types, error behavior)
## Data and config (schemas, env vars)
## Risks (max 5)
## Test strategy (exact commands)
Every file the spec requires must appear under Files. No code bodies.
'@
$p["sdd-tasks"] = @'
---
description: SDD 3 - write tasks.md in the strict format (strong tier)
---
~tasks
Read spec.md and plan.md in specs/<id>/ and write tasks.md. Small, weak models will execute the tasks, so each task must be fully self-contained. Use EXACTLY this block for every task:

  ## T-001: <imperative title, max 10 words>
  - tier: local | mid | strong
  - depends_on: none | T-000, ...
  - read: <up to 5 file paths, comma separated>
  - write: <up to 3 file paths, comma separated>
  - signature: <exact signature(s) to implement, in backticks>
  - steps:
    1. <one concrete action>
    2. ...
  - acceptance: <one shell command in backticks that exits 0 on success>
  - out_of_scope: <what must not be touched>

Rules: max 8 steps; one concern per task; copy exact names from plan.md; write tests as separate tasks placed before the code or together with it. Tier: local = mechanical or fully specified (boilerplate, tests, simple functions); mid = needs some judgement (multi-function logic, integration); strong = design-sensitive or cross-cutting. When unsure, choose mid.
When done, run: python scripts/validate_tasks.py specs/<id>/tasks.md and fix every error it prints.
'@
$p["sdd-implement"] = @'
---
description: SDD 4 - implement one task (local tier by default; add ~mid or ~strong to escalate)
---
~impl
Implement ONLY the task named in my message (example: T-004) from specs/<id>/tasks.md. Read only the files in its `read` field plus the task block. Write only the files in its `write` field. Follow `steps` literally and match `signature` exactly. Then run the `acceptance` command.
Reply with exactly: "TASK <id>: PASS" or "TASK <id>: FAIL", then the last 20 lines of command output, then the list of changed files. If it fails after 2 attempts, stop. Do not fix unrelated problems; list them as "Noticed:" lines, one line each.
'@
$p["sdd-fix"] = @'
---
description: SDD 4b - fix a failed task (mid tier)
---
~fix
The last acceptance command failed. Read the failure output in this chat and the task block. Make the smallest change inside the task's `write` files that fixes it. Do not refactor. Re-run the acceptance command and report PASS or FAIL.
'@
$p["sdd-review"] = @'
---
description: SDD 5 - review the diff against the spec (strong tier)
---
~review
Run git diff against the base of this branch and review it against the acceptance criteria in specs/<id>/spec.md and the interfaces in plan.md. Reply with EXACTLY: (1) a table: Requirement | Met (yes/no/partial) | Evidence (file:line); (2) defects ordered by severity, max 10, one line each with a suggested fix; (3) Verdict: APPROVE or CHANGES REQUIRED. Do not edit files.
'@
foreach ($n in $p.Keys) { Set-Content "$pr/$n.prompt.md" -Encoding utf8 $p[$n] }
"Done. Open $Project in VS Code and type / in chat to see the sdd-* commands."