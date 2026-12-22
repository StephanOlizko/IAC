resource "libvirt_network" "lab" {
  name      = "iac-lab"
  mode      = "nat"
  domain    = "iac.test"
  addresses = ["192.168.124.0/24"]
  autostart = true
  dhcp {
    enabled = true
  }
}

resource "libvirt_pool" "lab" {
  name = "iac-lab"
  type = "dir"
  target {
    path = "/var/lib/libvirt/images/iac-lab"
  }
}

resource "libvirt_volume" "disk" {
  for_each = var.nodes

  name = "iac-${each.key}.qcow2"
  pool = libvirt_pool.lab.name

  base_volume_pool = "iac-base"
  base_volume_name = "noble-server-cloudimg-amd64.img"
  format           = "qcow2"
  size             = each.value.disk_gib * 1024 * 1024 * 1024
}

resource "libvirt_cloudinit_disk" "seed" {
  for_each = var.nodes

  name = "iac-${each.key}.iso"
  pool = libvirt_pool.lab.name

  meta_data = yamlencode({
    instance-id    = "iac-${each.key}"
    local-hostname = "iac-${each.key}"
  })

  user_data = "#cloud-config\n${yamlencode({
    ssh_authorized_keys = [trimspace(file(pathexpand(var.ssh_public_key)))]
    ssh_pwauth          = false
    manage_etc_hosts    = true
  })}"
}

resource "libvirt_domain" "node" {
  for_each = var.nodes

  name   = "iac-${each.key}"
  vcpu   = each.value.vcpu
  memory = each.value.ram_mib

  autostart = true
  cloudinit = libvirt_cloudinit_disk.seed[each.key].id

  cpu {
    mode = "host-passthrough"
  }

  disk {
    volume_id = libvirt_volume.disk[each.key].id
  }

  network_interface {
    network_id = libvirt_network.lab.id
    hostname   = "iac-${each.key}"
    addresses  = [each.value.ip]
    mac        = each.value.mac
  }


  console {
    type        = "pty"
    target_type = "serial"
    target_port = "0"
  }
}
