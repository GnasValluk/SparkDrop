# Security Policy

## Reporting a vulnerability

Report vulnerabilities through this repository's GitHub Security Advisories or
contact the maintainer directly. Do **not** open a public issue for an
unpatched vulnerability.

Include the version, platform, reproduction steps, impact, and filtered logs
(never file contents).

## Scope

- Frame and manifest parsers (`sparkdrop-proto`).
- TLS, fingerprint pinning and pairing (`sparkdrop-net`).
- Path traversal and writes outside the destination (`sparkdrop-engine`).
- Private key leakage and sensitive data in logs.
- FFI boundaries: panics across the boundary, use-after-free, handle leaks.

## Design principles

- No plaintext transfer mode.
- Received files are never opened automatically; no shell execution; symlinks
  are not followed.
- Hard limits on frames, manifests, connections and offers.
- Confirmation is required by default; automatic accept applies only to trusted
  devices and can be disabled.
- A device that has not been paired can still receive a one-off transfer, but
  only after the receiver accepts the OFFER prompt; the sender pins the TLS
  certificate announced by discovery.

## Disclosure

Once a fix is available, add a `CHANGELOG.md` entry describing the impact and
the fixed version. Do not publish exploit details before users can update.
