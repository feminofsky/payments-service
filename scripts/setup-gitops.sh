#!/usr/bin/env bash
# Run on the repository owner's workstation. Never put the App key in Git.
set -euo pipefail
set +x
export GH_HOST=github.com
unset GH_DEBUG
app=feminofsky/payments-service
catalog=feminofsky/platform-lab-gitops
env_api="repos/$app/environments/gitops"

[[ "$(gh api user --jq .login)" == feminofsky ]] || { echo "Use the GitHub owner account feminofsky." >&2; exit 1; }

protect() {
  local repo=$1 check=$2 url="repos/$1/branches/main"
  if [[ "$(gh api "$url" --jq .protected)" == false ]]; then
    printf 'Require a PR and %s on %s main, including admins? [y/N] ' "$check" "$repo"
    read -r answer
    [[ "$answer" == y || "$answer" == Y ]] || exit 1
    # Existing protections are never replaced.
    [[ "$(gh api "$url" --jq .protected)" == false ]] || exit 1
    gh api --method PUT "$url/protection" --input - --silent <<JSON
{"required_status_checks":{"strict":false,"checks":[{"context":"$check","app_id":15368}]},
 "enforce_admins":true,"required_pull_request_reviews":{"required_approving_review_count":0},
 "restrictions":null,"allow_force_pushes":false,"allow_deletions":false}
JSON
  fi
  gh api "$url/protection" | jq -e --arg check "$check" '
    .required_pull_request_reviews != null and
    (.required_status_checks.contexts | index($check) != null)' >/dev/null ||
    { echo "Check $repo main protection manually. Expected PRs and $check." >&2; exit 1; }
}

protect "$app" verify
protect "$catalog" catalog
environments=$(gh api "repos/$app/environments" --paginate --jq '.environments[].name')
if ! grep -qx gitops <<< "$environments"; then
  gh api --method PUT "$env_api" --silent --input - <<'JSON'
{"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}
JSON
  gh api --method POST "$env_api/deployment-branch-policies" -f name=main -f type=branch --silent
fi
gh api "$env_api" | jq -e '.deployment_branch_policy.custom_branch_policies == true' >/dev/null &&
gh api "$env_api/deployment-branch-policies" | jq -e '
  .total_count == 1 and .branch_policies[0].name == "main" and .branch_policies[0].type == "branch"' >/dev/null ||
  { echo 'Restrict the gitops environment to the branch main only, then retry.' >&2; exit 1; }

names=$(gh api "repos/$app/actions/variables" --paginate --jq '.variables[].name')
keys=$(gh api "$env_api/secrets" --paginate --jq '.secrets[].name')
repo_keys=$(gh api "repos/$app/actions/secrets" --paginate --jq '.secrets[].name')
if grep -qx GITOPS_CLIENT_ID <<< "$names" || grep -qx GITOPS_PRIVATE_KEY <<< "$keys" || grep -qx GITOPS_PRIVATE_KEY <<< "$repo_keys"; then
  echo "Existing App settings found. Review them in GitHub before rotating credentials." >&2
  exit 1
fi
echo 'Create a private GitHub App using the following link. Leave webhooks off.'
echo 'https://github.com/settings/apps/new?name=feminofsky-payments-gitops&url=https%3A%2F%2Fgithub.com%2Ffeminofsky%2Fpayments-service&public=false&webhook_active=false&contents=write&pull_requests=write'
echo 'Install it only on platform-lab-gitops. Generate a private key and keep the PEM outside all repositories.'
read -r -p 'App client ID (not the client secret): ' client
[[ "$client" =~ ^[A-Za-z0-9_.-]+$ ]] || exit 1
read -r -p 'Absolute path to the downloaded PEM file: ' key
[[ "$key" == /* && -f "$key" && ! -L "$key" ]] || exit 1
if git -C "$(dirname "$key")" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo 'Move the key outside the Git working tree.' >&2
  exit 1
fi
openssl rsa -in "$key" -noout -check -passin pass: >/dev/null
gh secret set GITOPS_PRIVATE_KEY --repo "$app" --env gitops < "$key"
gh variable set GITOPS_CLIENT_ID --repo "$app" --body "$client"
echo 'Configured GitOps delivery.'
read -r -p 'Run Delivery on main to publish and propose a digest now? [y/N] ' answer
if [[ "$answer" == y || "$answer" == Y ]]; then
  gh workflow run delivery.yml --repo "$app" --ref main
fi
