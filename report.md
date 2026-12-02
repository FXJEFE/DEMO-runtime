# LocalLarry — System Inventory
Generated 28 Nov 2026, from live `locallarry`.

## Hardware & OS
- **Host:** locallarry — ASUS TUF GAMING B650-E WIFI
- **OS:** Ubuntu 26.04.1 LTS, kernel 7.0.0-44-generic, x86-64
- **CPU:** AMD Ryzen 5 7500F, 6 cores / 12 threads
- **RAM:** 61 GiB (5.1 used, 56 available) + 8 GiB swap (unused)
- **GPU:** NVIDIA RTX 4060, 8 GB VRAM, driver 595.99.02
- **Disk:** 913 GB total, 283 GB used (33%), 584 GB free

## Ollama models (18)
| Model | Size |
|---|---|
| qwen-tools:latest (your tuned MCP model) | 19 GB |
| qwen2.5:32b-instruct-q4_K_M | 19 GB |
| qwen2.5vl:32b-fullctx | 21 GB |
| qwen3-vl:32b-fullctx | 20 GB |
| nemotron-3.5-lightning:latest-fullctx | 25 GB |
| llama3.1:70b-fullctx | 42 GB |
| qwen2.5vl:32b | 21 GB |
| qwen3-vl:32b | 20 GB |
| qwen3-embedding:8b | 4.7 GB |
| bge-m3 | 1.2 GB |
| mxbai-embed-large | 669 MB |
| nomic-embed-text | 274 MB |
| llama3.1:70b | 42 GB |
| mixtral:8x7b | 26 GB |
| mistral-nemo:12b | 7.1 GB |
| Qwen2.5-Coder | 4.7 GB |
| nemotron-3.5-lightning | 25 GB |
| qwen3.8 | 17 GB |

Note: the two 70B and the full-ctx 32B models far exceed 8 GB VRAM and run mostly from RAM.

## Running services (notable)
ollama · nvidia-persistenced · NetworkManager · systemd-resolved · rsyslog · cron · cups/cups-browsed · bluetooth · gdm · snapd · unattended-upgrades · canonical-livepatch · multipassd
(No ssh.service — SSH is not running. apport/whoopsie not in running set.)

## Packages
- **APT:** 2399 installed packages
- **pipx:** ollmcp 0.35.1, sherlock-project 0.16.2 (Python 3.14.4)

## Snap apps (installed)
beekeeper-studio, blender, chromium, code-insiders (VS Code Insiders), dotnet SDK/runtime 10, emacs, firefox, freecad, gemini-desktop, gitkraken, gedit, master-pdf-editor-5, multipass, notepad-plus-plus, opencode, pi-coding-agent, postman, powershell, signal-desktop, spotify, termius-app, thunderbird, wine-platform, data-science-stack, workshop, and the usual canonical core/theme snaps.
