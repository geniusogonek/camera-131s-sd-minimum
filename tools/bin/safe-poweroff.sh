#!/bin/sh
echo "Syncing and unmounting /mnt/mmc01..."
sync
umount /mnt/mmc01 2>/dev/null || echo "warning: /mnt/mmc01 busy; synced anyway"
sync
poweroff
