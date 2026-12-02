---
name: fxjefe-session-lock
description: Lock an FXJEFE work session so live scripts, OG models, and the feature registry are not overwritten. Use when the user says session lock, do not replace scripts, strap, keep OG safe, or starts a pipeline on a machine that already has FXJEFE_Project.
---

# FXJEFE session lock

Apply this before editing or running anything in an existing FXJEFE tree.

## Roots

- Mac and Linux: `~/Documents/FXJEFE_Project`
- Windows: `%USERPROFILE%\Documents\FXJEFE_Project`
- Override only with `PROJECT_ROOT`. Do not invent a second project root.

## Do not replace

- Never overwrite a file that already exists in the project.
- New helpers go in new paths (`scripts/run_pipeline_index.py`, `skills/`, `pipeline_index.json`).
- `pipeline_manifest.json` stays as it is. A new index is a new file.
- OG model files are read-only. Sub-models go in a new directory and are recorded in SQLite. They do not replace the OG files that emit live signals.
- The only replace path is an explicit `--force-backup-replace`, and that must write a `.bak` first.

## Registry

- Frozen registry: predict 17 features, train 28, `min_confidence` 0.77.
- Do not edit `v1_april2025`. A new feature count is a new version key.
- After the first successful full production run, seal with `python secure_strap.py`. That seals the registry and `STRAP_SEAL`. It does not rewrite scripts.

## Failures

One script failure does not stop the rest. A soft timeout stops that process only. Record `skipped`, `failed`, or `soft_timeout`, then continue.

## Shell

On macOS and Linux, `python` means `python3` and `pip` / `pip3` mean `python3 -m pip`. If the project has an active venv or conda env, that interpreter wins over the alias.
