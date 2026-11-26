# Wi-Fi: Broadcom BCM43224

Chip: `14e4:4353`, 2×2 802.11a/b/g/n (2.4 + 5 GHz), subsystem `106b:00e9`
(Apple AirPort Extreme). On this install it is driven by **`wl`** from
`broadcom-sta-dkms` 6.30.223.271, built through DKMS for the running kernel
(currently 7.0.0-44-generic).

## History on this machine

The in-kernel driver was never broken here — it is worth recording what
actually happened, because the repo used to imply otherwise.

| Phase | Driver | What the logs show |
| --- | --- | --- |
| First boot | `bcma` + `brcmsmac` | `b43` probe failed (`-524`, chip unsupported), `brcmsmac` bound, associated to the 2.4 GHz SSID and had a DHCP lease ~1 s later. |
| Install | — | `broadcom-sta-dkms` 6.30.223.271-23ubuntu1.3 installed |
| Since | `wl` | Every boot since (`Broadcom BCM4353 … 6.30.223.271 (r587334)`) |

So switching to `wl` was a choice for throughput, not a rescue. `brcmsmac`
is a working fallback on this Air.

## The two drivers

| | `brcmsmac` | `wl` |
| --- | --- | --- |
| Source | in-tree, mac80211 SoftMAC | proprietary, DKMS |
| Kernel upgrade | automatic | `dkms autoinstall` must succeed |
| Rate control | software (minstrel) | firmware |
| WPA3 | yes, via wpa_supplicant | no (firmware limitation) |
| Side effects | none | taints kernel; rebuild per kernel |
| Role here | fallback | default |

Both negotiate the same PHY rates (2×2, up to 300 Mb/s at 40 MHz), so the
driver choice matters far less than **which band you are on**.

## Measured: band beats driver

Cloudflare 20 MB single stream + 4×5 MB parallel, `ping` to the gateway,
`rx_crc_errors` deltas — measured on this machine. Units Mbps
unless noted; throughput varies with the upstream, so read the shape, not
the last digit.

| Configuration | Single | 4× parallel | Gateway RTT avg / max (mdev) | Bad FCS |
| --- | --- | --- | --- | --- |
| `wl`, 2.4 GHz ch2, powersave on | 1.2–4.7 | 13.6 | 4.3 / 11.8 ms (3.4) | 39 % |
| `wl`, 2.4 GHz ch2, powersave off | 7.8 | 12.8 | 2.6 / 32.5 ms (4.2) | 21 % load, 51 % idle |
| `wl`, 5 GHz ch48, powersave off | 12.4–12.6 | 13.2–20.5 | 1.3 / 2.5 ms (0.5) | 0.8–5.9 % |
| `brcmsmac`, 2.4 GHz ch2 | 3.4–9.1 | 18.9 | 8.1 / 95.9 ms (15.5) | n/a¹ |

¹ `brcmsmac` does not update `rx_crc_errors`, so error rate cannot be compared.

What this says:

- **2.4 GHz channel 2 is the problem.** It is shared with many neighbouring
  APs; about half the frames the card hears fail FCS, and latency
  jitters to 30–90 ms. No driver fixes that.
- **5 GHz ch48** cuts RTT to ~1 ms, jitter below 1 ms and errors under 1 %.
- **Powersave roughly halves single-stream throughput** on `wl` (1.2–4.7 →
  7.8 Mbps) — this is why the repo disables it.
- **Parallel throughput is capped by the upstream WAN**, not the radio
  (13–20 Mbps here). Single-stream is latency-bound.
- `brcmsmac` matched `wl` on parallel throughput and was never fairly tested
  on 5 GHz: NetworkManager fell back to the 2.4 GHz twin of the SSID both
  times. There is no evidence it is slower in throughput; it is simply not
  better.

## What this machine runs

- `wl` active, `brcmsmac`/`bcma`/`ssb`/`b43` blacklisted in
  `/etc/modprobe.d/mba12-wifi.conf`.
- Powersave off globally: `wifi.powersave = 2` in
  `/etc/NetworkManager/conf.d/99-mba12-wifi-powersave.conf`.
- 5 GHz preferred: the 5 GHz profile carries
  `connection.autoconnect-priority 10`, its 2.4 GHz twin `0`. NM connects to
  5 GHz when in range and falls back to 2.4 GHz otherwise.

```bash
nmcli -f GENERAL.CONNECTION,802-11-wireless.powersave connection show --active
iwconfig wlp2s0                    # ESSID, Frequency, Power Management
nmcli connection modify '<5GHz-profile>' connection.autoconnect-priority 10
```

## Measuring the two drivers yourself

`scripts/wifi-ab.sh` benchmarks the active driver, switches to `brcmsmac`,
and always restores `wl` through a `trap`. It needs root and drops Wi-Fi for
a minute or two, so run it from the console, not over SSH:

```bash
sudo bash scripts/wifi-ab.sh          # log: /tmp/wifi-ab.txt
```

Two caveats baked into the script, learned the hard way:

- It re-activates the **same** profile in both phases. NM otherwise
  auto-connects to the 2.4 GHz twin of the SSID and the comparison becomes a
  band comparison instead of a driver comparison.
- It waits for connectivity before phase A. A run started while
  NetworkManager was restarting recorded a 0 Mbps baseline.

## After a kernel upgrade

```bash
dkms status | grep -i broadcom
# broadcom-sta/6.30.223.271, 7.0.0-44-generic, x86_64: installed
```

- No `installed:` line for the new kernel → `sudo dkms autoinstall`.
- Build failed → **do not reboot** into that kernel without a wired fallback;
  pick the previous kernel in GRUB, or switch to `brcmsmac` first.
- To get Wi-Fi back on the running kernel:

```bash
sudo rm /etc/modprobe.d/mba12-wifi.conf        # stop blacklisting brcmsmac
sudo modprobe -r wl
sudo modprobe brcmsmac
```

`linux-firmware` already ships `brcm/bcm43xx-0.fw`, so the fallback needs no
downloads. Step 20 deliberately does not swap drivers by itself; it prints
the commands and waits for `MBA_INSTALL_WL=1`.

## Diagnosing

```bash
nmcli device status
nmcli -f GENERAL,WIFI dev show wlp2s0
iw dev wlp2s0 link                  # iw comes from step 10
iwconfig wlp2s0                     # no iw? this still shows band + powersave
journalctl -k -b | grep -iE 'wl |brcm|firmware'
rfkill list wifi
```

Common causes, in order: rfkill block (`rfkill unblock wifi`), powersave
still on, DKMS module missing for the running kernel, 2.4 GHz congestion,
wrong regulatory domain (`iw reg get`).

## 5 GHz

The chip is dual-band but the stock regulatory domain may hide some
channels. If the 5 GHz AP is invisible:

```bash
sudo iw reg set XX          # replace XX with your country code
```

and make it persistent with `cfg80211`/`wireless-regdb` configuration.

Prefer 5 GHz whenever the AP has it: on this Air it is worth roughly 10× in
error rate and 3–5× in latency jitter, which is far more than any driver
difference.
