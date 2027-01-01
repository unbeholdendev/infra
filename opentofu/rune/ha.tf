resource "proxmox_virtual_environment_vm" "ha" {
  node_name           = "rune"
  vm_id               = 113
  name                = "ha"
  bios                = "ovmf"
  machine             = "q35"
  scsi_hardware       = "virtio-scsi-pci"
  boot_order          = ["scsi0"]
  on_boot             = true
  started             = true
  reboot_after_update = false

  cpu {
    cores = 2
    type  = "host"
  }

  memory {
    dedicated = 4096
    floating  = 4096
  }

  agent {
    enabled = true

    wait_for_ip {
      disabled = true
    }
  }

  efi_disk {
    datastore_id      = "local-lvm"
    type              = "4m"
    pre_enrolled_keys = false
  }

  disk {
    datastore_id = "local-lvm"
    interface    = "scsi0"
    file_format  = "raw"
    size         = 32
    cache        = "none"
    discard      = "on"
    ssd          = true
    import_from  = "local:import/haos_ova-19.0.qcow2"
  }

  network_device {
    bridge      = "vmbr0"
    vlan_id     = 4
    model       = "virtio"
    firewall    = true
    mac_address = "02:00:00:04:01:17"
  }

  operating_system {
    type = "l26"
  }

  lifecycle {
    prevent_destroy = true
  }
}
