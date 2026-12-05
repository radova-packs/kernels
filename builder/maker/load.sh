#!/usr/bin/env bash
set -euo pipefail


return 

# 1. Install toolchain, compression utilities, and kernel build dependencies
pacman -Syu --noconfirm bc cpio gettext initramfs libelf pahole perl python tar xz zstd schedtool github-cli sudo

# 2. Pastikan direktori kerja bersih lalu shallow clone upstream Linux-TKG sebagai builder
rm -rf /home/builder/linux-tkg /home/builder/radova.cfg
su - builder -c "git clone --depth=1 https://github.com/Frogging-Family/linux-tkg.git /home/builder/linux-tkg"

# 3. Generate external build configuration for Linux Radova (BORE scheduler)
cat << 'EOF' > /home/builder/radova.cfg
_distro="Arch"
_custom_pkgbase="linux-radova"
_cpusched="bore"
_processor_opt="x86-64"
_timer_freq="500"
_default_cpu_gov="schedutil"
_glitched_base="false"
_modprobeddb="false"
_menucfg="false"
_user_patches="false"
_custom_config="true"
_NUKR="true"
EOF

# 4. Apply CIS Benchmark kernel configuration fragment
cat << 'EOF' > /home/builder/linux-tkg/cis.myfrag
CONFIG_CRAMFS=n
CONFIG_VXFS_FS=n
CONFIG_JFFS2_FS=n
CONFIG_HFS_FS=n
CONFIG_HFSPLUS_FS=n
CONFIG_UDF_FS=n
CONFIG_IP_DCCP=n
CONFIG_IP_SCTP=n
CONFIG_RDS=n
CONFIG_TIPC=n
CONFIG_FIREWIRE=n
CONFIG_THUNDERBOLT=n
EOF

chown -R builder:builder /home/builder/radova.cfg /home/builder/linux-tkg

# 5. Execute unattended package build as builder (hindari `yes |` agar tidak memicu SIGPIPE 141)
su - builder -c "
  set -euo pipefail
  cd /home/builder/linux-tkg
  _EXT_CONFIG_PATH=/home/builder/radova.cfg makepkg -s --noconfirm
"

# 6. Siapkan folder staging dan repository
mkdir -p ./repo ./archive
cp -v /home/builder/linux-tkg/*.pkg.tar.zst ./archive/

# Download existing assets from 'latest' release to preserve other kernel variants
gh release download latest --dir ./repo --clobber || true

# Prune older builds of linux-radova from the rolling repository
rm -f ./repo/linux-radova-*.pkg.tar.zst

# Copy newly compiled linux-radova packages into merged repository directory
cp -v ./archive/*.pkg.tar.zst ./repo/

# 7. Parse versi paket dan regenerate Pacman repository index (bebas SIGPIPE / exit 141)
(
  cd ./repo

  PKG_FILE=""
  for f in linux-radova-[0-9]*.pkg.tar.zst; do
    [ -e "$f" ] || continue
    case "$f" in
      *-headers-*|*-docs-*|*-dbg-*) continue ;;
      *) PKG_FILE="$f"; break ;;
    esac
  done

  if [ -z "$PKG_FILE" ]; then
    echo "Error: main kernel package linux-radova-*.pkg.tar.zst not found in ./repo" >&2
    exit 1
  fi

  PKG_VER=$(echo "$PKG_FILE" | sed -E 's/^linux-radova-(.*)-(x86_64|any)\.pkg\.tar\.zst$/\1/')
  echo "Detected package: ${PKG_FILE} (version: ${PKG_VER})"

  if [ -n "${GITHUB_OUTPUT:-}" ]; then
    echo "version=linux-radova-v${PKG_VER}" >> "$GITHUB_OUTPUT"
  fi

  rm -f radova-core.db* radova-kernel.files*
  repo-add radova-core.db.tar.gz ./*.pkg.tar.zst
  rm -f radova-kernel.db radova-kernel.files
  cp radova-core.db.tar.gz radova-kernel.db
  cp radova-kernel.files.tar.gz radova-kernel.files
)

echo "Build and repository indexing finished successfully."