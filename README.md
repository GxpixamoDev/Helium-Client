# Helium Client backup · December 8, 2026

The active Rust client and its launcher are in `horizon-main/`. See [roadmap.md](roadmap.md) for the OS migration handoff. This branch includes browsable source from the active tree, the reference tree and the earlier Zig prototype. Some machine-specific files and key fixtures appear only in the encrypted snapshot.

## Download the packaged build

The private release also includes [the packaged Linux launcher and client](https://github.com/GxpixamoDev/helium-client-backup-2026-12-08/releases/download/os-migration-2026-12-08/helium-linux-x86_64.tar.gz) and [the friends and wardrobe service](https://github.com/GxpixamoDev/helium-client-backup-2026-12-08/releases/download/os-migration-2026-12-08/helium-network.tar.gz). These two packages can be downloaded individually with your GitHub login. The roadmap records their build dates and checksums.

## Restore the full snapshot on Linux

Open the [migration release](https://github.com/GxpixamoDev/helium-client-backup-2026-12-08/releases/tag/os-migration-2026-12-08). Use the recovery key saved separately as `Helium-Client-Backup-Recovery-2026-12-08.txt` beside the original project directory. Keep a copy of that file in your password manager or on a separate drive before reinstalling.

With GitHub CLI signed into the repository owner's account or another account granted private access, download the assets into an empty directory. Install GNU tar, GnuPG, zstd and GNU coreutils for extraction. Use a Linux filesystem with enough room for the project, home data and sparse VM disk.

```bash
set -euo pipefail
repo=GxpixamoDev/helium-client-backup-2026-12-08
gh release download os-migration-2026-12-08 --repo "$repo" --dir helium-backup
cd helium-backup
sha256sum --check SHA256SUMS
read -r -p 'Path to recovery key file: ' recovery_key
mkdir -p restored/project restored/home
for group in project player build; do
  destination=restored/home
  if [ "$group" = project ]; then destination=restored/project; fi
  cat "$group".tar.zst.gpg.part-* |
    gpg --batch --pinentry-mode loopback --passphrase-file "$recovery_key" --decrypt |
    zstd -d -c |
    tar --extract --preserve-permissions --no-same-owner --acls --xattrs -f - -C "$destination"
done
```

The project group contains the complete `Helium-Client/` folder, including hidden files, references, prepared game resources, release archives and build outputs. The player group restores the game data under `restored/home/.local/share/horizon-rust/game/` including `saves/Test!/`, the Horizon logs, the earlier Helium client data and the original project brief. The build group restores the local project-specific toolchains, Cargo and Zig caches, build VM disk and the shared phase-two build environment under `restored/home/`. Move the restored files into place after reviewing them. Some build scripts and symlinks refer to the original username or mount point. Sign in to the launcher again on the new OS.
