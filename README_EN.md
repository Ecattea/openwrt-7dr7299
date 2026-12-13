<div align="center">

# TP-Link TL-7DR7299 v1 · ImmortalWrt 6.6.94 Sealed

**Lean, hardened daily-driver firmware for TP-Link TL-7DR7299 v1**  
Full proprietary MT7992 Wi-Fi 7 &amp; HNAT/WED offload · On-device verified fixes for WPA3 multicast drops, proxy stalls &amp; cross-STA PPE misbinds

[简体中文](./README.md) · **English**

[![Latest Release](https://img.shields.io/github/v/release/Ecattea/openwrt-7dr7299?style=flat-square&label=Release&color=2563eb)](https://github.com/Ecattea/openwrt-7dr7299/releases/latest)
![Kernel](https://img.shields.io/badge/Kernel-Linux%206.6.94%20Sealed-0f766e?style=flat-square)
![Base](https://img.shields.io/badge/Base-padavanonly%406b7374feb-475569?style=flat-square)
![Patches](https://img.shields.io/badge/Driver%20Patches-11%20Baked--in-7c3aed?style=flat-square)
![Verified](https://img.shields.io/badge/On--Device-0%20Misbinds%20(387%2F388%20CT)-16a34a?style=flat-square)

<br />

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./docs/architecture-dark.svg" />
  <source media="(prefers-color-scheme: light)" srcset="./docs/architecture-light.svg" />
  <img alt="TL-7DR7299 v1 6.6.94 Sealed Offload and Patch Architecture" src="./docs/architecture-light.svg" width="920" />
</picture>

</div>

> [!IMPORTANT]
> **Status (2026-12-13 Sealed & Frozen)**: [`tl-7dr7299-2026.12.13-1254`](https://github.com/Ecattea/openwrt-7dr7299/releases/tag/tl-7dr7299-2026.12.13-1254) (373 packages, Vantage `v1.3.3`, iStore stripped) has passed full on-device verification across single/dual-STA same-origin downloads, active-BIND Wi-Fi reconnects, asymmetric uplink SQM, and 10×50 MB proxy stress tests. The `6.6.94` kernel patchset is now frozen for long-term observation.

## Firmware Overview

| Item | Specification |
| :--- | :--- |
| **Device** | TP-Link TL-7DR7299 v1 (`tplink,tl-7dr7299-v1`) |
| **Platform** | MediaTek MT7988A (Cortex-A73) + MT7992 proprietary Wi-Fi 7 (`20240805` firmware) |
| **RF Front End** | Radio 1: `iPA/iLNA` · Radio 2: `ePA/eLNA` (matching known-good baseline) |
| **Source Base** | `padavanonly/immortalwrt-mt798x-6.6` (`mt798x-mt799x-6.6-mtwifi` @ `6b7374feb`), forked from [huladabang/openwrt-7dr7299](https://github.com/huladabang/openwrt-7dr7299) |
| **Default Access** | `http://192.168.6.1` · User `root` · Empty initial password (set immediately on first login) |
| **Latest Sealed Hashes** | `sysupgrade.itb` SHA-256 `2c29c1c5...0fee01f22091e` · `mtkhnat.ko` SHA-256 `da814d26...773f3711` |

## Key Fixes Over Upstream

All 11 driver and kernel patches are baked directly into `/rom` (no `/overlay` module overrides), targeting four classes of hardware-reproduced defects on TL-7DR7299 v1:

| Problem Domain | Root Cause Reproduced on Device | Baked-in Fix |
| :--- | :--- | :--- |
| **WPA3/PMF Multicast & Broadcast Black Hole** | Pure WPA3 broke ARP / mDNS / LocalSend: `mt_wifi` WTBL GTK install failed (`Key Loc=8191`), dual-band teardown freed shared EC tables, and `mt_hwifi` routed BMC frames into WED | `980` + `980-110` + `070`: independent PTK/GTK/IGTK/BIGTK installs, safe multi-interface active counting, and BMC bypass around WED/HNAT |
| **Proxy Stalls & `sent_ppd` WAN Black Hole** | Non-stock `do_hnat_cpu_to_ge()` and stale `sent_ppd` across RX descriptors in `mtk_poll_rx()` stalled connections | `010` + `999991`: drop `do_hnat_cpu_to_ge()` + backport `padavanonly 60d2c1ed` per-descriptor `sent_ppd = 0` |
| **Downlink PPE1 Cross-STA Misbind** | Legacy two-stage `UDF_HNAT_PRE_FILLED` wrote directly into hardware PPE slots without ownership checks, misbinding PC downloads onto another STA's MAC/port under hash-bucket concurrency | `999992` + `999993` + `999995`: unified multi-PPE allocation, MediaTek `foe_flow` software staging + commit-lock key re-check, TX `dmac` + lightweight `IPV4_HNAPT` CT ownership guards, read-only `flow_stats` (13 counters), safe `hnat_warm_init`, and bridged `bfib1.ttl=0` |
| **Entry Delete, Cache Flush, Lifecycle & QDMA Edge Cases** | `hook_toggle` re-armed SMA timer on disable, lockless `memset(0)` entry deletion, missing `cah_lock`/`PPE_CAH_DBG` flush, cleared WDMA callbacks, `strncmp` on binary MACs, `fq_ring` tail overwrite into `tx_ring[0]`, and missing TX `dma_wmb()` | `999994` + `999996` + `999997`: SMA timer fix, safe `__entry_delete()` / `__hnat_cache_clr()` / `hnat_flow_entry_delete_by_mac()` / `skb_cow_head()`, `mtk_init_fq_dma()` `cnt - 1` tail fix, and `dma_wmb()` + `WRITE_ONCE(desc->txd3, txd3)` ordering |

<details>
<summary><strong>Expand all 11 baked-in patches (0-fuzz verified)</strong></summary>

#### Wi-Fi 7 (`mt_wifi7` / `mt_hwifi`)
- [`patches/6.6/mt_wifi7/980-fix-wtbl-group-key-install.patch`](./patches/6.6/mt_wifi7/980-fix-wtbl-group-key-install.patch): Converts mutually exclusive `if / else if` branches in `cmm_sec.c` into independent PTK/GTK, IGTK, and BIGTK installs (`keyloc0=8191` fix).
- [`patches/6.6/mt_wifi7/980-110-mt_wifi7-fix-multi-inf-active-cnt-and-teardown-guards.patch`](./patches/6.6/mt_wifi7/980-110-mt_wifi7-fix-multi-inf-active-cnt-and-teardown-guards.patch): Counts active adapters across `physical_device_list` to prevent single-band reloads from freeing shared WPA3/OWE EC tables.
- [`patches/6.6/mt_hwifi/070-mt_hwifi-skip-wed-hnat-hook-on-bmc-tx.patch`](./patches/6.6/mt_hwifi/070-mt_hwifi-skip-wed-hnat-hook-on-bmc-tx.patch): Excludes `TK_MGMT_BMC` broadcast/multicast frames from WED/HNAT offload hooks.

#### MediaTek HNAT & Ethernet (`mtk_hnat` / `mtk_eth_soc`)
- [`patches/6.6/mtk_hnat/010-mtkhnat-disable-cpu-to-ge.patch`](./patches/6.6/mtk_hnat/010-mtkhnat-disable-cpu-to-ge.patch): Disables non-stock `do_hnat_cpu_to_ge()` ping-pong path.
- [`patches/6.6/kernel/999991-7dr7299-mtk_eth_soc-reset-sent-ppd-per-rx-desc.patch`](./patches/6.6/kernel/999991-7dr7299-mtk_eth_soc-reset-sent-ppd-per-rx-desc.patch): Resets `sent_ppd = 0` per RX descriptor (`padavanonly 60d2c1ed`).
- [`patches/6.6/kernel/999992-7dr7299-mtk_hnat-unify-multi-ppe-table-alloc.patch`](./patches/6.6/kernel/999992-7dr7299-mtk_hnat-unify-multi-ppe-table-alloc.patch): Unifies multi-PPE table allocation, fallback sizing, and failure cleanup.
- [`patches/6.6/kernel/999993-7dr7299-mtk_hnat-use-foe-flow-for-whnat-tx-bind.patch`](./patches/6.6/kernel/999993-7dr7299-mtk_hnat-use-foe-flow-for-whnat-tx-bind.patch): Removes `UDF_HNAT_PRE_FILLED`, backports MediaTek `foe_flow` software staging + commit-lock `orig_pkt_type` key re-check.
- [`patches/6.6/kernel/999994-7dr7299-mtk_hnat-fix-hook-toggle-sma-timer.patch`](./patches/6.6/kernel/999994-7dr7299-mtk_hnat-fix-hook-toggle-sma-timer.patch): Prevents `hook_toggle` disable from re-arming `hnat_sma_build_entry_timer`.
- [`patches/6.6/kernel/999995-7dr7299-mtk_hnat-add-ownership-guards-and-flow-stats.patch`](./patches/6.6/kernel/999995-7dr7299-mtk_hnat-add-ownership-guards-and-flow-stats.patch): Adds TX `dmac` guard + lightweight `IPV4_HNAPT` CT ownership check, read-only `/sys/kernel/debug/hnat/flow_stats` (13 `atomic64_t` counters), safe `hnat_warm_init`, and bridged `bfib1.ttl=0` fix (MTK `efde37b3`).
- [`patches/6.6/kernel/999996-7dr7299-mtk_hnat-safe-entry-delete-cache-clr-and-cow.patch`](./patches/6.6/kernel/999996-7dr7299-mtk_hnat-safe-entry-delete-cache-clr-and-cow.patch): Backports `__hnat_cache_clr()` (`cah_lock` + `PPE_CAH_DBG`), `__entry_delete()`, `hnat_flow_entry_delete_by_mac()`, preserves `hnat_get_wdma_*` on disable, fixes `foe_clear_entry()`, and adds keepalive `skb_cow_head()` (MTK `1f00a035`).
- [`patches/6.6/kernel/999997-7dr7299-mtk_eth_soc-fix-fq-ring-tail-and-tx-desc-order.patch`](./patches/6.6/kernel/999997-7dr7299-mtk_eth_soc-fix-fq-ring-tail-and-tx-desc-order.patch): Fixes `mtk_init_fq_dma()` `cnt - 1` tail overwrite into `tx_ring[0]` and enforces `txd4..txd8` → `dma_wmb()` → `WRITE_ONCE(desc->txd3, txd3)` in `mtk_tx_set_dma_desc_v2()`.

</details>

## On-Device Verification (2026-12-13)

Verified on TL-7DR7299 v1 after keep-settings sysupgrade to `tl-7dr7299-2026.12.13-1254` with `eth1` GRO enabled, dual-band pure WPA3 SAE, asymmetric uplink SQM (`0x99` skipping `PPE0`), and 4-core RPS balancing:

| Category | Test Workload | Result |
| :--- | :--- | :--- |
| **Single-STA Direct Offload** | `short` (512 KiB × 40) + `paced` (2 MiB × 40) + `long` (128 MiB single flow) | **100% pass**; 128 MiB flow at **222.4 Mbps**, `cpu0_soft=4.98%`, clean PPE1 release |
| **Same-Origin Dual-STA Concurrency** | iPhone + PC downloading concurrently from the same mirror IP (`:443`) | iPhone PPE1 offloaded **+760 MB** continuously while PC ran `paced` **40/40** with zero cross-STA contamination |
| **Passive Misbind Monitor** | Continuous polling of `all_entry` + `nf_conntrack` + `arp` + src conservation | 278 samples, 388 BIND rows, **387 CT bidirectional checks, 0 misbinds, `max_bind_ppe0=0`** |
| **`flow_stats` Counters** | `/sys/kernel/debug/hnat/flow_stats` cumulative totals | `stage_ok=904`, `tx_enter=249`, `tx_miss=42`, `bind_ok=207` (**0 false rejects**), **`tx_no_ct=0`** |
| **Active-BIND Wi-Fi Reconnect** | Disconnect Wi-Fi for 10s while PC holds an active PPE1 BIND (7.2 MB) | Reconnected in **1.27s** (2402/2402 Mbps), zero `cache idle check timeout` in `dmesg`, post-reconnect `short` 40/40 |
| **Uplink SQM & Proxy Stress** | 40 MiB full-load direct POST + 10×50 MB proxy downloads (Fake-IP) | `BIND_PPE0=0`, loaded ping to `223.5.5.5` **P50/P95 12/14 ms**; proxy **10/10** (145–195 Mbps) |
| **WPA3 & Kernel Health** | Dual-band WTBL GTK, BMC token counters, `dmesg`, `softnet_stat` | `wtbl 258/257` `Key Loc 2/3 & 0/1`, 0 BMC errors, 0 kernel warnings, 0 softnet drops across 4 cores |

## Package Selection (373 Packages Total)

| Group | Packages |
| :--- | :--- |
| **Networking & Proxy** | **Nikki `v1.26.2`** + **Mihomo Meta `v1.19.32`** (`kmod-dummy`, `kmod-tun`, `nft-tproxy`, `dnsmasq-full`, `yq`), TurboACC (MTK HNAT / WED / WARP) |
| **Web UI & Utilities** | **Vantage `v1.3.3`** theme & dashboard, LuCI file manager, Chinese localization, `ttyd` (required by TurboACC — **do not remove**), `nlbwmon`, `miniupnpd-nftables`, `avahi-dbus-daemon`, `tcpdump`, `jq`, `htop`, `openssh-sftp-server` |
| **USB Storage** | USB 3.0 + UAS + `ext4` / `exFAT` / `NTFS3` / `vfat` / `btrfs` |
| **Stripped** | iStore & dedicated feed/deps (`luci-app-store`, `taskd`, etc.), OpenClash / Ruby, Tailscale, Samba4 / `wsdd2`, eQoS, Docker, PassWall, DiskMan, ZeroTier |

## Build & Flashing

<details>
<summary><strong>GitHub Actions Build Workflow</strong></summary>

1. Open the **Actions** tab, select **Build TL-7DR7299 closed-source Wi-Fi firmware**, and click **Run workflow**.
2. `artifact_only` defaults to `true` (uploads Actions Artifacts only without publishing a Release); uncheck it only when intentionally cutting a release.
3. CI enforces automated verification gates:
   - Asserts iStore and stripped packages/feeds are absent from `.config`;
   - Verifies legacy `UDF_HNAT_PRE_FILLED` / `is_hnat_pre_filled` symbols are removed across `*.c` / `*.h`;
   - Verifies all 7 sealed kernel patches and exported `mtkhnat.ko` symbols (`flow_stats`, `hnat_flow_entry_delete_by_mac`, `hnat_cache_clr`, `__entry_delete`, `synchronize_net`).

</details>

<details>
<summary><strong>Flashing & Verification Checklist</strong></summary>

- **Use sysupgrade image only**: Flash `immortalwrt-mediatek-filogic_a73-tplink_tl-7dr7299-v1-squashfs-sysupgrade.itb` for routine upgrades. Never flash `preloader.bin`, `bl31-uboot.fip`, or images for other devices as sysupgrade.
- **Verify `tl-7dr7299-2026.12.13-1254` SHA-256**:
  - `immortalwrt-mediatek-filogic_a73-tplink_tl-7dr7299-v1-squashfs-sysupgrade.itb`: `2c29c1c5b519bb05d59f2d4c81188aa143e7caeb1f66b70bb4f0fee01f22091e`
  - `mtkhnat.ko`: `da814d269c7bf2772a86d1409e04eb759971997e44c0df030b88b629773f3711`
- **Keep-settings tip**: Register custom files (e.g., `/etc/nikki/ucode/hijack.ut`, `/etc/nikki/ucode/mixin.uc`, `/etc/opkg/distfeeds.conf`, `/etc/hotplug.d/iface/*`) in `/etc/sysupgrade.conf` and review `sysupgrade -l` before upgrading.

</details>

> [!WARNING]
> - This build uses a custom kernel `vermagic`. **Do not install third-party `kmod-*` packages** built against different kernels.
> - **Do not uninstall `ttyd`** — removing it also removes `luci-app-turboacc-mtk`.
> - Flashing third-party firmware carries bricking risk. Back up your configuration and critical partitions beforehand, and ensure you have a working TL-7DR7299 U-Boot recovery setup.

## Credits & References

- Base firmware & repo: [padavanonly/immortalwrt-mt798x-6.6](https://github.com/padavanonly/immortalwrt-mt798x-6.6) · [huladabang/openwrt-7dr7299](https://github.com/huladabang/openwrt-7dr7299)
- Driver patch references: [mediatek/mtk-openwrt-feeds](https://github.com/mediatek/mtk-openwrt-feeds) · [padavanonly/immortalwrt-mt798x-6.6#446](https://github.com/padavanonly/immortalwrt-mt798x-6.6/pull/446) (`sKyissKy`)
- Bundled apps: [nikkinikki-org/OpenWrt-nikki](https://github.com/nikkinikki-org/OpenWrt-nikki) · [anothaDev/luci-theme-vantage](https://github.com/anothaDev/luci-theme-vantage)
