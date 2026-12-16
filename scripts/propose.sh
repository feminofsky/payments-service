#!/usr/bin/env bash
set -euo pipefail
repo=feminofsky/platform-lab-gitops
file=teams/team-a/team-a/payments/kustomization.yaml
branch="release/payments-$GITHUB_SHA"
scripts/render.sh "$1" > "$RUNNER_TEMP/payments.yaml"
gh auth setup-git --hostname github.com
git clone --depth 1 --branch main "https://github.com/$repo.git" "$RUNNER_TEMP/catalog"
cd "$RUNNER_TEMP/catalog"
git switch -c "$branch"
# Never follow a symlink in the target path while holding write access.
for path in teams teams/team-a teams/team-a/team-a teams/team-a/team-a/payments "$file"; do
  [[ ! -L "$path" ]] || exit 1
done
mkdir -p "$(dirname "$file")"
cp "$RUNNER_TEMP/payments.yaml" "$file"
git add -- "$file"
if git diff --cached --quiet; then exit 0; fi
git -c user.name='payments delivery' -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
  commit -m "Promote payments-service ${GITHUB_SHA:0:12} to team-a"
git push origin "HEAD:refs/heads/$branch"
gh pr create --repo "$repo" --base main --head "$branch" \
  --title "Team A payments ${GITHUB_SHA:0:12}" \
  --body "Signed image ghcr.io/feminofsky/payments-service@$1

Source https://github.com/$GITHUB_REPOSITORY/commit/$GITHUB_SHA
Evidence https://github.com/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID

Confirm the cluster can pull this digest and verify the workflow signer before merging."
