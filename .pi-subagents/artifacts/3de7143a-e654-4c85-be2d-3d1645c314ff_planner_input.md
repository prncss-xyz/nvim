# Task for planner

Create an implementation plan only; do not modify files. Task: In lua/my/git.lua add an exported function that, when called for a file matching `.artifacts/<branch>/spec.md`, creates a worktree using the existing function in that module. After creation, spawn a Pi terminal through lua/plugins/toggleterm/terms/init.lua with cwd set to the new worktree and prompt `/implement @<filepath>`, where filepath points to the spec file appropriately for the new worktree. Approved decisions: accept an optional filepath argument, falling back to current buffer; export only (no command/keymap); notify an error for nonmatching paths; map the branch using exact folder text. Inspect relevant source, tests, imports, issue-tracker/domain docs, and git status. Produce a concise implementation-ready plan with exact files/functions, control flow, path handling, error behavior, tests to add/update, validation commands, assumptions, and residual risks. Avoid widening scope. Do not launch nested subagents. Return the plan in your final response.

---
**Output:**
Write your findings to exactly this path: /home/prncss/projects/nvim/main/.pi-subagents/artifacts/outputs/3de7143a-e654-4c85-be2d-3d1645c314ff/plan.md
This path is authoritative for this run.
Ignore any other output filename or output path mentioned elsewhere, including output destinations in the base agent prompt, system prompt, or task instructions.

## Acceptance Contract
Acceptance level: checked
Completion is not accepted from prose alone. End with a structured acceptance report.

Criteria:
- criterion-1: Return concrete findings with file paths and severity when applicable

Required evidence: changed-files, tests-added, commands-run, residual-risks, no-staged-files

Finish with a fenced JSON block tagged `acceptance-report` in this shape:
Use empty arrays when no items apply; array fields contain strings unless object entries are shown.
`criteriaSatisfied[].status` must be exactly one of: satisfied, not-satisfied, not-applicable.
`commandsRun[].result` must be exactly one of: passed, failed, not-run.
`manualNotes` and `notes` are optional strings; an empty string means no note and does not satisfy `manual-notes` evidence.
```acceptance-report
{
  "criteriaSatisfied": [
    {
      "id": "criterion-1",
      "status": "satisfied",
      "evidence": "specific proof"
    }
  ],
  "changedFiles": [
    "src/file.ts"
  ],
  "testsAddedOrUpdated": [
    "test/file.test.ts"
  ],
  "commandsRun": [
    {
      "command": "command",
      "result": "passed",
      "summary": "short result"
    }
  ],
  "validationOutput": [
    "validation output or concise summary"
  ],
  "residualRisks": [
    "none"
  ],
  "noStagedFiles": true,
  "diffSummary": "short description of the diff",
  "reviewFindings": [
    "blocker: file.ts:12 - issue found, or no blockers"
  ],
  "manualNotes": "anything else the parent should know"
}
```