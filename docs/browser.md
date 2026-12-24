# Web browser

**No browser is installed yet.** The choice will be made by measuring on the handheld, in stage 4.

Checked on 24 December 2026 for this processor type (arm64):

| Browser | Available | Security fixes | Plan |
|---|---|---|---|
| **Firefox ESR** | Mozilla's own repository | From Mozilla | **Test.** Best website support, but the heaviest |
| **GNOME Web** | Ubuntu | Its engine gets Ubuntu security updates | **Test.** Good balance on paper |
| Falkon | Ubuntu | Its engine got none since Ubuntu 26.04 came out | Not as the main browser |
| NetSurf | Ubuntu | Few | Tiny, but many modern sites break |
| Firefox or Chromium from Ubuntu | Snap only | Yes | No: Snap adds background services, and expects AppArmor, which our kernel lacks |

## What will be measured
Memory with one and with three tabs, time to open the same pages, video, scrolling with the stick, typing with the on-screen
keyboard, and how it behaves when memory runs out.

## A browser of our own?
Only as a thin, controller-friendly window around an existing engine, and only if neither candidate is comfortable to use.
We will never write a browser engine.
