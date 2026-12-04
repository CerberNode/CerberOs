#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_DIR="$REPO_ROOT/work_profile"
WORK_DIR="$REPO_ROOT/work"
OUT_DIR="$REPO_ROOT/out"

if ! command -v mkarchiso >/dev/null 2>&1; then
    echo "[build] Ошибка: не найден 'mkarchiso'. Установи пакет 'archiso' (sudo pacman -S archiso)."
    exit 1
fi

echo "[build] Подготовка профиля сборки..."
sudo rm -rf "$PROFILE_DIR" "$WORK_DIR"
mkdir -p "$OUT_DIR"

# Берём стандартный консольный профиль baseline из archiso за основу
cp -r /usr/share/archiso/configs/baseline "$PROFILE_DIR"

# Подставляем наш список базовых пакетов
cat "$REPO_ROOT/packages.txt" > "$PROFILE_DIR/packages.x86_64"

# Накладываем файлы CerberLinux поверх будущей корневой ФС
mkdir -p "$PROFILE_DIR/airootfs/etc" "$PROFILE_DIR/airootfs/usr/local/bin"
cp "$REPO_ROOT/system/os-release" "$PROFILE_DIR/airootfs/etc/os-release"
cp "$REPO_ROOT/system/motd"       "$PROFILE_DIR/airootfs/etc/motd"
cp "$REPO_ROOT/system/cerber"     "$PROFILE_DIR/airootfs/usr/local/bin/cerber"
chmod 755 "$PROFILE_DIR/airootfs/usr/local/bin/cerber"

# Меняем имя выходного ISO
sed -i 's/^iso_name=.*/iso_name="cerberlinux"/' "$PROFILE_DIR/profiledef.sh"
sed -i 's/^iso_label=.*/iso_label="CERBERLINUX"/' "$PROFILE_DIR/profiledef.sh"

echo "[build] Запуск mkarchiso..."
sudo mkarchiso -v -w "$WORK_DIR" -o "$OUT_DIR" "$PROFILE_DIR"

echo "[build] Готово! Образ находится в: $OUT_DIR"
