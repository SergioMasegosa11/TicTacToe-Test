#!/usr/bin/env bash
# Traegt die Werte EINER Umgebung in das gleichnamige GitHub Environment ein
# (Auftrag 324-2). Quelle der Wahrheit ist der OpenTofu-Output des passenden
# Workspaces - so koennen GitHub und Infrastruktur nicht auseinanderlaufen
# (z.B. nach destroy+apply von staging: neue IP + neuer SSH-Schluessel).
#
# Verwendung (im Ordner infra/ oder von ueberall):
#   bash infra/update-github-env.sh staging
#   bash infra/update-github-env.sh prod
#
# Voraussetzungen: gh (angemeldet: gh auth login) und tofu im PATH oder via $TOFU.
set -euo pipefail

env_name="${1:?Verwendung: $0 <staging|prod>}"
case "$env_name" in staging|prod) ;; *) echo "Unbekannte Umgebung: $env_name" >&2; exit 1 ;; esac

cd "$(dirname "$0")"
TOFU="${TOFU:-tofu}"

"$TOFU" workspace select "$env_name" >/dev/null
repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner)

# Environment anlegen, falls es noch nicht existiert (idempotent).
gh api --method PUT "repos/$repo/environments/$env_name" >/dev/null
echo "GitHub Environment '$env_name' in $repo vorhanden."

# Unkritische Werte als Environment-Variables (oeffentliche Adressen/Namen).
# -R pinnt das Ziel-Repo: in einem Fork wuerde gh sonst evtl. das Upstream-Repo
# waehlen und mit 404 scheitern.
gh variable set EC2_HOST           -R "$repo" --env "$env_name" --body "$("$TOFU" output -raw public_ip)"
gh variable set EC2_USER           -R "$repo" --env "$env_name" --body "ec2-user"
gh variable set S3_BUCKET_FRONTEND -R "$repo" --env "$env_name" --body "$("$TOFU" output -raw frontend_bucket)"
gh variable set FRONTEND_URL       -R "$repo" --env "$env_name" --body "$("$TOFU" output -raw frontend_url)"

# Der private SSH-Schluessel ist GEHEIM -> Environment-Secret. Er wird direkt von
# tofu nach gh gepiped und landet nie in einer Datei oder im Terminal.
"$TOFU" output -raw ssh_private_key | gh secret set EC2_SSH_PRIVATE_KEY -R "$repo" --env "$env_name"

echo "Fertig: Variables + Secret fuer '$env_name' gesetzt (EC2_HOST=$("$TOFU" output -raw public_ip))."
echo "Hinweis: Die AWS_*-Secrets bleiben Repo-Secrets (gleiches Lab-Konto fuer beide Umgebungen)."
