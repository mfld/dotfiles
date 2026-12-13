#!/bin/bash
set -e

# ==========================================
# HELPER FUNCTIONS
# ==========================================

ErrorExit() {
  echo "Error: $1"
  echo ""
  exit 1
}

LogInfo() {
  printf "\n\e[1m[INFO] %s\e[0m\n" "$1"
}

i() {
  sudo dnf install -y \
    --allowerasing \
    --setopt=install_weak_deps=False \
    --best \
    --exclude=PackageKit-gstreamer-plugin \
    "$@"
}

NMBridge() {
  IF=$(ip route show default | awk '{print $5}')
  sudo nmcli connection add type bridge ifname br0 stp no
  sudo nmcli connection add type bridge-slave ifname $IF master br0
  sudo nmcli device disconnect $IF
  sudo nmcli connection up bridge-slave-$IF
}

mkd() {
  test -d "$1" ||
    mkdir -p "$1"
}

# ==========================================
# PHASE 1: Validation & Setup
# ==========================================
LogInfo "Phase 1: Validation & Setup"

test -f /etc/fedora-release ||
  ErrorExit "run on fedora based distribution"

command -v dnf ||
  ErrorExit "could not find dnf package utility"

sudo -v ||
  ErrorExit "unable to run sudo commands"

command -v tee ||
  i coreutils

# Configuration Options
# Define these environment variables before running the script to enable features
AUTOFS="${AUTOFS:-}"
SYNDRIVE="${SYNDRIVE:-}"

# Resolve the physical user invoking the script
REALUSER=$(logname)
REALHOME=$(getent passwd "$REALUSER" | cut -d: -f6)

# ==========================================
# PHASE 2: Core System Configuration
# ==========================================
LogInfo "Phase 2: Core System Configuration"

LogInfo "Disable sudo password check"
echo "$REALUSER ALL=(ALL) NOPASSWD: ALL" | sudo tee /etc/sudoers.d/"$REALUSER"

LogInfo "Tune the system with (sysctl)"
sudo tee /etc/sysctl.d/20-"$HOSTNAME".conf <<EOF
vm.vfs_cache_pressure = 50 # improve performance on systems with a large number of files
EOF

LogInfo "Enable PSI for better telemetry"
sudo grubby --update-kernel=ALL --args="psi=1"

LogInfo "Disable DNF Telemetry"
sudo grep -q "^countme=" /etc/dnf/dnf.conf || echo "countme=False" | sudo tee -a /etc/dnf/dnf.conf

LogInfo "Setup DNF repositories"
sudo rpmkeys --import https://gitlab.com/paulcarroty/vscodium-deb-rpm-repo/-/raw/master/pub.gpg
sudo tee /etc/yum.repos.d/vscodium.repo <<EOF
[gitlab.com_paulcarroty_vscodium_repo]
name=download.vscodium.com
baseurl=https://download.vscodium.com/rpms/
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=https://gitlab.com/paulcarroty/vscodium-deb-rpm-repo/-/raw/master/pub.gpg
metadata_expire=1h
EOF

# ==========================================
# PHASE 3: Package Management
# ==========================================
LogInfo "Phase 3: Package Management"

LogInfo "Update the system"
sudo dnf update -y

LogInfo "Install from rpmfusion"
i https://download1.rpmfusion.org/free/fedora/rpmfusion-free-release-"$(rpm -E %fedora)".noarch.rpm       # rpm fusion free
i https://download1.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-"$(rpm -E %fedora)".noarch.rpm # rpm fusion non-free

packages=(
  # Desktop & Browser
  tilix gnome-tweaks gnome-extensions-app gnome-shell-extension-appindicator
  gnome-software gnome-system-monitor gnome-disk-utility gnome-weather
  gnome-calculator gnome-characters gnome-pomodoro gnome-text-editor
  nautilus xdg-user-dirs xdg-user-dirs-gtk desktop-backgrounds-gnome
  gnome-icon-theme ptyxis file-roller totem loupe evince cups yt-dlp
  firefox mozilla-ublock-origin mozilla-privacy-badger mozilla-noscript

  # Development & Terminal
  vim-enhanced neovim vim-default-editor bat fzf htop ncdu iotop nvtop tree
  wget tar unzip make git-core golang python3-pip podman podman-docker
  node-exporter codium p7zip perl-HTML-Parser sequoia-sq gnumeric

  # Multimedia
  ffmpeg ffmpegthumbnailer mplayer libavcodec-freeworld @multimedia mkvtoolnix
  audacity blender krita mesa-dri-drivers mesa-va-drivers mesa-vulkan-drivers libva-utils

  # System & Networking
  kernel-tools python3-dnf-plugin-versionlock fwupd ethtool net-tools usbutils
  pciutils smartmontools lm_sensors cifs-utils gvfs-mtp gvfs-smb
  rsync pwgen telnet bind9-next-utils @virtualization libvirt-daemon NetworkManager-tui
  ioping fio @fonts plymouth-theme-breeze plymouth-system-theme tuned socat
)

LogInfo "Install packages"
i "${packages[@]}"

