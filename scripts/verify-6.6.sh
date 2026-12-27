#!/bin/bash
# Shared verification & artifact collection gate used identically by WSL ~/7dr7299/fw and GitHub Actions.
# Usage: scripts/verify-6.6.sh <collect_dir>
# Must be executed with CWD = OpenWrt build root and GITHUB_WORKSPACE pointing to openwrt-7dr7299 repo.
set -euo pipefail

COLLECT_DIR="${1:?Usage: scripts/verify-6.6.sh <collect_dir>}"
WORKSPACE="${GITHUB_WORKSPACE:?GITHUB_WORKSPACE must point to openwrt-7dr7299 repo}"
fail() { echo "ERROR: $*" >&2; exit 1; }

# 1. Verify external lock integrity (no drift in base OpenWrt or 4 feeds; no istore feed).
"$WORKSPACE/scripts/lock-feeds.sh" --verify-only

# 2. Verify .config matches target RF, required packages, and explicit exclusions.
[ -s .config ] || fail "missing .config"
for key in \
  TARGET_mediatek_filogic_a73_DEVICE_tplink_tl-7dr7299-v1 \
  LINUX_6_6 USE_MUSL \
  MTK_WIFI7_FIRST_IF_IPAILNA MTK_WIFI7_SECOND_IF_EPAELNA \
  PACKAGE_kmod-dummy PACKAGE_kmod-mt_wifi7 PACKAGE_kmod-mediatek_hnat \
  PACKAGE_nikki PACKAGE_mihomo-meta PACKAGE_luci-app-nikki \
  PACKAGE_luci-theme-vantage PACKAGE_luci-app-vantage \
  PACKAGE_luci-i18n-vantage-zh-cn PACKAGE_luci-i18n-vantage-theme-zh-cn \
  PACKAGE_luci-app-turboacc-mtk PACKAGE_kmod-nf-ipvs PACKAGE_ttyd \
  PACKAGE_luci-app-upnp PACKAGE_miniupnpd-nftables \
  PACKAGE_luci-app-filemanager PACKAGE_dnsmasq-full \
  PACKAGE_avahi-nodbus-daemon; do
  grep -Fxq "CONFIG_$key=y" .config || fail "missing CONFIG_$key=y in .config"
done
grep -Fxq '# CONFIG_MTK_WIFI7_FIRST_IF_EPAELNA is not set' .config || fail "unexpected radio1 RF config"

if grep -xE 'CONFIG_(FEED_istore|PACKAGE_(luci-app-store|luci-lib-taskd|luci-lib-xterm|taskd|luci-app-openclash|tailscale|luci-app-samba4|samba4-server|wsdd2|luci-app-eqos-mtk|avahi-dbus-daemon|libavahi-dbus-support|dbus|libdbus|coremark|luci-theme-argon|ebtables-legacy|ebtables-legacy-utils|kmod-ebtables))=[ym]' .config; then
  fail "excluded package unexpectedly enabled in .config"
fi

