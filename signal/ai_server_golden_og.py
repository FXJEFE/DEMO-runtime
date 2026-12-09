#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OG golden server: a separate copy of ai_server_golden.py that serves the OG models.

The original ai_server_golden.py is not touched. This file reads the three OG
artifacts from models_og (xgb_6, avg_9feat, rf_28) and blends the models that are
allowed to vote by their golden_weights from config.json, against the confidence
gate (min_confidence_threshold, 0.77).

Who votes:
  rf_28     self-describing: classes_ = [-1, 0, 1] = sell/hold/buy. Always allowed.
  avg_9feat classes_ = [0, 1, 2] and nothing in the file or the training script says
            which is sell or buy. It votes ONLY if config.json carries AVG9_CLASS_MAP.
  xgb_6     JSON booster, 3 softprob columns, no class labels stored. It votes ONLY if
            config.json carries XGB6_CLASS_MAP.
A map is one explicit string in config.json: three signals in class-index order,
e.g. "sell,hold,buy" means column 0=sell, 1=hold, 2=buy. Unset = the model abstains
and every request logs that it abstained and why. There is no default and no
environment override.

A model missing any of its features abstains (nothing is zero-filled). Blend:
weights of the voting models are renormalised to sum to 1 (xgb_6 0.35 + rf_28 0.25
-> 0.35/0.60 and 0.25/0.60 when both vote; rf_28 alone -> 1.0). The class with the
highest blended probability is the signal; buy/sell needs blended probability >= gate.
stop_loss = price -/+ 1.5 * atr. This process never sends orders. Default port 8091;
port 8080 is refused (live EAs send real orders to whatever answers there).
"""
from __future__ import annotations

import argparse
import json
import logging
import math
import sys
import threading
import warnings
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any, Dict, List, Optional

log = logging.getLogger("fxjefe.golden_og")

SIGNALS = ("sell", "hold", "buy")
STOP_ATR_MULT = 1.5
DEFAULT_GATE = 0.77
DEFAULT_PORT = 8091
FORBIDDEN_PORTS = (8080,)
LTDM_PATH = "/ltdm/predict"

# name -> (file in models_og, kind, config key holding its class map or None)
REGISTRY = {
    "xgb_6": ("xgboost_model (1).json", "xgb_json", "XGB6_CLASS_MAP"),
    "avg_9feat": ("my_model (5).pkl", "sklearn", "AVG9_CLASS_MAP"),
    "rf_28": ("my_model (8).pkl", "sklearn", None),
}


def parse_class_map(value: Any, key: str) -> List[str]:
    """One explicit string, three distinct signals in class-index order."""
    if not isinstance(value, str):
        raise ValueError("{0} must be a single string like 'sell,hold,buy', got {1!r}".format(key, value))
    parts = [p.strip().lower() for p in value.split(",")]
    if sorted(parts) != sorted(SIGNALS):
        raise ValueError("{0}={1!r} must name sell, hold and buy exactly once each".format(key, value))
    return parts


def load_models(models_dir: Path, config: Dict[str, Any]) -> List[Dict[str, Any]]:
    """Load the registry artifacts. Every entry is returned, voting or not."""
    entries: List[Dict[str, Any]] = []
    weights = config.get("golden_weights") or {}
    for name, (fname, kind, map_key) in REGISTRY.items():
        entry: Dict[str, Any] = {"name": name, "file": fname, "kind": kind, "model": None, "features": [],
                                 "columns": None, "abstain": None, "weight": weights.get(name)}
        path = models_dir / fname
        try:
            if kind == "xgb_json":
                import xgboost as xgb
                model = xgb.Booster()
                model.load_model(str(path))
                entry["features"] = [str(n) for n in (model.feature_names or [])]
                if not entry["features"]:
                    raise ValueError("booster has no feature names")
            else:
                import joblib
                with warnings.catch_warnings():
                    warnings.simplefilter("ignore")
                    model = joblib.load(path)
                entry["features"] = [str(n) for n in model.feature_names_in_]
            entry["model"] = model
        except Exception as exc:  # file missing, unreadable, wrong type
            entry["abstain"] = "load failed ({0})".format(exc.__class__.__name__)
            log.warning("%s: %s -> abstains", name, entry["abstain"])
            entries.append(entry)
            continue
        # which probability column is sell / hold / buy
        try:
            if map_key:
                if config.get(map_key) in (None, ""):
                    entry["abstain"] = "{0} not set in config.json (class meaning unproven)".format(map_key)
                else:
                    entry["columns"] = parse_class_map(config[map_key], map_key)
            else:
                labels = [int(c) for c in model.classes_]
                if sorted(labels) != [-1, 0, 1]:
                    entry["abstain"] = "classes_ {0} are not -1/0/1".format(labels)
                else:
                    entry["columns"] = [{-1: "sell", 0: "hold", 1: "buy"}[l] for l in labels]
        except ValueError as exc:
            entry["abstain"] = "bad class map: {0}".format(exc)
        if entry["abstain"] is None and not isinstance(weights.get(name), (int, float)):
            entry["abstain"] = "no golden_weights entry"
        if entry["abstain"]:
            log.warning("%s: ABSTAINING: %s", name, entry["abstain"])
        else:
            log.info("%s: votes, features=%d columns=%s weight=%s", name, len(entry["features"]),
                     entry["columns"], weights.get(name))
        entries.append(entry)
    return entries


def _number(v: Any) -> Optional[float]:
    try:
        f = float(v)
    except (TypeError, ValueError):
        return None
    return f if math.isfinite(f) else None


def model_proba(entry: Dict[str, Any], features: Dict[str, Any]) -> Dict[str, Any]:
    """{'sell','hold','buy'} probabilities, or an abstention with its reason."""
    if entry["abstain"]:
        return {"model": entry["name"], "signal": "abstain", "reason": entry["abstain"]}
    missing = [n for n in entry["features"] if _number(features.get(n)) is None]
    if missing:
        return {"model": entry["name"], "signal": "abstain", "reason": "missing features",
                "missing": missing[:10]}
    names = entry["features"]
    row = [[float(features[n]) for n in names]]
    try:
        if entry["kind"] == "xgb_json":
            import xgboost as xgb
            raw = entry["model"].predict(xgb.DMatrix(row, feature_names=names))[0]
        else:
            import pandas as pd
            raw = entry["model"].predict_proba(pd.DataFrame(row, columns=names))[0]
    except Exception as exc:
        return {"model": entry["name"], "signal": "abstain", "reason": "predict failed: {0}".format(exc.__class__.__name__)}
    proba = {s: 0.0 for s in SIGNALS}
    for col, p in zip(entry["columns"], raw):
        proba[col] += float(p)
    return {"model": entry["name"], "signal": "vote", "proba": proba}


def blend(entries: List[Dict[str, Any]], features: Dict[str, Any], gate: float) -> Dict[str, Any]:
    results = [model_proba(e, features) for e in entries]
    by_name = {e["name"]: e for e in entries}
    voters = [r for r in results if r["signal"] == "vote"]
    out: Dict[str, Any] = {"signal": "hold", "confidence": 0.0, "n_models": len(voters), "stop_loss": None,
                           "gate": gate, "n_loaded": sum(1 for e in entries if e["model"] is not None)}
    total = sum(float(by_name[r["model"]]["weight"]) for r in voters)
    votes = []
    for r in results:
        if r["signal"] == "vote":
            w = float(by_name[r["model"]]["weight"]) / total
            r["weight"] = round(w, 4)
            best = max(SIGNALS, key=lambda s: r["proba"][s])
            votes.append({"model": r["model"], "signal": best, "confidence": round(r["proba"][best], 4),
                          "weight": r["weight"], "proba": {s: round(p, 4) for s, p in r["proba"].items()}})
        else:
            log.info("abstain %s: %s", r["model"], r["reason"])
            votes.append(dict(r))
    out["votes"] = votes
    out["abstained"] = [v["model"] for v in votes if v["signal"] == "abstain"]
    if not voters or total <= 0:
        out["reason"] = "no model is allowed to vote on this request"
        return out
    mix = {s: sum(r["weight"] * r["proba"][s] for r in voters) for s in SIGNALS}
    side = max(SIGNALS, key=lambda s: mix[s])
    out["blend"] = {s: round(p, 4) for s, p in mix.items()}
    out["confidence"] = round(mix[side], 4)
    if side == "hold":
        out["reason"] = "blend says hold"
        return out
    if mix[side] < gate:
        out["reason"] = "blend says {0} but confidence {1:.3f} < gate {2}".format(side, mix[side], gate)
        return out
    price = _number(features.get("price")) or 0.0
    atr = _number(features.get("atr")) or 0.0
    if price <= 0 or atr <= 0:
        out["reason"] = "no price/atr for a stop"
        return out
    out["signal"] = side
    out["stop_loss"] = price - STOP_ATR_MULT * atr if side == "buy" else price + STOP_ATR_MULT * atr
    out["reason"] = "weighted blend"
    return out


def render(payload: Dict[str, Any], spaced: bool) -> bytes:
    """Same EA-parser formats as ai_server_golden.render (G-Top777Amen no space, Predict333 one space)."""
    separators = (", ", ": ") if spaced else (",", ":")
    return json.dumps(payload, separators=separators).encode("utf-8")


def make_handler(entries: List[Dict[str, Any]], gate: float):
    lock = threading.Lock()

    class Handler(BaseHTTPRequestHandler):
        def _send(self, code: int, payload: dict, spaced: bool = True) -> None:
            body = render(payload, spaced)
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self) -> None:  # noqa: N802
            if self.path.split("?", 1)[0] == "/health":
                self._send(200, {
                    "status": "running", "server": "ai_server_golden_og", "gate": gate,
                    "models": [{"model": e["name"], "file": e["file"], "loaded": e["model"] is not None,
                                "votes": e["abstain"] is None and e["model"] is not None,
                                "abstain_reason": e["abstain"], "weight": e["weight"]} for e in entries]})
                return
            self._send(404, {"status": "not_found"})

        def do_POST(self) -> None:  # noqa: N802
            path = self.path.split("?", 1)[0]
            length = int(self.headers.get("Content-Length") or 0)
            raw = self.rfile.read(length) if length else b""
            if path not in ("/predict", LTDM_PATH):
                self._send(404, {"status": "not_found"})
                return
            raw = raw.rstrip(b"\x00").strip()  # MQL5 StringToCharArray adds a NUL
            try:
                payload = json.loads(raw.decode("utf-8") or "{}")
            except ValueError:
                payload = None
            if not isinstance(payload, dict):
                self._send(400, {"signal": "hold", "confidence": 0.0, "reason": "bad json"})
                return
            spaced = "timeframe" in payload  # Predict333 always sends timeframe
            features = payload.get("features") if isinstance(payload.get("features"), dict) else payload
            with lock:
                result = blend([] if path == LTDM_PATH else entries, features, gate)
            if path == LTDM_PATH:
                result["reason"] = "no ltdm models in the OG server"
            result.update({"symbol": payload.get("symbol"), "timeframe": payload.get("timeframe"),
                           "sentiment": "neutral", "endpoint": path})
            log.info("predict %s %s %s -> %s conf=%s voters=%s abstained=%s (%s)", path, result["symbol"],
                     result["timeframe"], result["signal"], result["confidence"], result["n_models"],
                     result.get("abstained"), result.get("reason"))
            self._send(200, result, spaced)

        def log_message(self, fmt: str, *args) -> None:
            return

    return Handler


def main(argv=None) -> int:
    here = Path(__file__).resolve().parent
    ap = argparse.ArgumentParser(description="FXJEFE golden server on the OG models (separate copy)")
    ap.add_argument("--models-dir", required=True, help="folder with the OG models (models_og)")
    ap.add_argument("--config", default=str(here / "config.json"))
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=DEFAULT_PORT)
    ap.add_argument("--log-file", default=None)
    args = ap.parse_args(argv)
    handlers: List[logging.Handler] = [logging.StreamHandler()]
    if args.log_file:
        handlers.append(logging.FileHandler(args.log_file, encoding="utf-8"))
    logging.basicConfig(level=logging.INFO, format="%(asctime)s [GOLDEN-OG] %(levelname)s %(message)s", handlers=handlers)
    if args.port in FORBIDDEN_PORTS:
        log.error("port %s is refused: live EAs send real orders there", args.port)
        return 2
    with open(args.config, "r", encoding="utf-8") as fh:
        config = json.load(fh)
    try:
        gate = float(config.get("min_confidence_threshold", DEFAULT_GATE))
    except (TypeError, ValueError):
        gate = DEFAULT_GATE
    entries = load_models(Path(args.models_dir), config)
    log.info("config=%s models_dir=%s gate=%s voting=%s abstaining=%s", args.config, args.models_dir, gate,
             [e["name"] for e in entries if e["model"] is not None and not e["abstain"]],
             {e["name"]: e["abstain"] for e in entries if e["abstain"]})
    server = ThreadingHTTPServer((args.host, args.port), make_handler(entries, gate))
    print("golden OG server listening on {0}:{1}".format(args.host, args.port), flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
