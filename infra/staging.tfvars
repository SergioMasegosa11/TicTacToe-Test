# Umgebung STAGING (Auftrag 324-2): das ist die bisherige, "historisch gewachsene"
# Umgebung - sie wurde per Workspace-Migration uebernommen, NICHT neu gebaut.
#
# Verwendung (immer zuerst den passenden Workspace waehlen!):
#   tofu workspace select staging
#   tofu plan  -var-file=staging.tfvars
#   tofu apply -var-file=staging.tfvars
#
# Diese Datei ist bewusst committet: sie enthaelt KEINE Geheimnisse (nur Namen,
# Region und einen oeffentlichen CIDR). Geheim sind nur State + privater Schluessel.
environment = "staging"
region      = "us-east-1"

# 0.0.0.0/0 statt eigener IP: deploy.yml verbindet sich per SSH von GitHub-Runnern,
# die keine festen IPs haben. Schutz bleibt die Key-Authentifizierung (kein Passwort-Login).
allowed_cidr = "0.0.0.0/0"

# BEWUSST ohne "-staging"-Suffix: die Ressourcen (Key Pair, Security Group, Instanz)
# existieren bereits unter diesen Namen. Ein Umbenennen waere KEIN In-Place-Update,
# sondern wuerde Key Pair + Security Group ERSETZEN und damit auch die Instanz neu
# erstellen (deployter Stand weg, neue IP). Die Zuordnung zur Umgebung passiert
# stattdessen ueber den Environment-Tag (provider default_tags). Siehe
# docs/environments.md, "Was haette eine Neuerstellung ausgeloest?".
name_prefix = "tictactest"

# Einmalig per CLI erstellt (Learner-Lab-SCP verbietet die Verwaltung des Buckets
# selbst in OpenTofu, siehe infra/s3.tf):
frontend_bucket = "tictactest-sergio"
