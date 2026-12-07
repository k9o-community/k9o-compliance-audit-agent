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
