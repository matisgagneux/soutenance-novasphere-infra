# Règles de travail

Projet mené par un seul membre (voir `CADRAGE.md`). Les règles d'équipe de la séance 1 sont gardées, adaptées à ce cas.

## Branches et pull requests

- `main` est protégée : aucun push direct, aucun force-push, aucune suppression. La règle s'applique aussi au propriétaire.
- Une branche par sujet, nommée `feat/...`, `fix/...`, `docs/...` ou `chore/...`.
- Tout passe par une pull request vers `main`. Jamais de fork : un fork ne reçoit pas les secrets de la CI.
- Une PR ne peut être mergée que si `fmt`, `plan (dev)` et `plan (prod)` sont verts et si la branche est à jour avec `main`.
- Avant de merger, relire les deux plans postés en commentaire : nombre de ressources créées, modifiées, **détruites**.
- Équipe d'un membre : aucune approbation n'est exigée sur les PR (GitHub interdit d'approuver sa propre PR). La relecture automatique de Copilot est lue et traitée, mais ne remplace pas la relecture du plan.

## Commits

- Format : `type(portée): résumé`, par exemple `fix(prod): ...`, `feat(ci): ...`.
- Types : `feat`, `fix`, `docs`, `chore`, `test`.
- Commits faits depuis le poste du membre, sous son nom.
- Un changement de dev se fait aussi dans prod, dans le même commit : le code des deux environnements reste identique (`diff -r envs/dev envs/prod` ne montre que la clé du backend et le tfvars).

## Avant chaque push

```bash
terraform fmt -recursive
terraform -chdir=envs/dev validate
terraform -chdir=envs/prod validate
git status   # jamais de terraform.tfvars, de .terraform/ ni de *.tfstate
```

## Module

- Le module vit dans `terraform-aws-webstack`. Ses changements passent aussi par une PR, puis `terraform test` doit passer.
- Chaque changement donne un **nouveau** tag (`vX.Y.Z`). Un tag publié n'est jamais déplacé ni supprimé.
- Les environnements changent de version dans une PR dédiée, en même temps pour dev et prod.

## Déploiement

- Le déploiement se fait par la CI : merge sur `main`, apply de dev, puis apply de prod après approbation de l'environnement `prod`.
- `terraform apply` en local : seulement en dev, pour tester avant la PR.
- `terraform destroy` en fin de session, depuis le poste du référent AWS, puis **End Lab**.
- Mise à jour d'un provider : volontaire, dans une PR dédiée, dans dev et prod (`terraform init -upgrade` dans les deux).

## Secrets

- Jamais de valeur secrète dans un fichier, un message de commit, une PR, un log ou une capture d'écran.
- Les identifiants AWS du lab vivent dans `~/.aws/config` (profil `learnerlab`) et dans les secrets du dépôt, via `scripts/ci-secrets.sh`.
- Le secret applicatif passe par `TF_VAR_app_secret` (local) ou `APP_SECRET_DEV` / `APP_SECRET_PROD` (CI).
