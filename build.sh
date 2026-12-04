#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_DIR="$REPO_ROOT/src"
ROOTFS="$REPO_ROOT/work/rootfs"
ISO_DIR="$REPO_ROOT/work/iso"
OUT_DIR="$REPO_ROOT/out"

BUSYBOX_VER="1.36.1"
KERNEL_VER="6.6.63"

mkdir -p "$SRC_DIR" "$ROOTFS" "$ISO_DIR/boot/grub" "$OUT_DIR"

echo "=== [1/4] Скачивание и сборка BusyBox $BUSYBOX_VER ==="
cd "$SRC_DIR"
if [ ! -f "busybox-${BUSYBOX_VER}.tar.bz2" ]; then
    wget -q --show-progress "https://busybox.net/downloads/busybox-${BUSYBOX_VER}.tar.bz2"
fi
rm -rf "busybox-${BUSYBOX_VER}"
tar -xf "busybox-${BUSYBOX_VER}.tar.bz2"
cd "busybox-${BUSYBOX_VER}"
make defconfig
# Включаем статическую линковку, чтобы не тащить glibc
sed -i 's/# CONFIG_STATIC is not set/CONFIG_STATIC=y/' .config
# Отключаем tc, который иногда конфликтует с новыми заголовками ядра
sed -i 's/CONFIG_TC=y/# CONFIG_TC is not set/' .config
make -j"$(nproc)"
make CONFIG_PREFIX="$ROOTFS" install

echo "=== [2/4] Сборка корневой файловой системы (initramfs) ==="
mkdir -p "$ROOTFS"/{proc,sys,dev,etc,tmp,usr/local/bin}
cp "$REPO_ROOT/system/os-release" "$ROOTFS/etc/os-release"
cp "$REPO_ROOT/system/motd"       "$ROOTFS/etc/motd"
cp "$REPO_ROOT/system/cerber"     "$ROOTFS/usr/local/bin/cerber"
chmod 755 "$ROOTFS/usr/local/bin/cerber"

# Главный стартовый скрипт ядра (/init)
cat << 'INIT' > "$ROOTFS/init"
#!/bin/sh
mount -t proc none /proc
mount -t sysfs none /sys
mount -t devtmpfs none /dev

clear
cat /etc/motd
exec /bin/sh
INIT
chmod +x "$ROOTFS/init"

# Упаковка rootfs в initrd.img
cd "$ROOTFS"
find . -print0 | cpio --null -ov --format=newc 2>/dev/null | gzip -9 > "$ISO_DIR/boot/initrd.img"

echo "=== [3/4] Скачивание и сборка ядра Linux $KERNEL_VER ==="
cd "$SRC_DIR"
if [ ! -f "linux-${KERNEL_VER}.tar.xz" ]; then
    wget -q --show-progress "https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-${KERNEL_VER}.tar.xz"
fi
if [ ! -d "linux-${KERNEL_VER}" ]; then
    tar -xf "linux-${KERNEL_VER}.tar.xz"
fi
cd "linux-${KERNEL_VER}"
if [ ! -f "arch/x86/boot/bzImage" ]; then
    make x86_64_defconfig
    make -j"$(nproc)" bzImage
fi
cp arch/x86/boot/bzImage "$ISO_DIR/boot/vmlinuz"

echo "=== [4/4] Создание загрузочного ISO через GRUB ==="
cat << 'GRUB' > "$ISO_DIR/boot/grub/grub.cfg"
set timeout=1
set default=0

menuentry "CerberLinux (Minimal LFS)" {
    linux /boot/vmlinuz console=tty0 console=ttyS0 quiet
    initrd /boot/initrd.img
}
GRUB

grub-mkrescue -o "$OUT_DIR/cerberlinux.iso" "$ISO_DIR"
echo "=== ГОТОВО: $OUT_DIR/cerberlinux.iso ==="
