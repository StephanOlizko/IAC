terraform {
  required_providers {
    libvirt = {
      source  = "dmacvicar/libvirt"
      version = "0.8.3"
    }
  }
}
provider "libvirt" {
  uri = "qemu:///system"
}

variable "nodes" {
  type = map(object({ ip = string, cpu = number, ram = number }))
  default = {
    cp      = { ip = "192.168.124.10", cpu = 2, ram = 3072 }
    worker1 = { ip = "192.168.124.11", cpu = 2, ram = 3072 }
    worker2 = { ip = "192.168.124.12", cpu = 2, ram = 3072 }
  }
}

resource "libvirt_network" "lab" {
  name      = "iac-lab"
  mode      = "nat"
  domain    = "iac.test"
  addresses = ["192.168.124.0/24"]
  autostart = true
  dhcp { enabled = true }
}

resource "libvirt_pool" "lab" {
  name = "iac-lab"
  type = "dir"
  target { path = "/var/lib/libvirt/images/iac-lab" }
}

resource "libvirt_volume" "disk" {
  for_each         = var.nodes
  name             = "iac-${each.key}.qcow2"
  pool             = libvirt_pool.lab.name
  base_volume_pool = "iac-base"
  base_volume_name = "noble-server-cloudimg-amd64.img"
  format           = "qcow2"
  size             = 32 * 1024 * 1024 * 1024
}

resource "libvirt_cloudinit_disk" "seed" {
  for_each  = var.nodes
  name      = "iac-${each.key}.iso"
  pool      = libvirt_pool.lab.name
  meta_data = yamlencode({ instance-id = "iac-${each.key}", local-hostname = "iac-${each.key}" })
  user_data = "#cloud-config\n${yamlencode({
    ssh_authorized_keys = [trimspace(file("${path.module}/../.local/node.pub"))]
    ssh_pwauth          = false
    manage_etc_hosts    = true
  })}"
}

resource "libvirt_domain" "node" {
  for_each  = var.nodes
  name      = "iac-${each.key}"
  memory    = each.value.ram
  vcpu      = each.value.cpu
  autostart = true
  cpu { mode = "host-passthrough" }
  cloudinit = libvirt_cloudinit_disk.seed[each.key].id
  disk { volume_id = libvirt_volume.disk[each.key].id }
  network_interface {
    network_id = libvirt_network.lab.id
    hostname   = "iac-${each.key}"
    addresses  = [each.value.ip]
  }
  console {
    type        = "pty"
    target_port = "0"
    target_type = "serial"
  }
}

output "ips" {
  value = { for k, n in var.nodes : k => n.ip }
}
