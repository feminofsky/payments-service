#!/usr/bin/env bash
set -euo pipefail
arch=$1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL --retry 3 https://github.com/aquasecurity/trivy/releases/download/v0.77.0/trivy_0.77.0_Linux-64bit.tar.gz -o "$tmp/trivy.tgz"
echo "c9504e6ff8184b91e8e7266c84ad8538f76347f1e5488e07cb083855883cd9a6  $tmp/trivy.tgz" | sha256sum -c -
tar -xzf "$tmp/trivy.tgz" -C "$tmp" trivy
if [[ "$arch" == amd64 ]]; then
  "$tmp/trivy" fs --scanners secret --exit-code 1 .
fi
mkdir -p dist
docker buildx build --platform "linux/$arch" --provenance=false --load \
  --build-arg REVISION="$GITHUB_SHA" -t "payments:$arch" .
docker save -o dist/image.tar "payments:$arch"
"$tmp/trivy" image --input dist/image.tar --platform "linux/$arch" --scanners vuln \
  --severity HIGH,CRITICAL --exit-code 1
"$tmp/trivy" image --input dist/image.tar --platform "linux/$arch" \
  --format cyclonedx --output dist/sbom.cdx.json
jq -e '.bomFormat == "CycloneDX" and (.components | length > 0)' dist/sbom.cdx.json
if [[ "$arch" == amd64 ]]; then
  docker run -d --name smoke --read-only --cap-drop ALL --security-opt=no-new-privileges \
    -p 127.0.0.1:18080:8080 payments:amd64
  trap 'docker rm -f smoke; rm -rf "$tmp"' EXIT
  url=http://127.0.0.1:18080
  curl -fsS --retry 5 --retry-connrefused "$url/readyz"
  curl -fsS "$url/healthz"
  curl -fsS "$url/" | jq -e --arg rev "$GITHUB_SHA" '.revision == $rev'
  curl -fsS -H 'Content-Type: application/json' -d '{"amount_minor":1250,"currency":"GBP"}' \
    "$url/v1/payments/simulate" | jq -e '.status == "simulated" and .amount_minor == 1250'
fi
