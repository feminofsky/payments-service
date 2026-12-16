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

### One-time owner setup

After merging the setup changes, use an updated checkout of main on your Mac. Install GitHub CLI, jq and OpenSSL. Sign in as the owner with repository administration access. Run this outside Actions.

```sh
gh auth status
make setup-gitops
```

1. The helper asks before enabling PR-only main with the GitHub Actions checks **verify** for this service and **catalog** for platform-lab-gitops. It leaves existing protection intact. It creates a **gitops** Actions environment restricted to the main branch, or checks the current restriction.
2. Open the prefilled GitHub link it prints. Register a private App with webhooks disabled. Grant Contents and Pull requests read/write plus default Metadata read. Choose **Install App**, then **Only select repositories** and select **platform-lab-gitops** alone. The App needs no access to payments-service.
3. In the App settings, copy the client ID and generate a private key. Keep the downloaded PEM outside repositories. Enter the ID and the absolute path when prompted. The helper uses GitHub CLI to encrypt the key from standard input and store it as the environment secret `GITOPS_PRIVATE_KEY`. It sets the repository variable `GITOPS_CLIENT_ID` last. Never paste the key into chat or source files. Keep the original in a secure vault.
4. Choose whether to run Delivery on main immediately. The job summary links to the proposed PR. Check its single-file diff, the **catalog** result and the signed index digest before approving. The bot never merges. An earlier draft for another release stays untouched.

### Release and recovery

The publish job verifies the signature before promotion. The propose job requests a short-lived App installation token scoped to the catalog. A missing client ID skips promotion. No kubeconfig or Argo CD token is used.

- A retry preserves open and closed PRs, resumes a matching branch after an interrupted push and stops on unexpected changes. A superseded release or a manifest already on main needs no PR.
- Merging the reviewed catalog PR lets Argo CD discover `team-a-payments`. Kyverno checks the payments workflow identity and signing predicate. The smoke test checks HTTP and the PostSync hook checks DNS.
- Revert the catalog change through a PR to return to the last known good digest. Reverting the first onboarding removes the service when Argo prunes it.
- To pause proposals, remove the client ID variable. To revoke access, suspend the App installation and rotate or delete its key. The helper refuses to overwrite existing App settings.
