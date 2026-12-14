# Fullsail Releases

Public signed distribution repository for **Fullsail** (desktop AI agent derived from LobsterAI).

- **Source code** lives privately in `LyonBernard/fullsail` (holds zero signing keys).
- **This repository** holds only build/signing workflows, signed installers, `zstd` hot-payload delta patches, bilingual release notes, and static update channel manifests (`channels` branch: `nightly.json`, `daily.json`, `stable.json`).

## Offline Verification (Ed25519)

Every release includes `SHA256SUMS` and `SHA256SUMS.sig` signed over:

```text
fullsail release <version>
<contents of SHA256SUMS>
```

Hardcoded Ed25519 public key (raw 32-byte base64):

```text
oVvbBf+JYEyOMguW+NOD3wOEvAmB9e30d3yz9mGeIyE=
```

SLSA build provenance can also be verified via GitHub CLI:

```bash
gh attestation verify <downloaded-file> -R LyonBernard/fullsail-releases
```
