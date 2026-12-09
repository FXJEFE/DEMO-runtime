# Signal path: server to MT5 terminal

Snapshot of the live code taken 2026-12-09 from the Windows machine, so the
path can be traced and timed. Nothing here was changed except where noted
under "Redactions".

This folder is for reading and timing, not for running in place. The Python
files import modules that live in
[FXJEFE/user_documents_fxjefe_project](https://github.com/FXJEFE/user_documents_fxjefe_project)
(`path_resolver`, `garch_async`, `ftmo_rules` and others). On the machine they
run from `C:\Users\jefem\user_documents_fxjefe_project`. Files that already
exist in that repo (`ai_server_golden.py`, `strategy_loop.py`, `run_pipeline.py`,
`config.json`, `configftmo.example.json`, `checksums.json`) are copied here in
their uncommitted local state. Paths in the table below are relative to this
`signal/` folder.

## Where each piece came from

| Repo path | Source on the machine | Role |
|---|---|---|
| `ai_server_golden_ltdmfix.py` | `~/user_documents_fxjefe_project` | Server the autostart runs on 127.0.0.1:8080 |
| `ai_server_golden.py`, `ai_server_golden_og.py`, `ai_server_golden_og2.py` | same | Earlier/alternate servers (og2 computes xgb_6 / avg_9feat features server-side from MT5 bars) |
| `symbol_resolver.py`, `live_features.py`, `og_server_config.json` | same | Helpers and og2 config |
| `strategy_loop.py`, `run_pipeline.py`, `config.json`, `configftmo.example.json`, `checksums.json` | same | Local edits that were not committed (8080 to 8090 for the pipeline, longer /health wait) |
| `scripts/startup/Start-FxjefeStack*.ps1` | `~/Documents/FXJEFE_Project/startup` | Sign-in autostart: two MT5 terminals, then the server in a restart loop |
| `mql5/Experts/G-Top777Amen_suffix.mq5` | Eightcap terminal `MQL5/Experts` | Live trading EA (converted from UTF-16 to UTF-8) |
| `mql5/Experts/GenerateFeatures333_eightcap*.mq5` | same | Feature generator EA (base, `_bars`, `_bars_v2`) |

Not found as source: a Flask server, an LSTM predict loop, any ZMQ code, and
`Predict333.mq5` (only `Predict333.ex5` is in the terminal folder). The
server is stdlib `ThreadingHTTPServer` serving sklearn `.pkl` models from
`models_live`.

## The path today

1. **GenerateFeatures333_eightcap(_bars)** runs on `EventSetTimer(max(10, TimerSeconds))`,
   default 60 s. Each round computes 27 indicators for 9 symbols and replaces
   `Common\Files\<broker>\FXJEFE_Features.csv` (write tmp, then `FileMove`).
2. **G-Top777Amen_suffix** runs on `EventSetTimer(60)`. In `OnTimer` it loops
   over every pair, serially:
   - opens and reads the whole `FXJEFE_Features.csv` to find that pair's row,
   - `WebRequest POST AI_API_URL` (`127.0.0.1:8080/predict`, 10 s timeout),
   - `WebRequest POST LTDM_API_URL` (`127.0.0.1:8080/ltdm/predict`, 10 s timeout),
   - applies `ConfidenceThreshold` (0.60), local filters, then sends the order.
   `FetchSentiment` also calls `127.0.0.1:8081/sentiment` when indicators are
   computed in the EA (`UseCSVIndicators=false`).
3. **ai_server_golden_ltdmfix.py** answers both endpoints. Each request runs
   every model under one global lock, building a pandas DataFrame per model,
   then returns a consensus (gate 0.77 from `config.json`). It replies with
   HTTP/1.1 keep-alive (the "ltdmfix", so MT5 can reuse the pooled socket).

## Why this is far above 200 ms

- **Timers dominate.** Features are at most 60 s fresh when written, and G-Top
  only looks every 60 s, out of phase with the generator. A price move can
  wait up to about 120 s before a signal is even requested. The 10 s floor in
  the generator still leaves seconds, not milliseconds.
- **CSV handoff.** Every pair re-reads the full CSV from disk each round.
- **Serial HTTP.** Two blocking WebRequests per pair, nine pairs, one after
  another, so the last pair waits for all the earlier round trips.
- **Server lock.** One lock across all models serializes concurrent requests.
- **Port collision risk.** `config.json` now says 8090 and the server's
  default is 8090, but the autostart passes `--port 8080` explicitly, which
  is the port G-Top trades on.

Getting under 200 ms needs an event-driven path (OnTick or a push such as
ZMQ PUB/SUB from the server) instead of two 60 s timers and a CSV file. That
change is not part of this snapshot.

## Redactions

- `G-Top777Amen_suffix.mq5`: the hard-coded `SecurityKey` value is replaced
  with `REDACTED_SET_LOCALLY` in both places it appears (the input default and
  `CheckSecurityKey`). Set your own value locally before compiling.
- `Start-FxjefeStack*.ps1`: the MT5 account number in a comment is removed.

## Known test change

In user_documents_fxjefe_project, `tests/test_run_pipeline.py::ContractTests::test_paper_does_not_send_and_live_does_after_gate`
fails with the local `strategy_loop.py` (live mode sent 0 orders). Five other
tests already fail on `main` in a Linux checkout.
