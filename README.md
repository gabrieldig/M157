# M157 – Automatisierte VM-Erstellung in Azure mit Terraform

Erstellt VMs aus festen Vorlagen (Small / Medium / Large) in Microsoft Azure.

| Vorlage | Azure-Grösse  | vCPU | RAM  |
|---------|---------------|------|------|
| small   | Standard_B1s  | 1    | 1 GB |
| medium  | Standard_B2s  | 2    | 4 GB |
| large   | Standard_B2ms | 2    | 8 GB |

Betriebssysteme: `ubuntu2404`, `debian12`, `win2022`, `win2025` (Windows ab `medium`).

## Dateien

| Datei | Inhalt | Im Git? |
|-------|--------|---------|
| `main.tf` | Ressourcen (Netzwerk, NSG, VMs, Auto-Shutdown) | ja |
| `backend.tf` / `backend.hcl` | Speicherort des gemeinsamen States | ja |
| `vms.auto.tfvars` | **VM-Liste** – hier wird bestellt, geändert, gelöscht | ja |
| `terraform.tfvars` | Persönliche Werte (Subscription-ID, IP) | **nein** |
| `terraform.tfvars.example` | Vorlage für `terraform.tfvars` | ja |
| `cloud-init/default.yaml` | Grundkonfiguration Linux (Updates, Zeitzone) | ja |
| `bootstrap/` | Einmalig: Storage Account für den State | ja |

## Voraussetzungen

- Terraform, Azure CLI, Git (Windows: `winget install Hashicorp.Terraform Microsoft.AzureCLI Git.Git`)
- SSH-Key für Linux-VMs: `ssh-keygen -t ed25519`
- Anmeldung mit dem **TBZ-Konto**: `az login`, prüfen mit `az account show`

## Ersteinrichtung (einmalig)

```bash
cp terraform.tfvars.example terraform.tfvars   # Werte eintragen

# 1. Storage Account für den State anlegen (nur einmal pro Projekt)
cd bootstrap
terraform init
terraform apply -var-file=../terraform.tfvars
cd ..

# 2. Hauptprojekt mit gemeinsamem State verbinden
terraform init -backend-config=backend.hcl
```

`backend.hcl` danach committen, damit das zweite Gruppenmitglied direkt
`terraform init -backend-config=backend.hcl` ausführen kann.

**Zugriff für das zweite Gruppenmitglied:** Portal → Subscription →
Zugriffssteuerung (IAM) → Rollenzuweisung hinzufügen → *Mitwirkender*
(Contributor) → TBZ-Konto auswählen.

## Bedienung

Immer zuerst den aktuellen Stand holen: `git pull`

### VM erstellen / ändern
1. Eintrag in `vms.auto.tfvars` hinzufügen bzw. anpassen
2. `terraform plan` – prüfen, was passiert
3. `terraform apply` – mit `yes` bestätigen
4. Zugangsdaten aus der Ausgabe an den Kunden schicken
   (Windows-Passwort: `terraform output -raw windows_admin_password`)
5. `git commit -am "VM <name> erstellt" && git push`

### Einzelne VM löschen
1. Eintrag aus `vms.auto.tfvars` **entfernen**
2. `terraform apply` – löscht VM, Disk, NIC und Public IP dieser VM
3. `git commit -am "VM <name> gelöscht" && git push`

### Alles löschen
`terraform destroy` – löscht **alle** VMs inkl. Netzwerk und Ressourcengruppe.
Kontrolle im Portal: `rg-m157` existiert nicht mehr.

## Regeln

- VMs werden **nur über Terraform** geändert, nie von Hand im Portal
  (sonst stimmt der State nicht mehr).
- Test-VMs nach dem Testen sofort wieder entfernen (Guthaben!).
- Alle VMs fahren täglich um 19:00 automatisch herunter.
- Nie zwei `terraform apply` gleichzeitig – der State wird dabei gesperrt.
