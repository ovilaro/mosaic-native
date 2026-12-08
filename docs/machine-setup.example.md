# Machine setup — template

Copy this file to `.machine/<hostname>.md` (for example `.machine/my-laptop.md`) and fill it in
with what is actually installed on that machine. The `.machine/` directory is gitignored: it is
per-machine state, never shared, never committed, and never quoted in the public docs.

Why it exists: this repository is worked on from more than one computer. The plans are
machine-agnostic on purpose; this note is where the real tool paths, versions and known breakages
live so a fresh session does not waste an hour rediscovering them.

---

## Checklist to verify (fill in per track)

| Track | Requirement | Status |
|---|---|---|
| iOS | Xcode with an iOS 26+ SDK | |
| iOS | `xcodegen` (`brew install xcodegen`) | |
| iOS | One simulator device named `Mosaic iPhone` created (see [`ios-plan.md`](ios-plan.md) §4.3) | |
| iOS | `swift` 6.x on PATH | |
| Android | JDK 17 or newer (Android Studio JBR is fine) | |
| Android | Android SDK + `adb` | |
| Android | `ANDROID_HOME` / `local.properties` able to find the SDK | |
| Android | On Windows: `local.properties` points at the SDK (no `ANDROID_HOME` needed) | |
| Server | Node 22 LTS + `pnpm` (to edit and test) | |
| Server | Docker + Compose (optional; the dev host runs Postgres/API) | |
| Server | SSH access to the dev host, tunnel ports 5432/8080 | |
| All | Repository `.env` present with the three API values | |
| All | The original Flutter app available locally as the behavioural reference | |

## Template

```markdown
# <hostname> — machine notes

Last verified: YYYY-MM-DD
OS / arch:
Shell:
Package manager (Homebrew / winget / scoop):
Working copy: <absolute path>   ← keep this file gitignored; absolute paths are fine here

## iOS
- Xcode:
- iOS SDKs / simulator runtimes:
- Simulator devices created:
- xcodegen:
- swift:
- Known issues (signing team, SPM cache, etc.):

## Android
- JDK (path/version):
- Android SDK path:
- `ANDROID_HOME` / `local.properties`:
- Android Studio version:
- Emulator/AVD available:
- Known issues:

## Server
- Node / pnpm:
- Docker / Compose (optional; daemon running?):
- Local Postgres (optional):
- Known issues:

## Dev host
- SSH alias:
- Forwarded ports (`ssh -L 5432:127.0.0.1:5432 -L 8080:127.0.0.1:8080 <alias>`):
- Database names (`mosaic_dev`, `mosaic_test_*`):
- Compose path on the host:
- Deploy command (`git pull && docker compose up -d --build`):
- Notes (never paste secrets):

## Repository
- `.env` present: yes/no (never paste the values here)
- Flutter reference checkout path:
- Branch / commit:
```

## Rules

- No secrets in this file. State that `.env` exists; never copy its contents.
- Absolute paths are acceptable **here only**; they must never leak into `docs/`, code, tests or
  commit messages.
- Update it when a tool is installed or a version changes, and bump "Last verified".
- If this file is missing on a machine, create it from this template before the first build.
