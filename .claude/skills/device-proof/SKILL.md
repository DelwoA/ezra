---
name: device-proof
description: Use when a change touches memory, haptics, the Neural Engine, background audio, the keyboard-to-app handoff or model loading, or when filling a Device proof cell in docs/FEATURE_MAP.md. Covers installing on a physical iPhone, measuring, and recording the evidence.
---

# Device proof

A device cell holds what a phone did, not what should happen. If no phone is available, leave the cell empty and say so.

## 1. Prepare

- Use a Release build. Debug builds change memory and speed.
- Note the commit, iPhone model, iOS version, model variant, and whether Full Access is on.
- For a first-load test, use a model this phone has never loaded on this iOS version. A warm Core ML cache hides the memory peak.
- Detach the debugger before background, suspension or memory-limit tests. It changes all three.

## 2. Install and run

```sh
xcrun devicectl list devices
xcrun devicectl device install app --device <device> <path to .app>
```

Run the steps by hand in a real app such as Notes. Repeat timing runs three times and report every value.

## 3. Measure

- Footprint: Instruments, Activity Monitor or Allocations template, attached to the right process. The keyboard and the host are separate processes.
- Headroom: log `os_proc_available_memory()` just before the step.
- Kills: a memory kill leaves no crash log. Pull the jetsam reports and read `reason` for our process:

```sh
xcrun devicectl device info files --device <device> --domain-type systemCrashLogs
xcrun devicectl device copy from --device <device> --domain-type systemCrashLogs \
  --source <JetsamEvent file> --destination <folder outside the repository>
```

`per-process-limit` means we used too much. `vm-pageshortage` means iOS reclaimed us for another app.

## 4. Record

Add `docs/device-runs/<yyyy-mm-dd>-<topic>.md`:

- Setup: the facts from step 1
- Steps: what was done, in order
- Result: raw numbers in a table, then pass or fail against the criterion in `docs/MILESTONES.md`
- Surprises: anything that contradicts the architecture document

Then link that file from the feature's Device proof cell. Record failures too.

Never commit `.ips` files, traces, device names, identifiers or real dictated text. This repository is public.
