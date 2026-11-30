# Sécurité

## Les secrets et où ils vivent

| Secret | Où il vit | Où il ne va jamais |
|---|---|---|
| Identifiants AWS du lab (clé, clé secrète, jeton de session, 4 h) | `~/.aws/config` du référent (profil `learnerlab`) ; secrets du dépôt `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` | Code, historique Git, logs de CI, captures |
| Secret applicatif dev | Parameter Store `/novasphere/dev/app_secret` (SecureString, clé KMS `aws/ssm`) ; secret du dépôt `APP_SECRET_DEV` ; sur les instances dev, `/etc/novasphere/app_secret` (600, root) | Code, tfstate, plan, script de démarrage, page web |
| Secret applicatif prod | `/novasphere/prod/app_secret` ; `APP_SECRET_PROD` ; instances prod | Idem ; jamais lisible par la CI ou les instances de dev dans la politique idéale |

### Comment le secret circule

1. `scripts/ci-secrets.sh` génère une valeur aléatoire (`openssl rand -hex 16`) et l'envoie directement dans `gh secret set` par un pipe : elle n'est jamais affichée.
2. La CI la passe à Terraform par `TF_VAR_app_secret`. La variable est `sensitive` et **`ephemeral`** : Terraform ne l'écrit ni dans le plan ni dans le state.
3. `aws_ssm_parameter` la reçoit en **`value_wo`** (écriture seule) : envoyée à AWS, jamais enregistrée. Pour la changer, on incrémente `app_secret_version`.
4. Le script de démarrage ne reçoit que le **nom** de l'environnement (`templatefile`). Il lit le chemin `/novasphere/<env>/app_secret` avec le profil de l'instance, écrit le fichier en 600, puis `unset` la variable. Pas de `set -x`, qui l'écrirait dans les logs.
5. La page affiche « Secret chargé : oui » et `sha256sum | cut -c1-8`, jamais la valeur.

### Vérifications

```bash
# Le secret n'est pas dans le state
terraform -chdir=envs/dev state pull | grep '"value_wo"'   # "value_wo": null

# Rien dans le dépôt ni dans son historique
git grep -n -i -E "aws_secret_access_key|aws_session_token|ASIA[0-9A-Z]{16}" $(git rev-list --all) || echo "rien"

# Preuve sur l'instance sans afficher la valeur (Session Manager)
sudo stat -c "%n %a %U:%G %s octets" /etc/novasphere/app_secret
```

Les logs de CI masquent automatiquement les secrets du dépôt (`***`), et aucun job n'affiche de variable d'environnement.

## Réseau

- SG de l'ALB : seul le port 80 est ouvert depuis internet.
- SG des instances : port 80 accepté **uniquement depuis le SG de l'ALB**. Aucun port 22, aucune paire de clés. L'administration passe par Session Manager.
- Les instances ont une IP publique pour sortir (paquets, API SSM) sans NAT Gateway ; elles restent injoignables directement, puisque le SG refuse tout autre trafic entrant.
- IMDSv2 obligatoire (`http_tokens = "required"`, `hop_limit = 1`).
- L'ALB rejette les en-têtes HTTP invalides (`drop_invalid_header_fields`).

## La politique IAM que l'instance devrait avoir

