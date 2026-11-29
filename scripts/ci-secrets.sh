#!/usr/bin/env bash
# Copie les identifiants du Learner Lab dans les secrets du dépôt GitHub.
# À relancer à chaque Start Lab (identifiants valables 4 h).
# Aucune valeur n'est affichée : tout passe par des pipes vers gh.
set -euo pipefail

PROFILE="${AWS_PROFILE:-learnerlab}"

# On vérifie qu'on est bien dans le lab avant d'envoyer quoi que ce soit
ARN=$(aws sts get-caller-identity --profile "$PROFILE" --query Arn --output text)
case "$ARN" in
  *voclabs*) echo "Lab OK : $ARN" ;;
  *) echo "Ce n'est pas le Learner Lab ($ARN), arrêt." >&2; exit 1 ;;
esac

aws configure get aws_access_key_id     --profile "$PROFILE" | gh secret set AWS_ACCESS_KEY_ID
aws configure get aws_secret_access_key --profile "$PROFILE" | gh secret set AWS_SECRET_ACCESS_KEY
aws configure get aws_session_token     --profile "$PROFILE" | gh secret set AWS_SESSION_TOKEN

# Secret applicatif : un par environnement, généré une seule fois
for env in DEV PROD; do
  if ! gh secret list | grep -q "^APP_SECRET_${env}\b"; then
    openssl rand -hex 16 | gh secret set "APP_SECRET_${env}"
    echo "APP_SECRET_${env} créé"
  fi
done

gh secret list
