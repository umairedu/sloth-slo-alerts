FROM ghcr.io/slok/sloth:v0.16.0 AS sloth
FROM quay.io/prometheus/prometheus:v3.15.1 AS prometheus
FROM alpine/helm:3.19.0 AS helm
FROM mikefarah/yq:4.48.1 AS yq

FROM alpine:3.22
COPY --from=sloth /usr/local/bin/sloth /usr/local/bin/
COPY --from=prometheus /bin/promtool /usr/local/bin/
COPY --from=helm /usr/bin/helm /usr/local/bin/
COPY --from=yq /usr/bin/yq /usr/local/bin/
COPY charts/slos /chart
COPY toolbox/slo-check /usr/local/bin/slo-check
# No USER: GitHub runs Docker actions as root and mounts the workspace for it.
WORKDIR /work
ENTRYPOINT ["slo-check"]
