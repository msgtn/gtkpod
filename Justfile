ipod_mount := "/media/ms/iPod"
ipod_dev := "/dev/sda2"
firewire_guid := "000A27001EAE26B8"
model_num := "xC060"
serial_number := "YM0060SAE26B8"
sysinfo_extended := '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0">\n<dict>\n\t<key>BuildVersion</key>\n\t<string>34A20020</string>\n\t<key>ConnectedBus</key>\n\t<string>USB</string>\n\t<key>DBVersion</key>\n\t<integer>3</integer>\n\t<key>FamilyID</key>\n\t<integer>16</integer>\n\t<key>FireWireGUID</key>\n\t<string>000A27001EAE26B8</string>\n\t<key>FireWireVersion</key>\n\t<integer>0</integer>\n\t<key>KeyTypeSupportVersion</key>\n\t<integer>1</integer>\n\t<key>MinITunesVersion</key>\n\t<string>9.0</string>\n\t<key>RBRequestVersion</key>\n\t<integer>3</integer>\n\t<key>SQLiteDB</key>\n\t<true/>\n\t<key>SerialNumber</key>\n\t<string>YM0060SAE26B8</string>\n\t<key>VisibleBuildID</key>\n\t<string>1.0.2</string>\n</dict>\n</plist>'

libgpod_orig_url := "https://launchpad.net/ubuntu/+archive/primary/+sourcefiles/libgpod/0.8.3-19.1ubuntu4/libgpod_0.8.3.orig.tar.bz2"
libgpod_debian_url := "https://launchpad.net/ubuntu/+archive/primary/+sourcefiles/libgpod/0.8.3-19.1ubuntu4/libgpod_0.8.3-19.1ubuntu4.debian.tar.xz"
libgpod_dir := "/tmp/claude-1000/libgpod-0.8.3"
libgpod_so := libgpod_dir / "src/.libs/libgpod.so.4.3.2"

# Download, patch (Debian + Nano 5G), and build libgpod
build-libgpod:
  mkdir -p /tmp/claude-1000
  cd /tmp/claude-1000 && curl -fL "{{ libgpod_orig_url }}" | tar xj
  cd /tmp/claude-1000 && curl -fL "{{ libgpod_debian_url }}" | tar xJ -C libgpod-0.8.3
  cd {{ libgpod_dir }} && for p in $(cat debian/patches/series); do patch -p1 < "debian/patches/$p"; done
  cd {{ libgpod_dir }} && patch -p1 < /home/ms/Developer/gtkpod/libgpod-nano5g.patch
  cd {{ libgpod_dir }} && CFLAGS="-g -O2 -fcommon" LIBGPOD_CFLAGS="$(pkg-config --cflags glib-2.0 gobject-2.0 sqlite3 libplist-2.0 gmodule-2.0)" LIBGPOD_LIBS="$(pkg-config --libs glib-2.0 gobject-2.0 sqlite3 libplist-2.0 gmodule-2.0)" ./configure --disable-udev --without-hal && make -C src -j$(nproc)
  @echo "Patched libgpod built at {{ libgpod_so }}"

# Reconfigure and rebuild from clean
build:
  CFLAGS="-g -O2 -fcommon" ./configure --enable-deprecations --without-flac
  make clean
  make -j$(nproc)
  glib-compile-schemas --targetdir=/tmp/claude-1000/ src/

# Clear cached session (fixes blank window after rebuild)
clear-session:
  rm -rf ~/.gtkpod/session
  @echo "Session cache cleared."

open:
  GSETTINGS_SCHEMA_DIR=/tmp/claude-1000/ LD_PRELOAD=/tmp/claude-1000/libgpod-0.8.3/src/.libs/libgpod.so.4.3.2 ./src/gtkpod

mount:
  # Unmount all existing mounts of the iPod device
  while sudo umount {{ ipod_dev }} 2>/dev/null; do true; done
  sudo fsck.hfsplus -f {{ ipod_dev }}
  sudo mkdir -p {{ ipod_mount }}
  sudo mount -t hfsplus -o rw,force,uid=$(id -u),gid=$(id -g) {{ ipod_dev }} {{ ipod_mount }}

# Try remounting read-write if mount gave read-only
remount-rw:
  sudo mount -o remount,rw,force,uid=$(id -u),gid=$(id -g) {{ ipod_mount }}

