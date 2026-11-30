# NovaSphere Status : infrastructure AWS avec Terraform

Page de statut NovaSphere servie par nginx derrière un Application Load Balancer, en deux environnements isolés (`dev` et `prod`), déployée par GitHub Actions dans un AWS Academy Learner Lab.

- Module de la pile web : [terraform-aws-webstack](https://github.com/matisgagneux/terraform-aws-webstack), appelé par tag
- Architecture et choix : [ARCHITECTURE.md](ARCHITECTURE.md)
- Secrets, IAM et scan : [SECURITE.md](SECURITE.md)
- Règles de travail : [CONTRIBUTING.md](CONTRIBUTING.md)

## Arborescence

```
envs/dev, envs/prod        même code ; seules la clé du backend et le tfvars diffèrent
  backend.tf               state S3, une clé par environnement, verrou natif
  versions.tf              Terraform, provider AWS, default_tags
  variables.tf             variables avec validation, secret éphémère
  network.tf               VPC du registre (2 zones, subnets publics, sans NAT)
  main.tf                  AMI Amazon Linux 2023 et appel du module webstack
  secrets.tf               paramètre SSM SecureString en écriture seule (value_wo)
  outputs.tf               vpc_id, alb_dns_name
  terraform.tfvars.example modèle des valeurs (le vrai tfvars n'est jamais commité)
  ci_oidc_compte_classique.tf.exemple   fédération OIDC, documentaire
scripts/create-state-bucket.sh          crée le bucket du state (une seule fois)
scripts/ci-secrets.sh                   identifiants du lab vers les secrets du dépôt
.github/workflows/terraform-pr.yml      fmt, validate, plan en commentaire de PR
.github/workflows/terraform-apply.yml   apply dev au merge, prod après approbation, dérive
```

## Prérequis

- Terraform 1.11 ou plus (testé en 1.14.8)
- AWS CLI v2
- `gh` (GitHub CLI), connecté : `gh auth login`
- `openssl`
- Un AWS Academy Learner Lab démarré
- Être collaborateur du dépôt

## 1. Identifiants du Learner Lab

À chaque **Start Lab** (identifiants valables 4 heures) :

1. Dans le lab : **AWS Details**, puis **Show** à côté de *AWS CLI*, et copier le bloc.
2. Le charger dans un profil séparé `learnerlab`, sans afficher les valeurs :

```bash
pbpaste | tr -d '\r' | grep '^aws_' | while read -r line; do
  aws configure set "${line%%=*}" "${line#*=}" --profile learnerlab
done
aws configure set region us-east-1 --profile learnerlab

export AWS_PROFILE=learnerlab AWS_PAGER=""
aws sts get-caller-identity --query Arn --output text   # doit contenir voclabs
```

(Sous Linux, remplacer `pbpaste` par `xclip -o` ou coller le bloc dans un fichier temporaire.)

## 2. Bucket du state (une seule fois par compte)

Le Learner Lab interdit `aws_s3_bucket` dans Terraform : le bucket se crée à la CLI.

```bash
./scripts/create-state-bucket.sh novasphere-tfstate-$(aws sts get-caller-identity --query Account --output text)
```

Le bucket est versionné, chiffré (SSE-S3) et privé. Si son nom change, mettre à jour `bucket` dans `envs/dev/backend.tf` et `envs/prod/backend.tf`.

## 3. Brancher la CI sur le lab

```bash
./scripts/ci-secrets.sh
```

Le script vérifie que le profil est bien celui du lab (`voclabs`), puis écrit dans les secrets du dépôt :

| Secret | Contenu |
|---|---|
| `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` | identifiants de session du lab |
| `APP_SECRET_DEV`, `APP_SECRET_PROD` | secret applicatif aléatoire, créé une seule fois par environnement |

**À relancer à chaque Start Lab**, sinon la CI échoue avec des identifiants expirés.

Réglages du dépôt, à faire une fois par le propriétaire :

- **Settings → Rules** : ruleset sur `main` : pull request obligatoire, blocage du force-push et de la suppression, checks requis `fmt`, `plan (dev, APP_SECRET_DEV)` et `plan (prod, APP_SECRET_PROD)`, branche à jour avant le merge.
- **Settings → Environments → `prod`** : relecteur requis, déploiement autorisé depuis `main` uniquement.

## 4. Déployer (par la chaîne)

```bash
git checkout main && git pull
git checkout -b feat/mon-changement
# ... modifications ...
git add <fichiers> && git commit -m "feat: ..."
git push -u origin feat/mon-changement
gh pr create --fill
```

1. La PR lance `terraform-pr.yml` : `fmt`, puis `validate` et `plan` de dev et prod, postés en commentaire.
2. Relire les deux plans, puis merger : `gh pr merge --merge --delete-branch`.
3. Le merge lance `terraform-apply.yml` : **apply de dev**, puis le job **prod attend une approbation**.
4. Dans **Actions**, ouvrir le run, **Review deployments**, cocher `prod`, puis **Approve and deploy**.

Pour redéployer sans changement de code : **Actions → Terraform Apply → Run workflow → `apply`**.

## 5. Vérifier

```bash
cd envs/dev     # ou envs/prod
cp -n terraform.tfvars.example terraform.tfvars
terraform init -input=false
URL=$(terraform output -raw alb_dns_name)

# Les 2 instances sont saines derrière l'ALB
aws elbv2 describe-target-health \
  --target-group-arn $(aws elbv2 describe-target-groups --names novasphere-dev-tg --query 'TargetGroups[0].TargetGroupArn' --output text) \
  --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State]' --output table

# La page répond, alterne entre les instances et a lu son secret
for i in 1 2 3 4; do curl -s -w "  [HTTP %{http_code}]\n" "$URL" | grep -E "Environnement|Instance|Secret|HTTP"; done
```

Attendu : `healthy` sur les 2 instances, `HTTP 200`, l'identifiant d'instance qui alterne, et `Secret chargé : oui` avec une empreinte de 8 caractères (différente entre dev et prod). La valeur du secret n'est jamais affichée.

Le secret n'est pas dans le state :

```bash
terraform state pull | grep '"value_wo"'    # "value_wo": null
```

## 6. Détecter une dérive

**Actions → Terraform Apply → Run workflow → `drift`**. Le job lance `terraform plan -detailed-exitcode` sur dev et prod et passe au rouge si le réel ne correspond plus au code (code de sortie 2).

## 7. Détruire

La destruction se fait depuis le poste du référent AWS :

```bash
export TF_VAR_app_secret=x    # variable obligatoire, rien n'est écrit pendant un destroy
cd envs/prod && cp -n terraform.tfvars.example terraform.tfvars && terraform init -input=false && terraform destroy
cd ../dev    && cp -n terraform.tfvars.example terraform.tfvars && terraform init -input=false && terraform destroy
```

Attendu : `Destroy complete! Resources: 19 destroyed.` pour chacun. Le bucket du state, créé hors Terraform, est conservé. Puis **End Lab**.

## Travailler en local (sans passer par la CI)

Pour tester un changement avant d'ouvrir la PR :

```bash
cd envs/dev
cp -n terraform.tfvars.example terraform.tfvars
export TF_VAR_app_secret="$(openssl rand -hex 16)"
terraform init && terraform fmt -check && terraform validate && terraform plan
```

Le déploiement de référence reste celui de la CI.

## Problèmes connus dans le Learner Lab

| Symptôme | Cause | Solution |
|---|---|---|
| `Access denied when attempting to assume role ... AWSServiceRoleForAutoScaling` au premier apply | Rôle de service créé à la première utilisation, pas encore actif | Attendre une minute, relancer l'apply (l'ASG `tainted` est recréé) |
| `doesn't comply with restrictions` sur une description de SG | L'API AWS refuse les apostrophes et les accents | Corrigé dans le module `v1.0.1` |
| La CI échoue sur `ExpiredToken` | Identifiants du lab expirés | Start Lab, puis `./scripts/ci-secrets.sh` |
| `not authorized to perform: autoscaling:StartInstanceRefresh` | L instance refresh est interdit par le Learner Lab | Corrigé dans le module `v1.2.1` : nouvel ASG en create_before_destroy |
