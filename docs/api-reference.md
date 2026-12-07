# Compliance Audit Agent: API reference

For operators and integrators. Every route, collection and error the extension exposes. Start with the [README](README.md); task walkthroughs are in the [usage guide](usage-guide.md).

## Contents

1. [Calling the routes](#calling-the-routes)
2. [Routes and webhooks](#routes-and-webhooks)
3. [Collections](#collections)
4. [Errors](#errors)

The extension has one schedule (the daily stale-control check, below) and twelve install settings, listed in the [README](README.md#4-install-and-configure); each is read on every request, and one that cannot be read refuses the request. It has no webhooks and no feature flags, and it writes no events of its own (two optional settings try audit events that the platform does not accept yet), so those headings are absent.

## Calling the routes

Base address: `<gateway-url>/@<project-slug>/extensions/compliance-audit-agent/api`.

Send `Authorization: Bearer <operator-token>` on every call. Every route takes an operator token and no other credential. A token whose role is below the route's role is refused by the gateway before the agent runs. A request body is JSON with `Content-Type: application/json`. Every error body has the shape `{ "ok": false, "error": string, "code": string }`; the `error` text names a field and never repeats your data.

A failure also carries `message` (the same text as `error`) and `context` (the other fields of the failure).

A single sandbox function, `bff`, serves the nine routes. It is not called by name.

Every route that produces a record proposes it and answers `status: "queued"`; a proposal always waits for an admin to approve it in the platform approval queue. The list and coverage routes return approved records only.

## Routes and webhooks

### `POST /baselines/ratify`

Propose a policy baseline for one framework.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR`; acts in the project in the URL |
| Idempotent | no. Each call makes a new baseline id and a new proposal. |
| Limits | `baseline_snapshot` at most 16,384 characters as JSON |

**Input** (JSON body)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `framework` | string | yes | none | A label the record is filed under: one of the six values of the `Framework` schema in the runtime API spec. The agent applies no framework's control set. |
| `baseline_snapshot` | object | yes | none | The policy state to compare against. At least one entry. |
| `ratified_by` | string | yes | none | 1 to 128 characters. An identifier you supply for the person ratifying. The operator who calls is stored as well. |

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `baseline_id` | string | A UUID made for this call. |
| `framework` | string | Echo of the input. |
| `ratified_by` | string | Echo of the input. |
| `ratified_at` | ISO 8601 timestamp | The time of the proposal. |
| `pending_change_id` | string | The proposal's id. |
| `status` | string | `queued`. |

The baseline counts for drift checks once an admin approves the proposal in the platform approval queue.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A body field is missing or out of range. | Fix the field named in `error`. |
| `COMPLIANCE_AUDIT_AGENT_BASELINE_NOT_RATIFIABLE` | 412 | `baseline_snapshot` has no entries. | Send a snapshot with at least one entry. |
| `COMPLIANCE_AUDIT_AGENT_WRITE_FAILED` | 502 | The proposal was not made or not answered as pending. | Call again. |

**Call shape**: `snippets/illustrative/ratify-a-baseline.sh` (curl: `snippets/illustrative/ratify-a-baseline.sh`)

### `GET /baselines`

List approved baselines.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_ADMIN`; acts in the project in the URL |
| Idempotent | yes (read only) |
| Limits | `limit` 1 to 500 |

**Input** (query)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `framework` | string | no | all | One of the six frameworks. |
| `limit` | integer | no | 50 | 1 to 500. |
| `cursor` | string | no | first page | 1 to 512 characters. A `next_cursor` from an earlier answer. |

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `items` | array of object | Each `{ baseline_id, framework, ratified_by, ratified_at }`, all strings. The order is the store's. |
| `next_cursor` | string | Present when more records exist. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `framework`, `limit` or `cursor` is invalid. | Fix the value. |
| `COMPLIANCE_AUDIT_AGENT_READ_FAILED` | 502 | The read failed. | Call again. |

**Call shape**: `snippets/illustrative/list-baselines.sh` (curl: `snippets/illustrative/list-baselines.sh`)

### `POST /narratives/generate`

Narrate one control over a window of the project's audit events and propose the narrative.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_ADMIN`; acts in the project in the URL |
| Idempotent | no. Each call makes a new narrative id and a new proposal. |
| Limits | 600 events read; window at most 400 days; see the README, section 7 |

**Input** (JSON body)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `framework` | string | yes | none | One of the six frameworks. |
| `control_id` | string | yes | none | 1 to 128 characters. Your control identifier, for example `CC6.1`. |
| `time_window` | object | no | 7 days before now to now | `since` and/or `until`, each ISO 8601 with an offset (`2026-11-01T00:00:00Z`). `since` must be earlier than `until`; the span is at most 400 days. |
| `format` | string | no | `markdown` | `markdown` asks for a Markdown narrative. `structured` asks for plain text and also returns `drift_flags` and `control_gaps`. |

The model is not read from the body.

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `narrative_id` | string | A UUID made for this call. |
| `framework`, `control_id` | string | Echo of the input. |
| `narrative` | string | The narrative. When events were left out of the prompt it ends with a note saying how many. |
| `cited_event_ids` | array of string | Window events whose id or resource id the text names, at most 200. Empty when the text names only an actor id or an action. |
| `generated_at` | ISO 8601 timestamp | |
| `pending_change_id` | string | The proposal's id. |
| `status` | string | `queued`. |
| `disposition` | string | `evidence_complete`, `control_gap`, `drift_detected` or `manual_review` (below). |
| `drift_flags`, `control_gaps` | array of string | Only with `format: "structured"`. |
| `window` | object | `{ since, until }`, ISO 8601 timestamps. |
| `events_reviewed` | integer | Events the model saw. |
| `events_read` | integer | Events read for the window. |
| `events_omitted` | integer | Events read and not shown to the model. |
| `prompt_truncated` | boolean | `true` when events were left out. |
| `window_truncated` | boolean | `true` when the window held more than the 600 events read. |

The disposition is computed in code, first match wins: `manual_review` when the prompt was truncated or there are 5 or more drift flags; `control_gap` when there is any control gap; `drift_detected` when there is any drift flag; otherwise `evidence_complete`.

The narrative must name an event id, resource id, actor id or action of the events shown, or the route answers `422`. A window with no events passes this check. When the model's answer is not JSON, the whole text becomes the narrative and the control gap `Inference output could not be parsed` is added, so the disposition is `control_gap`; the text must still pass the citation check.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A body field is missing or invalid, including a `time_window` that is not ISO 8601 with an offset, out of order or longer than 400 days. | Fix the field named in `error`. |
| `COMPLIANCE_AUDIT_AGENT_AUDIT_READ_FAILED` | 502 | The audit events could not be read. | Call again. |
| `COMPLIANCE_AUDIT_AGENT_INFERENCE_FAILED` | 503 | The model call failed. | Call again. |
| `COMPLIANCE_AUDIT_AGENT_AGENT_PROVENANCE_VIOLATION` | 422 | The narrative names nothing from the events. | Call again. |
| `COMPLIANCE_AUDIT_AGENT_WRITE_FAILED` | 502 | The proposal was not made or not answered as pending. | Call again. |

**Call shape**: `snippets/illustrative/generate-a-narrative.sh` (curl: `snippets/illustrative/generate-a-narrative.sh`)

### `GET /narratives`

List approved narratives.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_ADMIN`; acts in the project in the URL |
| Idempotent | yes (read only) |
| Limits | `limit` 1 to 500 |

**Input** (query): the same `framework`, `limit` and `cursor` as `GET /baselines`.

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `items` | array of object | Each item has `narrative_id`, `framework`, `control_id`, `narrative`, `cited_event_ids` (array of string), `generated_at`, `disposition`, `drift_flags` (array of string), `control_gaps` (array of string), `prompt_truncated` (boolean) and `events_omitted` (integer). |
| `next_cursor` | string | Present when more records exist. |

**Errors**: `K9O_VALIDATION_ERROR` (400) for an invalid `framework`, `limit` or `cursor`; `COMPLIANCE_AUDIT_AGENT_READ_FAILED` (502) when the read fails. Fix the value, or call again.

**Call shape**: `snippets/illustrative/list-narratives.sh` (curl: `snippets/illustrative/list-narratives.sh`)

### `POST /drift/check`

Check a window of the project's audit events against the latest approved baseline of a framework and propose the report.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_ADMIN`; acts in the project in the URL |
| Idempotent | no. Each call makes a new drift id and a new proposal. |
| Limits | 600 events read; 100 deltas per report |

**Input** (JSON body)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `framework` | string | yes | none | One of the six frameworks. |
| `thresholds` | object | no | `{}` | Only the keys below. Any other key returns `400`. |
| `thresholds.material` | string | no | `high` | `info`, `low`, `medium`, `high` or `critical`. A delta at or above it makes the report `drift-material`. |
| `thresholds.window_days` | integer | no | 7 | 1 to 400. The check covers the events of the last this-many days. |

The baseline is the one of the framework with the latest `ratified_at` among approved baselines.

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `framework` | string | Echo of the input. |
| `baseline_id` | string | The baseline used. |
| `deltas` | array of object | At most 100. Each `{ control_id: string, severity: string, baseline_diff?: object, recommended_action?: string }`, as the model reported them. Entries with a missing `control_id` or an unknown `severity` are dropped; `recommended_action` is cut at 1000 characters. |
| `classification` | string | `compliant` with no deltas; `drift-material` when a delta is at or above `thresholds.material`; otherwise `drift-acceptable`. |
| `drift_id` | string | A UUID made for this call. |
| `cited_event_ids` | array of string | Event ids the model cited that are in the window, at most 200. |
| `generated_at` | ISO 8601 timestamp | |
| `pending_change_id`, `status` | string | The proposal's id and `queued`. |
| `window` | object | `{ since, until }`, ISO 8601 timestamps. |
| `events_reviewed`, `events_read`, `events_omitted` | integer | As for narratives. |
| `prompt_truncated`, `window_truncated` | boolean | As for narratives. |
| `note` | string | Only when `prompt_truncated` is `true`: how many events were not reviewed. |

A report with deltas must cite at least one event of the window. A report with no deltas claims nothing and needs no citation.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `framework` or `thresholds` is invalid. | Fix the value. |
| `COMPLIANCE_AUDIT_AGENT_BASELINE_NOT_RATIFIED` | 412 | No approved baseline exists for the framework. | Propose a baseline and have it approved. |
| `COMPLIANCE_AUDIT_AGENT_READ_FAILED` | 502 | The baseline lookup failed, or more than 10,000 baselines exist. | Call again. |
| `COMPLIANCE_AUDIT_AGENT_AUDIT_READ_FAILED` | 502 | The audit events could not be read. | Call again. |
| `COMPLIANCE_AUDIT_AGENT_INFERENCE_FAILED` | 503 | The model call failed. | Call again. |
| `COMPLIANCE_AUDIT_AGENT_MODEL_OUTPUT_INVALID` | 422 | The answer is not a JSON object. | Call again. |
| `COMPLIANCE_AUDIT_AGENT_AGENT_PROVENANCE_VIOLATION` | 422 | The report has deltas and cites no event of the window. | Call again. |
| `COMPLIANCE_AUDIT_AGENT_WRITE_FAILED` | 502 | The proposal was not made or not answered as pending. | Call again. |

**Call shape**: `snippets/illustrative/check-drift.sh` (curl: `snippets/illustrative/check-drift.sh`)

### `POST /incidents/report`

Reconstruct an incident from a root audit event and propose the report.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_ADMIN`; acts in the project in the URL |
| Idempotent | no. Each call makes a new incident id and a new proposal. |
| Limits | the root is searched in the newest 2000 events of the last 400 days; 100 candidates |

**Input** (JSON body)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `root_event_id` | string | yes | none | 1 to 128 characters. An audit event id. |
| `depth` | integer | no | 10 | 1 to 50. Most related events returned. |

The model is shown the root and up to 100 events before it, and picks the related ones from them.

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `incident_summary` | string | The summary. When candidates were left out it ends with a note saying so. |
| `root_event_id` | string | Echo of the input. |
| `candidates_reviewed` | integer | Events before the root that the model saw. |
| `candidates_omitted` | integer | Events before the root that it did not see. |
| `prompt_truncated` | boolean | `true` when `candidates_omitted` is above 0. |
| `related_events` | array of object | Each `{ event_id, action, occurred_at }`, newest first, at most `depth`. Only events the model was shown. |
| `recommended_remediation` | string | Present when the model gave one. |
| `incident_id` | string | A UUID made for this call. |
| `generated_at` | ISO 8601 timestamp | |
| `pending_change_id`, `status` | string | The proposal's id and `queued`. |

The summary must name a token (id, resource id, action or actor id) of the root or the candidates, or the route answers `422`.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `root_event_id` or `depth` is invalid. | Fix the value. |
| `COLLECTION_MISSING` | 409 | The collection `_ext_compliance_audit_agent` does not exist in the project. The body also carries `collection`. | Yes, once an operator creates the collection in the Console (Data > Collections). |
| `COMPLIANCE_AUDIT_AGENT_ROOT_EVENT_NOT_FOUND` | 404 | The event is not among the newest 2000 events of the last 400 days. | Check the id. |
| `COMPLIANCE_AUDIT_AGENT_AUDIT_READ_FAILED` | 502 | The audit events could not be read. | Call again. |
| `COMPLIANCE_AUDIT_AGENT_INFERENCE_FAILED` | 503 | The model call failed. | Call again. |
| `COMPLIANCE_AUDIT_AGENT_MODEL_OUTPUT_INVALID` | 422 | The answer is not a JSON object with a non-empty `incident_summary`. | Call again. |
| `COMPLIANCE_AUDIT_AGENT_AGENT_PROVENANCE_VIOLATION` | 422 | The summary names nothing from the events. | Call again. |
| `COMPLIANCE_AUDIT_AGENT_WRITE_FAILED` | 502 | The proposal was not made or not answered as pending. | Call again. |

**Call shape**: `snippets/illustrative/report-an-incident.sh` (curl: `snippets/illustrative/report-an-incident.sh`)

### `GET /coverage`

Per-control coverage scores computed from approved narratives.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_ADMIN`; acts in the project in the URL |
| Idempotent | yes (read only) |
| Limits | `limit` 1 to 500; reads at most 10,000 approved narratives |

**Input** (query)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `framework` | string | yes | none | One of the six frameworks. |
| `limit` | integer | no | 100 | 1 to 500. |
| `cursor` | string | no | first page | A `next_cursor` from an earlier answer (an offset into the list, recomputed on every call). |

One item per control that has at least one approved narrative, sorted by `control_id`. A control with no approved narrative is not listed.

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `items` | array of object | See below. |
| `next_cursor` | string | Present when more items exist. |

Each item:

| Field | Type | Notes |
|---|---|---|
| `framework` | string | |
| `control_id` | string | |
| `score` | integer | 0 to 100. `round(base x recency)`. Base by the latest narrative's disposition: `evidence_complete` 100, `drift_detected` 60, `control_gap` 40, `manual_review` 20. Recency is 1 when the latest narrative is at most 30 days old, 0.75 up to 90 days, otherwise 0.5. |
| `evidence_count` | integer | Approved narratives of the control. |
| `last_updated` | ISO 8601 timestamp | When the latest narrative was generated. |
| `recency_days` | integer | Whole days since `last_updated`; -1 when it is not a date. |
| `disposition` | string | The latest narrative's disposition. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `framework` is missing or invalid, `limit` is out of range, or `cursor` is not one this route returned. | Fix the value. |
| `COMPLIANCE_AUDIT_AGENT_READ_FAILED` | 502 | The read failed, or more than 10,000 approved narratives exist. | Call again. |

**Call shape**: `snippets/illustrative/read-coverage.sh` (curl: `snippets/illustrative/read-coverage.sh`)

### `DELETE /actors/:actor_id/records`

Erase one actor from the approved records, for answering an erasure request.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_ADMIN`; acts in the project in the URL |
| Idempotent | yes. A repeat call changes only what is left and returns zero counts when nothing is. |
| Limits | scans at most 10,000 records (50 pages of 200) |

Narrative, drift and incident records whose `cited_actor_ids` include the actor are deleted. Baselines are the project's policy state and are kept: where the actor proposed or ratified one, the id is replaced by the fixed marker `erased` in `ratified_by`, `proposed_by` and `cited_actor_ids`. Baselines are changed first, and no record about the actor is deleted until every baseline change is applied. Pending proposals are not reached; once approved, a later call reaches them.

**Input** (path)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `actor_id` | string | yes | none | 1 to 128 characters. Not the value `erased`. |

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `actor_id` | string | Echo of the input. |
| `deleted` | integer | Records deleted by this call. |
| `baselines_redacted` | integer | Baselines kept with the actor's id replaced by `erased`. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `actor_id` is empty, longer than 128 characters, or `erased`. | Fix the value. |
| `COMPLIANCE_AUDIT_AGENT_ERASE_QUEUED` | 409 | A project approval policy queued a baseline change or a deletion. It was not applied and the erasure is not complete. | Approve the queued change or lift the policy, then call again. |
| `COMPLIANCE_AUDIT_AGENT_ERASE_FAILED` | 502 | The scan or a removal failed, or the collection holds more than 10,000 records (nothing is changed then). | Call again. Applied changes stay applied. |

**Call shape**: `snippets/illustrative/erase-an-actor.sh` (curl: `snippets/illustrative/erase-an-actor.sh`)

### `POST /schedules/stale-control-check`

The daily stale-control check. The platform scheduler calls it for the schedule `stale-control-check` (`@daily`); an operator cannot.

| | |
|---|---|
| Called by | the platform scheduler only. Any other caller is refused with `403` before anything is read. |
| Needs | no role; the request body is never read |
| Idempotent | a repeat fire proposes an alert again only while the earlier proposal is still waiting for approval |
| Limits | reads up to 1,000 stored records a call (5 pages of 200, within 20 seconds), proposes at most 50 alerts, re-reads at most 100 controls |

The install setting `scheduled_stale_control_check_enabled` is read first on every call, with `stale_control_days`, in one read; `frameworks_evaluation_cadence` is read next: `weekly` runs only on Mondays (UTC) and otherwise answers `{ "skipped": "not_due" }`, `on-demand` answers `{ "skipped": "cadence_on_demand" }`, and an unreadable cadence answers `settings_unavailable`. Off answers `{ "skipped": "disabled" }`. A setting that cannot be read, an enable that is not a boolean, or a `stale_control_days` that is present but not a whole number from 1 to 365 answers `{ "skipped": "settings_unavailable" }`. A missing `stale_control_days` is 90. A skip reads and proposes nothing.

When on, the call reads the agent's own approved narratives and takes the newest narrative of each control by `generated_at`. A control is stale when that narrative's disposition is not `evidence_complete` (at any age), or when it is `evidence_complete` and at least `stale_control_days` old but less than `stale_control_days` plus 30 days old. A control that has never had a narrative is not seen: the agent holds no list of a framework's controls, so it cannot be flagged. The call reads the existing alert records (at most 25 pages of 200; if they cannot all be read it proposes nothing and answers `stopped: "alerts_read_cap"`) and skips a control already alerted for the same narrative. Before each proposal it re-reads that control's narratives and builds the alert from the current newest one; if that narrative is now `evidence_complete` and fresh, or is already alerted, nothing is proposed. A failed re-read stops the call with `stopped: "reread_failed"` and nothing is proposed from the earlier copy. The alert is one `stale_control_alert` record proposed through Maker-Checker; the call writes and approves nothing. It calls no model, sends no message and reads no audit event. The record appears in no list, get or coverage route.

The call tries to emit one audit event with counts only (no ids, no content). The platform does not accept extension audit events yet, so the response carries `audit: "failed"` and no event is written until it does. A failed emit does not change the result of the run.

**Input**: none.

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `skipped` | string | `disabled` or `settings_unavailable`; present instead of the fields below. |
| `ran` | boolean | `true` when the check ran. |
| `records_read` | integer | Narratives, existing alert records and re-read records read this call. |
| `proposals` | integer | Alert records proposed this call. |
| `alerts` | integer | Equal to `proposals`. |
| `stopped` | string or null | `page_cap`, `time_budget`, `proposal_cap`, `reread_cap` or `reread_failed` when a bound or a failed re-read ended the call early; `null` otherwise. The next call continues. |
| `audit` | string | `failed` when the audit event could not be recorded; present on every response until the platform accepts extension audit events. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `COMPLIANCE_AUDIT_AGENT_SCHEDULE_CALLER_REQUIRED` | 403 | The caller is not the platform scheduler for this schedule. Nothing was read. | None; only the scheduler calls this route. |
| `COMPLIANCE_AUDIT_AGENT_READ_FAILED` | 502 | A narrative or alert read failed. | The next fire continues. |
| `COMPLIANCE_AUDIT_AGENT_WRITE_FAILED` | 502 | The alert could not be proposed. | The next fire continues. |

## Collections

### `_ext_compliance_audit_agent` (documents collection)

Approved records of all five kinds. The agent proposes into, reads from and deletes from this collection, and patches baselines in it during erasure. Fields common to every record: `id` (string, the platform's document id), `record_kind` (string: `baseline`, `narrative`, `drift`, `incident` or `stale_control_alert`), `proposed_by` (string, the operator), `cited_actor_ids` (array of string).

| Kind | Fields |
|---|---|
| `baseline` | `baseline_id` (string), `framework` (string), `baseline_snapshot_json` (string, the snapshot as JSON), `ratified_by` (string), `ratified_at` (ISO 8601 timestamp, the proposal time) |
| `narrative` | `narrative_id`, `framework`, `control_id`, `narrative` (string), `drift_flags` (array of string), `control_gaps` (array of string), `cited_event_ids` (array of string), `disposition` (string), `generated_at`, `window_since`, `window_until` (ISO 8601 timestamps), `events_reviewed`, `events_read`, `events_omitted` (integer), `prompt_truncated`, `window_truncated` (boolean), `model` (string, `phi-3-mini`) |
| `drift` | `drift_id`, `framework`, `baseline_id`, `classification` (string), `deltas` (array of object), `cited_event_ids`, `generated_at`, `window_since`, `window_until`, `events_reviewed`, `events_read`, `events_omitted`, `prompt_truncated`, `note` (string, only when truncated), `window_truncated` |
| `stale_control_alert` | `framework`, `control_id`, `narrative_id` (the narrative that was flagged), `flagged_disposition` (string), `flagged_at` (ISO 8601 timestamp), `days` (integer, the narrative's age in days when flagged, `-1` when its time is not a date). No narrative text. |
| `incident` | `incident_id`, `root_event_id`, `incident_summary` (string), `related_event_ids` (array of string, ids only), `candidates_in_prompt`, `candidates_omitted` (integer), `prompt_truncated` (boolean), `recommended_remediation` (string, empty when none), `generated_at`, `cited_event_ids` |

| | |
|---|---|
| Indexes | none declared by the extension |
| Who writes | an admin's approval of the agent's proposal in the platform approval queue; the agent's own patch of a baseline during erasure (`documents write` grant, for erasure only: the patch carries `cited_actor_ids`, `ratified_by` and `proposed_by` and nothing else) |
| Personal-data columns | declared in the manifest's `personal_data`, subject kind `member`, subject column `cited_actor_ids`: `cited_actor_ids`, `ratified_by`, `proposed_by` (class "identifier", the subject is the actor) and `narrative`, `incident_summary`, `recommended_remediation` (class "content", model text that can name an actor id) |
| Who reads | the agent's list and coverage routes, and its baseline lookup for drift checks (`documents read` grant) |
| Who deletes | the agent's erase route (`documents delete` grant, `PROJECT_ADMIN`) |
| Retention | none set; records stay until deleted |
| Largest page a read returns | 200 records |

Narrative records also hold `generated_day` (UTC date, `YYYY-MM-DD`; the daily limit counts on it). Narrative, drift and incident records also hold `review_tier` (`named_checker` or `standard`, set by `mc_evidence_threshold`). When `transparency_anchor_emit_enabled` is on, every record the ratify, narrative, drift and incident routes propose also holds `anchor_digest` (hex SHA-256 of its kind, ids, verdict, cited event ids and counts); a stale-control alert does not.

Drift and incident records are stored; no route reads them back. A `stale_control_alert` record is read only by the scheduled check itself; no list, get or coverage route returns it, and its `cited_actor_ids` is always empty.

## Errors

Every error has the body `{ "ok": false, "error": string, "code": string }`. None of the agent's errors carries a `reason` field.

| Code | Status | Meaning | Retry can succeed |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A request field is missing or out of range. `error` names the field and never the value. | No, until the request is fixed. |
| `COMPLIANCE_AUDIT_AGENT_ROOT_EVENT_NOT_FOUND` | 404 | The root event is not among the newest 2000 audit events of the last 400 days. | No, unless the id was wrong. |
| `COMPLIANCE_AUDIT_AGENT_BASELINE_NOT_RATIFIABLE` | 412 | The baseline snapshot has no entries. | No, until the snapshot has an entry. |
| `COMPLIANCE_AUDIT_AGENT_BASELINE_NOT_RATIFIED` | 412 | No approved baseline exists for the framework. | Yes, once a baseline is approved. |
| `COMPLIANCE_AUDIT_AGENT_AGENT_PROVENANCE_VIOLATION` | 422 | The model's answer cites nothing from the audit events. Nothing was proposed. | Yes. |
| `COMPLIANCE_AUDIT_AGENT_MODEL_OUTPUT_INVALID` | 422 | A drift or incident answer was not valid JSON of the expected shape. Nothing was proposed. | Yes. |
| `COMPLIANCE_AUDIT_AGENT_INFERENCE_FAILED` | 503 | The model call failed. | Yes. |
| `COMPLIANCE_AUDIT_AGENT_SETTINGS_UNAVAILABLE` | 503 | An install setting could not be read or holds a value its declaration does not allow. Nothing was read, called or proposed. | Yes, once the setting is corrected. |
| `COMPLIANCE_AUDIT_AGENT_FRAMEWORK_NOT_ENABLED` | 403 | The framework is not in the `enabled_frameworks` install setting. | No, until it is added. |
| `COMPLIANCE_AUDIT_AGENT_NARRATIVE_LIMIT_REACHED` | 429 | The project has reached `narrative_generation_max_per_day` approved narratives for today (UTC). | Yes, the next UTC day or when the setting is raised. |
| `COMPLIANCE_AUDIT_AGENT_AUDIT_READ_FAILED` | 502 | The audit events could not be read. | Yes. |
| `COMPLIANCE_AUDIT_AGENT_WRITE_FAILED` | 502 | The proposal could not be made, or the gateway did not answer it as pending. | Yes. |
| `COMPLIANCE_AUDIT_AGENT_READ_FAILED` | 502 | A record read failed, or more than 10,000 records match a scan. | Yes for a failed read; no for an oversized scan. |
| `COMPLIANCE_AUDIT_AGENT_ERASE_FAILED` | 502 | The erase scan or a removal failed, or the collection holds more than 10,000 records. | Yes for a failed read or removal. Call again to continue. |
| `COMPLIANCE_AUDIT_AGENT_ERASE_QUEUED` | 409 | A project approval policy queued a baseline change or a deletion; the erasure is not complete. | Yes, once the queued change is approved or the policy lifted. |
| `COMPLIANCE_AUDIT_AGENT_SCHEDULE_CALLER_REQUIRED` | 403 | The scheduled stale-control check was called by something other than the platform scheduler. | No. |

Errors the gateway raises before the agent runs (a missing or invalid token, a role below the route's role) are the gateway's and are not listed here. An unexpected failure inside the agent is returned by the host as a `500`.
