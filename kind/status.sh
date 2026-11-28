#!/bin/sh
# What the SLOs say right now: budget left, what fired, what reached a person.
set -eu
ctx=kind-sloth-slo

query() {
  kubectl --context "$ctx" -n monitoring exec prometheus-kps-prometheus-0 -c prometheus -- \
    promtool query instant http://localhost:9090 "$1"
}
# promtool prints {labels} => value @[time]; keep service, SLO, severity and value.
rows() {
  awk -F' => ' '{
    split($2, v, " "); svc = slo = sev = ""
    if (match($1, /sloth_service="[^"]+"/)) svc = substr($1, RSTART + 15, RLENGTH - 16)
    if (match($1, /sloth_slo="requests-[^"]+"/)) slo = substr($1, RSTART + 20, RLENGTH - 21)
    if (match($1, /severity="[^"]+"/)) sev = substr($1, RSTART + 10, RLENGTH - 11)
    print svc, slo, sev, v[1]
  }' | sort
}

echo "Error budget left (30 day window, so far)"
query 'slo:period_error_budget_remaining:ratio' | rows |
  awk '{ printf "  %-14s %-13s %s\n", $1, $2, ($3 == "NaN") ? "NaN" : sprintf("%.0f%%", $3 * 100) }'

echo
echo "Fired in the last 20 minutes"
query 'max by (sloth_service, sloth_slo, severity) (max_over_time(ALERTS{alertstate="firing",alertname=~"SLO.*"}[20m]))' |
  rows | awk '{ printf "  %-14s %-13s %s\n", $1, $2, $3 }'

echo
echo "In Alertmanager now (suppressed = inhibited by a page)"
kubectl --context "$ctx" -n monitoring exec alertmanager-kps-alertmanager-0 -c alertmanager -- \
  amtool alert query --alertmanager.url=http://localhost:9093 --active --inhibited \
  -o extended 'alertname=~SLO.*' | tr -d '"' |
  awk 'NR > 1 { for (i = 1; i <= NF; i++) { if ($i ~ /^severity=/) sev = substr($i, 10); if ($i ~ /^sloth_service=/) svc = substr($i, 15); if ($i ~ /^sloth_slo=/) slo = substr($i, 20) }
       printf "  %-14s %-13s %-7s %s\n", svc, slo, sev, $NF }' | sort
