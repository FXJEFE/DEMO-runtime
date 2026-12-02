---
name: fxjefe-signal-contract
description: Enforce the FXJEFE live signal contract. Use when wiring predict, training, MT5, confidence gates, feature width, or a new sub-model. Triggers include signal contract, min confidence, 17 features, buy sell hold, and port 8080.
---

# FXJEFE signal contract

OG models are the only models that emit live signals. Sub-models are tracked in SQLite and do not replace those files.

## Frozen registry

- Version key `v1_april2025` is frozen.
- Predict width: 17 features.
- Train width: 28 features.
- Train gate: `min_confidence` 0.77.
- Live EA gate: `MinAIConfidence` >= 0.70.
- A new feature count is a new version key. Do not edit v1.

## Signal mapping

Every model uses the same labels: `buy`, `sell`, `hold`. Do not invent a second encoding in one script.

## Ports

- AI server and health: `8080`.
- ZMQ companion PUB: `5555`.
- Server fallback: `8081`.
- `path_validate` web URLs use `8080`.

## Sub-models

Write new trainers beside the OG scripts. Record each run in the sub-model SQLite registry. Do not copy over the OG model files.
