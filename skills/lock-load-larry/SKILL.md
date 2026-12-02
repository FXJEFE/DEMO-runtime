---
name: lock&load_larry
description: >-
  Use when the user wants to pitch a batch of suppliers, distributors or
  investors by email: find targets with published emails, build and refine the
  pitch, vet supporting media, make a branded one-pager, draft one individual
  email per recipient, and schedule a follow-up check.
---
# Lock & Load: batch outreach pitch

Goal: take the user from "pitch these kinds of companies/investors" to individually drafted emails, sent only by the user, with a scheduled follow-up.

Standing rule: always professional in tone, and always state the sender's correct legal business details (registered entity name, entity type, organisation number, city, owner/role) exactly as the official company registry shows, with a link to the registry entry.

## 1. Define the ask
- Pin down: who to target (sector, region, criteria the user names), what is being asked (exclusive distribution, managed capital, partnership), the brand name, website, and the sender's legal entity.
- Verify the legal entity against the official registry (e.g. Brreg for Norway) and use its exact registered details.
- Check memory and past threads for an existing pitch or file pack the user already sent and reuse it when the user says so.
- Treat each new user detail (credentials, experience, headcount, office address, risk terms, social links) as an addition to the pitch; record it in the task body as it arrives.

## 2. Find targets
- Research a shortlist (default 10) that fits the user's stated criteria. Prefer the company's own site for contact emails; only list emails published on official pages. Verify each site loads.
- For each: name, location, one-line fit, website link, published email, and a realistic note on how likely they are to engage.
- Note any regulatory or structural blockers in plain words (licensing, entity type, certifications such as CE/RED, import VAT, e-waste schemes); flag once, then follow the user's lead.
- Send the shortlist to the user before drafting.

## 3. Build the pitch
- Short, confident, professional, in the user's voice: who they are, what they already have, the specific ask, what they want back (terms, MOQ, docs, a call or visit), and a clear close.
- Persuasive is fine; never promise guaranteed returns or state facts the user hasn't given. Word risk limits as rules, not guarantees.
- Use the user's real signature block (name, role, legal entity and org number, phone, email, website, verified links).
- Keep internal-only notes out of the outgoing text.

## 4. Vet supporting material
- Watch every video and look at every screenshot before including it. Check for sensitive data (ID, account numbers), results that contradict the pitch, and tone that undermines credibility.
- Recommend plainly what to include or leave out, with the reason; the user decides.
- Verify public links (website, GitHub, LinkedIn, posts, job ads) resolve before adding them.

## 5. One-pager (template style)
- Build a one-page A4 one-pager from `templates/template-onepager.html`, filled by `templates/render_onepager.py` from a YAML or JSON file (see `templates/example-full-send.json`).
- Placeholders include: brand, tagline, intro, who we are, what we offer, what we ask, preferred terms, proof link (e.g. a LinkedIn post) with QR code, website, contact block, legal entity, entity type, org number, registry link and disclaimer.
- Fill only with facts already in the pitch or confirmed by the user. The render script embeds a QR code, writes self-contained HTML (inline CSS, QR as base64), renders a PDF with Chromium, and fails unless the PDF is exactly one page. Check that links are clickable.
- Attach the PDF to emails or follow-ups that need it.

## 6. Draft and send
- One individual email per recipient: no CC/BCC, personalised greeting where possible.
- Every email goes out through a draft card the user reviews and sends. When attachments are required (e.g. the one-pager PDF), save Gmail drafts with the files instead and tell the user they are in Drafts.
- Answer auto-replies or support-ticket forms by drafting a reply that fills in their template and asks to route the enquiry to sales/business development.
- After sends, report which went out, which are unverified, and any bounces.

## 7. Follow up
- Create a one-off routine at the time the user names that checks Sent, replies, auto-replies and bounces for every recipient, reports one status line per recipient in chat, and asks for follow-up drafts (with the one-pager attached where relevant) for non-responders. The routine never sends anything itself and deletes itself after reporting.
