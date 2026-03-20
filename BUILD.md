# Building gtkpod on Ubuntu 24.04

## Install required dependencies

```bash
sudo apt-get install -y \
  build-essential \
  autoconf \
  automake \
  libtool \
  flex \
  intltool \
  pkg-config \
  libgtk-3-dev \
  libglib2.0-dev \
  libgdl-3-dev \
  libgpod-dev \
  libid3tag0-dev \
  libxml2-dev \
  libcurl4-openssl-dev
```

### Anjuta (special handling)

The `libanjuta-dev` package was dropped from Ubuntu 24.04 repos but the runtime
library is still available. You need to install the dev package manually:

```bash
# Install runtime library and common files
sudo apt-get install -y libanjuta-3-0 anjuta-common

# Download and install the missing dev packages from the Ubuntu archive
wget -O /tmp/gir1.2-anjuta.deb \
  "http://archive.ubuntu.com/ubuntu/pool/universe/a/anjuta/gir1.2-anjuta-3.0_3.34.0-5_amd64.deb"
wget -O /tmp/libanjuta-dev.deb \
  "http://archive.ubuntu.com/ubuntu/pool/universe/a/anjuta/libanjuta-dev_3.34.0-5_amd64.deb"

sudo dpkg -i /tmp/gir1.2-anjuta.deb /tmp/libanjuta-dev.deb
```

## Install optional dependencies

These enable additional plugins. The build will succeed without them, but you
will lose the corresponding functionality.

```bash
sudo apt-get install -y \
  libgstreamer1.0-dev \
  libgstreamer-plugins-base1.0-dev \
  libvorbis-dev \
  libflac-dev \
  libclutter-gtk-1.0-dev \
  libmusicbrainz5-dev \
  libdiscid-dev \
  libbrasero-media3-dev
```

Note: `webkitgtk-3.0` (for the coverweb plugin) is no longer available on
modern distros. This plugin will be disabled automatically.

### File format conversion (ogg, m4a)

gtkpod can add ogg and m4a files and automatically convert them to mp3 when
syncing to the iPod. Install the runtime conversion tools:

```bash
sudo apt-get install -y vorbis-tools lame faad2
```

- `libvorbis-dev` is needed at build time for the ogg plugin
- `vorbis-tools` provides `oggdec` (ogg decoder at runtime)
- `lame` encodes to mp3
- `faad2` provides `faad` (m4a/AAC decoder at runtime)

The ogg and m4a plugins are enabled in `data/default.profile`. Conversion
happens via `scripts/convert-2mp3.sh` when files are saved to the iPod. If you
rebuild gtkpod, clear the cached session afterward:

```bash
just clear-session
```

## Build

GCC 10+ defaults to `-fno-common`, which breaks this codebase's use of globals
in headers. Use `-fcommon` to work around it. The `--enable-deprecations` flag
is needed to allow deprecated GTK3 API calls (GTK_STOCK_* etc). Ogg and FLAC
can be disabled if their dev libraries are not installed.

```bash
autoreconf --install --force
CFLAGS="-g -O2 -fcommon" ./configure --enable-deprecations --without-ogg --without-flac
make -j$(nproc)
sudo make install
```

Or run directly from the build tree without installing:

```bash
./src/gtkpod
```

## Regenerating the build system

If you modify `configure.ac`, regenerate first:

```bash
autoreconf --install --force
```

## iPod Nano 5G Setup

### Prerequisites

```bash
sudo apt-get install -y hfsprogs
```

### Patched libgpod

The system libgpod 0.8.3 has bugs that prevent writing to the Nano 5G. The
patch `libgpod-nano5g.patch` (checked in to this repo) fixes them.

To apply the patch to a fresh libgpod source and build:

```bash
# Get the source
apt-get source libgpod
cd libgpod-0.8.3

# Apply the Nano 5G patch
patch -p1 < /path/to/gtkpod/libgpod-nano5g.patch

# Build (only the src/ directory is needed)
./configure
make -j$(nproc) -C src
```

The patched library will be at `src/.libs/libgpod.so.4.3.2`. gtkpod loads it
via `LD_PRELOAD` (see `just open`) so you don't need to install it system-wide.

To rebuild after further edits:

```bash
cd /tmp/claude-1000/libgpod-0.8.3 && make -j$(nproc) -C src
```

Key fixes:

**Hash/signature fixes** (`itdb_device.c`, `itdb_hash72.c`):
- Nano 5G reports HASH58 (DBVersion=3) but requires BOTH hash58 and hash72
  signatures on the iTunesCDB. Patched `itdb_device_write_checksum` to write
  both for HASH58 devices with SQLite support.
- `itdb_hash72_compute_itunesdb_sha1` now preserves hash58 during SHA1
  computation (upstream zeroed it permanently).
- Generates random IV/random_bytes for HashInfo when the hash72 field is empty
  (first-time setup from a HASH58-only database).

**iTunesDB format fixes** (`itdb_itunesdb.c`):
- Preserves DB version from existing database (upstream hardcoded 0x30, Nano 5G
  needs 0x75).
- mhit header size increased to 624 bytes (from 584) to match iTunes 12.
- mhyp header size increased to 184 bytes (from 108) to match iTunes 12.
- SQLite generation failure no longer aborts the entire iTunesCDB write.

