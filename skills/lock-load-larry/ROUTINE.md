# Routine proposal: lock&load_larry

Source skill: https://github.com/FXJEFE/lock-load-larry (private), default branch `main`, commit `975a072c3a884a289728d35c0f3c45c7eb2dcb1f`.
Canonical files: `SKILL.md`, `README.md`, `templates/template-onepager.html`, `templates/render_onepager.py`, `templates/example-full-send.json`.

This skill is a human-gated outreach pipeline, not an auto-sender. Automate campaign prep and follow-up checks only. Never send, post, or merge without the user's yes.

## Triggers and cadence

### A. Campaign run (event, not cron)

- **Trigger:** the user asks to pitch a batch of suppliers, distributors, or investors, or says to run lock&load_larry / Lock & Load Larry.
- **Cadence:** on demand only. Do not put the send/draft path on a schedule.

### B. Follow-up check (one-off scheduled routine) — primary automation

- **Trigger:** after a campaign's emails have been sent (by the user), create a one-off routine at the time the user names, as required by section 7 of `SKILL.md`.
- **Default time if the user does not name one:** 5 business days later at 09:00 Europe/Oslo. Outreach and legal-entity checks are Norway-based (Brreg). The bot clock is America/Toronto (UTC-5 in winter); convert when scheduling and label times with the zone.
- **Cadence:** once. The routine reports in chat, offers follow-up drafts for non-responders, never sends anything itself, and deletes itself after reporting.

### C. Optional weekly inbox scan (off unless the user turns it on)

- **Trigger:** cron, Monday 09:00 Europe/Oslo.
- **Action:** report status only for open campaigns (Sent / reply / auto-reply / bounce / no response). Still never send. Do not enable this without an explicit yes.

## Saved prompt — follow-up routine (use this as the routine body)

```
You are running the lock&load_larry follow-up check. This is a one-off routine.

Campaign: [CAMPAIGN_NAME]
Sent date: [SENT_DATE]
Recipient list: [RECIPIENTS — name, company, email, message/thread id if known]
One-pager PDF path (if any): [PATH or "none"]

Rules:
- Never send, reply, or forward email yourself.
- Do not CC or BCC.
- Stay professional. Do not invent facts or promise returns.

Do this:
1. For every recipient, check Gmail Sent, inbox replies, auto-replies, and bounces.
2. Report one status line per recipient in chat: sent / replied / auto-reply / bounced / no response. Include the date of the last event.
3. For non-responders, ask whether to prepare follow-up drafts. If yes, draft (do not send) a short professional follow-up, personalised, with the one-pager attached where relevant. If an attachment is required, save a Gmail draft with the file and tell the user it is in Drafts; otherwise use a draft card for the user to review and send.
4. If a recipient sent a support-ticket or form auto-reply, draft a reply that fills their template and asks to route the enquiry to sales or business development. Still do not send it.
5. After reporting, delete this routine. It must not run again.
```

## Saved prompt — on-demand campaign (reusable, not a cron job)

```
Run lock&load_larry for this outreach ask:

Target type and criteria: [SECTOR / REGION / OTHER CRITERIA]
The ask: [exclusive distribution / managed capital / partnership / other]
Brand and website: [BRAND], [WEBSITE]
Legal entity to verify against the official registry: [ENTITY]

Follow SKILL.md in this skill folder exactly:
1. Define the ask. Verify the legal entity against the official registry (Brreg for Norway) and use exact registered details. Reuse an existing pitch or file pack if the user says to.
2. Research a shortlist (default 10). Only list emails published on official company pages. Verify each site loads. Send the shortlist to the user and wait before drafting.
3. Build a short professional pitch in the user's voice. No guaranteed returns. No facts the user has not given. Use the real signature block.
4. Vet any supporting media before including it.
5. If a one-pager is needed, fill templates/template-onepager.html with templates/render_onepager.py from a YAML or JSON data file. The PDF must be exactly one A4 page. Attach it only when needed.
6. Draft one individual email per recipient (no CC/BCC). Every send goes through a draft card the user reviews and sends. If attachments are required, save Gmail drafts with the files and tell the user they are in Drafts.
7. After sends, report what went out, what is unverified, and any bounces. Then schedule the one-off follow-up routine in section B at the time the user names (or the default if they agree).
```

## Requirements

### Connectors

- **Gmail** (required for drafts, Sent, replies, auto-replies, bounces). No other mail send path.
- **Web access** (required) for company research, verifying published emails and public links, and official registry lookups (Brreg or equivalent).
- **Memory / prior threads** (optional but useful) to reuse a pitch or file pack the user already sent.

### Render toolchain (one-pager)

- Python 3
- Packages: `qrcode`, Pillow; `PyYAML` only if the data file is YAML
- Chromium or Chrome (headless) for PDF print
- poppler-utils: `pdfinfo` (required), `pdftoppm` (optional preview)
- Font default in the script: `/usr/share/fonts/truetype/sand-box/google/IBM Plex Sans/IBMPlexSans-VariableFont_wdth,wght.ttf` — pass `--font` if that path is missing

### Machines

- The one-pager can be rendered on this box if Chrome, poppler-utils, the font, and Python deps are present.
- **LocalLarry** (or another desktop/VPS with that toolchain) is the preferred render host when the box lacks the font or Chrome path used by the script.
- No skill-specific API keys, SSH keys, or tokens are required. Do not put secrets in the campaign JSON.

### Secrets / PII note

- No API keys were present in the source repo.
- `templates/example-full-send.json` is a real campaign example and includes personal contact details (street address, phone, email). The staged copy is faithful. Any copy pushed to a public repo must redact those fields.
