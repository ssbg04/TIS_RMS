<div align="center">

# TIS RMS

**Records Management System** 

A multi-platform records management system for managing student records, documents, academic structures, and DepEd school forms.

[![Stable Release](https://img.shields.io/github/v/release/ssbg04/tis-rms?label=Release&color=1D7D38)](https://github.com/ssbg04/tis-rms/releases/latest)
[![Pre-release (Dev)](https://img.shields.io/github/v/tag/ssbg04/tis-rms?filter=*-dev*&sort=date&label=Pre-release%20(Dev)&color=D97706)](https://github.com/ssbg04/tis-rms/releases)
[![License: AGPL v3](https://img.shields.io/badge/License-AGPL%20v3-blue.svg)](LICENSE)

[Stable Release](https://github.com/ssbg04/tis-rms/releases/latest) · [Pre-releases (Dev)](https://github.com/ssbg04/tis-rms/releases) · [Landing Page](https://tisrms.de5.net) · [Documentation](https://docs.tisrms.de5.net)

</div>

---

## Downloads & Releases

Pre-built client installers and packages for **Windows** and **Android** (official supported platforms) — plus **experimental** builds for **macOS**, **iOS**, and **Web** — are published on GitHub Releases in two separate tracks:

### Stable Release

- **Download:** [github.com/ssbg04/tis-rms/releases/latest](https://github.com/ssbg04/tis-rms/releases/latest)
- Recommended for production school deployments (`vX.Y.Z`, Windows & Android).

### Pre-release (Dev Builds)

- **Download:** [github.com/ssbg04/tis-rms/releases](https://github.com/ssbg04/tis-rms/releases) (look for the **Pre-release** label)
- Automated builds from the `dev` branch (`v*-dev.*`) with the newest features, for testing only.

### Release Artifacts & Platform Status
- **Windows (Official):** Installer (`.exe`) and portable package
- **Android (Official):** Universal and per-ABI `.apk` builds
- **macOS / iOS (Experimental Only):** Builds on the `apple-ios-macos` branch, provided for testing/experimentation only
- **Web (Experimental Only):** Browser client experiments on a separate branch, not part of the core production scope

---

## Features

- **Document Management** — Upload, preview, version-track, and organize student documents, with direct "Open With" / default-app editing on desktop.
- **Student Records & Bulk Import** — Manage enrollment information, LRN, grade level, strand, document compliance, and bulk enrollment via CSV or multi-file OCR scanning.
- **Academic & Class Management** — Configure school years, grade levels, sections, strands, document requirements, templates, and teacher adviser assignments.
- **OCR Extraction** — Extract student information from scanned documents offline using bundled Tesseract OCR and Ghostscript.
- **DepEd Reports** — Generate DepEd School Form 10 (SF10) for JHS and SHS.
- **Smart Network Discovery** — Automatic LAN server discovery with cross-subnet fallback, cached LAN IP learning, and seamless Cloudflare Tunnel fallback.
- **Guided Onboarding & First-Run Setup** — Built-in first-run administrator setup wizard, interactive spotlight guided tours, and a live Dashboard setup checklist.
- **Security & Session Control** — JWT authentication with bcrypt password hashing, role-based access control, profile avatars, and real-time remote session revocation.
- **Push Notifications** — Real-time updates via Socket.IO and push notifications via Firebase Cloud Messaging.
- **Windows Service** — Run the backend as a persistent Windows service.

---

## Architecture

Two components communicating over the local network (with optional Cloudflare Tunnel fallback):

- **Frontend** — Flutter multi-platform client (Windows, Android, macOS, iOS) built with Riverpod, Dio, Syncfusion PDF Viewer, and Socket.IO. ***Note:***
- **Backend** — Node.js + Express REST API with a local SQLite database (`better-sqlite3`), Socket.IO, Sharp image processing, and bundled Tesseract OCR + Ghostscript for offline document processing.

---

## Getting Started

**Prerequisites:** Node.js v18+, Flutter SDK (stable), and Visual Studio 2022 with C++ workload (for Windows builds).

> Tesseract OCR and Ghostscript are bundled — no extra installation needed.

### Backend

```bash
cd backend
npm install
copy .example.env .env
npm run dev
```

Configure the required environment variables in `.env` before starting the backend.

For production:

```bash
npm start
```

### Frontend

```bash
cd frontend
flutter pub get
```

Run on Windows:

```bash
flutter run -d windows
```

Build for Windows:

```bash
flutter build windows
```

Run on Android:

```bash
flutter run -d android
```

Build an Android APK:

```bash
flutter build apk
```

### Windows Installer

To build the Windows installer, compile:

```text
frontend/TIS_RMS_Client.iss
```

using Inno Setup, or run:

```powershell
.\build_release.ps1
```

---

## Links

- **Stable Release:** [github.com/ssbg04/tis-rms/releases/latest](https://github.com/ssbg04/tis-rms/releases/latest)
- **Pre-releases (Dev):** [github.com/ssbg04/tis-rms/releases](https://github.com/ssbg04/tis-rms/releases)
- **Documentation:** [docs.tisrms.de5.net](https://docs.tisrms.de5.net)
- **Website:** [tisrms.de5.net](https://tisrms.de5.net)

---

## License

TIS RMS is licensed under the GNU Affero General Public License v3.0 (AGPL-3.0).

See the [LICENSE](LICENSE) file for the full license text.

---

## Project

Developed by **BSIT3DSB — PLSP**.
