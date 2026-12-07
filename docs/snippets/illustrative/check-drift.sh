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
