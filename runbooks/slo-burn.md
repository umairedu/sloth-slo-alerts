# SLO burn alerts

`SLOAvailabilityBurn` and `SLOLatencyBurn` mean a service is using its error budget faster than it can afford. The description says how many requests went wrong and out of how many.

- **page**: at this pace the 30 day budget is gone in about 2 days (14.4x over 1h and 5m, or 6x over 6h and 30m). Look now.
- **ticket**: gone before the 30 days are over (3x over 1d and 2h, or 1x over 3d and 6h). Look this week.

A page hides the ticket for the same SLO, so you get one of them.

## First checks

How fast it's burning (1 means on pace to use exactly the budget):

```promql
slo:current_burn_rate:ratio{sloth_service="checkout"}
```

How much budget is left:

```promql
slo:period_error_budget_remaining:ratio{sloth_service="checkout"}
```

Which routes fail (swap the labels if your metric uses other names):

```promql
sum by (http_route, http_response_status_code) (
  rate(http_server_request_duration_seconds_count{service_name="checkout", http_response_status_code=~"5.."}[15m]))
```

Then the usual: what was deployed, what changed in a dependency.

## The budget shows NaN or nothing

The SLI went 0/0 at some point, and one NaN in 30 days makes the average NaN. It happens when a window has no requests at all and the SLO has no floor (`minRequestsPerHour: 0`). Set a floor, then wait for the bad samples to leave the 30 day window, or delete the series in Prometheus.

## A quiet service had an outage and nothing paged

Expected. Below `minRequestsPerHour` the SLI reads 0. Check the traffic:

```promql
sum(rate(http_server_request_duration_seconds_count{service_name="quiet"}[1h])) * 3600
```

If that service matters, lower its floor in the values file or put a synthetic probe on it.
