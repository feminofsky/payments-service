#!/usr/bin/env bash
# Real Git remotes on disk, a fake gh executable and no network or credentials.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1 GIT_ALLOW_PROTOCOL=file
export GITHUB_REPOSITORY=feminofsky/payments-service GITHUB_REF=refs/heads/main GITHUB_RUN_ID=123
export GITHUB_STEP_SUMMARY="$tmp/summary" APP_SLUG=test-app PATH="$tmp:$PATH"
export CASE_DIR="$tmp"
unset GH_TOKEN GITHUB_TOKEN
git config --global user.email test@localhost
git config --global user.name test
git init -q -b main "$tmp/base"
git -C "$tmp/base" commit -qm initial --allow-empty
git clone -q --bare "$tmp/base" "$tmp/catalog.git"
git config --global url."file://$tmp/base".insteadOf https://github.com/feminofsky/payments-service.git
git config --global url."file://$tmp/catalog.git".insteadOf https://github.com/feminofsky/platform-lab-gitops.git
GITHUB_SHA=$(git -C "$tmp/base" rev-parse HEAD)
export GITHUB_SHA
ref=release/payments-$GITHUB_SHA
file=teams/team-a/team-a/payments/kustomization.yaml
digest=$(printf 'sha256:%064d' 9)
cat > "$tmp/gh" <<'MOCK'
#!/usr/bin/env bash
set -eu
case "$1 $2" in
  'pr list') echo "${EXISTING:-}" ;;
  'pr create')
    [[ "$*" == *"--repo feminofsky/platform-lab-gitops --base main --head release/payments-$GITHUB_SHA "* ]]
    echo "$*" >> "$CASE_DIR/requests"
    echo 'https://example.invalid/pull/1' ;;
  *) exit 1 ;;
esac
MOCK
chmod +x "$tmp/gh"
propose() {
  RUNNER_TEMP=$(mktemp -d "$tmp/run.XXXXXX")
  export RUNNER_TEMP
  scripts/propose.sh "$1"
}

propose "$digest"
git --git-dir="$tmp/catalog.git" show "$ref:$file" | cmp - <(scripts/render.sh "$digest")
[[ $(git --git-dir="$tmp/catalog.git" diff --name-only main "$ref") == "$file" ]]
[[ $(git --git-dir="$tmp/catalog.git" rev-parse main) == "$GITHUB_SHA" ]]
# Resume after an interrupted PR creation without another commit.
before=$(git --git-dir="$tmp/catalog.git" rev-parse "$ref")
propose "$digest"
[[ $(git --git-dir="$tmp/catalog.git" rev-parse "$ref") == "$before" ]]
if propose "$(printf 'sha256:%064d' 8)"; then exit 1; fi
EXISTING='OPEN existing-draft' propose "$digest"
EXISTING='CLOSED previously-reviewed' propose "$digest"
grep -q 'OPEN existing-draft' "$GITHUB_STEP_SUMMARY"
grep -q 'CLOSED previously-reviewed' "$GITHUB_STEP_SUMMARY"
git --git-dir="$tmp/catalog.git" update-ref refs/heads/main "$before"
propose "$digest"
grep -q 'already contains' "$GITHUB_STEP_SUMMARY"
git -C "$tmp/base" commit -qm newer --allow-empty
propose "$digest"
grep -q 'Superseded' "$GITHUB_STEP_SUMMARY"
[[ $(grep -c '^pr create' "$tmp/requests") == 2 ]]
echo 'Promotion tests passed'