**SQLite schema fixes** (`itdb_sqlite_queries.h`, `itdb_sqlite.c`):
- Library.itdb uses v1 schema (major=1, device_update_level=1100) matching
  iTunes 12 / Nano 5G. Key differences from upstream v2 schema:
  - `track_artist` and `track_size_calc` tables instead of `item_to_album`,
    `item_to_artist`, `item_to_composer`
  - Extra columns on `item`, `album`, `artist`, `composer`, `genre_map`, etc.
  - Indexes on item table for ordering/lookup
  - `container` table has `smart_evaluation_order` column
- Dynamic.itdb uses v1 schema: `item_stats` has `play_count_user_original`,
  `skip_count_user_original` instead of `hidden`, `deleted`, `has_changes`.
- Extras.itdb simplified (no `db_schema_upgrade_info` table).
- All INSERT statements use named columns to be forward-compatible with schema
  changes.

gtkpod is launched with `LD_PRELOAD` to use the patched library (see `just open`).

### Mounting the iPod (HFS+ read-write)

The iPod uses HFS+, which Linux mounts read-only by default. Use the Justfile:

```bash
just mount
```

Or manually:

```bash
sudo umount /dev/sda2 2>/dev/null || true
sudo umount /dev/sda2 2>/dev/null || true
sudo fsck.hfsplus -f /dev/sda2
sudo mkdir -p /media/ms/iPod
sudo mount -t hfsplus -o rw,force,uid=$(id -u),gid=$(id -g) /dev/sda2 /media/ms/iPod
```

The `uid=/gid=` options are required so gtkpod can write files (HFS+ files are
otherwise owned by uid 99). The double unmount handles cases where both udisks2
and a manual mount exist.

If `mount` gives read-only, try:
```bash
just remount-rw
```

HFS+ remounts read-only after unclean unmounts. Always eject cleanly:
```bash
just eject
```

### SysInfo setup (critical)

The iPod needs `SysInfo` (FirewireGuid + ModelNumStr) and `SysInfoExtended`
(device properties). These tell libgpod the checksum type and capabilities.

**SysInfoExtended IS required.** It tells libgpod that `DBVersion=3` (HASH58)
and `SQLiteDB=true`. Our patched libgpod handles the Nano 5G's quirk: it
reports HASH58 via DBVersion but actually needs both hash58 AND hash72
signatures on the iTunesCDB, plus HASH72 on the Locations.itdb.cbk file.

**Do NOT include `com.apple.mobile.iTunes.SQLMusicLibraryPostProcessCommands`**
in SysInfoExtended. Those commands would modify the SQLite databases after
generation, invalidating the cbk checksum.

```bash
just init-sysinfo
```

### First-time setup after iPod reset

1. Reset the iPod via iTunes (or Settings → Reset)
2. Sync at least one song via iTunes to create a valid initial database
3. Connect to Linux:

```bash
just setup              # mount + write SysInfo/SysInfoExtended
just backup             # save the known-good iTunes state
just open               # launch gtkpod with patched libgpod
# In gtkpod: load iPod, add songs, File → Save All Changes
just eject              # clean unmount before disconnecting
```

### Adding more songs (subsequent sessions)

```bash
just mount              # or just remount-rw
just open               # gtkpod reads existing database
# Add songs, File → Save All Changes
just eject
```

### Restoring known-good state

If the iPod shows 0 songs after a failed save, restore the fresh iTunes state:

```bash
just mount
just restore-fresh      # restores the iTunes-generated databases from backup
just init-sysinfo       # re-write SysInfo/SysInfoExtended
just eject
```

### Justfile commands

| Command              | Description                                         |
|----------------------|-----------------------------------------------------|
| `just open`          | Launch gtkpod with patched libgpod                  |
| `just mount`         | Mount iPod HFS+ read-write (unmounts existing)      |
| `just remount-rw`    | Remount read-write if mount gave read-only          |
| `just init-sysinfo`  | Write SysInfo + SysInfoExtended                     |
| `just setup`         | remount-rw + init-sysinfo                           |
| `just backup`        | Backup iPod databases to /tmp/claude-1000/ipod-backup/ |
| `just restore-fresh` | Restore fresh iTunes databases from backup          |
| `just eject`         | Sync and unmount iPod                               |

### Technical notes

**Database architecture**: The Nano 5G uses three database formats simultaneously:
- `iTunesCDB`: Compressed iTunesDB (zlib). Contains the full track/playlist
  database with HASH58 + HASH72 signatures in the mhbd header. `iTunesDB` is
  intentionally left as 0 bytes.
- `iTunes Library.itlp/`: SQLite databases (Library.itdb, Locations.itdb,
  Dynamic.itdb, Extras.itdb, Genius.itdb). The iPod reads song metadata from
  these — if they're missing or invalid, songs don't appear.
- `Locations.itdb.cbk`: HASH72 signature over SHA1 checksums of 1024-byte
  blocks of Locations.itdb. The iPod verifies this before accepting the
  database.
- `iTunesSD`: Simplified database (bdhs format). Written by libgpod for
  shuffle support.

**Hashing**: The Nano 5G's `SysInfoExtended` reports `DBVersion=3` which maps
to HASH58, but the device actually requires HASH72 on the cbk file and both
HASH58 + HASH72 on the iTunesCDB. The HASH72 signature uses AES-CBC encryption
with a hardcoded key + a per-device IV stored in `HashInfo`. The IV is extracted
from an existing iTunes-signed database on first use, or generated randomly if
no valid hash72 signature exists.
