# Fiche de cadrage (séance 8)

## Équipe

| Membre | Rôle | Compte GitHub |
|---|---|---|
| Matis GAGNEUX | Référent Git et référent AWS (son Learner Lab porte toute l'infrastructure) | `matisgagneux` |

- **Équipe d'un seul membre** : les projets sont réalisés individuellement. Suppléant AWS : aucun.
- Conséquence : GitHub interdit d'approuver sa propre pull request. La protection de `main` exige la pull request, les checks `fmt` et `plan`, mais pas d'approbation par un tiers. L'environnement `prod` a le membre lui-même comme relecteur requis.
- **Dépôts publics** :
  - projet : https://github.com/matisgagneux/soutenance-novasphere-infra
  - module : https://github.com/matisgagneux/terraform-aws-webstack

## Le contexte

- **Application** : NovaSphere Status, la page de statut publique de la plateforme NovaSphere.
- **Métier** : informer les utilisateurs de l'état de la plateforme et montrer, pour l'exploitation, quel environnement et quelle instance répondent.
- **Ce que servent les instances** : une page HTML servie par nginx sur `/`, qui affiche l'environnement, l'identifiant de l'instance et « Secret chargé : oui » avec une empreinte de 8 caractères (jamais la valeur).
- **Environnements** : `dev` et `prod`, répertoires `envs/dev` et `envs/prod`, même module au même tag.

## L'extension choisie

**Tests de module (`terraform test`)**

- **Ressources** : aucune. Les tests utilisent `mock_provider` : aucun appel à AWS.
- **Coût horaire** : 0 $.
- **Contenu** : `tests/webstack.tftest.hcl` dans le dépôt du module. Il vérifie IMDSv2, l'ASG d'au moins 2 instances avec contrôle ELB, l'absence de port 22, l'accès aux instances réservé à l'ALB, le nommage par environnement, et que les validations refusent un environnement inconnu, un seul subnet et `min_size` à 1.
- **CI** : `.github/workflows/test.yml` dans le dépôt du module, sur chaque pull request.

## Ce qui est écarté, et pourquoi

- **NAT Gateway** : facturée à l'heure, inutile (instances en subnets publics, entrée limitée à l'ALB).
- **HTTPS** : pas de domaine dans le lab.
- **RDS** : coût horaire, aucun besoin pour une page de statut.
- **Workspaces Terraform** : refusés par le cahier, remplacés par deux répertoires.
- **Paire de clés SSH et port 22** : interdits par le socle.

## Validation

Validée par l'intervenant le `____` :

- [ ] telle quelle
- [ ] réduite à : `____`
