#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_DIR="$REPO_ROOT/src"
ROOTFS="$REPO_ROOT/work/rootfs"
ISO_DIR="$REPO_ROOT/work/iso"
OUT_DIR="$REPO_ROOT/out"

BUSYBOX_VER="1.36.1"

mkdir -p "$SRC_DIR" "$ROOTFS" "$ISO_DIR/boot/grub" "$OUT_DIR"
rm -rf "$ROOTFS"/*

echo "=== [1/4] Берём готовое ядро хоста ==="
HOST_KERNEL=""
for k in /boot/vmlinuz /boot/vmlinuz-*-generic /boot/vmlinuz-*; do
    if [ -e "$k" ]; then
        HOST_KERNEL="$k"
        break
    fi
done

if [ -z "$HOST_KERNEL" ]; then
    echo "Ошибка: в /boot не найдено файлов vmlinuz*."
    exit 1
fi

if [ -r "$HOST_KERNEL" ]; then
    cp -L "$HOST_KERNEL" "$ISO_DIR/boot/vmlinuz"
else
    echo "Нет прав на прямое чтение $HOST_KERNEL — копируем через sudo..."
    sudo cp -L "$HOST_KERNEL" "$ISO_DIR/boot/vmlinuz"
    sudo chown "$(id -u):$(id -g)" "$ISO_DIR/boot/vmlinuz"
fi
echo "Ядро скопировано: $HOST_KERNEL -> $ISO_DIR/boot/vmlinuz"

echo "=== [2/4] Сборка BusyBox $BUSYBOX_VER (без компиляции ядра) ==="
cd "$SRC_DIR"
if [ ! -f "busybox-${BUSYBOX_VER}.tar.bz2" ]; then
    wget -q --show-progress "https://busybox.net/downloads/busybox-${BUSYBOX_VER}.tar.bz2"
fi
if [ ! -d "busybox-${BUSYBOX_VER}" ]; then
    tar -xf "busybox-${BUSYBOX_VER}.tar.bz2"
    cd "busybox-${BUSYBOX_VER}"
    make defconfig
    sed -i 's/# CONFIG_STATIC is not set/CONFIG_STATIC=y/' .config
    sed -i 's/CONFIG_TC=y/# CONFIG_TC is not set/' .config
    make -j"$(nproc)"
else
    cd "busybox-${BUSYBOX_VER}"
fi
make CONFIG_PREFIX="$ROOTFS" install

echo "=== [3/4] Сборка rootfs и initramfs ==="
mkdir -p "$ROOTFS"/{proc,sys,dev,etc,tmp,usr/local/bin}
cp "$REPO_ROOT/system/os-release" "$ROOTFS/etc/os-release"
cp "$REPO_ROOT/system/motd"       "$ROOTFS/etc/motd"
cp "$REPO_ROOT/system/cerber"     "$ROOTFS/usr/local/bin/cerber"
mkdir -p "$REPO_ROOT/build/bin"
gcc -O2 -Wall -Wextra -static "$REPO_ROOT/system/cerber_tools.c" -o "$REPO_ROOT/build/bin/cerber-tools"
cp "$REPO_ROOT/build/bin/cerber-tools" "$ROOTFS/usr/local/bin/cerber-tools"
chmod 755 "$ROOTFS/usr/local/bin/cerber-tools"
chmod 755 "$ROOTFS/usr/local/bin/cerber"

cat << 'INIT' > "$ROOTFS/init"
#!/bin/sh
mount -t proc none /proc
mount -t sysfs none /sys
mount -t devtmpfs none /dev

clear
cat /etc/motd
exec setsid cttyhack /bin/sh
INIT
chmod +x "$ROOTFS/init"

cd "$ROOTFS"
find . -print0 | cpio --null -ov --format=newc 2>/dev/null | gzip -1 > "$ISO_DIR/boot/initrd.img"

echo "=== [4/4] Создание ISO через GRUB ==="
cat << 'GRUB' > "$ISO_DIR/boot/grub/grub.cfg"
set timeout=1
set default=0

menuentry "CerberLinux (Fast BusyBox + Host Kernel)" {
    linux /boot/vmlinuz console=tty0 console=ttyS0 quiet
    initrd /boot/initrd.img
}
GRUB

grub-mkrescue -o "$OUT_DIR/cerberlinux.iso" "$ISO_DIR"
echo "=== ГОТОВО: $OUT_DIR/cerberlinux.iso ==="
