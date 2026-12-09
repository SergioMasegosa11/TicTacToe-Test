# Umgebungskonzept für TicTacTest (Aufträge 324-1 und 324-2)

Dieses Dokument beantwortet den Auftrag 324-1 „Warum mehrere Umgebungen?" (Konzept,
Teile 1-4) und dokumentiert die Umsetzung aus Auftrag 324-2 „Zwei Umgebungen mit
OpenTofu" (unten, eigenes Kapitel). Es ist die Grundlage für 324-3 (Promotion und
Hotfix) und 450-1 (Testkonzept und Quality Gates).

Zuordnung der bestehenden Dinge zu Umgebungen (gemäss Auftrag):

| Was wir haben | Was es künftig ist |
|---|---|
| Devcontainer bzw. lokale Web-Konsole (Web-App-Auftrag 1) | **dev** |
| EC2-Instanz + S3-Frontend in AWS, mit OpenTofu aufgebaut (Web-App-Auftrag 2) | **staging** |
| Release-Prozess: Tag `v*` → GitHub-Release → automatisches Deployment (Web-App-Auftrag 3) | der Weg von **dev nach staging** |
| - | **prod** gibt es noch nicht (Auftrag 324-2) |

## Teil 1 - Wozu mehrere Umgebungen?

### 1. Was gehört bei unserer AWS-Umgebung alles zur Umgebung?

Zuordnung zu den fünf Bestandteilen aus der Theorie:

| Bestandteil | Bei uns konkret |
|---|---|
| **Infrastruktur** | EC2-Instanz (`t3.micro`), Elastic IP, Security Group (22/7681/8080), SSH-Key-Pair, LabInstanceProfile, S3-Bucket `tictactest-sergio` als Static Website - alles aus [`infra/`](../infra) |
| **Konfiguration** | `config.js` (von OpenTofu in den Bucket geschrieben: URLs der Web-Konsole und Versionsabfrage), `version.txt` / `current`-Symlink auf der Instanz, systemd-Units, GitHub Secrets (AWS-Credentials, SSH-Key) und Variables (`EC2_HOST`, `S3_BUCKET_FRONTEND`, `FRONTEND_URL`), `terraform.tfvars` |
| **Artefakt** | `tictactest-<version>.jar` und `tictactest-frontend-<version>.zip` aus dem GitHub-Release, per SHA-256 verifiziert |
| **Daten** | heute: keine persistenten Spieldaten; es gibt nur flüchtige Partien pro Besucher, systemd-/Journal-Logs auf der Instanz und die Deployment-Historie in GitHub |
| **Personen** | Entwickler (SSH, AWS-Konsole, GitHub), die Deploy-Pipeline (SSH-Key + AWS-Credentials), Spielerinnen und Spieler (nur Frontend/Web-Konsole) |

### 2. Welche Probleme hätte eine zweite Umgebung verhindert - welche nicht?

**Hätte sie verhindert** (alles real passiert in den Web-App-Aufträgen):

- Der erste automatische Deploy schlug fehl, weil die Security Group nur meine Heim-IP
  auf Port 22 erlaubte - der GitHub-Runner kam nicht durch. Mit einer prod-Umgebung
  wäre das auf staging aufgefallen, ohne dass Spieler je eine kaputte Pipeline erleben.
- Die GitHub-Variable `S3_BUCKET_FRONTEND` enthielt versehentlich die ganze URL statt
  des Bucket-Namens → Frontend-Deploy rot. Auf staging entdeckt = für Spieler unsichtbar.
- Beim `tofu plan` wollte OpenTofu wegen eines neuen Amazon-Linux-AMI plötzlich die
  **Instanz ersetzen** (AMI-Drift). Auf einer staging-Umgebung testet man so ein Apply,
  bevor man es auf prod loslässt.

**Hätte sie nicht verhindert:**

- Das Auslaufen des Learner-Lab-Kontos: Das hätte dev/staging/prod im selben Konto
  gleichzeitig getroffen. (Echte Trennung bräuchte getrennte Konten pro Umgebung.)
- Abgelaufene AWS-Session-Credentials in der Pipeline: Das ist ein Problem der
  Pipeline-Secrets, nicht der Umgebung - es wäre mit jeder Anzahl Umgebungen passiert.
- Fehler im Spiel selbst, die nur echte Benutzer durch echtes Spielen finden.

### 3. Warum genügt lokal/Devcontainer nicht vor einem prod-Release?

Weil die lokale Umgebung prod in fast allem widerspricht: anderes Betriebssystem
(Windows/Devcontainer statt Amazon Linux 2023), andere Java-Herkunft (lokales JDK statt
Corretto 25 aus `dnf`), kein systemd (Dienst-Neustart, `Restart=always` und Verhalten
nach Reboot sind lokal nicht prüfbar), kein S3/kein zweiter Origin (CORS-Fehler zwischen
Frontend und Versions-Endpoint tauchen lokal gar nicht auf), keine Security Group, keine
Elastic IP, kein Instance Profile. Unsere echten Fehler (Firewall, CORS-Konfiguration,
Dienst-Ownership `/opt/tictactest`) waren **alle** lokal unsichtbar.

### 4. Warum testet man nicht einfach direkt auf prod?

Weil jeder Test dort echte Nutzer trifft: Ein Dienst-Neustart beendet laufende Partien
sofort (pro Besucher läuft eine JVM, die beim Restart stirbt), ein kaputtes Release
bedeutet Downtime für alle, und ein Experiment an der Infrastruktur (z.B. das
AMI-Drift-Apply) könnte die Instanz ersetzen und den deployten Stand löschen. Dazu
kommt: Auf prod gibt es keinen gefahrlosen Zustand „darf gerade kaputt sein" - auf
staging ist genau das erlaubt.

