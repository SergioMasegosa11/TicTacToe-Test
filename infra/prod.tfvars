# Umgebung PROD (Auftrag 324-2): von Anfang an sauber benannt, komplett getrennt
# von staging (eigener Workspace = eigener State, eigene Instanz, eigene IP,
# eigener Bucket, eigener SSH-Schluessel).
#
# Verwendung (immer zuerst den passenden Workspace waehlen!):
#   tofu workspace select prod
#   tofu plan  -var-file=prod.tfvars
#   tofu apply -var-file=prod.tfvars
environment = "prod"
region      = "us-east-1"

# 0.0.0.0/0 wie bei staging: SSH-Deploys kommen von GitHub-Runnern ohne feste IP;
# Schutz bleibt die Key-Authentifizierung (eigener prod-Schluessel!).
allowed_cidr = "0.0.0.0/0"

# Neue Umgebung -> saubere Namen mit "-prod" sind hier gratis (alles wird eh neu erstellt).
name_prefix = "tictactest-prod"

# Einmalig per CLI erstellt, analog zu staging (Learner-Lab-SCP, siehe infra/s3.tf):
#   aws s3api create-bucket --bucket tictactest-sergio-prod
frontend_bucket = "tictactest-sergio-prod"
