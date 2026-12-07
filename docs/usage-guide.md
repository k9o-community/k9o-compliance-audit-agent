# Compliance Audit Agent: usage guide

For integrators and operators. Each task starts from a project with the extension installed and ends in a result you can see. Do the tasks in order the first time. The [README](README.md) explains what the agent does and the [API reference](api-reference.md) lists every field and error.

Operators reach this extension only through the extension forwarder, signed in with a Console or CLI session. A personal access token is refused.

Every snippet reads your operator token from `K9O_OPERATOR_TOKEN` and uses these placeholders:

| Placeholder | Meaning |
|---|---|
| `<gateway-url>` | The base address of your gateway. |
| `<project-slug>` | The slug of the project. |

All routes except `POST /baselines/ratify` need a token with `PROJECT_ADMIN`; ratify needs `PROJECT_EDITOR`.

## Contents

0. [Create the collections](#create-the-collections)
1. [Write the first narrative and read the proposal](#1-write-the-first-narrative-and-read-the-proposal)
2. [Approve the narrative and read it back](#2-approve-the-narrative-and-read-it-back)
3. [Read coverage scores](#3-read-coverage-scores)
4. [Propose a policy baseline](#4-propose-a-policy-baseline)
5. [Check drift against the baseline](#5-check-drift-against-the-baseline)
6. [Reconstruct an incident](#6-reconstruct-an-incident)
7. [Change what the agent is told](#7-change-what-the-agent-is-told)
8. [Erase an actor](#8-erase-an-actor)

A concept used throughout: every record is a proposal. The agent never stores a narrative, baseline, drift report or incident report itself. An admin approves the proposal in the platform approval queue (Approvals in the Console), and only then does the record exist for the list and coverage routes. Drift reports and incident reports are not listed by any route: the response to the call is your copy.

## Create the collections

**Goal.** Have the collection the agent stores its records in before the first call.

An operator creates collections; the extension does not. The agent uses one collection, `_ext_compliance_audit_agent`. It holds every baseline, narrative, drift report and incident report, told apart by `record_kind`. Create it in the Console under Data > Collections before the first call.

A route that needs the collection while it does not exist answers `409` with the code `COLLECTION_MISSING`, and the `error` text and the `collection` field name it. Create the collection and call again.

## 1. Write the first narrative and read the proposal

**Goal.** Ask the agent to narrate one control from your recent audit events and see what it proposes.

**Before you start**

- The extension is installed and enabled in the project, holds the `audit read` grant on `project`, and the `_ext_compliance_audit_agent` collection exists.
- The project has audit events in the last 7 days.
- You have an operator token with `PROJECT_ADMIN` in `K9O_OPERATOR_TOKEN`.

**Steps**

1. Call `POST /narratives/generate` with an operator token in the `Authorization: Bearer` header and a JSON body. See [`POST /narratives/generate`](api-reference.md#post-narrativesgenerate).
2. Put these fields in the body: `framework` (a label, one of the six values of the `Framework` schema in the runtime API spec), `control_id` (1 to 128 characters) and, to see the flags and gaps, `format: "structured"`.
3. Read the `200` answer. Its fields include `narrative_id`, `narrative`, `status`, `disposition`, `cited_event_ids`, `events_reviewed`, `events_read` and `prompt_truncated`; the reference describes each.

**Check.** `status` is `queued`. `events_reviewed` and `events_read` show how many events the model saw. `cited_event_ids` lists the events the text names. `disposition` is one of `evidence_complete`, `control_gap`, `drift_detected` or `manual_review`, computed in code from the flags and gaps.

**When it goes wrong**

- `422` `COMPLIANCE_AUDIT_AGENT_AGENT_PROVENANCE_VIOLATION`: the model's answer named no event of the window and nothing was proposed. Run the call again.
- `prompt_truncated: true`: the window held more events than fit the prompt. The narrative ends with a note and the disposition is `manual_review`. Use a narrower `time_window` (task 7).
- `502` `COMPLIANCE_AUDIT_AGENT_AUDIT_READ_FAILED` or `503` `COMPLIANCE_AUDIT_AGENT_INFERENCE_FAILED`: run the call again.

**Next.** Task 2 approves the proposal.

## 2. Approve the narrative and read it back

**Goal.** Turn the queued proposal into a stored narrative and list it.

**Before you start**

- Task 1 produced a proposal.
- An admin can open Approvals in the Console.

**Steps**

1. Run `snippets/illustrative/list-narratives.sh` before approval. It returns `items: []`, because only approved records are listed.
2. Open Approvals in the Console (an admin approves it in the platform approval queue), find the pending change on `_ext_compliance_audit_agent`, read the narrative, flags and gaps, and approve it.
3. Run `snippets/illustrative/list-narratives.sh` again. The curl twin is `snippets/illustrative/list-narratives.sh`.

`snippets/illustrative/list-narratives.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# List approved narratives. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_ADMIN).
curl --fail-with-body -sS \
  "<gateway-url>/@<project-slug>/extensions/compliance-audit-agent/api/narratives?framework=soc2&limit=10" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}"
```

**Check.** The second list holds the narrative with its `disposition`, `drift_flags` and `control_gaps`.

**When it goes wrong**

- Still empty after approval: check that you approved this proposal and that `framework` matches.
- `502` `COMPLIANCE_AUDIT_AGENT_READ_FAILED`: run the list again.

**Next.** Task 3 scores coverage from approved narratives.

## 3. Read coverage scores

**Goal.** See, per control, how fresh and how clean the approved evidence is.

**Before you start**

- At least one narrative is approved for the framework (task 2).

**Steps**

1. Open `snippets/illustrative/read-coverage.sh` and set `framework`.
2. Run it. The curl twin is `snippets/illustrative/read-coverage.sh`.

`snippets/illustrative/read-coverage.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Read per-control coverage scores. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_ADMIN).
curl --fail-with-body -sS \
  "<gateway-url>/@<project-slug>/extensions/compliance-audit-agent/api/coverage?framework=soc2" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}"
```

**Check.** One item per control that has an approved narrative. `score` is the base for the latest disposition (`evidence_complete` 100, `drift_detected` 60, `control_gap` 40, `manual_review` 20) times 1 within 30 days, 0.75 within 90 days, and 0.5 after. A `control_gap` narrative from today scores 40.

**When it goes wrong**

- `items` is empty: no narrative is approved for the framework. Check that an admin approved a narrative for this `framework`.
- A control you expect is missing: the agent holds no list of a framework's controls, so only controls with an approved narrative appear. Generate and approve a narrative for it.
- `400` `K9O_VALIDATION_ERROR`: `framework` is required on this route.

**Next.** Task 4 proposes a baseline for drift checks.

## 4. Propose a policy baseline

**Goal.** Record the policy state that drift checks compare against.

**Before you start**

- An operator token with `PROJECT_EDITOR` or higher.
- The snapshot you want to ratify: an object with at least one entry, at most 16,384 characters as JSON.

**Steps**

1. Open `snippets/illustrative/ratify-a-baseline.sh`. Set `framework`, `baseline_snapshot` and `ratified_by` (an identifier for the person ratifying).
2. Run it. The curl twin is `snippets/illustrative/ratify-a-baseline.sh`.
3. Approve the proposal in Approvals (an admin approves it in the platform approval queue).

`snippets/illustrative/ratify-a-baseline.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Propose a policy baseline. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_EDITOR or higher).
curl --fail-with-body -sS -X POST \
  "<gateway-url>/@<project-slug>/extensions/compliance-audit-agent/api/baselines/ratify" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "framework": "soc2",
    "baseline_snapshot": {
      "adminRoleHolders": 2,
      "mfaRequired": true,
      "sessionMaxHours": 12
    },
    "ratified_by": "user-7"
  }'
```

**Check.** `status` is `queued`. After approval, `GET /baselines?framework=soc2` lists it (`snippets/illustrative/list-baselines.sh`; the curl twin is `snippets/illustrative/list-baselines.sh`).

**When it goes wrong**

- `412` `COMPLIANCE_AUDIT_AGENT_BASELINE_NOT_RATIFIABLE`: the snapshot has no entries.
- `400` `K9O_VALIDATION_ERROR`: `framework` is not one of the six, `ratified_by` is empty or over 128 characters, or the snapshot is over 16,384 characters.
- The list is empty: the proposal is not approved yet.

**Next.** Task 5 checks drift against it.

## 5. Check drift against the baseline

**Goal.** Ask which controls the recent audit events show drifting from the baseline.

**Before you start**

- An approved baseline for the framework (task 4).

**Steps**

1. Open `snippets/illustrative/check-drift.sh`. Set `framework`. `thresholds.material` and `thresholds.window_days` are optional.
2. Run it. The curl twin is `snippets/illustrative/check-drift.sh`.

`snippets/illustrative/check-drift.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Check recent audit events against the latest approved baseline. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_ADMIN).
curl --fail-with-body -sS -X POST \
  "<gateway-url>/@<project-slug>/extensions/compliance-audit-agent/api/drift/check" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "framework": "soc2",
    "thresholds": {
      "material": "high",
      "window_days": 7
    }
  }'
```

**Check.** `baseline_id` is the approved baseline used. `classification` is `compliant` with no deltas, `drift-material` when a delta is at or above `thresholds.material`, and otherwise `drift-acceptable`. Each delta cites events through `cited_event_ids`. The report is a proposal; keep the response, because no route lists drift reports.

**When it goes wrong**

- `412` `COMPLIANCE_AUDIT_AGENT_BASELINE_NOT_RATIFIED`: no baseline is approved for the framework. Approve one (task 4).
- `422` `COMPLIANCE_AUDIT_AGENT_AGENT_PROVENANCE_VIOLATION` or `COMPLIANCE_AUDIT_AGENT_MODEL_OUTPUT_INVALID`: the answer cited no event, or was not valid JSON. Run the call again.
- `400` `K9O_VALIDATION_ERROR`: `thresholds` accepts only `material` and `window_days`.

**Next.** Task 6 reconstructs an incident.

## 6. Reconstruct an incident

**Goal.** Get a summary of what led up to one audit event.

**Before you start**

- The id of the audit event to start from. It must be among the newest 2000 events of the last 400 days.

**Steps**

1. Open `snippets/illustrative/report-an-incident.sh`. Set `root_event_id`. `depth` (1 to 50, default 10) limits the related events returned.
2. Run it. The curl twin is `snippets/illustrative/report-an-incident.sh`.

`snippets/illustrative/report-an-incident.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Reconstruct an incident from a root audit event. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_ADMIN).
curl --fail-with-body -sS -X POST \
  "<gateway-url>/@<project-slug>/extensions/compliance-audit-agent/api/incidents/report" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "root_event_id": "evt-1002",
    "depth": 5
  }'
```

**Check.** `related_events` lists events before the root that the model judged related, newest first. `candidates_reviewed` is how many events it saw. Keep the response: no route lists incident reports.

**When it goes wrong**

- `404` `COMPLIANCE_AUDIT_AGENT_ROOT_EVENT_NOT_FOUND`: the event is older than the search covers, or the id is wrong.
- `422` `COMPLIANCE_AUDIT_AGENT_MODEL_OUTPUT_INVALID` or `COMPLIANCE_AUDIT_AGENT_AGENT_PROVENANCE_VIOLATION`: run the call again.
- `prompt_truncated: true`: the summary ends with a note saying how many earlier events were not reviewed.

**Next.** Task 7 changes what the agent is told.

## 7. Change what the agent is told

**Goal.** Cover a different window, a different control or a stricter drift threshold.

**Before you start**

- Task 1 or task 5 works for you.

The agent's instructions to the model and the dispositions are fixed. The model, the frameworks in scope, the daily narrative limit and the drift severity are install settings (README section 4), never request fields. What you control is the request:

- `framework` and `control_id` (narratives): which control the model is asked to narrate.
- `time_window` (narratives): `since` and `until`, ISO 8601 with an offset. A narrower window keeps more of its events inside the prompt. The span is at most 400 days.
- `format` (narratives): `structured` returns `drift_flags` and `control_gaps` in the response.
- `thresholds.window_days` and `thresholds.material` (drift): the days covered, and a severity that can only lower the install's `drift_thresholds_per_framework` severity for this call.
- `baseline_snapshot` (baselines): what the drift check compares against. Propose and approve a new baseline; the latest approved one by `ratified_at` is used.

**Steps**

1. In `snippets/illustrative/generate-a-narrative.sh` (quoted below; the curl twin is `snippets/illustrative/generate-a-narrative.sh`), replace the placeholders and add `time_window: { since: "2026-11-01T00:00:00Z", until: "2026-11-02T00:00:00Z" }` to the body.
2. Run it. The result is a new proposal.

`snippets/illustrative/generate-a-narrative.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Narrate one control from the project's audit events. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_ADMIN).
curl --fail-with-body -sS -X POST \
  "<gateway-url>/@<project-slug>/extensions/compliance-audit-agent/api/narratives/generate" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "framework": "soc2",
    "control_id": "CC6.1",
    "format": "structured"
  }'
```

**Check.** `window` in the response shows the window you set, and `events_read` is the number of events in it.

**When it goes wrong**

- `400` `K9O_VALIDATION_ERROR` on `time_window`: `since` and `until` need an offset (`Z` or `+01:00`), `since` must be earlier than `until`, and the span is at most 400 days. A date without a time is refused.
- `window_truncated: true`: more than 600 events fell in the window and the newest 600 were read. Narrow the window.

**Next.** Task 8 erases an actor.

## 8. Erase an actor

**Goal.** Remove one actor's id from the approved records.

**Before you start**

- An operator token with `PROJECT_ADMIN`.
- You know that this deletes approved narrative, drift and incident records that cite the actor, and cannot be undone. Baselines are kept, with the actor's id replaced by `erased`. Pending proposals are not reached; approve or reject them first, then call again.

**Steps**

1. Open `snippets/illustrative/erase-an-actor.sh` and set the actor id in the path.
2. Run it. The curl twin is `snippets/illustrative/erase-an-actor.sh`.

`snippets/illustrative/erase-an-actor.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Erase one actor from the approved records. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_ADMIN).
curl --fail-with-body -sS -X DELETE \
  "<gateway-url>/@<project-slug>/extensions/compliance-audit-agent/api/actors/user-7/records" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}"
```

**Check.** `deleted` is the number of records removed and `baselines_redacted` the number of baselines kept with the id replaced. Call the route again: both are `0` when nothing is left.

**When it goes wrong**

- `409` `COMPLIANCE_AUDIT_AGENT_ERASE_QUEUED`: a project approval policy queued a write or deletion, and the erasure is not complete. Approve the queued change or lift the policy, then call again. Applied changes stay applied. A queued baseline change stops the call before any record is deleted.
- `502` `COMPLIANCE_AUDIT_AGENT_ERASE_FAILED`: a read or removal failed, or the collection holds more than 10,000 records. Call again.
- `400` `K9O_VALIDATION_ERROR`: the id `erased` is refused.

**Next.** None. See the [API reference](api-reference.md) for every field and error.