### 5. Wer arbeitet in welcher Umgebung? Wer bemerkt Fehler wo?

- **dev (lokal):** nur der Entwickler. Fehler bemerkt er selbst, sofort.
- **staging (AWS heute):** Entwickler und Abnehmer (z.B. Lehrperson/Auditor bei der
  Abnahme). Fehler fallen bei der Abnahme oder durch die automatische Versionsprüfung
  der Pipeline auf - sie treffen keine Spieler.
- **prod (künftig):** Spielerinnen und Spieler. Fehler bemerken zuerst die Nutzer -
  das ist der schlechteste Entdecker. Deshalb braucht es davor staging und zusätzlich
  automatische Prüfung (Versionsabfrage nach jedem Deploy, künftig Monitoring).

### 6. Was wird komplizierter mit mehreren Umgebungen?

1. **Mehr Infrastruktur:** Jede Umgebung muss aufgebaut, aktuell gehalten und bezahlt
   werden - im Learner Lab doppelt relevant (Budget, Sessions, ablaufende Konten).
2. **Mehr Konfiguration:** GitHub Secrets/Variables, tfvars und OpenTofu-State **pro
   Umgebung**; Verwechslungsgefahr (ein `apply` gegen die falsche Umgebung wäre fatal).
3. **Versionsübersicht:** Es laufen gleichzeitig verschiedene Versionen (siehe Teil 3) -
   man muss jederzeit wissen, welche Version wo läuft (unsere `version.txt` pro Umgebung
   hilft genau dabei).
4. **Prozess:** Promotion braucht Entscheidungen und Freigaben - ein Release ist nicht
   mehr automatisch „überall".
5. **Änderungserkennung:** „Nur deployen, was sich geändert hat" muss pro Umgebung
   gerechnet werden (siehe Szenario B).

### 7. Gibt es Situationen, in denen eine Umgebung genügt?

Ja: Lern- und Hobbyprojekte ohne echte Nutzer, Prototypen, interne Werkzeuge, bei denen
Downtime egal ist - überall dort, wo die Folgen eines Fehlers kleiner sind als der
Aufwand für eine zweite Umgebung. TicTacTest war bis jetzt genau so ein Fall; sobald
„echte" Spieler darauf spielen sollen, kippt die Abwägung.

### Ergebnisse aus dem Plenum

> _TODO: Nach dem Plenum ergänzen - die drei wichtigsten Gründe der anderen Gruppen und
> was die Klasse als „wird komplizierter" gesammelt hat._

## Teil 2 - Umgebungsmatrix

Kennzeichnung: **[U]** = in diesem Projekt umgesetzt (bzw. in 324-2 konkret geplant),
**[K]** = gilt nur konzeptionell.

| Kriterium | dev | staging | prod |
|---|---|---|---|
| Zweck | entwickeln, ausprobieren [U] | Release prüfen und abnehmen, möglichst prod-nah [U] | echte Nutzung durch Spieler [U ab 324-2] |
| Wer benutzt die Umgebung? | nur der Entwickler [U] | Entwickler + Abnehmer (Lehrperson/Auditor) [U] | Spielerinnen und Spieler [U] |
| Wo läuft sie? | Devcontainer / lokal [U] | AWS (bestehende Umgebung: EC2 + Bucket `tictactest-sergio`; IP siehe `tofu output`, ändert bei jedem Neuaufbau) [U] | AWS, zweite Instanz + Bucket `tictactest-sergio-prod` (aufgebaut in 324-2) [U] |
| Was wird deployt? | lokaler Build (`./gradlew jar`) oder zum Testen das Release-JAR [U] | **nur Release-Artefakte** (JAR + Frontend-Zip, Prüfsumme verifiziert) [U] | **dasselbe Release-Artefakt** wie auf staging - nie neu gebaut [U] |
| Was löst ein Deployment aus? | Entwickler startet von Hand (ttyd lokal) [U] | ein Release (Tag `v*`) → automatisch [U] | manueller, bewusster Schritt (workflow_dispatch) nach Freigabe [K bis 324-3] |
| Debug-Ausgaben, Log-Level | alles erlaubt, Stacktraces ok [U] | produktionsnah: normale Ausgaben, Logs via `journalctl` [U] | keine Debug-Ausgaben; Eingaben werden nie ungefiltert ausgegeben (siehe E2E-Sicherheitstests) [U] |
| Daten (falls TicTacTest Spielstände/Rangliste hätte) | Wegwerf-Testdaten, dürfen jederzeit verloren gehen [K] | anonymisierte/synthetische Testdaten, Verlust ok, Format identisch mit prod [K] | echte Daten, dürfen **nicht** verloren gehen → Backup + getestetes Restore, Migrationen zuerst auf staging [K] |
| Zugriff (Applikation / Logs / SSH) | alles: der Entwickler selbst [U] | App: Entwickler+Abnehmer; SSH/Logs: Entwickler + Pipeline [U] | App: öffentlich; SSH/Logs: nur Entwickler + Pipeline, keine Experimente [U] |
| Grösse der Infrastruktur | 0 (eigener Rechner) [U] | `t3.micro` - bewusst klein, muss nur die Abnahme tragen [U] | `t3.micro`, bei Bedarf `t3.small` (pro Besucher eine JVM, ~5-10 parallele Spiele pro GB RAM) [K] |
| Darf jederzeit abgebaut werden? | ja [U] | ja - Wiederaufbau ist in docs/deployment.md nachgewiesen (< 10 Min + Redeploy) [U] | nein, nur geplant; Abbau = Downtime für Nutzer [K] |
| Woran erkennt man die Umgebung? | localhost-URLs aus `config.js` [U] | eigene URL/IP und AWS-Tag `Environment=staging` an jeder Ressource (der `name_prefix` bleibt aus Übernahme-Gründen `tictactest`, siehe 324-2 Teil 2) [U] | eigene URL, `name_prefix` `tictactest-prod` **und** Tag `Environment=prod` [U]; Umgebungsname im Frontend-Footer wäre der nächste Ausbau [K] |
| **(eigene Zeile)** Versionsstand | Arbeitsstand von `main`, ungetaggt | neuestes Release, automatisch | hinkt staging kontrolliert hinterher: nur freigegebene Releases [U ab 324-3] |
| **(eigene Zeile)** Versionsabfrage/Überwachung | - | `http://<staging-ip>:8080/version.txt`, von der Pipeline nach jedem Deploy geprüft [U] | eigene `version.txt`-URL, Prüfung nach jedem Deploy + manueller Smoke-Check [U ab 324-2] |
| **(eigene Zeile)** GitHub-Konfiguration | keine | GitHub Environment `staging` mit eigenen Secrets/Variables [U ab 324-2] | GitHub Environment `prod` mit eigenen Secrets/Variables [U ab 324-2]; zusätzlich **Required Reviewer** [K bis 324-3] |

