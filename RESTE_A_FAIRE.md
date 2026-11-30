# Reste-à-faire (fiche de la séance 9)

Équipe : Matis GAGNEUX (équipe d'un membre, voir `CADRAGE.md`)

## État au checkpoint

- [x] Backend S3 partagé avec verrou, dès le premier commit Terraform
- [x] Module `terraform-aws-webstack` publié par tag (`v1.0.0`, `v1.0.1`, `v1.1.0`)
- [x] dev déployé : page servie par l'ALB, « Secret chargé : oui », secret absent du state
- [x] CI : plan dev et prod en commentaire de PR, apply dev au merge, prod après approbation
- [x] prod déployée par la CI après approbation
- [x] Fédération OIDC documentée (`ci_oidc_compte_classique.tf.exemple`)

## Reste à faire (trois items maximum)

| # | Item | Qui | Quand |
|---|---|---|---|
| 1 | ✅ Extension : tests du module (`terraform test`) et leur workflow, tag `v1.1.0` | Matis GAGNEUX | 30/11 |
| 2 | ✅ Livrables : README, ARCHITECTURE, SECURITE (scan checkov traité : 1 corrigé, les autres justifiés), CONTRIBUTING, CADRAGE | Matis GAGNEUX | 30/11 |
| 3 | Démonstration répétée (PR préparée avec un changement visible, dérive), tag `rendu-final` posé, infrastructure détruite après la soutenance | Matis GAGNEUX | avant la date de gel |

Date de gel (tag) : ________

Signature : ________
