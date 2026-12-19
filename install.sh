#!/bin/sh
# Install:  curl -fsSL https://raw.githubusercontent.com/VglntzrX-MKII/motd/main/install.sh | sudo sh
# Remove:   curl -fsSL https://raw.githubusercontent.com/VglntzrX-MKII/motd/main/install.sh | sudo sh -s -- --uninstall
set -eu

ref=${MOTD_REF:-main}
base=https://raw.githubusercontent.com/VglntzrX-MKII/motd/$ref
banner=/etc/profile.d/motd.sh
apthook=/etc/apt/apt.conf.d/99motd-refresh
dnfhook=/etc/systemd/system/dnf-makecache.service.d/motd.conf

die() { echo "motd install: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "run it as root (with sudo)"

if [ "${1-}" = --uninstall ]; then
    rm -f "$banner" "$apthook" "$dnfhook"
    rmdir "${dnfhook%/*}" 2>/dev/null || true
    command -v systemctl >/dev/null 2>&1 && systemctl daemon-reload 2>/dev/null || true
    rm -rf /var/cache/motd
    echo "motd removed"
    exit 0
fi
[ $# -eq 0 ] || die "unknown option: $1 (only --uninstall)"

if command -v curl >/dev/null 2>&1; then fetch() { curl -fsSL "$base/$1" -o "$2"; }
elif command -v wget >/dev/null 2>&1; then fetch() { wget -qO "$2" "$base/$1"; }
else die "needs curl or wget"; fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fetch motd.sh "$tmp/motd.sh" || die "download failed: $base/motd.sh"
grep -q '^_motd() ($' "$tmp/motd.sh" && sh -n "$tmp/motd.sh" || die "downloaded motd.sh is not the banner script"
install -m 0644 "$tmp/motd.sh" "$banner"
echo "installed $banner"

if command -v apt-get >/dev/null 2>&1; then
    fetch contrib/apt-motd-refresh.conf "$tmp/hook" || die "download failed: apt hook"
    install -m 0644 "$tmp/hook" "$apthook"
    echo "installed $apthook"
elif command -v dnf >/dev/null 2>&1; then
    fetch contrib/dnf-makecache-motd.conf "$tmp/hook" || die "download failed: dnf hook"
    install -D -m 0644 "$tmp/hook" "$dnfhook"
    systemctl daemon-reload 2>/dev/null || true
    echo "installed $dnfhook"
else
    echo "no apt or dnf here: banner installed without the update check"
fi

MOTD_REFRESH=1 sh -c ". $banner" >/dev/null 2>&1 || true
echo "done: log in again to see it"