### Gleich und verschieden zwischen staging und prod

**Muss identisch sein** (sonst sagt die staging-Prüfung nichts über prod aus):

- das **Artefakt** (bit-identisches JAR + Frontend-Zip aus demselben Release, Prüfsumme),
- Betriebssystem und Laufzeit: Amazon Linux 2023, Corretto **25**, ttyd **1.7.7** mit
  Prüfsumme (ist bei uns in `deploy/bootstrap.sh` fest verdrahtet → gilt automatisch
  für jede Instanz, die daraus entsteht),
- der Aufbau: gleiche OpenTofu-Konfiguration, gleiche systemd-Units, gleiche Ports,
  gleiche Security-Group-Regeln, S3-Static-Website vor der gleichen Web-Konsole.

**Darf/muss sich unterscheiden** - und zwar ausschliesslich über **Konfiguration und
Infrastruktur-Werte**, nie über das Artefakt:

- Adressen: eigene Elastic IP, eigener Bucket, eigene `config.js` (schreibt OpenTofu
  pro Umgebung), eigene GitHub-Environment-Werte,
- `name_prefix` (`tictactest` vs. `tictactest-prod`, siehe 324-2 Teil 2) und
  AWS-Tag `Environment`, eigener OpenTofu-State (Workspace),
- Freigaberegeln und Zugriff (prod strenger),
- allenfalls Instanzgrösse (Infrastruktur-Wert in tfvars).

