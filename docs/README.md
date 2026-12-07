# Compliance Audit Agent

Compliance Audit Agent reads your project's audit events when you ask and has a language model write a compliance narrative for one control, check recent events against a policy baseline you ratified, or reconstruct an incident from one event. Every result is queued as a proposal that an admin approves in the platform approval queue before it is stored in your project. It calls no external system.

For evaluators (sections 2 to 3), integrators (sections 1 and 4) and operators (sections 5 to 7). Task walkthroughs are in the [usage guide](usage-guide.md); every route, field and error is in the [API reference](api-reference.md).

## Contents

1. [Quick start](#1-quick-start)
2. [What it does and does not do](#2-what-it-does-and-does-not-do)
3. [Requirements](#3-requirements)
4. [Install and configure](#4-install-and-configure)
5. [Troubleshooting](#5-troubleshooting)
6. [What it stores and where it sends data](#6-what-it-stores-and-where-it-sends-data)
7. [Limits](#7-limits)
8. [Placeholders](#8-placeholders)
9. [Where to go next](#9-where-to-go-next)

## 1. Quick start

You need these in place before you call the agent:

- The extension is installed and enabled in the project, with its `audit read` grant on `project`.
- An operator token with `PROJECT_ADMIN`, held in `K9O_OPERATOR_TOKEN`. Proposing a baseline needs only `PROJECT_EDITOR`.
- An admin who can open Approvals in the Console. Every narrative, baseline, drift report and incident report is a proposal, and nothing is stored or listed until that admin approves it.
- The `_ext_compliance_audit_agent` collection exists in the project. The agent proposes into it, reads from it and deletes from it; the extension does not create it.
- Audit events in the project from the last 7 days, or a `time_window` that covers events. A window with no events passes the citation check (section 2).
- The environment variables `K9O_GATEWAY_URL`, `K9O_PROJECT_SLUG` and `K9O_OPERATOR_TOKEN` ([section 8](#8-placeholders)) set.

The first route to call is `POST /narratives/generate`. It requires two fields: `framework` (a label, one of the six values of the `Framework` schema in the runtime API spec) and `control_id`; `time_window` and `format` are optional. See [`POST /narratives/generate`](api-reference.md#post-narrativesgenerate) in the API reference for the types, ranges and errors. The call answers `200` with `status: "queued"`. After an admin approves the proposal in the platform approval queue, `GET /narratives` lists it.

Make the first call:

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

The [usage guide](usage-guide.md) walks through each task, and [snippets/illustrative/generate-a-narrative.sh](snippets/illustrative/generate-a-narrative.sh) is the complete script for this call.

## 2. What it does and does not do

**Does**

- Writes a narrative for one control of one framework over a window of the project's audit events (`POST /narratives/generate`). `framework` is a label the record is filed under: one of the six values of the `Framework` schema in the runtime API spec. The agent applies no framework's control set. The window is the 7 days before the call unless you set `time_window`.
- Lists drift flags and control gaps with each narrative and labels it with a disposition computed in code: `evidence_complete`, `control_gap`, `drift_detected` or `manual_review`.
- Proposes a policy baseline for a framework (`POST /baselines/ratify`) and checks recent audit events against the latest approved baseline (`POST /drift/check`). Each drift is rated `info`, `low`, `medium`, `high` or `critical`, and the report is classified `compliant`, `drift-acceptable` or `drift-material` in code.
- Reconstructs an incident from a root audit event (`POST /incidents/report`): a summary, the related events and a remediation.
- Scores coverage per control from the approved narratives (`GET /coverage`), in code, not by the model.
- Lists approved baselines (`GET /baselines`) and approved narratives (`GET /narratives`).
- Optionally runs one scheduled stale-control check (daily by default; weekly or never on the schedule through `frameworks_evaluation_cadence`) (`POST /schedules/stale-control-check`), off until you switch it on (section 4). It looks at the agent's own approved narratives and, for each control whose latest narrative is not `evidence_complete` or is older than `stale_control_days`, proposes one `stale_control_alert` record for an admin to approve. It calls no model, sends no message and reads no audit event. A control that has never had a narrative cannot be flagged: the agent holds no list of a framework's controls.
- Erases one actor from the approved records on request (`DELETE /actors/:actor_id/records`). This is the only direct write the agent makes; it replaces the actor's id with the marker `erased` on the baselines the actor proposed or ratified.
- Requires every narrative, drift report and incident report to cite an event of the window. An answer that cites none returns `422` and proposes nothing.
- Queues every record as a proposal. Nothing is stored until an admin approves it in Approvals in the Console.

**Does not**

- Does not decide or certify anything. "Reviewed" means an admin approved the proposal in the platform approval queue. A disposition or a coverage score is a label computed from the model's answer, not an audit opinion.
- Does not read live policy or configuration. A drift check compares audit events with the baseline snapshot you ratified.
- Does not know a framework's controls. You send the control id, and coverage lists only controls that have an approved narrative.
- Does not watch the ledger. Its one schedule, the stale-control check, is off by default and reads only the agent's own stored narratives; every other call is a request.
- Does not verify the ledger's integrity. The audit read carries no chain hash, so none is checked and no tampering alert is raised.
- Does not read event payloads or network addresses. It reads, per event, the id, actor id and type, action, resource type and id, time and outcome.
- Does not copy events. A record keeps event ids and the model's findings.
- Does not return stored drift reports or incident reports. No route lists them; the response to the call that made them is the caller's copy.
- Does not build an evidence package, notify anyone or open a remediation task. A stale-control alert is a proposal in the approval queue and nothing more.
- Does not write audit events of its own. Each stale-control fire tries to emit one audit event with counts only, and the two optional settings above try one per model call or per record; no event is written until the platform accepts extension audit events, and the stale-control response says `audit: "failed"` until then.
- Does not add Console pages. Approval happens in the Console's Approvals page, which belongs to the platform.
- Does not choose its model from the request or from a setting. It always asks for `phi-3-mini`; a `model` field in a body is not read.
- Does not remove pending proposals. A checker's rejection removes a pending proposal.

## 3. Requirements

| Need | Detail |
|---|---|
| Operator token | A token for a project operator. `PROJECT_EDITOR` to propose a baseline. `PROJECT_ADMIN` for every other route. Routes accept no other credential. |
| Approving admin | An admin approves each proposal in the platform approval queue (Approvals). |
| Audit read grant | The manifest requests `audit read` on `project`. This is sensitive: the agent can read every audit event of the project. |
| Other grants | `documents write` (for erasure only), `documents read` and `documents delete` on `_ext_compliance_audit_agent`, and `ai generate`. The `write` grant is used for one thing: replacing an erased actor's id on a baseline. Every record the agent creates is a proposal, never a direct write. No file, user or webhook access. |
| Model | `phi-3-mini`, served by the gateway. `llm.compatibility` lists `phi-3-mini` and `mistral-7b`. |
| Network | None. The agent calls no host of its own. |
| To run the snippets | `curl`. |

## 4. Install and configure

Installing needs no input. The manifest declares twelve install settings. Each needs a fresh step-up to change, and each is read again on every request, never cached. A setting that cannot be read, or holds a value its declaration does not allow, refuses the request (`503` `COMPLIANCE_AUDIT_AGENT_SETTINGS_UNAVAILABLE`) or, for the scheduled check, skips the run. The agent never falls back to a weaker value. A request body never changes a setting.

| Setting | Type | Default | Range | Effect |
|---|---|---|---|---|
| `scheduled_stale_control_check_enabled` | boolean | off | on or off | While off, or while the settings cannot be read, the daily check answers `skipped` and reads nothing. |
| `frameworks_evaluation_cadence` | choice | `daily` | `daily`, `weekly`, `on-demand` | How often the scheduled check runs once it is on: every daily fire, Mondays (UTC) only, or never on the schedule. |
| `stale_control_days` | integer | 90 | 1 to 365 | Age at which an evidence-complete control's latest narrative counts as stale. It is flagged only while it is less than this many days plus 30 days old, so the first run does not raise old narratives. A narrative that is not evidence complete is flagged at any age. A value outside the range, or not a whole number, stops the check (`settings_unavailable`) until it is corrected. |

The other settings apply to the routes that propose records:

| Setting | Type | Default | Range | Effect |
|---|---|---|---|---|
| `enabled_frameworks` | list | `soc2` | any of `soc2`, `hipaa`, `pci-dss`, `gdpr`, `iso-27001`, `nist-csf`; an empty list is allowed | Ratify, narrative and drift requests for a framework outside the list are refused with `403`. Approved records stay readable, and the scheduled check reads every framework's narratives. |
| `inference_models_allowlist` | list | `phi-3-mini` | `phi-3-mini`, `mistral-7b` | The models the agent may use. |
| `default_inference_model` | choice | `phi-3-mini` | `phi-3-mini`, `mistral-7b` | The model every narrative, drift and incident request uses. It must be in the list above, or those requests are refused. A request never names a model. |
| `narrative_generation_max_per_day` | integer | 10 | 1 to 1000, or -1 for no limit | Once this many approved narratives carry today's date (UTC), the generate route answers `429`. A narrative waiting for approval is counted once it is approved. |
| `drift_thresholds_per_framework` | list | `soc2:high`, `hipaa:high` | `framework:severity`, severity `info` to `critical` | The severity at which a drift finding counts as material, per framework; `high` for a framework with no entry. A call's `thresholds.material` can lower it for that call, never raise it. |
| `incident_report_max_event_depth` | integer | 50 | 1 to 50 | The ceiling for an incident request's `depth`; a larger depth is a `400`. |
| `mc_evidence_threshold` | choice | `high-severity` | `all`, `high-severity`, `none` | Sets `review_tier` on each narrative, drift and incident record (`named_checker` or `standard`) so an approval policy bound to the collection can match it. The agent proposes every record whatever this is set to. |
| `audit_inference_execution_enabled` | boolean | off | on or off | When on, each model call tries to emit one audit event (route, model, outcome). No event is written until the platform accepts extension audit events. |
| `transparency_anchor_emit_enabled` | boolean | off | on or off | When on, each proposed record carries `anchor_digest`, a SHA-256 digest of its kind, ids, verdict, cited event ids and counts, and the agent tries to emit it in an audit event. No event is written until the platform accepts them. |

What you can change per call:

| Parameter | Route | Type | Default | Range | Effect |
|---|---|---|---|---|---|
| `time_window.since`, `time_window.until` | narratives/generate | ISO 8601 with offset | 7 days before now, now | at most 400 days | The events the narrative covers. |
| `format` | narratives/generate | string | `markdown` | `markdown`, `structured` | `structured` also returns `drift_flags` and `control_gaps`. |
| `thresholds.window_days` | drift/check | integer | 7 | 1 to 400 | Days before now that the check covers. |
| `thresholds.material` | drift/check | string | `high` | `info` to `critical` | A delta at or above this severity makes the report `drift-material`. |
| `depth` | incidents/report | integer | 10 | 1 to 50 | Most related events returned. |

The model is fixed: `phi-3-mini`, at most 2048 output tokens.

## 5. Troubleshooting

| You see | Cause | Fix |
|---|---|---|
| A call answered `queued`, but the list does not show it | The proposal waits for an admin's approval. | Approve it in Approvals, then list again. |
| `412` `COMPLIANCE_AUDIT_AGENT_BASELINE_NOT_RATIFIED` | No approved baseline exists for the framework. | Propose a baseline, have an admin approve it, then check again. |
| `412` `COMPLIANCE_AUDIT_AGENT_BASELINE_NOT_RATIFIABLE` | The baseline snapshot has no entries. | Send a snapshot with at least one entry. |
| `422` `COMPLIANCE_AUDIT_AGENT_AGENT_PROVENANCE_VIOLATION` | The model's answer cited no event of the window. Nothing was proposed. | Call again. |
| `422` `COMPLIANCE_AUDIT_AGENT_MODEL_OUTPUT_INVALID` | A drift or incident answer was not valid JSON of the expected shape. | Call again. |
| `404` `COMPLIANCE_AUDIT_AGENT_ROOT_EVENT_NOT_FOUND` | The event is not among the newest 2000 events of the last 400 days. | Check the event id. |
| `503` `COMPLIANCE_AUDIT_AGENT_INFERENCE_FAILED` | The model call failed. | Call again. |
| `503` `COMPLIANCE_AUDIT_AGENT_SETTINGS_UNAVAILABLE` | An install setting could not be read, or holds a value its declaration does not allow (for the model, a default that is not in the allowed list). Nothing was done. | Correct the setting, then call again. |
| `403` `COMPLIANCE_AUDIT_AGENT_FRAMEWORK_NOT_ENABLED` | The framework is not in `enabled_frameworks`. | Add it to the setting. |
| `429` `COMPLIANCE_AUDIT_AGENT_NARRATIVE_LIMIT_REACHED` | The project reached `narrative_generation_max_per_day` for today (UTC). | Try again tomorrow, or raise the setting. |
| `502` `COMPLIANCE_AUDIT_AGENT_AUDIT_READ_FAILED`, `..._WRITE_FAILED` or `..._READ_FAILED` | The audit read, the proposal or a record read failed. | Call again. For a write failure that repeats, check the extension's grants. |
| `prompt_truncated: true` | The window held more events than fit the prompt. | Use a narrower window. The record says how many events were not reviewed, and its disposition is `manual_review`. |
| `409` `COMPLIANCE_AUDIT_AGENT_ERASE_QUEUED` | A project approval policy queued a write or deletion. The erasure is not complete. | Approve the queued change or change the policy, then call again. |
| `502` `COMPLIANCE_AUDIT_AGENT_ERASE_FAILED` | A read or removal failed, or the collection holds more than 10,000 records. | Call again. Applied changes stay applied. |
| The scheduled check answers `skipped: "disabled"` | The install setting is off (the default). | Switch `scheduled_stale_control_check_enabled` on. |
| The scheduled check answers `skipped: "settings_unavailable"` | The settings could not be read, `stale_control_days` is not a whole number from 1 to 365, or the cadence is not one of the allowed values. | Correct the setting. |
| The scheduled check answers `skipped: "cadence_on_demand"` or `"not_due"` | `frameworks_evaluation_cadence` is `on-demand`, or is `weekly` and today is not Monday (UTC). | Change the cadence if you want it to run. |
| The scheduled check answers `stopped: "reread_failed"` | A re-read of a control's narratives failed. Nothing was proposed from the earlier copy. | The next daily fire continues. |
| `400` `K9O_VALIDATION_ERROR` | A field is missing or out of range. The `error` text names the field. | Fix the field. |
| The gateway refuses the call before the agent runs | The token's role is below the route's role. | Use a token with the role in section 3. |

## 6. What it stores and where it sends data

**Stored.** Approved records are documents in the project's `_ext_compliance_audit_agent` collection, told apart by `record_kind` (`baseline`, `narrative`, `drift`, `incident` or `stale_control_alert`). Every record holds `proposed_by` (the operator who made the call) and `cited_actor_ids` (the actor ids its text names and the operator). Narratives and reports hold event ids and the model's text, never a copy of an event. The full field list per kind is in the [API reference](api-reference.md#tables).

**Personal data.** The manifest declares the collection's personal data in `personal_data`, with subject kind `member` and subject column `cited_actor_ids`. Three columns hold an actor's id: `cited_actor_ids`, `ratified_by` and `proposed_by`, each class "identifier", and the subject is the actor the id names. `narrative`, `incident_summary` and `recommended_remediation` are class "content": the model's text can name an actor id. The erase route replaces the id columns today. When the platform's erasure reaches extension collections it replaces them itself, and the agent's `write` grant is then removed.

A `stale_control_alert` record holds the framework label, control id, narrative id, the flagged disposition, the time it was raised and the age in days. It copies no narrative text and no actor id (`cited_actor_ids` is empty), and no list, get or coverage route returns it.

The agent sets no retention period: a record stays until the erase route or a project admin removes it. Pending proposals sit in the platform's approvals queue until an admin approves or rejects them.

**Sent.** Each model call goes to the gateway's model call (`ai generate`) and holds the framework, the control id or root event, the window, one line per event (`id | time | action | actor id or type | resource type/id | outcome`), and for a drift check the baseline snapshot. The agent contacts no other host.

## 7. Limits

| Limit | Value |
|---|---|
| Audit events per read page | 200 |
| Events read for a narrative or a drift check | 600 (3 pages, newest first); `window_truncated` is `true` when more existed |
| Events the model sees | the newest that fit about 6000 characters of event lines (a drift check: 12,000 less the snapshot's length, at least 1500); `prompt_truncated` is `true` when events were left out |
| Root event search | the newest 2000 events of the last 400 days |
| Incident candidates | up to 100 events before the root |
| Window | at most 400 days |
| `baseline_snapshot` | at least 1 entry; at most 16,384 characters as JSON |
| `control_id`, `ratified_by`, `root_event_id`, `actor_id` | 1 to 128 characters |
| Drift deltas per report | 100 |
| Cited event ids per record | 200 |
| List `limit` | 1 to 500; default 50 (coverage: default 100) |
| `cursor` | 1 to 512 characters |
| Records scanned by coverage, the baseline lookup and erase | 10,000 (50 pages of 200); more than that fails with `502` and changes nothing |
| Scheduled check, narratives read | up to 1,000 stored records a day (5 pages of 200, within 20 seconds); `stopped` names a bound that ended a fire early |
| Scheduled check, existing alerts read | at most 25 pages of 200 (5,000 alerts); if they cannot all be read in that, the fire proposes nothing and says `stopped: "alerts_read_cap"` |
| Narratives per UTC day | `narrative_generation_max_per_day`, default 10 |
| Scheduled check, alerts | at most 50 proposed a run, at most 100 re-reads; the oldest narrative is handled first and the next fire continues |
| Scheduled check, age rule | a control is raised only while its latest narrative is less than `stale_control_days` plus 30 days old |
| Call rate | The agent sets none. |

## 8. Placeholders

| Placeholder | Meaning |
|---|---|
| `<gateway-url>` | The base address of your gateway. |
| `<project-slug>` | The slug of the project the extension is installed in. |
| `<operator-token>` | Your operator token. Put it in the `K9O_OPERATOR_TOKEN` environment variable; the snippets read it from there. It is the access token from a Console sign-in or from CLI device login. A personal access token is refused. |

The snippets read these environment variables:

| Variable | Value |
|---|---|
| `K9O_GATEWAY_URL` | `<gateway-url>` |
| `K9O_PROJECT_SLUG` | `<project-slug>` |
| `K9O_OPERATOR_TOKEN` | The operator token. |

Every route is under `<gateway-url>/@<project-slug>/extensions/compliance-audit-agent/api`.

## 9. Where to go next

- [Usage guide](usage-guide.md): write the first narrative, approve it, read coverage, ratify a baseline, check drift, reconstruct an incident, erase an actor.
- [API reference](api-reference.md): every route, field and error.
