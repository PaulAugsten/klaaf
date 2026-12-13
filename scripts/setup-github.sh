#!/usr/bin/env bash
# Idempotent GitHub setup: merge settings, security features and a ruleset on main.
# Run after the first push, and again whenever a workflow job is added, renamed or removed.
#
#   ./scripts/setup-github.sh
#
# Needs gh signed in with admin access. Private-repo rulesets need a paid plan.
set -euo pipefail

REPO="${REPO:-PaulAugsten/klaaf}"
REQUIRED_REVIEWS="${REQUIRED_REVIEWS:-0}"

if ! command -v gh >/dev/null; then
    echo "error: needs the GitHub CLI: https://cli.github.com/" >&2
    exit 1
fi
if ! gh auth status >/dev/null 2>&1; then
    if [[ -t 0 ]]; then
        echo "==> gh is not signed in"
        gh auth login
    else
        echo "error: gh is not signed in; run 'gh auth login' first" >&2
        exit 1
    fi
fi
login="$(gh api user --jq .login)"
echo "==> Setting up ${REPO} as ${login}"

echo "==> Merge settings (squash only, PR title becomes the commit on main)"
gh api --method PATCH "repos/${REPO}" \
    -F allow_squash_merge=true \
    -F allow_merge_commit=false \
    -F allow_rebase_merge=false \
    -f squash_merge_commit_title=PR_TITLE \
    -f squash_merge_commit_message=PR_BODY \
    -F allow_auto_merge=true \
    -F allow_update_branch=true \
    -F delete_branch_on_merge=true \
    >/dev/null

echo "==> Security features"
# Renovate reads Dependabot alerts; Dependabot's own fix PRs would duplicate Renovate's.
gh api --method PUT "repos/${REPO}/vulnerability-alerts" >/dev/null
gh api --method DELETE "repos/${REPO}/automated-security-fixes" >/dev/null
gh api --method PUT "repos/${REPO}/private-vulnerability-reporting" >/dev/null
# Push protection blocks pushes that contain a detected secret (free on public repos).
gh api --method PATCH "repos/${REPO}" --input - >/dev/null <<'JSON'
{
    "security_and_analysis": {
        "secret_scanning": { "status": "enabled" },
        "secret_scanning_push_protection": { "status": "enabled" }
    }
}
JSON

echo "==> Actions permissions"
# Every action is SHA-pinned, so GitHub can reject any that use a mutable tag.
gh api --method PUT "repos/${REPO}/actions/permissions" \
    -F enabled=true \
    -f allowed_actions=all \
    -F sha_pinning_required=true \
    >/dev/null
# Read-only GITHUB_TOKEN unless a workflow asks for more; workflows can't approve PRs.
gh api --method PUT "repos/${REPO}/actions/permissions/workflow" \
    -f default_workflow_permissions=read \
    -F can_approve_pull_request_reviews=false

# Bots author automated commits unless repo variables name someone.
# SETUP_GITHUB_COMMIT_AS_ME=1 makes that the signed-in gh user.
current_author="$(gh variable list --repo "${REPO}" --json name,value \
    --jq '.[] | select(.name == "RENOVATE_GIT_AUTHOR") | .value')"
commit_as_me="${SETUP_GITHUB_COMMIT_AS_ME:-}"
if [[ "${commit_as_me}" != 1 && -z "${current_author}" && -t 0 ]]; then
    read -r -p "Author automated commits as ${login} instead of bots? [y/N] " answer || answer=""
    if [[ "${answer}" == [yY]* ]]; then
        commit_as_me=1
    fi
fi
if [[ "${commit_as_me}" == 1 ]]; then
    email="$(gh api user --jq '"\(.id)+\(.login)@users.noreply.github.com"')"
    echo "==> Automated commits authored as ${login} <${email}>"
    gh variable set RENOVATE_GIT_AUTHOR --repo "${REPO}" --body "${login} <${email}>"
    gh variable set RELEASE_GIT_AUTHOR_NAME --repo "${REPO}" --body "${login}"
    gh variable set RELEASE_GIT_AUTHOR_EMAIL --repo "${REPO}" --body "${email}"
elif [[ -n "${current_author}" ]]; then
    echo "==> Automated commits authored as ${current_author} (existing repo variable)"
else
    echo "    WARNING: automated commits will be authored by bots;" \
        "re-run with SETUP_GITHUB_COMMIT_AS_ME=1 to author them as ${login}"
fi

# Lets semantic-release push its release commit past the main ruleset.
if ! gh secret list --repo "${REPO}" | grep -q '^RELEASE_DEPLOY_KEY\b'; then
    echo "==> Release deploy key"
    keydir="$(mktemp -d)"
    trap 'rm -rf "${keydir}"' EXIT
    ssh-keygen -t ed25519 -N '' -C "semantic-release@${REPO}" -f "${keydir}/key" >/dev/null
    gh repo deploy-key add "${keydir}/key.pub" --repo "${REPO}" --allow-write --title semantic-release
    gh secret set RELEASE_DEPLOY_KEY --repo "${REPO}" <"${keydir}/key"
fi

for secret in CI_AUTOMATION_TOKEN RELEASE_TOKEN; do
    if ! gh secret list --repo "${REPO}" | grep -q "^${secret}\b"; then
        echo "    NOTE: secret ${secret} is not set yet - see README.md > Repository setup"
    fi
done

# Required checks match workflow job ids, so keep these in sync with .github/workflows/.
ruleset="$(
    cat <<JSON
{
    "name": "main",
    "target": "branch",
    "enforcement": "active",
    "conditions": { "ref_name": { "include": ["~DEFAULT_BRANCH"], "exclude": [] } },
    "bypass_actors": [{ "actor_id": null, "actor_type": "DeployKey", "bypass_mode": "always" }],
    "rules": [
        { "type": "deletion" },
        { "type": "non_fast_forward" },
        { "type": "required_linear_history" },
        {
            "type": "pull_request",
            "parameters": {
                "required_approving_review_count": ${REQUIRED_REVIEWS},
                "dismiss_stale_reviews_on_push": true,
                "require_code_owner_review": false,
                "require_last_push_approval": false,
                "required_review_thread_resolution": true,
                "allowed_merge_methods": ["squash"]
            }
        },
        {
            "type": "required_status_checks",
            "parameters": {
                "strict_required_status_checks_policy": true,
                "required_status_checks": [
                    { "context": "pre-commit" },
                    { "context": "lint" },
                    { "context": "typecheck" },
                    { "context": "knip" },
                    { "context": "unit" },
                    { "context": "build" },
                    { "context": "conventional" },
                    { "context": "scan" },
                    { "context": "analyze" },
                    { "context": "review" }
                ]
            }
        }
    ]
}
JSON
)"

existing_id="$(gh api "repos/${REPO}/rulesets" --jq '.[] | select(.name == "main") | .id')"
if [[ -n "${existing_id}" ]]; then
    echo "==> Updating ruleset 'main' (#${existing_id})"
    gh api --method PUT "repos/${REPO}/rulesets/${existing_id}" --input - <<<"${ruleset}" >/dev/null
else
    echo "==> Creating ruleset 'main'"
    gh api --method POST "repos/${REPO}/rulesets" --input - <<<"${ruleset}" >/dev/null
fi

echo "Done."
