#!/usr/bin/env bash
# shellcheck disable=SC2034
#
# NanoArch Linux live profile for archiso.

iso_name="nanoarch"
iso_label="NANOARCH"
iso_publisher="NanoArch"
iso_application="NanoArch Linux - lightweight LXQt live system with persistent storage"
iso_version="$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y.%m.%d)"
install_dir="nanoarch"
buildmodes=('iso')
bootmodes=('bios.syslinux'
           'uefi.grub')
pacman_conf="pacman.conf"
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'xz' '-Xbcj' 'x86' '-b' '1M' '-Xdict-size' '1M')
bootstrap_tarball_compression=('zstd' '-c' '-T0' '--auto-threads=logical' '--long' '-19')

# Extra kernel command line. cow_spacesize is the size of the tmpfs that holds
# the overlay upperdir (the live session). copytoram=n disables archiso's
# automatic copy of the ~900 MB squashfs image into RAM, which saves about
# 900 MB of RAM at idle: the read-only squashfs is loop-mounted straight from
# the USB stick and cached on demand by the kernel page cache.
kernel_params_x86_64="cow_directory=nanoarch cow_spacesize=50% copytoram=n quiet loglevel=3"

file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/etc/gshadow"]="0:0:400"
  ["/etc/sudoers"]="0:0:440"
  ["/etc/sudoers.d"]="0:0:750"
  ["/etc/sudoers.d/10-nano"]="0:0:440"
  ["/root"]="0:0:750"
  ["/usr/local/bin/nanoarch-save"]="0:0:755"
  ["/usr/local/bin/nanoarch-display"]="0:0:755"
)
