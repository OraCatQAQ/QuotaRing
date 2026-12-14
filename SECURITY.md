# Security and privacy

Please report vulnerabilities privately through [GitHub private vulnerability reporting](https://github.com/OraCatQAQ/QuotaRing/security/advisories/new). Include the affected version, OS and steps to reproduce using a test account. Do not post live credentials, QR codes, account identifiers, session transcripts or identity files in an issue.

## Trust boundaries

- Keep the bridge on a trusted LAN or a restricted private overlay. Only approved peers should reach TCP 47971. The app pins the certificate distributed in the pairing QR. Anyone who can scan an unused code during its three-minute lifetime may enroll a device.
- Revoke all devices on the computer if a phone or pairing code is lost. Revocation stops authenticated access but cannot erase snapshots previously stored on a phone.
- Local processes can read the sanitized Mac widget snapshot at 127.0.0.1:47972. Protect your local account, CLI installations, hooks, application binaries and private QuotaRing state directory.
- Local Codex and Grok session files may contain sensitive text. The bridge inspects completion records locally. Stop hooks receive local event payloads and create temporary empty signals. Only quota summaries and completion metadata are sent to paired devices.
- Subscriptions are read via the relevant tools or provider APIs. Update checks query public GitHub Releases. These checks can be disabled. We do not run a hosted relay for your conversations or credentials.

Only the latest stable release receives security fixes. Verify release assets against SHA256SUMS. The Android public signing certificate fingerprint is listed in the README. Mac binaries are ad-hoc signed, and Windows binaries are unsigned.
