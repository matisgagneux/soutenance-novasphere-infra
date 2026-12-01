Matis : Infrastructure Terraform : architecture : https://github.com/matisgagneux/soutenance-novasphere-infra / https://github.com/matisgagneux/terraform-aws-webstack
Homai : Configuration et secret :  https://github.com/ordonezhomai/terraform-aws-novasphere-web / https://github.com/ordonezhomai/novasphere-infra
Moadh : Chaîne CI/CD : https://github.com/Mdh931/terraform-aws-webstack-moadh / https://github.com/Mdh931/novasphere-moadh
Victor : Sécurité et livrables : https://github.com/matisgagneux/soutenance-novasphere-infra / https://github.com/matisgagneux/terraform-aws-webstack




# Architecture

## Schéma

```
                        Internet
                           │ HTTP :80
          ┌────────────────▼────────────────┐
          │  ALB  novasphere-<env>-alb      │  SG alb : 80 depuis 0.0.0.0/0
          │  listener :80 → target group    │
          └───────┬─────────────────┬───────┘
                  │ :80             │ :80       SG web : 80 depuis le SG alb seulement,
   VPC 10.0.0.0/16 (un VPC par env) │           aucun port 22
   ┌──────────────┼─────────────────┼──────────────┐
   │ us-east-1a   │                 │  us-east-1b  │
   │ subnet public│                 │ subnet public│
   │  10.0.1.0/24 │                 │  10.0.2.0/24 │
   │   ┌──────────▼──┐        ┌─────▼───────┐      │
   │   │ EC2 AL2023  │        │ EC2 AL2023  │      │   Auto Scaling Group
   │   │ nginx       │        │ nginx       │      │   min 2, max 4, contrôle ELB
   │   │ IMDSv2      │        │ IMDSv2      │      │   Launch Template
   │   └──────┬──────┘        └──────┬──────┘      │
   └──────────┼──────────────────────┼─────────────┘
              │ ssm:GetParameter (LabInstanceProfile), sortie par l'Internet Gateway
              ▼
   Parameter Store  /novasphere/<env>/app_secret  (SecureString)

   S3 novasphere-tfstate-<compte>
     novasphere/dev/terraform.tfstate     verrou natif (.tflock), versionné, chiffré
     novasphere/prod/terraform.tfstate

   GitHub Actions
     PR      : fmt → validate + plan dev/prod → commentaire
     merge   : apply dev → [approbation prod] → apply prod
     manuel  : apply, ou drift (plan -detailed-exitcode)
```

Chaque environnement a son VPC, son ALB, son ASG, son secret et son state. Les deux VPC utilisent le même plan d'adresses : ils ne sont jamais reliés entre eux.

## Décisions

| Sujet | Choix | Pourquoi |
|---|---|---|
| Environnements | Deux répertoires `envs/dev` et `envs/prod`, même code | Un state par env, et un `apply` en dev ne peut pas toucher la prod. La différence tient dans `backend.tf` (la clé) et le tfvars |
| State | S3 + `use_lockfile` | Partagé, versionné, chiffré, verrou sans DynamoDB (Terraform 1.11+) |
| Module | `terraform-aws-webstack` dans son propre dépôt, appelé par tag | Version figée par environnement ; un changement du module passe par un nouveau tag (`v1.0.1` a corrigé un bug trouvé en dev) |
| VPC | Module public `terraform-aws-modules/vpc/aws ~> 6.0` | Imposé par le cahier ; code maintenu et connu |
| Sortie internet des instances | Subnets publics avec IP publique, sans NAT | La NAT Gateway est facturée à l'heure. Le SG web refuse tout trafic entrant sauf depuis l'ALB |
| AMI | Amazon Linux 2023, la plus récente, via `data "aws_ami"` | CLI AWS et agent SSM inclus ; pas d'ID codé en dur |
| Métadonnées | IMDSv2 obligatoire, `hop_limit = 1` | Bloque le vol des identifiants de l'instance par SSRF |
| Disponibilité | ASG min 2 sur 2 zones, `health_check_type = "ELB"` | Une instance dont nginx ne répond plus est remplacée, pas seulement une machine éteinte |
| Mises à jour | Nouvel ASG à chaque version du Launch Template (`create_before_destroy`, `min_elb_capacity`) | Les nouvelles instances doivent être saines derrière l ALB avant la destruction de l ancien ASG : aucune coupure. L instance refresh est interdit par le Learner Lab (SCP) |
| Secret | `aws_ssm_parameter` SecureString, `value_wo` et variable `ephemeral` | La valeur n'est ni dans le code, ni dans le plan, ni dans le state |
| Page | Environnement, ID d'instance, « secret chargé : oui » + empreinte de 8 caractères | Prouve la lecture du secret et la répartition de charge sans rien divulguer |
| Valeurs par env | La CI recopie `terraform.tfvars.example` | Une seule source de vérité pour les valeurs non secrètes |
| CI | Identifiants de session du lab en secrets du dépôt | OIDC impossible dans le lab ; la version OIDC est documentée dans `ci_oidc_compte_classique.tf.exemple` |
| Prod | Environnement GitHub `prod` avec relecteur requis, branche `main` uniquement | Aucune modification de la prod sans plan relu et approbation |
| Dérive | Job `drift` lancé à la main | Les identifiants du lab expirent en 4 h : un lancement nocturne échouerait presque toujours |

## Alternatives écartées

| Alternative | Raison |
|---|---|
| Workspaces Terraform | Interdits par le cahier ; un seul répertoire rend un `apply` dans le mauvais env trop facile |
| NAT Gateway + subnets privés | Coût horaire dans un lab à budget fixe ; la sécurité vient du SG web fermé |
| Table DynamoDB pour le verrou | Inutile depuis `use_lockfile` |
| Rôle IAM dédié aux instances | `iam:CreateRole` interdit par le lab ; `LabInstanceProfile` imposé, politique idéale dans `SECURITE.md` |
| Paire de clés SSH | Interdite par le socle ; Session Manager remplace SSH |
| Secrets Manager | Payant par secret ; Parameter Store SecureString suffit pour un secret par environnement |
| Bucket du state créé par Terraform | `aws_s3_bucket` refusé dans le lab ; script CLI `scripts/create-state-bucket.sh` |
| HTTPS | Pas de domaine dans le lab |
| Dérive planifiée chaque nuit | Échecs systématiques avec des identifiants expirés |
| Instance refresh de l ASG | `autoscaling:StartInstanceRefresh` refusé par la politique du Learner Lab |

## L'extension choisie : tests de module

Le dépôt du module contient `tests/webstack.tftest.hcl`, lancé par `terraform test` avec un provider AWS simulé (`mock_provider`) : aucun appel à AWS, aucun coût. Les tests vérifient les exigences du socle (IMDSv2, ASG d'au moins 2 instances avec contrôle ELB, aucun port 22, instances joignables uniquement depuis l'ALB) et que les validations refusent les mauvaises valeurs. Ils tournent sur chaque pull request du module (`.github/workflows/test.yml`), donc un changement qui casserait une exigence ne peut pas recevoir de nouveau tag.
