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
