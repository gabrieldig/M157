# =====================================================================
# VM-Liste – wird ins Git committet (SOLL-Prozess GP1/GP2/GP3)
#
#   VM erstellen:  Eintrag hinzufügen  → terraform apply
#   VM ändern:     Eintrag anpassen    → terraform apply
#   VM löschen:    Eintrag entfernen   → terraform apply
#
#   template   small (B1s) | medium (B2s) | large (B2ms)
#   image      ubuntu2404 | debian12 | win2022 | win2025
#   disk_gb    optional, OS-Disk in GB
#   public_ip  optional, true/false (Standard: true)
#   cloud_init optional, nur Linux (Standard: cloud-init/default.yaml)
#
# Name = Schlüssel: max. 15 Zeichen, Kleinbuchstaben/Zahlen/Bindestrich
# Windows braucht mind. medium.
# =====================================================================

vms = {
  test-small = {
    template = "small"
    image    = "ubuntu2404"
  }
}
