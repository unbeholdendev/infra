# Rune VMs

OpenTofu manages two VMs on rune: `goddard` (ID 110) and `ha`
(ID 113).

The boot disk of `goddard` comes from here. Its data disk on `scsi1` is attached
by hand (see [`nixos/README.md`](../../nixos/README.md)) and stays out of the
configuration, so no plan can resize, move or delete it.
`delete_unreferenced_disks_on_destroy` is off, so a destroy also leaves it in
place.

Access, the API token, TLS and state work as in
[`opentofu/dion`](../dion/README.md), with rune's endpoint and a token scoped to
`/vms/110` and `/vms/113`. Keep the state in its own directory:

```sh
install -d -m 700 "$HOME/.local/state/opentofu/rune"
umask 077
tofu init -backend-config="path=$HOME/.local/state/opentofu/rune/terraform.tfstate"
tofu plan
```

The CD-ROM of `goddard` is empty once NixOS is installed. To create that VM from
scratch or reinstall, upload the NixOS 26.05 minimal ISO to `local` as
`nixos-minimal-26.05-x86_64-linux.iso`, set `cdrom.file_id` to
`"local:iso/nixos-minimal-26.05-x86_64-linux.iso"`, and apply. With an empty
boot disk the VM falls through to the CD-ROM. For a new VM, confirm ID 110 is
free on rune first; the plan should show one addition. Set `file_id` back to
`"none"` after the install.

## Home Assistant VM

`ha.tf` manages a Home Assistant OS (HAOS) VM, for testing.

| Proxmox name | ID | vCPU | RAM | System disk | MAC |
| --- | --- | --- | --- | --- | --- |
| ha | 113 | 2 | 4 GiB | 32 GiB | 02:00:00:04:01:17 |

Before applying:

1. Confirm ID 113 is free on rune and `192.168.4.104` is unused, then reserve that
   address for the MAC in OpenWrt. HAOS uses DHCP.
2. Enable the Import content type on rune's `local` storage.
3. Download
   [`haos_ova-19.0.qcow2.xz`](https://github.com/home-assistant/operating-system/releases/download/19.0/haos_ova-19.0.qcow2.xz)
   and verify its SHA-256 is
   `242ba983a8a736e2415b8a0702a9b7f68176ea1e2ee3196e1f0263ab4ce4ff97`.
4. Unpack it with `xz -d` and upload the qcow2 to `local` as an import image,
   keeping its name. OpenTofu neither downloads nor verifies it.

The plan should show one addition and no change to `goddard`. After applying,
the first start takes several minutes. Then open <http://192.168.4.104:8123> and
create the owner account straight away, because the first visitor can claim it.

HAOS updates itself from its own UI. The image version only matters for a new
install, so do not bump it for updates.

Its configuration is not in Git and no backup job covers it. Set up Home
Assistant's automatic backups to the NAS before relying on it.
