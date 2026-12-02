---
name: skill-creator
description: Create a new skill folder with a SKILL.md. Use when the user asks to add a skill, write a skill, or extend DEMO-runtime skills. Triggers include "create a skill", "skill-creator", and "add a skill to the demo repo".
---

# Skill creator

A skill is a directory with one `SKILL.md`. The agent reads it only when the description matches the task. Keep it short. Do not copy manuals into it.

## Layout

```
skills/<name>/SKILL.md
```

`<name>` is lowercase, digits, and hyphens. It must match the `name` field.

## SKILL.md

Start with YAML frontmatter:

```yaml
---
name: skill-name
description: What the skill does and when to use it. Include the phrases a user would actually say.
---
```

Then write the steps the agent must follow. Prefer commands and rules over background.

Rules for the description:

- Third person.
- Say what the skill does and when to trigger it.
- Name the tools or files it owns.
- Do not describe the whole product.

Rules for the body:

- One job per skill.
- Tell the agent what not to touch.
- If a fact can go stale (versions, URLs), say where to check it.
- Do not put secrets, passwords, or API tokens in the skill.

## After writing

Add the skill under `skills/` in FXJEFE/DEMO-runtime. Do not replace an existing skill unless the user asked to change that skill. Mention the new path in the repo README skills list.
