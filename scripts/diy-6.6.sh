#!/bin/bash
set -euo pipefail

WORKSPACE="${GITHUB_WORKSPACE:?GITHUB_WORKSPACE must point to openwrt-7dr7299 repo}"
LOCK_FILE="$WORKSPACE/locks/6.6.lock"
[ -f "$LOCK_FILE" ] || { echo "ERROR: missing lock file $LOCK_FILE" >&2; exit 1; }
# shellcheck source=/dev/null
source "$LOCK_FILE"

fetch_pinned_repo() {
  local name="$1" url="$2" ref="$3" expected_sha="$4" dest="$5"
  rm -rf "$dest"
  if [ -n "${VENDOR_CACHE_DIR:-}" ] && [ -d "$VENDOR_CACHE_DIR/$name/.git" ]; then
    local cached_sha
    cached_sha="$(git -C "$VENDOR_CACHE_DIR/$name" rev-parse HEAD || true)"
    if [ "$cached_sha" != "$expected_sha" ]; then
      git -C "$VENDOR_CACHE_DIR/$name" fetch --depth=1 origin "$expected_sha" || \
        git -C "$VENDOR_CACHE_DIR/$name" fetch origin "$ref"
      git -C "$VENDOR_CACHE_DIR/$name" checkout --detach "$expected_sha"
    fi
    cp -a "$VENDOR_CACHE_DIR/$name" "$dest"
  else
    git clone --depth=1 --branch "$ref" "$url" "$dest" || git clone --no-checkout "$url" "$dest"
    if [ "$(git -C "$dest" rev-parse HEAD 2>/dev/null || true)" != "$expected_sha" ]; then
      git -C "$dest" fetch --depth=1 origin "$expected_sha"
      git -C "$dest" checkout --detach "$expected_sha"
    fi
  fi
  local actual_sha
  actual_sha="$(git -C "$dest" rev-parse HEAD)"
  if [ "$actual_sha" != "$expected_sha" ]; then
    echo "ERROR: $name HEAD=$actual_sha != locked $expected_sha" >&2
    exit 1
  fi
  echo "Pinned $name -> $actual_sha ($ref)"
}

# 1. Nikki v1.27.0 (nikki 2026.12.12-r1 + luci-app-nikki 1.27.0 + mihomo-meta 1.19.35).
# Skip mihomo-alpha so PROVIDES:=mihomo remains unambiguous.
rm -rf package/mihomo-meta package/mihomo-alpha package/nikki package/luci-app-nikki
fetch_pinned_repo OpenWrt-nikki "$OPENWRT_NIKKI_URL" "$OPENWRT_NIKKI_TAG" "$OPENWRT_NIKKI_COMMIT" /tmp/OpenWrt-nikki
cp -a /tmp/OpenWrt-nikki/mihomo-meta package/mihomo-meta
cp -a /tmp/OpenWrt-nikki/nikki package/nikki
cp -a /tmp/OpenWrt-nikki/luci-app-nikki package/luci-app-nikki
for p in "$WORKSPACE/patches/6.6/nikki/"*.patch; do
  [ -f "$p" ] || continue
  patch -p1 -d package/nikki < "$p"
done

# 2. Vantage v1.4.1 LuCI theme & live dashboard (24.10 compatible).
rm -rf package/luci-theme-vantage package/luci-app-vantage
fetch_pinned_repo luci-theme-vantage "$LUCI_THEME_VANTAGE_URL" "$LUCI_THEME_VANTAGE_TAG" "$LUCI_THEME_VANTAGE_COMMIT" /tmp/luci-theme-vantage
cp -a /tmp/luci-theme-vantage/luci-theme-vantage package/luci-theme-vantage
cp -a /tmp/luci-theme-vantage/luci-app-vantage package/luci-app-vantage

# 3. LuCI lightweight file manager pinned to openwrt-24.10 commit.
rm -rf package/luci-app-filemanager
fetch_pinned_repo luci-upstream "$OPENWRT_LUCI_URL" "$OPENWRT_LUCI_BRANCH" "$OPENWRT_LUCI_FILEMANAGER_COMMIT" /tmp/luci-upstream
cp -a /tmp/luci-upstream/applications/luci-app-filemanager package/luci-app-filemanager

