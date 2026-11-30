# VPC du registre public : 2 zones, subnets publics, pas de NAT Gateway
module "vpc" {
  #checkov:skip=CKV_TF_1:module du registre épinglé par version (~> 6.0), version exacte figée par .terraform.lock.hcl
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name = "${var.project}-${var.environment}"
  cidr = "10.0.0.0/16"

  # Zones fixées : la liste ne change pas si AWS ajoute une zone (checkov CKV_AWS_394)
  azs            = ["us-east-1a", "us-east-1b"]
  public_subnets = ["10.0.1.0/24", "10.0.2.0/24"]

  # Pas de NAT Gateway (payante à l'heure, inutile ici)
  enable_nat_gateway = false

  # IP publique au lancement : les instances sortent sur internet sans NAT
  map_public_ip_on_launch = true
}
