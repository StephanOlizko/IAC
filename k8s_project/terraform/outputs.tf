output "nodes" {
  value = { for name, node in var.nodes : "iac-${name}" => node.ip }
}


output "inventory" {
  value = yamlencode({
    cluster = {
      children = {
        control = {
          hosts = { for name, node in var.nodes : name => { ansible_host = node.ip } if node.role == "control" }
        }
        workers = {
          hosts = { for name, node in var.nodes : name => { ansible_host = node.ip } if node.role == "worker" }
        }
      }
    }
  })
}
