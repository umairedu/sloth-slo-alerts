# slos

This chart turns a list of services into Sloth `PrometheusServiceLevel` objects. Every service gets two SLOs, `requests-availability` (no 5xx) and `requests-latency` (faster than `latencySeconds`), each with a page and a ticket alert.

## Fields

| Field | Default | What it does |
|---|---|---|
| `services` | `[]` | One entry per service. A name on its own, or a map with `name` plus any of `objective`, `latencySeconds`, `minRequestsPerHour`. |
| `defaults.objective` | `99.9` | Target in percent, over Sloth's 30 day window. |
| `defaults.latencySeconds` | `"1.0"` | A request slower than this counts as bad for the latency SLO. Has to be a string from `metric.buckets`. |
| `defaults.minRequestsPerHour` | `100` | Below this rate in a window, the error ratio for that window is 0. `0` turns the floor off. |
| `metric.name` | `http_server_request_duration_seconds` | The histogram, without `_count` or `_bucket`. |
| `metric.serviceLabel` | `service_name` | The label that holds the service name. |
| `metric.statusLabel` | `http_response_status_code` | The label that holds the HTTP status. Anything matching `5..` is an error. |
| `metric.routeLabel` | `http_route` | The label `excludeRoutes` is matched against. |
| `metric.buckets` | OTel defaults, `"0.005"` to `"10.0"` | The `le` values exactly as they appear in Prometheus. |
| `excludeRoutes` | `/health.*\|/ready.*\|/metrics` | Regex of routes that never count. |
| `labels` | `{}` | Extra labels on every SLO, which Sloth copies to every rule and alert. |
| `prometheusRuleLabels` | `{}` | Labels on the `PrometheusServiceLevel` objects. Sloth copies them onto the generated `PrometheusRule`. Put your Prometheus rule selector's label here, e.g. `release: kube-prometheus-stack`. |
| `runbookUrl` | `runbooks/slo-burn.md` in this repo | Goes into the `runbook_url` annotation. |

## Why latencySeconds is a string

Prometheus matches `le` as text. Prometheus 3 stores a bucket of 1 second as `le="1.0"`, so `le="1"` matches nothing, the latency SLO reads 0 errors forever, and nothing looks broken. The chart refuses to render a `latencySeconds` that isn't in `metric.buckets`. With `latencySeconds: "1"` on a service called `export`:

```
$ docker run --rm -v "$PWD:/work" docker.io/umairedu/sloth-slo-alerts:1 slos.yaml
Error: execution error at (slos/templates/servicelevels.yaml:9:4): export: latencySeconds "1" is not one of metric.buckets [0.005 0.01 0.025 0.05 0.075 0.1 0.25 0.5 0.75 1.0 2.5 5.0 7.5 10.0]. Prometheus matches le as a string, so this SLO would measure nothing.
```

Not sure how yours look? `count by (le) (your_metric_bucket)` in Prometheus lists them.

## Rules that never load

The Prometheus Operator only loads `PrometheusRule` objects that match its `ruleSelector`, which in kube-prometheus-stack is `release: <release name>`. Sloth's `--extra-labels` doesn't help here: it puts the label on every series, not on the object. Sloth copies the labels of a `PrometheusServiceLevel` onto the `PrometheusRule` it creates, so `prometheusRuleLabels` is the place. It's copied when Sloth generates the rule, so a label added to an existing SLO shows up on the next change to that SLO.

To see what your Prometheus selects on:

```bash
kubectl get prometheus -A -o jsonpath='{.items[*].spec.ruleSelector}'
```

## Start the error series at 0

If a service only creates its `5xx` series on the first failure, that series starts at 1 and `rate()` has no earlier sample to compare with. The first failed request is never counted. Most client libraries let you create the label combinations at startup; in Go it's one line per series:

```go
duration.WithLabelValues("/api", "500")
```

## Picking minRequestsPerHour

At 99.9% the fast page fires when more than 1.44% of requests fail in the last 5 minutes and the last hour. A service that gets 3 requests an hour crosses that with one failure. The floor says how much traffic a window needs before its ratio means anything. 100 an hour is where one failed request is 1%, just under the page line.

Below the floor nothing alerts for that service, even a real outage. Cover quiet services with a synthetic probe, or lower the floor for the ones you care about.

## Small example

[examples/minimal.yaml](../../examples/minimal.yaml). OpenTelemetry metric names, three services, one with a slower latency target:

```yaml
services:
  - checkout
  - catalog
  - name: export
    latencySeconds: "2.5"
```

## A different setup

[examples/spring-boot.yaml](../../examples/spring-boot.yaml). Spring Boot with Micrometer, which names things differently and only has the buckets you ask for:

```yaml
# Spring Boot services with Micrometer, scraped by Prometheus.
# application.yaml on each service:
#   management.metrics.tags.application: ${spring.application.name}
#   management.metrics.distribution.slo.http.server.requests: 250ms,500ms,1s,2s
services:
  - orders
  - payments
  - name: invoices
    objective: 99.5
    latencySeconds: "2.0"
  - name: notifications
    minRequestsPerHour: 30

defaults:
  latencySeconds: "0.5"

metric:
  name: http_server_requests_seconds
  serviceLabel: application
  statusLabel: status
  routeLabel: uri
  buckets: ["0.25", "0.5", "1.0", "2.0"]

excludeRoutes: "/actuator.*"

labels:
  team: payments

runbookUrl: https://wiki.example.com/runbooks/slo
```

## slo-check

The image runs `slo-check`, which renders the chart with your values, runs `sloth validate` and `sloth generate`, and then `promtool check rules` on the result.

```
slo-check [-o rules.yaml] values.yaml [more-values.yaml ...]
```

`-o` writes the generated rule groups to a file, for `promtool test rules` or a look at what Sloth made. Several values files are merged in order, like `helm -f`.
