#!/usr/bin/env bash
# Crée le bucket S3 qui porte les states Terraform de dev et de prod.
# Dans le Learner Lab, la ressource Terraform aws_s3_bucket est interdite :
# le bucket se crée à la CLI, une seule fois, dans le lab du référent AWS.
# Exemple : ./scripts/create-state-bucket.sh novasphere-tfstate-$(aws sts get-caller-identity --query Account --output text)
#
# Usage : ./scripts/create-state-bucket.sh <nom-du-bucket>
set -euo pipefail

REGION="us-east-1"
BUCKET="${1:?Usage : $0 <nom-du-bucket>}"

echo "Compte AWS : $(aws sts get-caller-identity --query Account --output text)"

if aws s3api head-bucket --bucket "$BUCKET" 2>/dev/null; then
  echo "Le bucket $BUCKET existe déjà, rien à créer."
else
  # En us-east-1, pas de --create-bucket-configuration
  aws s3api create-bucket --bucket "$BUCKET" --region "$REGION"
  echo "Bucket $BUCKET créé."
fi

# Versioning : permet de restaurer un state écrasé ou corrompu
aws s3api put-bucket-versioning --bucket "$BUCKET" \
  --versioning-configuration Status=Enabled

# Chiffrement au repos par défaut (SSE-S3)
aws s3api put-bucket-encryption --bucket "$BUCKET" \
  --server-side-encryption-configuration \
  '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"},"BucketKeyEnabled":true}]}'

# Aucun accès public : le state contient la carte de l'infrastructure
aws s3api put-public-access-block --bucket "$BUCKET" \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

echo "--- Vérification"
aws s3api get-bucket-versioning --bucket "$BUCKET"
aws s3api get-bucket-encryption --bucket "$BUCKET" \
  --query 'ServerSideEncryptionConfiguration.Rules[0].ApplyServerSideEncryptionByDefault'
