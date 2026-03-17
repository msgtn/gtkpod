ipod_mount := "/media/ms/iPod"
ipod_dev := "/dev/sda2"
firewire_guid := "000A27001EAE26B8"
model_num := "xC060"
serial_number := "YM0060SAE26B8"
sysinfo_extended := '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0">\n<dict>\n\t<key>BuildVersion</key>\n\t<string>34A20020</string>\n\t<key>ConnectedBus</key>\n\t<string>USB</string>\n\t<key>DBVersion</key>\n\t<integer>3</integer>\n\t<key>FamilyID</key>\n\t<integer>16</integer>\n\t<key>FireWireGUID</key>\n\t<string>000A27001EAE26B8</string>\n\t<key>FireWireVersion</key>\n\t<integer>0</integer>\n\t<key>KeyTypeSupportVersion</key>\n\t<integer>1</integer>\n\t<key>MinITunesVersion</key>\n\t<string>9.0</string>\n\t<key>RBRequestVersion</key>\n\t<integer>3</integer>\n\t<key>SQLiteDB</key>\n\t<true/>\n\t<key>SerialNumber</key>\n\t<string>YM0060SAE26B8</string>\n\t<key>VisibleBuildID</key>\n\t<string>1.0.2</string>\n</dict>\n</plist>'

open:
  GSETTINGS_SCHEMA_DIR=/tmp/claude-1000/ LD_PRELOAD=/tmp/claude-1000/libgpod-0.8.3/src/.libs/libgpod.so.4.3.2 ./src/gtkpod

mount:
  # Unmount all existing mounts of the iPod device
  sudo umount {{ ipod_dev }} 2>/dev/null || true
  sudo umount {{ ipod_dev }} 2>/dev/null || true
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
  mkdir -p /tmp/claude-1000/ipod-backup/iTunes /tmp/claude-1000/ipod-backup/itlp /tmp/claude-1000/ipod-backup/Device
  cp "{{ ipod_mount }}/iPod_Control/iTunes/iTunesCDB" /tmp/claude-1000/ipod-backup/iTunes/ 2>/dev/null || true
  cp "{{ ipod_mount }}/iPod_Control/iTunes/iTunesSD" /tmp/claude-1000/ipod-backup/iTunes/ 2>/dev/null || true
  cp "{{ ipod_mount }}/iPod_Control/iTunes/iTunesDB" /tmp/claude-1000/ipod-backup/iTunes/ 2>/dev/null || true
  cp "{{ ipod_mount }}/iPod_Control/iTunes/iTunes Library.itlp/"* /tmp/claude-1000/ipod-backup/itlp/ 2>/dev/null || true
  cp "{{ ipod_mount }}/iPod_Control/Device/SysInfo" /tmp/claude-1000/ipod-backup/Device/ 2>/dev/null || true
  cp "{{ ipod_mount }}/iPod_Control/Device/SysInfoExtended" /tmp/claude-1000/ipod-backup/Device/ 2>/dev/null || true
  cp "{{ ipod_mount }}/iPod_Control/Device/HashInfo" /tmp/claude-1000/ipod-backup/Device/ 2>/dev/null || true
  @echo "Backed up to /tmp/claude-1000/ipod-backup/"

# Restore the fresh iTunes-generated databases (1 song) to test if iPod works
restore-fresh:
  cp /tmp/claude-1000/ipod-fresh/iTunes/iTunesCDB "{{ ipod_mount }}/iPod_Control/iTunes/iTunesCDB"
  truncate -s 0 "{{ ipod_mount }}/iPod_Control/iTunes/iTunesDB" 2>/dev/null || true
  cp /tmp/claude-1000/ipod-fresh/itlp/* "{{ ipod_mount }}/iPod_Control/iTunes/iTunes Library.itlp/"
  rm -f "{{ ipod_mount }}/iPod_Control/iTunes/iTunesCDB.ext"
  rm -f "{{ ipod_mount }}/iPod_Control/iTunes/iTunesSD"
  rm -f "{{ ipod_mount }}/iPod_Control/Device/HashInfo"
  rm -f "{{ ipod_mount }}/iPod_Control/iTunes/gtkpod.prefs"
  @echo "Restored fresh iTunes databases. Eject and check if the 1 song appears."

# Safely eject iPod
eject:
  sync
  sudo umount {{ ipod_mount }}
  @echo "iPod ejected."