LogInfo "Configure and install flatpaks"
sudo flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
sudo flatpak install --noninteractive -y com.makemkv.MakeMKV com.spotify.Client md.obsidian.Obsidian \
  org.signal.Signal com.obsproject.Studio io.github.tntwise.REAL-Video-Enhancer

# ==========================================
# PHASE 4: Hardware & Networking
# ==========================================
LogInfo "Phase 4: Hardware & Networking"

LogInfo "Setup NTSync kernel module"
echo "ntsync" | sudo tee /etc/modules-load.d/ntsync.conf

LogInfo "Setup graphics"
sudo systemctl set-default graphical.target
sudo plymouth-set-default-theme bgrt -R

case $(lspci | grep ' VGA ' | sed -e 's/.*VGA compatible controller://') in
*Radeon*)
  # https://fedoraproject.org/wiki/SIGs/HC
  sudo usermod -a -G render,video "$REALUSER"
  sudo rm -f /etc/yum.repos.d/rpmfusion-nonfree-nvidia-driver.repo
  i rocm-hip rocm-hip-devel radeontop rocminfo rocm-opencl hiprt rocm-smi

  # https://rpmfusion.org/Howto/Multimedia#Hardware_codecs_with_AMD_.28mesa.29
  i mesa-va-drivers-freeworld

  ;;
*NVIDIA*)
  i akmod-nvidia
  ;;
*Virtio*)
  i qemu-device-display-qxl spice-vdagent
  ;;
esac

LogInfo "Setup bridge interface"
ip link show br0 >/dev/null 2>&1 ||
  NMBridge

if [ -n "$AUTOFS" ]; then
  LogInfo "Setup autofs"
  i autofs
  sudo tee /etc/auto.master.d/n.autofs <<-EOF
	/n   /etc/autofs.n --timeout=60
	EOF
  sudo tee /etc/autofs.n <<-EOF
	* -rw,hard,nosuid $AUTOFS/&
	EOF
  sudo systemctl enable --now autofs.service
fi

LogInfo "Setup lm-sensors"
systemd-detect-virt -q ||
  sudo sensors-detect --auto

# ==========================================
# PHASE 5: Services & Security
# ==========================================
LogInfo "Phase 5: Services & Security"

LogInfo "Configure systemd services"
sudo systemctl enable libvirtd.service node_exporter.service cups.service
sudo systemctl disable --now cockpit.socket iscsi-onboot.service iscsi-starter.service multipathd.service mdmonitor.service

LogInfo "Configure firewalld"
fWZone=$(firewall-cmd --get-default-zone)
sudo firewall-cmd --permanent --zone=$FWZone --add-port=9100/tcp
sudo firewall-cmd --permanent --zone=$FWZone --remove-service=cockpit
sudo firewall-cmd --permanent --zone=$FWZone --remove-service=ssh
sudo firewall-cmd --reload

# ==========================================
# PHASE 6: User Environment
# ==========================================
LogInfo "Phase 6: User Environment"

LogInfo "Add user to groups"
sudo usermod -aG libvirt "$REALUSER"

LogInfo "Disable Telemetry (Firefox)"
sudo mkdir -p /etc/firefox/defaults/pref
sudo tee /etc/firefox/defaults/pref/system.js <<-EOF
pref("app.normandy.enabled", false);
pref("datareporting.healthreport.uploadEnabled", false);
pref("datareporting.policy.dataSubmissionEnabled", false);
EOF

if [ -n "$SYNDRIVE" ]; then
  LogInfo "Setup synology drive"
  sudo -u "$REALUSER" flatpak install --user --noninteractive -y com.synology.SynologyDrive ||
    sudo flatpak install --noninteractive -y com.synology.SynologyDrive

  sudo -u "$REALUSER" mkdir -p "$REALHOME/.config/autostart"
  sudo cp /var/lib/flatpak/exports/share/applications/com.synology.SynologyDrive.desktop "$REALHOME/.config/autostart/"
  sudo chown "$REALUSER:$REALUSER" "$REALHOME/.config/autostart/com.synology.SynologyDrive.desktop"
fi

LogInfo "Setup home directories"
sudo -u "$REALUSER" mkdir -p "$REALHOME"/tmp
sudo -u "$REALUSER" mkdir -p "$REALHOME"/git
sudo -u "$REALUSER" mkdir -p "$REALHOME"/go

LogInfo "Setup LazyVim"
# https://www.lazyvim.org/installation
[ -d "$REALHOME/.config/nvim" ] ||
  sudo -u "$REALUSER" git clone https://github.com/LazyVim/starter "$REALHOME/.config/nvim"
sudo -u "$REALUSER" rm -rf "$REALHOME/.config/nvim/.git"

# ==========================================
# PHASE 7: Cleanup
# ==========================================
LogInfo "Phase 7: Cleanup"

LogInfo "Configure tuned for workstation workload"
sudo systemctl enable --now tuned
sudo tuned-adm profile latency-performance

LogInfo "Remove leaf packages"
sudo dnf autoremove -y

LogInfo "Reboot in 5 minutes"
sudo shutdown -r +5
