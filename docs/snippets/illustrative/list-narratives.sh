#!/bin/sh
# List approved narratives. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_ADMIN).
curl --fail-with-body -sS \
  "<gateway-url>/@<project-slug>/extensions/compliance-audit-agent/api/narratives?framework=soc2&limit=10" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}"
