nodes = {
  cp = {
    role     = "control"
    ip       = "192.168.124.10"
    mac      = "52:54:00:AA:11:A5"
    vcpu     = 2
    ram_mib  = 2560
    disk_gib = 20
  }

  worker1 = {
    role     = "worker"
    ip       = "192.168.124.11"
    mac      = "52:54:00:EE:7E:6E"
    vcpu     = "2"
    ram_mib  = "3072"
    disk_gib = "30"
  }

  worker2 = {
    role     = "worker"
    ip       = "192.168.124.12"
    mac      = "52:54:00:46:1E:C1"
    vcpu     = "1"
    ram_mib  = "2048"
    disk_gib = "20"
  }
}