# Write SysInfo and SysInfoExtended for Nano 5G.
# SysInfoExtended is required so libgpod knows the checksum type (HASH58/DBVersion 3).
# Our patched libgpod writes BOTH hash58 and hash72 for HASH58 devices with SQLite support.
init-sysinfo:
  printf 'FirewireGuid: {{ firewire_guid }}\nModelNumStr: {{ model_num }}\n' > "{{ ipod_mount }}/iPod_Control/Device/SysInfo"
  printf '{{ sysinfo_extended }}' > "{{ ipod_mount }}/iPod_Control/Device/SysInfoExtended"
  @echo "SysInfo and SysInfoExtended written."

# Full setup: mount + write device info
# setup: mount init-sysinfo
setup: remount-rw init-sysinfo

# Backup iPod databases to /tmp/claude-1000/ipod-backup/
backup:
  mkdir -p ./backup/ipod-backup/iTunes /tmp/claude-1000/ipod-backup/itlp /tmp/claude-1000/ipod-backup/Device
  cp "{{ ipod_mount }}/iPod_Control/iTunes/iTunesCDB" ./backup/ipod-backup/iTunes/ 2>/dev/null || true
  cp "{{ ipod_mount }}/iPod_Control/iTunes/iTunesSD" ./backup/ipod-backup/iTunes/ 2>/dev/null || true
  cp "{{ ipod_mount }}/iPod_Control/iTunes/iTunesDB" ./backup/ipod-backup/iTunes/ 2>/dev/null || true
  cp "{{ ipod_mount }}/iPod_Control/iTunes/iTunes Library.itlp/"* ./backup/ipod-backup/itlp/ 2>/dev/null || true
  cp "{{ ipod_mount }}/iPod_Control/Device/SysInfo" ./backup/ipod-backup/Device/ 2>/dev/null || true
  cp "{{ ipod_mount }}/iPod_Control/Device/SysInfoExtended" ./backup/ipod-backup/Device/ 2>/dev/null || true
  cp "{{ ipod_mount }}/iPod_Control/Device/HashInfo" ./backup/ipod-backup/Device/ 2>/dev/null || true
  @echo "Backed up to ./backup/ipod-backup/"

# Reset iPod to clean state: wipe databases, restore device files, ready for gtkpod
restore-fresh:
  # Wipe all databases
  rm -f "{{ ipod_mount }}/iPod_Control/iTunes/iTunesCDB"
  rm -f "{{ ipod_mount }}/iPod_Control/iTunes/iTunesCDB.ext"
  rm -f "{{ ipod_mount }}/iPod_Control/iTunes/iTunesDB"
  rm -f "{{ ipod_mount }}/iPod_Control/iTunes/iTunesSD"
  rm -f "{{ ipod_mount }}/iPod_Control/iTunes/gtkpod.prefs"
  rm -f "{{ ipod_mount }}/iPod_Control/iTunes/iTunes Library.itlp/"*
  mkdir -p "{{ ipod_mount }}/iPod_Control/iTunes/iTunes Library.itlp"
  # Restore device files from repo backup
  cp ./backup/Device/HashInfo "{{ ipod_mount }}/iPod_Control/Device/HashInfo"
  cp ./backup/Device/SysInfo "{{ ipod_mount }}/iPod_Control/Device/SysInfo"
  cp ./backup/Device/SysInfoExtended "{{ ipod_mount }}/iPod_Control/Device/SysInfoExtended"
  @echo "iPod reset. Open gtkpod, add songs, save, and eject."

# Wipe iPod databases so gtkpod can rebuild from orphaned files via "Check iPod's files"
rebuild-db:
  rm -f "{{ ipod_mount }}/iPod_Control/iTunes/iTunesCDB"
  rm -f "{{ ipod_mount }}/iPod_Control/iTunes/iTunesCDB.ext"
  rm -f "{{ ipod_mount }}/iPod_Control/iTunes/iTunesDB"
  rm -f "{{ ipod_mount }}/iPod_Control/iTunes/iTunesSD"
  rm -f "{{ ipod_mount }}/iPod_Control/iTunes/iTunes Library.itlp/"*
  @echo "Databases wiped. HashInfo and SysInfo preserved."
  @echo "Open gtkpod, load iPod, then use File > Check iPod's files to recover orphaned tracks."

# Safely eject iPod
eject:
  sync
  sudo umount {{ ipod_mount }}
  sudo rmdir {{ ipod_mount }} 2>/dev/null || true
  @echo "iPod ejected."
