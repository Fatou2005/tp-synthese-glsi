#!/usr/bin/env bash
set -euo pipefail

for grp in direction projets; do
  getent group "$grp" >/dev/null || groupadd "$grp"
done

for usr_grp in "dir1:direction" "dev1:projets"; do
  usr="${usr_grp%%:*}"
  grp="${usr_grp##*:}"
  if ! id "$usr" >/dev/null 2>&1; then
    useradd -m -G "$grp" "$usr"
  else
    usermod -aG "$grp" "$usr"
  fi
done

mkdir -p /srv/samba/direction /srv/samba/projets
chown -R root:direction /srv/samba/direction
chmod -R 2770 /srv/samba/direction
chown -R root:projets /srv/samba/projets
chmod -R 2770 /srv/samba/projets

testparm -s >/dev/null
systemctl reload smbd || systemctl restart smbd
echo "Provisionnement Samba idempotent OK"