# 4. dnsmasq 2.93-r28 (24.10 adapted: keeps ImmortalWrt 24.10 files/, replaces old 2.91 Q2 patches
#    with upstream 001-036 security patches + rebased 100/200 from pinned openwrt/openwrt commit).
rm -f package/network/services/dnsmasq/patches/*.patch
cp -f "$WORKSPACE/patches/6.6/dnsmasq/"[0-9]*.patch package/network/services/dnsmasq/patches/
patch -p1 -d package/network/services/dnsmasq < "$WORKSPACE/patches/6.6/dnsmasq/dnsmasq-2.93-r28-makefile.patch"

# 5. Backport padavanonly 07c39b7f (rpcd iwinfo mtk backend + eht_dcm) & df7f2834 (ifdown -> ifup symlink).
mkdir -p package/system/rpcd/patches
cp -f "$WORKSPACE/patches/6.6/rpcd/"*.patch package/system/rpcd/patches/
ln -sf ifup package/network/config/netifd/files/sbin/ifdown

# 6. Device-specific UI polish used by known-good TL-7DR7299 builds.
if ! grep -q '"mediatek/filogic_a73")' package/emortal/autocore/files/generic/cpuinfo; then
  sed -i '/"mediatek"\/\*|"mvebu"\/\*)/i "mediatek/filogic_a73")\n\tcpu_freq="1.8GHz" ;;' \
    package/emortal/autocore/files/generic/cpuinfo
fi

# 7. Apply minimal WPA3/PMF WTBL group-key, dual-band teardown, and BMC WED/HNAT bypass patches.
mkdir -p package/mtk/drivers/mt_wifi7/patches package/mtk/drivers/mt_hwifi/patches
cp -f "$WORKSPACE/patches/6.6/mt_wifi7/"*.patch package/mtk/drivers/mt_wifi7/patches/
cp -f "$WORKSPACE/patches/6.6/mt_hwifi/"*.patch package/mtk/drivers/mt_hwifi/patches/
ls -la package/mtk/drivers/mt_wifi7/patches/ package/mtk/drivers/mt_hwifi/patches/

# 8. Disable non-stock cpu->wifi PPE pingpong in mtkhnat to avoid sent_ppd WAN black-hole bug.
for p in "$WORKSPACE/patches/6.6/mtk_hnat/"*.patch; do
  [ -f "$p" ] || continue
  patch -p1 -d target/linux/mediatek/files-6.6 < "$p"
done

# 9. Apply post-series kernel patches (999991-999997) for sent_ppd, unified multi-PPE allocation,
#    MediaTek foe_flow WHNAT TX binding, ownership guards, safe delete/cache_clr, and QDMA tail/order.
mkdir -p target/linux/mediatek/patches-6.6
cp -f "$WORKSPACE/patches/6.6/kernel/"*.patch target/linux/mediatek/patches-6.6/
ls -la target/linux/mediatek/patches-6.6/99999*.patch

# 10. Fix mtk-smp board detection & 4-core RPS mapping for TL-7DR7299 v1, and skip eth2 in ext hotplug.
for p in "$WORKSPACE/patches/6.6/mtk_smp/"*.patch; do
  [ -f "$p" ] || continue
  patch -p1 -d package/mtk/applications/mtk-smp < "$p"
done
for p in "$WORKSPACE/patches/6.6/hotplug/"*.patch; do
  [ -f "$p" ] || continue
  patch -p1 -d target/linux/mediatek/filogic_a73/base-files < "$p"
done

# 11. Bake HNAT/PPPoE-friendly sysctl defaults into /rom/etc/sysctl.d/.
if [ -d "$WORKSPACE/files/6.6/etc/sysctl.d" ]; then
  mkdir -p package/base-files/files/etc/sysctl.d
  install -m 644 "$WORKSPACE/files/6.6/etc/sysctl.d/"*.conf package/base-files/files/etc/sysctl.d/
fi
