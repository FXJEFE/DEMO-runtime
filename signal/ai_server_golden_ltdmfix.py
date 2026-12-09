#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Golden HTTP server: /health and /predict with named-feature model consensus.

Models: every *.pkl in FXJEFE_LIVE_MODELS_DIR (default PROJECT_ROOT/models_live)
that exposes feature_names_in_ and classes drawn from {-1, 0, 1}
(training labels: 1=buy, 0=hold, -1=sell). Each model is fed its own features by
name, in its own order. A model missing any of its features abstains; nothing is
zero-filled.

Consensus: buy/sell only when every model that received all its features votes
the same direction and the mean confidence of those votes is at least
min_confidence_threshold (default 0.77). No eligible model means hold.
stop_loss = price -/+ 1.5 * atr for buy/sell.

Endpoints: POST /predict (all models), POST /ltdm/predict (ltdm models only),
GET /health. Replies are formatted for the EAs' string parsers (see render()).
Features come from the request as sent by the caller (EA or pipeline).

This process does not send orders.
"""
from __future__ import annotations

import argparse
import json
import logging
import os
import sys
import threading
import warnings
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any, Dict, List, Optional

try:
    import onnxruntime  # noqa: F401
    HAS_ONNX = True
except Exception:
    onnxruntime = None
    HAS_ONNX = False

try:
    import joblib
    HAS_JOBLIB = True
except Exception:
    joblib = None
    HAS_JOBLIB = False

sys.path.insert(0, str(Path(__file__).resolve().parent))
from symbol_resolver import base_symbol  # noqa: E402

log = logging.getLogger("fxjefe.golden")

LABEL_TO_SIGNAL = {-1: "sell", 0: "hold", 1: "buy"}
STOP_ATR_MULT = 1.5
DEFAULT_GATE = 0.77
# Not 8080: live EAs (G-Top777Amen) send real orders on whatever answers 127.0.0.1:8080/predict.
DEFAULT_PORT = 8090


def load_models(models_dir: Path) -> List[Dict[str, Any]]:
    """Load every usable named-feature classifier in models_dir."""
    loaded: List[Dict[str, Any]] = []
    if not HAS_JOBLIB:
        log.warning("joblib is not installed; no models loaded")
        return loaded
    if not models_dir.is_dir():
        log.warning("models dir not found: %s", models_dir)
        return loaded
    for path in sorted(models_dir.glob("*.pkl")):
        try:
            with warnings.catch_warnings(record=True) as caught:
                warnings.simplefilter("always")
                model = joblib.load(path)
            version_warnings = [str(w.message) for w in caught if "version" in str(w.message).lower()]
        except Exception as exc:
            log.warning("skip %s: load failed (%s)", path.name, exc.__class__.__name__)
            continue
        names = getattr(model, "feature_names_in_", None)
        classes = getattr(model, "classes_", None)
        if names is None or classes is None or not hasattr(model, "predict_proba"):
            log.warning("skip %s: no feature names, classes or predict_proba", path.name)
            continue
        try:
            labels = [int(c) for c in classes]
        except (TypeError, ValueError):
            log.warning("skip %s: classes are not integers %s", path.name, list(classes))
            continue
        if not set(labels) <= set(LABEL_TO_SIGNAL):
            log.warning("skip %s: classes %s are not the -1/0/1 training labels", path.name, labels)
            continue
        if version_warnings:
            log.warning("%s: %s", path.name, version_warnings[0][:160])
        loaded.append({
            "name": path.name,
            "model": model,
            "features": [str(n) for n in names],
            "labels": labels,
        })
        log.info("loaded %s features=%s classes=%s", path.name, len(names), labels)
    return loaded


def vote(entry: Dict[str, Any], features: Dict[str, Any]) -> Dict[str, Any]:
    names = entry["features"]
    missing = [n for n in names if n not in features or features[n] is None]
    if missing:
        return {"model": entry["name"], "signal": "hold", "confidence": 0.0,
                "reason": "missing features", "missing": missing[:10]}
    try:
        import pandas as pd
        row = pd.DataFrame([[float(features[n]) for n in names]], columns=names)
        proba = entry["model"].predict_proba(row)[0]
    except Exception as exc:
        return {"model": entry["name"], "signal": "hold", "confidence": 0.0,
                "reason": "predict failed: {0}".format(exc.__class__.__name__)}
    best = int(max(range(len(proba)), key=lambda i: proba[i]))
    label = entry["labels"][best]
    return {
        "model": entry["name"],
        "signal": LABEL_TO_SIGNAL[label],
        "confidence": float(proba[best]),
        "proba": {LABEL_TO_SIGNAL[l]: round(float(p), 4) for l, p in zip(entry["labels"], proba)},
    }


def consensus(models: List[Dict[str, Any]], features: Dict[str, Any], gate: float) -> Dict[str, Any]:
    """Consensus among the models that received every feature they need.

    A model missing any feature abstains (it is never fed a padded row and never
    blocks the others). With EA-supplied features, a request that carries only
    some names is decided by the models those names fully cover.
    """
    votes = [vote(entry, features) for entry in models]
    eligible = [v for v in votes if v.get("reason") != "missing features"]
    for v in votes:
        if v.get("reason") == "missing features":
            v["signal"] = "abstain"
    out: Dict[str, Any] = {"signal": "hold", "confidence": 0.0, "n_models": len(eligible),
                           "stop_loss": None, "gate": gate, "n_loaded": len(models)}
    if not models:
        out["reason"] = "no models loaded"
        out["votes"] = votes
        return out
    if not eligible:
        out["reason"] = "no model has all its features in this request"
        out["votes"] = votes
        return out
    sides = {v["signal"] for v in eligible}
    if len(sides) != 1 or "hold" in sides:
        out["reason"] = "models do not agree on a direction"
        out["confidence"] = round(sum(v["confidence"] for v in eligible) / len(eligible), 4)
        out["votes"] = votes
        return out
    out["votes"] = votes
    side = next(iter(sides))
    confidence = sum(v["confidence"] for v in eligible) / len(eligible)
    out["confidence"] = round(confidence, 4)
    if confidence < gate:
        out["reason"] = "all models say {0} but confidence {1:.3f} < gate {2}".format(side, confidence, gate)
        return out
    price = float(features.get("price") or 0.0)
    atr = float(features.get("atr") or 0.0)
    if price <= 0 or atr <= 0:
        out["reason"] = "no price/atr for a stop"
        return out
    out["signal"] = side
    out["stop_loss"] = price - STOP_ATR_MULT * atr if side == "buy" else price + STOP_ATR_MULT * atr
    out["reason"] = "consensus"
    return out


LTDM_PATH = "/ltdm/predict"


def render(payload: Dict[str, Any], spaced: bool) -> bytes:
    """Serialize a reply so the MQL5 string parsers in the EAs can read it.

    G-Top777Amen looks for '"signal":"' (no space) and reads confidence up to '}'.
    Predict333 skips one character after '"signal":' and '"confidence":', so it
    needs '"signal": "' (one space). Top-level signal/confidence come first in
    both styles because both EAs take the first match and votes repeat those keys.
    """
    separators = (", ", ": ") if spaced else (",", ":")
    return json.dumps(payload, separators=separators).encode("utf-8")


def reply_is_spaced(payload: Dict[str, Any]) -> bool:
    # Predict333 always sends "timeframe"; G-Top777Amen never does.
    return "timeframe" in payload


def make_handler(predict_path: str, models: List[Dict[str, Any]], gate: float):
    lock = threading.Lock()  # sklearn predict is not guaranteed thread-safe across models
    ltdm_models = [m for m in models if "ltdm" in m["name"].lower()]

    class Handler(BaseHTTPRequestHandler):
        # LTDMFIX: answer as HTTP/1.1 keep-alive (every reply already carries Content-Length).
        # With the default HTTP/1.0 the socket closes after each reply; MT5 WebRequest reuses the
        # pooled connection for the EA's 2nd call (LTDM) and fails with internal code 1003.
        protocol_version = "HTTP/1.1"
        def _send(self, code: int, payload: dict, spaced: bool = True) -> None:
            body = render(payload, spaced)
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self) -> None:  # noqa: N802
            path = self.path.split("?", 1)[0]
            if path == "/health":
                self._send(200, {
                    "status": "running",
                    "onnxruntime": HAS_ONNX,
                    "joblib": HAS_JOBLIB,
                    "models": [m["name"] for m in models],
                    "gate": gate,
                })
                return
            self._send(404, {"status": "not_found"})

        def do_POST(self) -> None:  # noqa: N802
            path = self.path.split("?", 1)[0]
            length = int(self.headers.get("Content-Length") or 0)
            raw = self.rfile.read(length) if length else b""
            if path not in (predict_path, LTDM_PATH):
                self._send(404, {"status": "not_found"})
                return
            # MQL5 StringToCharArray appends a NUL terminator; JSON rejects it.
            raw = raw.rstrip(b"\x00").strip()
            try:
                payload = json.loads(raw.decode("utf-8") or "{}")
            except ValueError:
                self._send(400, {"signal": "hold", "confidence": 0.0, "reason": "bad json"})
                return
            if not isinstance(payload, dict):
                self._send(400, {"signal": "hold", "confidence": 0.0, "reason": "bad json"})
                return
            spaced = reply_is_spaced(payload)
            features = payload.get("features") if isinstance(payload.get("features"), dict) else payload
            pool = ltdm_models if path == LTDM_PATH else models
            with lock:
                result = consensus(pool, features, gate)
            result["symbol"] = payload.get("symbol")
            # EURUSD.i / EURUSD.r / EURUSDm -> EURUSD; models are symbol-agnostic, this is for logs.
            result["base_symbol"] = base_symbol(payload.get("symbol") or "")
            result["timeframe"] = payload.get("timeframe")
            result["sentiment"] = "neutral"
            result["endpoint"] = path
            log.info("predict %s %s (%s) %s -> %s conf=%s eligible=%s (%s)", path, result["symbol"],
                     result["base_symbol"], result["timeframe"], result["signal"], result["confidence"], result["n_models"],
                     result.get("reason"))
            self._send(200, result, spaced)

        def log_message(self, fmt: str, *args) -> None:
            return

    return Handler


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description="FXJEFE golden HTTP server")
    parser.add_argument("--project-dir", default=None)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=0)
    args = parser.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(asctime)s [GOLDEN] %(levelname)s %(message)s")
    port = args.port
    predict_path = "/predict"
    gate = DEFAULT_GATE
    root: Optional[Path] = None
    if args.project_dir:
        root = Path(args.project_dir)
        code_root = str(Path(__file__).resolve().parent)
        if code_root not in sys.path:
            sys.path.insert(0, code_root)
        os.environ["FXJEFE_PROJECT_DIR"] = str(root)
        from path_resolver import load_config
        cfg = load_config(root)
        if not port:
            try:
                port = int(cfg.get("api_port") or DEFAULT_PORT)
            except (TypeError, ValueError):
                port = DEFAULT_PORT
        try:
            gate = float(cfg.get("min_confidence_threshold", DEFAULT_GATE))
        except (TypeError, ValueError):
            gate = DEFAULT_GATE
    if not port:
        port = DEFAULT_PORT
    env_dir = os.environ.get("FXJEFE_LIVE_MODELS_DIR", "").strip()
    models_dir = Path(env_dir) if env_dir else ((root or Path.cwd()) / "models_live")
    models = load_models(models_dir)
    log.info("models_dir=%s loaded=%s gate=%s", models_dir, [m["name"] for m in models], gate)
    server = ThreadingHTTPServer((args.host, port), make_handler(predict_path, models, gate))
    print("golden server listening on {0}:{1} models={2}".format(args.host, port, len(models)), flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
