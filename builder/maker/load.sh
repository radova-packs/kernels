#!/usr/bin/env bash
set -euo pipefail

# 1. Install toolchain, compression utilities, and kernel build dependencies
pacman -Syu --noconfirm bc cpio gettext initramfs libelf pahole perl python tar xz zstd schedtool github-cli sudo

# 2. Shallow clone upstream Linux-TKG as builder
su - builder -c "git clone --depth=1 https://github.com/Frogging-Family/linux-tkg.git /home/builder/linux-tkg"

# 3. Generate external build configuration for Linux Radova (BORE scheduler)
cat << 'EOF' > /home/builder/radova.cfg
_distro="Arch"
_custom_pkgbase="linux-radova"
_cpusched="bore"
_processor_opt="generic"
_timer_freq="500"
_default_cpu_gov="schedutil"
_glitched_base="false"
_modprobeddb="false"
_menucfg="false"
_user_patches="false"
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

# 5. Execute unattended package build as builder
su - builder -c "
  set -euo pipefail
  cd /home/builder/linux-tkg
  yes '' | _EXT_CONFIG_PATH=/home/builder/radova.cfg makepkg -s --noconfirm
"

mkdir -p ./repo ./archive

# Stage newly built artifacts separately for the immutable versioned archive
cp /home/builder/linux-tkg/*.pkg.tar.zst ./archive/

# Download existing assets from 'latest' release to preserve other kernel variants
gh release download latest --dir ./repo --clobber || true

# Prune older builds of linux-radova from the rolling repository
rm -f ./repo/linux-radova-*.pkg.tar.zst

# Copy newly compiled linux-radova packages into merged repository directory
cp ./archive/*.pkg.tar.zst ./repo/

(
  cd ./repo
  PKG_FILE=$(ls linux-radova-[0-9]*.pkg.tar.zst | grep -v -- '-headers-' | head -n 1)
  PKG_VER=$(echo "$PKG_FILE" | sed -E 's/^linux-radova-(.*)-(x86_64|any)\.pkg\.tar\.zst$/\1/')
  echo "version=linux-radova-v${PKG_VER}" >> "${GITHUB_OUTPUT:-/dev/stdout}"

  rm -f radova-core.db* radova-kernel.files*
  repo-add radova-core.db.tar.gz ./*.pkg.tar.zst
  rm -f radova-kernel.db radova-kernel.files
  cp radova-core.db.tar.gz radova-kernel.db
  cp radova-kernel.files.tar.gz radova-kernel.files
)