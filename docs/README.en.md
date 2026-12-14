# QuotaRing

Keep an eye on Codex, Antigravity, Grok and ZCode without opening four dashboards. The Mac or Windows bridge reads your existing subscriptions. A paired phone receives quota summaries and completion events, with no AI account login on the phone.

[中文](../README.md) · [Releases](https://github.com/OraCatQAQ/QuotaRing/releases/latest) · [Security](../SECURITY.md) · [MIT](../LICENSE)

<img src="images/dashboard.png" width="360" alt="QuotaRing dashboard with sample values">

## Get started

1. Install the tools you use on your computer. Sign in to Codex with ChatGPT, Antigravity CLI with `agy login` or Grok CLI with `grok login`. ZCode quotas require a personal GLM Coding Plan key.
2. Get the [Mac app](https://github.com/OraCatQAQ/QuotaRing/releases/latest/download/QuotaRing-Mac.zip) or [Windows x64 bridge](https://github.com/OraCatQAQ/QuotaRing/releases/latest/download/QuotaRing-Windows.zip). The Mac app requires Apple Silicon and macOS 14 or later. It is ad-hoc signed and has not been notarized. Check the [release hashes](https://github.com/OraCatQAQ/QuotaRing/releases/latest/download/SHA256SUMS) before installation.
3. On Mac, add the widget to Notification Center. For a phone, click 连接手机 or enter `p` in the Windows terminal. Scan the one-time QR code in the [Android app](https://github.com/OraCatQAQ/QuotaRing/releases/latest/download/QuotaRing-Android.apk). For iPhone, build QuotaRingPhone in Xcode with your own signing team and App Group. The UI currently uses Simplified Chinese.
4. Allow notifications. Quota updates stay quiet. Task completion alerts use a separate sound. Codex and Grok CLI detection is automatic. Enable the Antigravity Stop hook in Settings or enter `a on` on Windows. For ZCode, register the bridge executable as a Stop hook with arguments `--hook zcode`. Test delivery from Settings or enter `t` on Windows.

## Networking

The bridge must stay awake. Use one LAN or install Tailscale on both devices and pair with the computer's tunnel IPv4 address. Allow TCP 47971 only for trusted devices. Do not expose the port publicly. A VPN that forces all traffic through a tunnel may require a local-network exception. Background alerts on iOS can be delayed until the system schedules a refresh.

The bridge retains up to 64 completion records in memory for an hour. The app checks public GitHub releases for updates. You can disable these checks. No automatic installation takes place.

## Build

Use Go 1.24+, Xcode with XcodeGen, Android SDK 36 and JDK 17+. From the repository root, run `source tools-env.sh`, then `scripts/apple.sh mac`, `scripts/android.sh` or `scripts/windows.sh` as appropriate. Local Android builds use a local signing key. Run `cd server && go test -race ./... && go vet ./...` before submitting changes.
