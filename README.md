# payments-service

Team A's Go service for practicing delivery to the platform lab. It simulates a payment response in memory. It has no payment provider, database or card fields. Send synthetic amounts only.

## Run locally

Use the Go version in [go.mod](go.mod), a C compiler for the race detector, Bash and Make.

```sh
make test
make run
```

In a second terminal, try GBP 12.50.

```sh
curl -fsS http://localhost:8080/v1/payments/simulate \
  -H 'Content-Type: application/json' \
  -d '{"amount_minor":1250,"currency":"GBP"}'
```

Expect `{"amount_minor":1250,"currency":"GBP","status":"simulated"}`. Amounts must be positive integers up to 100,000,000 in GBP, EUR or USD. A malformed body returns 400, a wrong content type 415, and unsupported values 422.

| Endpoint | Purpose |
| --- | --- |
| GET / | Service name, simulation mode and build revision |
| GET /readyz | Readiness, including 503 while draining |
| GET /healthz | Process health |
| POST /v1/payments/simulate | Validate a synthetic payment and echo the amount |

For a container run, use `make image` then `docker run --rm --read-only --cap-drop ALL -p 127.0.0.1:8080:8080 payments:dev`.

## What a merge delivers

[Delivery](.github/workflows/delivery.yml) runs Go formatting, vet, race tests and digest validation alongside Linux AMD64 and ARM64 builds. Each build produces a non-root scratch image, fails on HIGH or CRITICAL Trivy findings and uploads a CycloneDX SBOM. The AMD64 runner also checks the API inside Docker. Require the aggregate **verify** check and a pull request on main. No cluster is needed.

On main, the publish job pushes those scanned archives to GHCR, attests each platform's SBOM, assembles a multi-platform index and uses GitHub OIDC with Cosign to sign and verify the index digest. The job summary contains the immutable reference. Tags use the full source SHA. To verify independently, authenticate to GHCR if needed and set DIGEST to the sha256 value from the summary.

```sh
cosign verify \
  --certificate-identity https://github.com/feminofsky/payments-service/.github/workflows/delivery.yml@refs/heads/main \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  "ghcr.io/feminofsky/payments-service@$DIGEST"
```

## Promotion to Team A

The [GitOps catalog](https://github.com/feminofsky/platform-lab-gitops) owns deployments. Preview the proposed file with `scripts/render.sh "$DIGEST"`. It uses the catalog's HTTP base, preserves the BusyBox PostSync DNS check, and sets application health probes. The hook checks service discovery only. The container smoke test covers HTTP.

1. Protect main in both repositories. Confirm the team-a namespace can pull the GHCR package and that the platform verifies the workflow identity above. The lab's localhost registry rule alone does not cover GHCR.
2. Install a dedicated GitHub App only on platform-lab-gitops with Contents and Pull requests read/write. Set the payments-service Actions secret `GITOPS_PRIVATE_KEY` first and the Actions variable `GITOPS_CLIENT_ID` last. Keep the key out of Git. Without the ID, the workflow stops after publishing.
3. Run Delivery on main. The App opens a review PR for `teams/team-a/team-a/payments/kustomization.yaml`. It never merges. Check the version and catalog CI before approving. Argo CD discovers team-a-payments after the catalog merge. No kubeconfig or Argo CD token enters this repository.
4. To roll back, revert the catalog change through a PR to the last known good digest. Reverting first onboarding removes the service when Argo prunes it.
