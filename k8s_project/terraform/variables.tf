variable "nodes" {
  type = map(object({
    role     = string
    ip       = string
    mac      = string
    vcpu     = number
    ram_mib  = number
    disk_gib = number
  }))
}

variable "ssh_public_key" {
  type    = string
  default = "~/.ssh/id_ed25519.pub"
}
