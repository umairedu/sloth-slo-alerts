#!/bin/sh
# kind cluster with kube-prometheus-stack, Sloth, four fake services and their SLOs.
set -eu
cd "$(dirname "$0")"
cluster=sloth-slo
k() { kubectl --context "kind-$cluster" "$@"; }
h() { helm --kube-context "kind-$cluster" "$@"; }

if ! kind get clusters | grep -qx "$cluster"; then
  prev=$(kubectl config current-context 2>/dev/null || true)
  kind create cluster --name "$cluster" --config cluster.yaml
  [ -z "$prev" ] || kubectl config use-context "$prev" >/dev/null
fi

docker build -q -t fakesvc:dev fakesvc >/dev/null
kind load docker-image fakesvc:dev --name "$cluster"

h upgrade --install kps kube-prometheus-stack --version 92.22.0 \
  --repo https://prometheus-community.github.io/helm-charts \
  -n monitoring --create-namespace -f kps-values.yaml --wait --timeout 10m
h upgrade --install sloth sloth --version 0.16.0 --repo https://slok.github.io/sloth \
  -n monitoring -f sloth-values.yaml --wait

# name:fail:slow, as fractions of requests
for s in checkout:0.05:0 catalog:0:0.004 quiet:0.5:0 quiet-nofloor:0.5:0; do
  set -- $(echo "$s" | tr : ' ')
  sed "s/__NAME__/$1/g; s/__FAIL__/$2/; s/__SLOW__/$3/" fakesvc.yaml | k apply -f -
done
k apply -f traffic.yaml
k wait --for=condition=Available deploy --all --timeout 3m

h upgrade --install slos ../charts/slos -f slos.yaml
echo
echo "Traffic is running. Check back in about 15 minutes with ./kind/status.sh"
