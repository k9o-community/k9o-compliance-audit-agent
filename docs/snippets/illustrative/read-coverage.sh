#!/bin/sh
# Read per-control coverage scores. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_ADMIN).
curl --fail-with-body -sS \
  "<gateway-url>/@<project-slug>/extensions/compliance-audit-agent/api/coverage?framework=soc2" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}"