**Verwechslungsschutz** (damit niemand „aus Versehen auf prod testet"):

1. Umgebungsname sichtbar machen: Footer des Frontends zeigt die Umgebung (z.B. Banner
   „STAGING"), unterschiedliche `name_prefix` in AWS-Ressourcennamen.
2. Getrennte OpenTofu-States/tfvars - ein `apply` kann nur die Umgebung ändern, deren
   State man explizit gewählt hat.
3. GitHub Environments: Deploy nach prod geht nur über den Workflow mit Required
   Reviewer - es gibt gar keinen „schnellen Handgriff" auf prod.
4. Keine prod-Zugangsdaten in lokalen Dateien; SSH-Keys pro Umgebung getrennt.

## Teil 3 - Szenarien durchspielen

### Szenario A - Normale Promotion

| Schritt | main | dev | staging | prod |
|---|---|---|---|---|
| Ausgangslage | v1.2.0 + 3 Commits | lokal | v1.2.0 | v1.2.0 |
| Tag `v1.3.0` → Release | v1.3.0 | lokal | v1.2.0 | v1.2.0 |
| Auto-Deploy nach staging + Versionsprüfung | v1.3.0 | lokal | **v1.3.0** | v1.2.0 |
| Abnahme auf staging ✓ → manuelle Promotion | v1.3.0 | lokal | v1.3.0 | **v1.3.0** |

- **Artefakt:** `tictactest-1.3.0.jar` + `tictactest-frontend-1.3.0.zip` aus dem
  GitHub-Release. Für prod wird **nicht** neu gebaut: Nur dann ist garantiert, dass
  prod exakt das bekommt, was auf staging geprüft wurde (build once, deploy many).
  Die Prüfsummen stellen sicher, dass es wirklich dasselbe Artefakt ist.
- **Auslöser:** Tag `v*` → Release-Workflow (bauen + testen) → **automatisch** nach
  staging. Nach prod: **manueller Knopf** (workflow_dispatch mit Version), erst nach
  bestandener Abnahme.
- **Entscheidungspunkte:** ① PR-Checks vor dem Merge auf main, ② Release-Workflow
  (alle Tests müssen grün sein, sonst entsteht gar kein Release), ③ automatische
  Versionsprüfung nach dem staging-Deploy, ④ Abnahme auf staging vor der Promotion,
  ⑤ Required Reviewer am prod-Deploy. *Was* an ③-⑤ geprüft wird und *wer* entscheidet,
  wird in Auftrag 450-1 im [Testkonzept](../Testkonzept_TicTacTest.md) festgelegt.

### Szenario B - Abgelehnter Release

| Schritt | main | dev | staging | prod |
|---|---|---|---|---|
| Ausgangslage | v1.3.0 | lokal | v1.3.0 (in Abnahme) | v1.2.0 |
| v1.3.0 fällt bei Abnahme durch | v1.3.0 + Fix-Commits | lokal | v1.3.0 ❌ | v1.2.0 |
| Tag `v1.4.0` (Frontend-Änderung + enthält v1.3.0-Backend inkl. Korrektur) | v1.4.0 | lokal | **v1.4.0** | v1.2.0 |
| Abnahme ✓ → Promotion nach prod | v1.4.0 | lokal | v1.4.0 | **v1.4.0** |

- **Was muss nach prod?** **Beides.** Gegenüber dem, was auf prod läuft (v1.2.0), hat
  sich auch das Backend geändert (die v1.3.0-Änderungen samt Korrektur) - obwohl
  v1.4.0 „nur ein Frontend-Release" ist, wenn man es mit v1.3.0 vergleicht.
- **Funktioniert der Vergleich mit dem vorherigen Release-Tag noch?** Nein - er würde
  v1.4.0 mit v1.3.0 vergleichen und fälschlich nur das Frontend deployen. Man muss
  mit dem **zuletzt in der Ziel-Umgebung deployten Tag** vergleichen. Unser
  `deploy.yml` tut genau das schon heute: Es fragt die GitHub-Deployments-API nach dem
  letzten erfolgreichen Deployment (pro `environment`) und diffe dagegen
  (`scripts/deploy-diff.sh`). Mit mehreren Umgebungen braucht es nur je einen
  Deployments-Eintrag pro Umgebung (`environment=staging|prod`).

### Szenario C - Hotfix

Ausgangslage: prod = v1.2.0 mit kritischem Fehler, staging = v1.3.0 in Abnahme,
main = v1.3.0 + unfertige v1.4.0-Commits. Weder v1.3.0 noch main dürfen nach prod.

| Schritt | main | dev | staging | prod |
|---|---|---|---|---|
| Ausgangslage | v1.3.0 + Commits für v1.4.0 | lokal | v1.3.0 (Abnahme) | v1.2.0 ⚠ Fehler |
| Hotfix-Branch ab Tag v1.2.0, Fix, Tag `v1.2.1` | unverändert | Fix lokal getestet | v1.3.0 | v1.2.0 |
| v1.2.1 kurz verifizieren (siehe Punkt 3) | unverändert | lokal | kurz v1.2.1, dann wieder v1.3.0 | v1.2.0 |
| v1.2.1 nach prod | unverändert | lokal | v1.3.0 | **v1.2.1** ✓ |
| Fix zurück nach main (Merge/Cherry-Pick) | v1.4.0-Arbeit **+ Fix** | | v1.3.0 | v1.2.1 |

```mermaid
gitGraph
   commit id: "..."
   commit id: "Release 1.2.0" tag: "v1.2.0"
   branch hotfix/v1.2.1
   checkout main
   commit id: "Release 1.3.0" tag: "v1.3.0"
   commit id: "Arbeit an v1.4.0 (unfertig)"
   checkout hotfix/v1.2.1
   commit id: "Fix Web-Konsolen-Absturz" tag: "v1.2.1"
   checkout main
   merge hotfix/v1.2.1 id: "Fix zurueck nach main"
```

1. **Von welchem Stand aus?** Vom Tag `v1.2.0` - exakt dem Stand, der auf prod läuft -
   auf einem **Hotfix-Branch** `hotfix/v1.2.1`. Würde man den Fix einfach auf `main`
   committen und releasen, käme die unfertige v1.4.0-Arbeit (und das durchgefallene
   v1.3.0) mit nach prod - genau das, was verboten ist.
2. **Versionsnummer:** `v1.2.1` (Patch auf die prod-Version). Der Tag wird **auf dem
   Hotfix-Branch** gesetzt, nicht auf main.
3. **Wo testen, wenn staging mit v1.3.0 belegt ist?** Möglichkeiten:
   - *staging kurz „ausleihen"*: v1.2.1 auf staging deployen, prüfen, danach v1.3.0
     per Redeploy zurück. + keine neue Infrastruktur; − unterbricht die laufende
     Abnahme, Versionswirrwarr, wenn man das Zurückstellen vergisst.
   - *temporäre Hotfix-Umgebung*: per OpenTofu kurz eine dritte Umgebung hochziehen
     (`apply` mit eigenen tfvars), testen, `destroy`. + Abnahme auf staging läuft
     ungestört, sehr prod-nah; − dauert etwas, kostet Budget.
   - *nur dev + automatisierte Tests*: schnellstes Vorgehen, aber am wenigsten
     prod-nah - nur für triviale Fixes vertretbar.
   **Entscheid:** temporäre Hotfix-Umgebung, wenn die Zeit reicht; sonst staging kurz
   ausleihen und v1.3.0 sofort danach per Redeploy wiederherstellen.
4. **Wie kommt der Fix zurück nach main?** Merge (oder Cherry-Pick) des Hotfix-Branches
   nach main, sofort nach dem prod-Deploy. Vergisst man es, ist der Fehler in v1.3.0/
   v1.4.0 wieder drin - die nächste Promotion bringt die **Regression zurück auf prod**.
5. **Wie kommt der Fix in v1.3.0?** v1.3.0 darf **ohne den Fix nicht mehr nach prod**
   (sonst Regression). Entweder wird v1.3.0 verworfen und nach dem Merge des Fixes ein
   v1.3.1 (bzw. v1.4.0) vom aktualisierten main getaggt, oder der Fix wird in den
   v1.3-Stand gecherry-pickt und neu getaggt. Einfachste Regel für uns: abgelöste
   Releases verwerfen, immer vom aktualisierten main neu releasen.
6. **Was in unserem heutigen Prozess nimmt an, dass jeder Tag auf main liegt?**
   (Vermutungen - zu prüfen in Auftrag 324-3):
   - `release.yml` **erzwingt** es sogar: `git merge-base --is-ancestor $COMMIT origin/main`
     → ein Hotfix-Tag abseits von main würde heute **abgelehnt**; die Prüfung müsste
     Hotfix-Branches erlauben.
   - Die Release-Notes vergleichen mit dem „vorherigen Tag" (`git describe`) - bei
     v1.2.1 neben v1.3.0 stimmt die Reihenfolge nicht mehr automatisch.
   - „Latest Release" auf GitHub ist das zuletzt **erstellte** - nach dem Hotfix wäre
     v1.2.1 „latest", obwohl v1.3.0 neuer nummeriert ist.
   - Changelog-Prüfung erwartet den Abschnitt der Version auf dem getaggten Stand -
     der Hotfix-Branch braucht einen eigenen Changelog-Eintrag.
   - Die Änderungserkennung selbst ist robust (vergleicht mit dem zuletzt deployten
     Tag, nicht mit main).

   **Vergleich der Vorgehen:** *GitFlow-Hotfix-Branch* (Branch ab prod-Tag, Fix, Tag,
   zurückmergen) vs. *Fix forward / trunk-based* (Fix auf main, sofort neues Release
   von main). Fix forward ist einfacher, funktioniert aber nur, wenn main **immer
   releasbar** ist - bei uns lagen unfertige v1.4.0-Commits auf main, also:
   **Entscheid: Hotfix-Branch ab dem prod-Tag** (`hotfix/vX.Y.Z+1`), danach Pflicht-
   Merge zurück nach main.

### Szenario D - Rollback oder Hotfix?

Nach der Promotion von v1.4.0 auf prod tritt ein Fehler auf.

- **Rollback genügt**, wenn die Vorversion v1.3.x den Fehler nicht hatte und ihr
  Funktionsumfang ausreicht: Es ist die schnellste, risikoärmste Reaktion, weil eine
  **bereits geprüfte und freigegebene** Version wiederhergestellt wird.
  **Hotfix nötig**, wenn der Fehler auch in v1.3.x steckt oder v1.4.0-Funktionen
  unverzichtbar sind - dann muss neuer Code den Weg durch die Gates nehmen.
- **Schneller** ist der Rollback (wenige Minuten, kein Build, keine Abnahme).
  **Riskanter** ist der Hotfix (neuer, unter Zeitdruck geschriebener Code mit
  abgekürztem Prüfweg).
- **Technischer Ablauf Rollback** (bei uns nachgewiesen): *Deploy-Workflow → Run
  workflow → Tag `v1.3.x`, `force: true`* → die **damaligen Release-Artefakte** werden
  erneut auf die prod-Instanz/den prod-Bucket deployt, Versionsprüfung bestätigt
  v1.3.x. Die Änderungserkennung bleibt korrekt: Der Rollback wird als Deployment
  vermerkt, der nächste Lauf vergleicht also gegen v1.3.x - ein späteres v1.5.0 würde
  damit automatisch wieder alles Nötige deployen.
- **Mit gespeicherten Daten** (z.B. Rangliste), deren **Format v1.4.0 geändert** hätte:
  Dann ist der Rollback nicht mehr trivial - v1.3.x kann die migrierten Daten evtl.
  nicht lesen. Es bräuchte rückwärtskompatible Migrationen (expand/contract) oder eine
  Daten-Rückmigration bzw. Restore vom Backup - und genau deshalb testet man
  Format-Migrationen zwingend zuerst auf staging mit prod-gleichem Datenformat.

## Teil 4 - Unser Ablauf (verbindliche Regeln)

### Promotion-Ablauf

```text
Entwickler ── dev (lokal): bauen, spielen, Unit/E2E lokal
     │  PR → main          [Gate ①: PR-Checks - Tests, Coverage-Gate, Review]
     ▼
   main ── Tag vX.Y.Z ──► release.yml   [Gate ②: alle Tests grün, JAR-Smoke-Test,
     │                     Release mit JAR + Frontend-Zip + Prüfsummen]
     ▼  automatisch
  STAGING ◄── deploy.yml   [Gate ③: Versionsprüfung version.txt == X.Y.Z, sonst rot]
     │
     │  Abnahme auf staging [Gate ④: Abnahme - Kriterien gemäss Testkonzept/450-1]
     ▼  manueller Knopf (workflow_dispatch) + Required Reviewer [Gate ⑤]
    PROD ◄── dasselbe Artefakt          [Versionsprüfung wie ③]
```

Es wird immer **dasselbe Artefakt** befördert; pro Umgebung ändern sich nur
Konfigurationswerte (GitHub Environment) und Ziel-Infrastruktur.

### Branching- und Tagging-Regeln

1. Entwicklung auf Feature-Branches, Merge nach `main` nur per PR mit grünen Checks
   (bereits umgesetzt: geschützter main).
2. Releases werden auf `main` getaggt (`vX.Y.Z`), Version = `gradle.properties` =
   Changelog-Abschnitt (bereits umgesetzt in `release.yml`).
3. **Hotfixes:** Branch `hotfix/vX.Y.(Z+1)` **ab dem Tag, der auf prod läuft**; Fix,
   Changelog-Eintrag, Tag auf dem Hotfix-Branch; nach dem prod-Deploy **Pflicht-Merge
   zurück nach main**. (Dafür muss die main-Prüfung in `release.yml` für
   `hotfix/*-Branches` gelockert werden - Auftrag 324-3.)
4. Ein von der Abnahme abgelehntes Release wird verworfen; der nächste Kandidat wird
   vom aktualisierten main neu getaggt (keine „reparierten" alten Tags).

### Hotfix-Weg

```text
Fehlerbericht von prod (läuft vX.Y.Z)
     │
     ▼
git switch -c hotfix/vX.Y.(Z+1) vX.Y.Z      ← Branch ab prod-Tag, NICHT ab main
     │  Fix schreiben, Test der den Fehler nachstellt (test-first), Changelog
     ▼
Tag vX.Y.(Z+1) auf dem Hotfix-Branch → Release-Workflow baut + testet
     │
     ▼
verifizieren: temporäre Hotfix-Umgebung (tofu apply/destroy)
              oder staging kurz ausleihen (danach alten Stand redeployen)
     │
     ▼
prod-Deploy per Knopf (+ Reviewer)  ──►  Versionsprüfung
     │
     ▼
Merge hotfix/* → main (Pflicht!)  ──►  Fehler ist in allen künftigen Releases behoben
```

### Rollback

- **Wohin:** auf die letzte auf prod freigegebene Version (`vX.Y.Z-1` bzw. letzter
  grüner Deployment-Eintrag der Umgebung).
- **Wie:** Deploy-Workflow → *Run workflow* → Tag + `force: true` → die
  Original-Artefakte dieses Releases werden erneut deployt (kein Build, keine neue
  Abnahme nötig - die Version war schon freigegeben). Mechanik und Nachweis: siehe
  [`docs/deployment.md`](deployment.md).
- Ein Rollback wird als Deployment vermerkt, damit die Änderungserkennung beim
  nächsten Release korrekt gegen den tatsächlich laufenden Stand vergleicht.

---

# Auftrag 324-2 - Zwei Umgebungen mit OpenTofu (Umsetzung)

Die bestehende AWS-Umgebung ist jetzt offiziell **staging**, zusätzlich gibt es eine
echte **prod**-Umgebung. Beide entstehen aus **demselben OpenTofu-Code** in
[`infra/`](../infra) und unterscheiden sich nur in Werten.

## Teil 1 - Wie bildet man zwei Umgebungen in OpenTofu ab?

Verglichene Ansätze (Bewertung vor der Umsetzung):

| Kriterium | A: `infra/` kopieren (`infra-prod/`) | B: **Workspaces + eine tfvars pro Umgebung** (gewählt) | C: gemeinsames Modul + ein Root-Ordner pro Umgebung |
|---|---|---|---|
| Code-Duplizierung | komplett dupliziert | keine (ein Code) | fast keine (nur dünne Root-Module) |
| Drift-Gefahr zwischen den Umgebungen | hoch: ein Fix muss in beide Kopien, wird vergessen | keine: jede Änderung gilt automatisch für beide | klein, aber Versionsstand des Moduls pro Umgebung pflegen |
| State-Trennung | ja (je Ordner ein State) | ja: ein Workspace = ein eigener State (`terraform.tfstate.d/<name>/`) | ja (je Ordner ein State) |
| Aufwand für uns (bestehende Umgebung übernehmen!) | Kopieren + die alte bleibt wie sie ist | sehr klein: State in den Workspace verschieben, Code bleibt | gross: alle Ressourcen müssten per `state mv` in Modul-Adressen umziehen |
| `prevent_destroy` nur für prod? | ja (in der Kopie eintragen) | **nein** (siehe unten) | ja (im prod-Root-Modul) |

**Entscheid: B - OpenTofu-Workspaces plus `staging.tfvars`/`prod.tfvars`.**
Ausschlaggebend: keine Duplizierung (A wäre genau das „kopierte Wissen", das wir
überall sonst vermeiden), und die bestehende Umgebung liess sich **ohne Neuerstellung**
übernehmen - für C hätten alle 9 Ressourcen im State auf neue Modul-Adressen
verschoben werden müssen, ohne Mehrwert bei genau zwei gleich gebauten Umgebungen.

Umgesetzt wurde dazu in [`infra/`](../infra):

- `variable "environment"` (nur `staging`/`prod` erlaubt) und Provider-`default_tags`:
  **jede** Ressource trägt automatisch `Environment=<umgebung>` und `Project=tictactest` -
  in der AWS-Konsole ist damit sofort sichtbar, was wozu gehört.
- committete [`staging.tfvars`](../infra/staging.tfvars) und
  [`prod.tfvars`](../infra/prod.tfvars) (enthalten keine Geheimnisse, nur Namen/Region).
- Arbeitsmuster: **immer Workspace und var-Datei zusammen**:

  ```bash
  tofu workspace select staging     # oder: prod
  tofu plan  -var-file=staging.tfvars
  tofu apply -var-file=staging.tfvars
  ```

**Was passiert bei einem `destroy` gegen die falsche Umgebung?** Ein `tofu destroy`
wirkt immer auf den **aktiven Workspace** - wer im falschen steht, zerstört die
falsche Umgebung. Zwei Schutzmechanismen:

1. Eine `precondition` an der EC2-Instanz bricht **jeden** plan/apply/destroy ab,
   wenn `var.environment` (aus der tfvars-Datei) nicht zum aktiven Workspace passt.
   Der klassische Unfall „im prod-Workspace mit `staging.tfvars` gearbeitet" (oder
   umgekehrt) ist damit unmöglich - man müsste schon **beides** konsistent falsch
   wählen, also ausdrücklich `workspace select prod` **und** `-var-file=prod.tfvars`
   angeben, um prod zu treffen.
2. `tofu workspace show` vor jedem destruktiven Befehl (steht so in den tfvars-Köpfen).

**Und `prevent_destroy` nur für prod - funktioniert das mit unserem Ansatz?**
Nein. `lifecycle`-Argumente müssen in Terraform/OpenTofu **Literale** sein - 
`prevent_destroy = var.environment == "prod"` ist nicht erlaubt. Mit einem gemeinsamen
Code für beide Umgebungen gälte der Schutz also immer oder nie. „Immer" wäre im
Learner Lab falsch: staging **soll** jederzeit abbaubar sein (und auch prod muss nach
jedem Konto-Ablauf neu entstehen). Selektives `prevent_destroy` wäre ein echter
Vorteil von Ansatz C - wir ersetzen ihn durch die precondition plus bewusste
Workspace-Wahl. (Das ist die Antwort auf die Vertiefungsfrage aus dem Auftrag.)

## Teil 2 - Bestehende Umgebung als staging übernehmen (Protokoll)

Ausgangslage: eine Umgebung im `default`-Workspace, Instanz `44.222.48.1`,
Release 1.0.6 deployt. Ziel: Übernahme **ohne** Neuerstellung und ohne URL-Änderung.

1. State gesichert (Kopie ausserhalb des Repos).
2. `tofu workspace new staging`, dann die bestehende `terraform.tfstate` nach
   `terraform.tfstate.d/staging/terraform.tfstate` verschoben - die Ressourcen
   „gehören" jetzt dem staging-Workspace, in AWS ist nichts passiert.
3. `environment`-Variable, `default_tags` und die precondition ergänzt,
   `terraform.tfvars` durch die committete `staging.tfvars` ersetzt.
4. `tofu plan -var-file=staging.tfvars` **vor** dem apply kontrolliert. Ergebnis:

   ```text
   Plan: 0 to add, 5 to change, 0 to destroy.
   ```

   Nur die fünf taggbaren Ressourcen bekommen `Environment=staging`/`Project` -
   alles in-place, keine einzige Ersetzung. Genau das verlangte der Auftrag
   („laufende Releases und Buckets überleben die Umstellung").
5. Apply: Instanz, IP, Bucket, deployte Version 1.0.6 - alles unverändert.

**Was hätte eine Neuerstellung ausgelöst - und wie haben wir entschieden?**
Der naheliegende Schritt „staging auch im Namen kennzeichnen"
(`name_prefix = "tictactest-staging"`) hätte `aws_key_pair.key_name` und
`aws_security_group.name` geändert - beides sind **erzwungene Ersetzungen**, die die
EC2-Instanz mitersetzen (neue IP, deployter Stand weg). Entscheid: **staging behält
den alten Präfix `tictactest`**, die Umgebungszuordnung übernimmt der
`Environment`-Tag; nur das neu gebaute prod bekommt saubere `tictactest-prod-*`-Namen.
Neue Namen gibt es für staging gratis beim nächsten ohnehin fälligen Neuaufbau
(Learner-Lab-Konto-Ablauf).

## Teil 3 - prod aufbauen und Isolation beweisen

Aufbau (2026-12-02):

- Bucket `tictactest-sergio-prod` einmalig per CLI erstellt (gleiche
  Learner-Lab-SCP-Einschränkung wie bei staging, siehe [`infra/s3.tf`](../infra/s3.tf)).
- `tofu workspace new prod` + `tofu apply -var-file=prod.tfvars`:
  **9 Ressourcen neu**, eigener SSH-Key (eigenes `tls_private_key` pro Workspace!),
  SG/Key/Instanz `tictactest-prod-*`, eigene Elastic IP, eigene `config.js` im
  prod-Bucket. Dauer: unter einer Minute plus cloud-init.
- Release **v1.0.6 von Hand** deployt, exakt die Schritte aus `deploy.yml`
  nachvollzogen (so steht es im Auftrag - die Pipeline kommt in Teil 4):
  Release-Artefakte von GitHub geladen, SHA-256 geprüft, JAR per `scp` nach
  `/opt/tictactest/releases/1.0.6/`, `bootstrap.sh 1.0.6`, Versionsprüfung
  `version.txt == 1.0.6`; Frontend-Zip entpackt und per
  `aws s3 sync --delete --exclude config.js` in den prod-Bucket.

**Isolationsnachweis** (Kernforderung des Auftrags): Während ein Monitor die
prod-Umgebung alle 15 Sekunden prüfte (Backend-`version.txt` **und** Frontend-HTTP),
wurde staging **komplett zerstört und neu aufgebaut**:

| Zeit (02.12.) | staging | prod laut Monitor |
|---|---|---|
| 10:23:07 | Monitor startet | 1.0.6 / HTTP 200 |
| ~10:23:30-10:24:30 | `tofu destroy`: 9 Ressourcen zerstört | 1.0.6 / HTTP 200, lückenlos |
| ~10:24:30-10:25:00 | `tofu apply`: 9 Ressourcen neu, **neue IP**, neuer SSH-Key | 1.0.6 / HTTP 200, lückenlos |
| 10:25-10:26 | cloud-init + manueller Deploy v1.0.6 | 1.0.6 / HTTP 200, lückenlos |

Ergebnis: **prod war in jeder einzelnen Messung erreichbar** - die Umgebungen teilen
keinerlei Ressourcen. Zwei Beobachtungen daraus:

- Die Frontend-Dateien im staging-Bucket überlebten sogar den destroy (der Bucket
  selbst ist wegen der SCP nicht im State; OpenTofu schrieb nur `config.js` mit der
  **neuen** IP neu) - das Frontend war nach dem apply sofort wieder korrekt verdrahtet.
- Nach einem staging-Neuaufbau sind **IP und SSH-Key neu** → die GitHub-Werte der
  Umgebung müssen nachgeführt werden. Genau dafür gibt es jetzt
  [`infra/update-github-env.sh`](../infra/update-github-env.sh) (Teil 4).

## Teil 4 - GitHub Environments

In GitHub sind zwei Environments **`staging`** und **`prod`** hinterlegt, mit
jeweils eigenen Werten (eintragen/nachführen per `infra/update-github-env.sh`,
das die Werte direkt aus `tofu output` des passenden Workspaces liest):

| Wert | Art | staging | prod |
|---|---|---|---|
| `EC2_HOST` | Variable | IP der staging-Instanz | IP der prod-Instanz |
| `EC2_USER` | Variable | `ec2-user` | `ec2-user` |
| `S3_BUCKET_FRONTEND` | Variable | `tictactest-sergio` | `tictactest-sergio-prod` |
| `FRONTEND_URL` | Variable | staging-Website-URL | prod-Website-URL |
| `EC2_SSH_PRIVATE_KEY` | **Environment-Secret** | staging-Schlüssel | **eigener** prod-Schlüssel |
| `AWS_*` (3 Werte) | **Repo-Secret** | gemeinsam: beide Umgebungen liegen im selben Learner-Lab-Konto | ← |

Workflow-Umbau ([`deploy.yml`](../.github/workflows/deploy.yml)):

- Der Deploy-Job deklariert `environment: <staging|prod>` und bekommt damit
  automatisch die Variables/Secrets **seiner** Umgebung - gleicher Workflow,
  andere Werte. Die `url:` daran macht den „View deployment"-Knopf im GitHub-UI.
- Ein veröffentlichtes **Release deployt automatisch nur nach staging**. Nach prod
  kommt ein Tag ausschliesslich per manuellem Lauf mit `environment: prod` -
  das ist die bewusste **Promotion** aus Teil 4 des Konzepts (Gate ⑤, Required
  Reviewer folgt in 324-3).
- Die Änderungserkennung führt **pro Umgebung** Buch (`environment=staging|prod` in
  der Deployments-API) - staging und prod dürfen auf verschiedenen Ständen sein
  (Szenario B!). Fehlgeschlagene und automatisch erzeugte Einträge werden beim
  Ermitteln des Vergleichspunkts übersprungen. Die bisherige Buchführung lief unter
  dem Namen `production`; der jeweils **erste** Lauf pro neuem Environment-Namen
  findet daher keinen Vergleichspunkt und deployt einmalig komplett - korrekt und
  gewollt.
- Neu: [`env-values.yml`](../.github/workflows/env-values.yml) („Umgebungswerte
  anzeigen") - derselbe Job gibt je nach gewähltem Environment andere Werte aus.
  Das ist der verlangte Nachweis, dass die Trennung in GitHub wirklich greift
  (Secrets werden dabei nie ausgegeben, nur ihre Existenz).

Secrets-Konzept im Detail: siehe [`docs/deployment.md`](deployment.md).

## Checkliste 324-2

- [x] Entscheid + Begründung für den OpenTofu-Ansatz (Teil 1, inkl. Vertiefungsfrage `prevent_destroy`)
- [x] Bestehende Umgebung ohne Neuerstellung als staging übernommen (Plan-Nachweis 0/5/0)
- [x] prod per `tofu apply` aufgebaut, eigener Bucket/Key/IP, `Environment`-Tags überall
- [x] Aktuelles Release v1.0.6 von Hand auf prod deployt (Versionsprüfung bestanden)
- [x] Isolation nachgewiesen: staging destroy + apply, prod lückenlos erreichbar
- [x] `deploy.yml` nutzt GitHub Environments; Release → staging, Promotion → prod
- [x] Demo-Workflow `env-values.yml` + `infra/update-github-env.sh`
- [x] GitHub Environments mit Werten gefüllt (per Skript aus `tofu output`); Nachweis
      unterschiedlicher Werte pro Umgebung: Läufe
      [staging](https://github.com/SergioMasegosa11/TicTacToe-Test/actions/runs/46865200602) /
      [prod](https://github.com/SergioMasegosa11/TicTacToe-Test/actions/runs/46865206774),
      Pipeline-Volltest mit Environment staging:
      [Deploy v1.0.6](https://github.com/SergioMasegosa11/TicTacToe-Test/actions/runs/46865329854);
      alte Repo-Variables/-Secret danach gelöscht (nur `AWS_*` bleiben Repo-Secrets)
- [x] Required Reviewer für prod - umgesetzt mit Auftrag 324-3 (plus Deployment-Regel
      nur `main`/Tags `v*` und technisches Gate "Tag lief erfolgreich auf staging";
      Details: [docs/deployment.md](deployment.md), Abschnitt "Promotion nach prod und Hotfix")

## Verweis

Die **Bedingungen** für jede Promotion (welche Tests/Prüfungen an den Gates ①-⑤, wer
entscheidet, Quality Gates) werden in **Auftrag 450-1** im
[Testkonzept](../Testkonzept_TicTacTest.md) festgelegt.