Le Learner Lab interdit `iam:CreateRole` et impose `LabInstanceProfile`, beaucoup trop large. Sur un compte classique, le rôle des instances de `<env>` aurait seulement :

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "LireLeSecretDeSonEnvironnement",
      "Effect": "Allow",
      "Action": "ssm:GetParameter",
      "Resource": "arn:aws:ssm:us-east-1:<compte>:parameter/novasphere/<env>/*"
    },
    {
      "Sid": "DechiffrerViaSSMSeulement",
      "Effect": "Allow",
      "Action": "kms:Decrypt",
      "Resource": "*",
      "Condition": { "StringEquals": { "kms:ViaService": "ssm.us-east-1.amazonaws.com" } }
    }
  ]
}
```

plus la politique gérée `AmazonSSMManagedInstanceCore` pour Session Manager. Une instance de dev ne pourrait donc jamais lire `/novasphere/prod/*`.

## L'écart OIDC

Dans le lab, la CI utilise des identifiants de session stockés dans GitHub : valables 4 h, avec tous les droits du lab, utilisables par tout job du dépôt. Sur un compte classique, on les supprimerait au profit d'OIDC : GitHub émet un jeton signé à chaque job, AWS vérifie qu'il vient de ce dépôt (et de `main` ou de l'environnement `prod`), et donne des droits limités pendant une heure. Rien n'est stocké, rien n'est réutilisable. Le code est dans `envs/<env>/ci_oidc_compte_classique.tf.exemple` (non appliqué : extension `.exemple`).

Mesures prises en attendant :

- `ci-secrets.sh` vérifie que le profil est celui du lab (`voclabs`) avant d'envoyer quoi que ce soit ;
- workflows en `pull_request` (jamais `pull_request_target`), jeton GitHub limité par `permissions` ;
- secrets applicatifs séparés par environnement (`secrets[matrix.secret]`) ;
- environnement `prod` protégé : relecteur requis, branche `main` uniquement ;
- dépôt sans fork autorisé à recevoir les secrets ; collaborateurs limités.

## Résultats du scan

Outil : checkov, `checkov -d . --framework terraform` sur le projet et sur le module.

### Premier passage (30/11)

| Dépôt | Réussis | Échecs |
|---|---|---|
| Projet (dev + prod) | 8 | 8 (4 contrôles, chacun dans dev et dans prod) |
| Module | 18 | 6 |

### Traitement de chaque alerte

| Contrôle | Où | Décision | Justification |
|---|---|---|---|
| `CKV_AWS_394` zones de disponibilité non figées | `envs/*/network.tf` | **Corrigé** | `data "aws_availability_zones"` remplacé par `azs = ["us-east-1a", "us-east-1b"]` : la liste ne change plus si AWS ajoute une zone |
| `CKV_TF_1` module non épinglé par hash de commit | appel du module `web` | Accepté (`#checkov:skip`) | Le cahier impose un appel par tag `ref=vX.Y.Z`. Les tags du module ne sont jamais déplacés (règle de `CONTRIBUTING.md`) |
| `CKV_TF_1` module non épinglé par hash de commit | appel du module `vpc` | Accepté (`#checkov:skip`) | Module du registre épinglé par version `~> 6.0` ; la version exacte est figée par `.terraform.lock.hcl` |
| `CKV_AWS_337` paramètre SSM sans clé KMS dédiée | `envs/*/secrets.tf` | Accepté (`#checkov:skip`) | Chiffré par la clé gérée `aws/ssm`. Une clé KMS dédiée (1 $/mois, politique de clé à écrire) serait l'amélioration sur un compte classique |
| `CKV_AWS_260` port 80 ouvert depuis 0.0.0.0/0 | module, SG de l'ALB | Accepté | C'est le rôle de l'ALB : la page est publique. Les instances, elles, n'acceptent que le SG de l'ALB |
| `CKV_AWS_382` sortie ouverte vers 0.0.0.0/0 | module, SG des instances | Accepté | Sans NAT ni VPC endpoints, les instances sortent par internet pour installer nginx et joindre l'API SSM / Parameter Store. Amélioration : VPC endpoints SSM et un dépôt de paquets interne, puis sortie limitée au port 443 |
| `CKV_AWS_382` sortie ouverte vers 0.0.0.0/0 | module, SG de l'ALB | Accepté, amélioration notée | L'ALB n'a besoin de joindre que les instances sur le port 80. Restreindre la sortie au bloc du VPC est prévu dans une prochaine version du module |
| `CKV_AWS_150` ALB sans protection contre la suppression | module | Accepté | Dans le lab, l'environnement doit pouvoir être détruit par `terraform destroy` en fin de session. Sur un compte classique : activé pour prod via une variable |
| `CKV_AWS_91` ALB sans journaux d'accès | module | Accepté | Nécessite un bucket S3 dédié (création interdite par Terraform dans le lab) et coûte en stockage. À activer sur un compte classique |
| `CKV_AWS_2` listener ALB en HTTP | module | Accepté | Pas de domaine ni de certificat dans le lab ; HTTPS est une extension non retenue (voir `CADRAGE.md`) |

### Relancer le scan

```bash
checkov -d . --framework terraform --compact --quiet
checkov -d ../terraform-aws-webstack --framework terraform --compact --quiet
```

Sur le projet, après correction et `#checkov:skip`, il ne reste aucun échec ; les contrôles ignorés apparaissent en « Skipped » avec leur justification. Les alertes du module sont acceptées et justifiées ci-dessus.
