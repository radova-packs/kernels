#!/bin/bash

# install required toolchain, GitHub CLI, compression utilities, and kernel build dependencies
pacman -S --noconfirm bc cpio gettext initramfs libelf pahole perl python tar xz zstd schedtool

 # Perform shallow clone of the upstream Linux-TKG repository
su - builder -c "git clone --depth=1 https://github.com/Frogging-Family/linux-tkg.git

# Generate external build configuration for Linux Radova (BORE scheduler, Zen 1 target)
cat << 'EOF' > /home/builder/performa.cfg
_distro=\"Arch\"
_custom_pkgbase=\"linux-radova\"
_cpusched=\"bore\"
_processor_opt=\"generic\"
_timer_freq=\"500\"
_default_cpu_gov=\"schedutil\"
_glitched_base=\"false\"
_modprobeddb=\"false\"
_menucfg=\"false\"
_user_patches=\"false\"
_NUKR=\"true\"
EOF

# Apply CIS Benchmark kernel configuration fragment to disable legacy filesystems and attack surfaces
cat << 'EOF' > /home/builder/linux-tkg/security.myfrag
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
"

# Execute unattended package build using default interactive prompts
su - builder -c "
cd linux-tkg
# Execute unattended package build using default interactive prompts
yes '' | _EXT_CONFIG_PATH=/home/builder/radova.cfg makepkg -s --noconfirm
"


mkdir -p ./repo ./archive

# Stage newly built artifacts separately for the immutable versioned archive
cp /home/builder/linux-tkg/*.pkg.tar.zst ./archive/


# Download existing assets from 'latest' release to preserve other kernel variants in the database
gh release download latest --dir ./repo --clobber || true


# Prune older builds of linux-radova from the rolling repository to prevent asset accumulation
rm -f ./repo/linux-radova-*.pkg.tar.zst


# Copy newly compiled linux-radova packages into the merged repository directory
cp ./archive/*.pkg.tar.zst ./repo/
cd ./repo


# Parse semantic version string from the compiled main kernel package artifact

PKG_FILE=$(ls linux-radova-[0-9]*.pkg.tar.zst | grep -v headers | head -n 1)
PKG_VER=$(echo "$PKG_FILE" | sed -E 's/^linux-radova-(.*)-(x86_64|any)\.pkg\.tar\.zst$/\1/')
echo "version=linux-radova-v${PKG_VER}" >> "$GITHUB_OUTPUT"


# Regenerate unified Pacman repository index containing all kernel variants present in ./repo

rm -f radova-core.db* radova-kernel.files*
repo-add radova-core.db.tar.gz *.pkg.tar.zst
rm -f radova-kernel.db radova-kernel.files
cp radova-core.db.tar.gz radova-kernel.db
cp radova-kernel.files.tar.gz radova-kernel.files