# 3. Locate unique firmware image, manifest, kernel tree, and final candidate rootfs.
shopt -s nullglob
images=(bin/targets/mediatek/filogic_a73/*tplink_tl-7dr7299-v1-squashfs-sysupgrade.itb)
kernels=(build_dir/target-*/linux-mediatek_filogic_a73/linux-6.6.94)
rootdirs=(build_dir/target-*/root-mediatek)
(( ${#images[@]} == 1 )) || fail "expected 1 sysupgrade.itb, found ${#images[@]}"
(( ${#kernels[@]} == 1 )) || fail "expected 1 linux-6.6.94 tree, found ${#kernels[@]}"
(( ${#rootdirs[@]} == 1 )) || fail "expected 1 root-mediatek tree, found ${#rootdirs[@]}"

image="${images[0]}"
ksrc="${kernels[0]}"
rootfs="${rootdirs[0]}"
manifest="${image%-squashfs-sysupgrade.itb}.manifest"
[ -s "$manifest" ] || fail "missing manifest: $manifest"

# 4. Verify sealed 6.6.94 HNAT & ETH kernel source patches.
m="$ksrc/drivers/net/ethernet/mediatek"
h="$m/mtk_hnat"
grep -Eq '^[[:space:]]+sent_ppd = 0;$' "$m/mtk_eth_soc.c" || fail "missing sent_ppd reset"
grep -Fq 'j * MTK_FQ_DMA_LENGTH + i < cnt - 1' "$m/mtk_eth_soc.c" || fail "missing fq_ring tail fix"
grep -Fq 'WRITE_ONCE(desc->txd3, txd3);' "$m/mtk_eth_soc.c" || fail "missing txd3 write barrier"
grep -Fq 'mtk_hnat_alloc_common_tables' "$h/hnat.c" || fail "missing multi-PPE unified alloc"
grep -Fq 'hnat_flow_entry_match' "$h/hnat_nf_hook.c" || fail "missing foe_flow match"
grep -Fq 'hnat_entry_dmac_equal' "$h/hnat_nf_hook.c" || fail "missing tx dmac guard"
grep -Fq 'hnat_ipv4_hnapt_stage_ok' "$h/hnat_nf_hook.c" || fail "missing ct stage guard"
grep -Fq 'hnat_is_bridging' "$h/hnat_nf_hook.c" || fail "missing bridge ttl fix"
grep -Fq 'skb_cow_head(skb, 0)' "$h/hnat_nf_hook.c" || fail "missing skb_cow_head"
grep -Fq 'hnat_flow_stats_fops' "$h/hnat_debugfs.c" || fail "missing flow_stats"
grep -Fq '__hnat_cache_clr' "$h/hnat.c" || fail "missing __hnat_cache_clr"
grep -Fq '__entry_delete' "$h/hnat.c" || fail "missing __entry_delete"
grep -Fq 'del_timer_sync(&hnat_priv->hnat_sma_build_entry_timer);' "$h/hnat.c" || fail "missing sma del_timer_sync"

if grep -qF 'mod_timer(&hnat_priv->hnat_sma_build_entry_timer' "$h/hnat.c"; then fail "SMA timer still re-arms"; fi
if grep -qF 'hnat_get_wdma_tx_port = NULL' "$h/hnat.c"; then fail "hnat_disable_hook still clears WDMA"; fi
if grep -qF 'strncmp(h_dest' "$h/hnat_nf_hook.c"; then fail "foe_clear_entry still uses strncmp"; fi
if grep -rnE --include='*.c' --include='*.h' 'UDF_HNAT_PRE_FILLED|is_hnat_pre_filled' "$h"; then
  fail "legacy UDF_HNAT_PRE_FILLED still in mtk_hnat source"
fi

# 5. Verify exact package versions & exclusions in final .manifest.
grep -Fxq 'nikki - 2026.12.12-r1' "$manifest" || fail "manifest missing nikki - 2026.12.12-r1"
grep -Fxq 'luci-app-nikki - 1.27.0-r1' "$manifest" || fail "manifest missing luci-app-nikki - 1.27.0-r1"
grep -Eq '^mihomo-meta - 1\.19\.35(-r[0-9]+)?$' "$manifest" || fail "manifest missing mihomo-meta 1.19.35"
grep -Fxq 'dnsmasq-full - 2.93-r28' "$manifest" || fail "manifest missing dnsmasq-full - 2.93-r28"
for vpkg in luci-app-vantage luci-theme-vantage luci-i18n-vantage-zh-cn luci-i18n-vantage-theme-zh-cn; do
  grep -Fxq "$vpkg - 1.4.1-r1" "$manifest" || fail "manifest version mismatch for $vpkg (expected 1.4.1-r1)"
done
grep -Eq '^avahi-nodbus-daemon - ' "$manifest" || fail "manifest missing avahi-nodbus-daemon"
grep -Eq '^kmod-nf-ipvs - ' "$manifest" || fail "manifest missing kmod-nf-ipvs (TurboACC dep)"
grep -Eq '^ttyd - ' "$manifest" || fail "manifest missing ttyd (TurboACC dep)"

if grep -E '^(luci-app-store|luci-lib-taskd|luci-lib-xterm|taskd|avahi-dbus-daemon|libavahi-dbus-support|dbus|libdbus|coremark|luci-theme-argon|ebtables-legacy|ebtables-legacy-utils|kmod-ebtables) - ' "$manifest"; then
  fail "excluded package present in final .manifest"
fi

# 6. Verify final candidate root-mediatek contents.
grep -Fq 'TL_7DR7299_whnat' "$rootfs/sbin/smp.sh" || fail "rootfs smp.sh missing TL_7DR7299_whnat"
[ -f "$rootfs/etc/sysctl.d/99-zero-latency.conf" ] || fail "rootfs missing 99-zero-latency.conf"
[ -f "$rootfs/etc/sysctl.d/99-tcp-mtu-probing.conf" ] || fail "rootfs missing 99-tcp-mtu-probing.conf"
[ -L "$rootfs/sbin/ifdown" ] && [ "$(readlink "$rootfs/sbin/ifdown")" = "ifup" ] || fail "rootfs sbin/ifdown is not symlink -> ifup"
grep -Fq '!= "eth2"' "$rootfs/etc/hotplug.d/iface/30-ext-devices-rps-setting" || fail "rootfs iface hotplug missing eth2 skip"
grep -Fq '!= "eth2"' "$rootfs/etc/hotplug.d/usb/30-ext-devices-rps-setting" || fail "rootfs usb hotplug missing eth2 skip"
grep -Fq 'NIKKI_RUN_PROFILE_PATH' "$rootfs/etc/nikki/ucode/include.uc" || fail "rootfs include.uc missing staging hook"
grep -Fq 'NIKKI_PROVIDER_DIR' "$rootfs/etc/nikki/ucode/mixin.uc" || fail "rootfs mixin.uc missing hardened hosts hook"
grep -Fq 'set -o pipefail' "$rootfs/etc/nikki/ucode/mixin.uc" || fail "rootfs mixin.uc missing pipefail"
grep -Fq 'reject-proxied-quic' "$rootfs/etc/nikki/ucode/hijack.ut" || fail "rootfs hijack.ut missing 0x40 quic mark"
grep -Fq 'NIKKI_NFT_TABLE' "$rootfs/etc/nikki/ucode/hijack.ut" || fail "rootfs hijack.ut missing table override"
grep -Fxq '/etc/nikki/run/cache.db' "$rootfs/lib/upgrade/keep.d/nikki" || fail "rootfs keep.d/nikki missing cache.db"

# 7. Verify all 4 sealed .ko modules (vermagic 6.6.94 + mtkhnat symbols).
mkdir -p "$COLLECT_DIR"
cp -f "$image" "$COLLECT_DIR/"
cp -f .config "$COLLECT_DIR/build.config"
cp -f "$manifest" "$COLLECT_DIR/"
cp -f "$WORKSPACE/locks/6.6.lock" "$COLLECT_DIR/6.6.lock"

for mod in mt_wifi mtk_hwifi mtkhnat dummy; do
  mapfile -t mods < <(find "${ksrc%/*}" -type f -path '*/ipkg-*' -name "$mod.ko")
  (( ${#mods[@]} == 1 )) || fail "expected 1 $mod.ko, found ${#mods[@]}"
  magic="$(strings "${mods[0]}" | grep '^vermagic=' | head -n 1)"
  [[ "$magic" == 'vermagic=6.6.94 '* ]] || fail "$mod.ko unexpected $magic"
  echo "$mod.ko: $magic"
  if [ "$mod" = "mtkhnat" ]; then
    text="$(strings "${mods[0]}")"
    [[ "$text" != *do_hnat_cpu_to_ge* ]] || fail "mtkhnat.ko still contains do_hnat_cpu_to_ge"
    [[ "$text" == *flow_stats* ]] || fail "mtkhnat.ko missing flow_stats"
    symbols="$(nm "${mods[0]}")"
    grep -Eq ' [Tt] hnat_flow_entry_delete$' <<< "$symbols" || fail "mtkhnat.ko missing hnat_flow_entry_delete"
    grep -Eq ' [Tt] hnat_flow_entry_delete_by_mac$' <<< "$symbols" || fail "mtkhnat.ko missing hnat_flow_entry_delete_by_mac"
    grep -Eq ' [Tt] hnat_cache_clr$' <<< "$symbols" || fail "mtkhnat.ko missing hnat_cache_clr"
    grep -Eq ' [Tt] __entry_delete$' <<< "$symbols" || fail "mtkhnat.ko missing __entry_delete"
    grep -Eq ' U synchronize_net$' <<< "$symbols" || fail "mtkhnat.ko missing synchronize_net"
  fi
  cp -f "${mods[0]}" "$COLLECT_DIR/$mod.ko"
done

# Record build-config own SHA separately from external lock.
git -C "$WORKSPACE" rev-parse HEAD > "$COLLECT_DIR/build-config.rev" 2>/dev/null || true

(
  cd "$COLLECT_DIR"
  sha256sum -- *.itb *.ko build.config *.manifest 6.6.lock > SHA256SUMS
  sha256sum -c SHA256SUMS
)
echo "Verification passed. Collected bundle in $COLLECT_DIR"
