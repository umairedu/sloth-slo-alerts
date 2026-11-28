#!/bin/sh
# Everything CI checks, run through the same image the GitHub Action uses.
set -eu
cd "$(dirname "$0")"
img=sloth-slo-alerts:dev
run() { docker run --rm -v "$PWD:/work" "$@"; }

docker build -q -t "$img" -f toolbox/Dockerfile . >/dev/null
mkdir -p .build
trap 'rm -rf .build' EXIT

run --entrypoint helm "$img" lint charts/slos
run "$img" -o .build/rules.yaml charts/slos/ci/busy-and-quiet-values.yaml
cp charts/slos/ci/burn-alerts.test.yaml .build/
run --entrypoint promtool "$img" test rules .build/burn-alerts.test.yaml

for f in kind/slos.yaml examples/*.yaml; do run "$img" "$f"; done

# Prometheus 3 has no le="1" bucket, only "1.0". This one has to fail.
printf 'services:\n  - name: export\n    latencySeconds: "1"\n' > .build/wrong-le.yaml
if run "$img" .build/wrong-le.yaml 2>/dev/null; then
  echo "latencySeconds \"1\" should have been rejected" >&2
  exit 1
fi
echo "all checks passed"
