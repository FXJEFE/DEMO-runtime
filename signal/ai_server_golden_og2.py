#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OG golden server v2: server-side OG features for xgb_6 and avg_9feat, OG class maps from a file.

New file. ai_server_golden.py and ai_server_golden_og.py are not touched (this one imports
og's loader, class-map parser, per-model predictor and renderer).

Config: og_server_config.json (NOT config.json) carries AVG9_CLASS_MAP, XGB6_CLASS_MAP,
golden_weights and min_confidence_threshold. Every value is logged with its source.
Class meaning for avg_9feat and xgb_6 is the user's decision (2026-12-08): column 0 = sell,
1 = hold, 2 = buy.

Features:
  xgb_6 and avg_9feat are fed SERVER-computed features: bars are pulled read-only from the
  Eightcap terminal (MetaTrader5, initialize(path=...), Eightcap account verified), for the
  request's symbol (.i suffix resolved) and timeframe (M15 when the EA sends none, as G-Top
  does). price, atr, ema_diff, rsi, macd_diff, vwap, price_vwap_diff, bb_position use the
  formulas of saturnsync mt5_generate_features.py, copied verbatim (helper bodies and the
  column lines). garch_vol uses garch_async.garch_vol_sync, copied verbatim, on the log
  returns of close with window=100 (garch_vol_from_close_df's input). If `arch` is missing
  or the fit fails (garch_vol_sync returns its 0.0 failure value), garch is UNAVAILABLE and
  the models that need it abstain; the reason is logged and returned.
  rf_28 keeps using the features the EA sent.
Bars: 2000 bars from position 0 (as the generator and the EA's shift-0 indicators do).
A model missing a feature abstains; nothing is zero-filled. Blend, gate, stop and reply
formats are those of ai_server_golden_og. No orders are ever sent. Port 8080 is refused.
"""
from __future__ import annotations

import argparse
import json
import logging
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import numpy as np
import pandas as pd

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import ai_server_golden_og as og  # noqa: E402
from symbol_resolver import pick_symbol  # noqa: E402

log = logging.getLogger("fxjefe.golden_og2")

try:
    from arch import arch_model
except Exception:  # arch missing: garch is unavailable, models needing it abstain
    arch_model = None

MT5_PATH = r"C:\Program Files\MetaTrader 5\terminal64.exe"
HISTORY_BARS = 2000
DEFAULT_TIMEFRAME = "M15"
TF_NAMES = {"M1": "TIMEFRAME_M1", "M5": "TIMEFRAME_M5", "M15": "TIMEFRAME_M15", "M30": "TIMEFRAME_M30",
            "H1": "TIMEFRAME_H1", "H4": "TIMEFRAME_H4", "D1": "TIMEFRAME_D1"}
SERVER_FEATURE_MODELS = ("xgb_6", "avg_9feat")
SERVER_FEATURES = ["price", "atr", "ema_diff", "rsi", "garch_vol", "macd_diff", "vwap", "price_vwap_diff",
                   "bb_position"]


# ---- verbatim from saturnsync mt5_generate_features.py -------------------------------------
def calc_rsi(series: pd.Series, period: int = 14) -> pd.Series:
    delta = series.diff()
    gain = delta.where(delta > 0, 0.0).rolling(period, min_periods=1).mean()
    loss = (-delta.where(delta < 0, 0.0)).rolling(period, min_periods=1).mean()
    rs = gain / loss.replace(0, np.nan)
    return (100 - 100 / (1 + rs)).fillna(50.0)


def calc_ema(series: pd.Series, span: int) -> pd.Series:
    return series.ewm(span=span, adjust=False).mean()


def calc_atr(high: pd.Series, low: pd.Series, close: pd.Series, period: int = 14) -> pd.Series:
    tr = pd.concat([
        high - low,
        (high - close.shift(1)).abs(),
        (low - close.shift(1)).abs()
    ], axis=1).max(axis=1)
    return tr.rolling(period, min_periods=1).mean()


def calc_bb_position(close: pd.Series, period: int = 20) -> pd.Series:
    sma = close.rolling(period, min_periods=1).mean()
    std = close.rolling(period, min_periods=1).std().replace(0, np.nan)
    return ((close - sma) / (2 * std) + 0.5).fillna(0.5)
# ---- end verbatim ---------------------------------------------------------------------------


# ---- verbatim from garch_async.py (project copy), arch import moved to module level --------
def garch_vol_sync(returns, window=100, scale=100.0) -> float:
    if arch_model is None:
        return 0.0
    try:
        if isinstance(returns, pd.Series):
            r = returns.astype(float).replace([np.inf, -np.inf], np.nan).dropna()
        else:
            r = pd.Series(np.asarray(returns, dtype=float)).replace([np.inf, -np.inf], np.nan).dropna()
        if len(r) < max(20, window // 5):
            return 0.0
        res = arch_model(r.iloc[-window:] * scale, vol="Garch", p=1, q=1, mean="Zero", rescale=False).fit(disp="off", show_warning=False)
        vol = float(res.conditional_volatility.iloc[-1]) / scale
        return float(vol) if np.isfinite(vol) and vol >= 0 else 0.0
    except Exception:
        return 0.0
# ---- end verbatim ---------------------------------------------------------------------------


def compute_og_features(rates: pd.DataFrame) -> Tuple[Dict[str, float], Optional[str]]:
    """OG features for the LAST bar of `rates`. Returns (features, garch_problem or None).

    Column lines are the generator's (compute_features_for_symbol); garch is left out of the
    dict when unavailable so the models that need it abstain instead of reading a fake 0.0.
    """
    df = pd.DataFrame(rates).copy()
    h, l, c, v = df['high'], df['low'], df['close'], df['tick_volume'].astype(float)
    atr_series = calc_atr(h, l, c, 14)
    ema_fast = calc_ema(c, 12)
    ema_slow = calc_ema(c, 26)
    df['price'] = c
    df['atr'] = atr_series
    df['ema_diff'] = ema_fast - ema_slow
    df['rsi'] = calc_rsi(c, 14)
    macd_fast = calc_ema(c, 12)
    macd_slow = calc_ema(c, 26)
    macd_signal = calc_ema(macd_fast - macd_slow, 9)
    df['macd_diff'] = (macd_fast - macd_slow) - macd_signal
    vwap_cum_vol = v.cumsum()
    df['vwap'] = (c * v).cumsum() / vwap_cum_vol.replace(0, np.nan)
    df['vwap'] = df['vwap'].fillna(c)
    df['price_vwap_diff'] = c - df['vwap']
    df['bb_position'] = calc_bb_position(c, 20)
    last = df.iloc[-1]
    feats = {k: float(last[k]) for k in ("price", "atr", "ema_diff", "rsi", "macd_diff", "vwap",
                                         "price_vwap_diff", "bb_position")}
    problem = None
    if arch_model is None:
        problem = "arch package is not installed in this Python"
    else:
        rets = np.log(c / c.shift(1)).replace([np.inf, -np.inf], np.nan).dropna()
        g = garch_vol_sync(rets, window=100)
        if g == 0.0:
            problem = "garch_vol_sync returned its 0.0 failure value (fit failed or too few returns)"
        else:
            feats["garch_vol"] = float(g)
    return feats, problem


class Mt5Source(object):
    """Read-only bar source: initialize(path=Eightcap), verify the account, copy_rates only."""

    def __init__(self, path: str = MT5_PATH):
        self.path = path
        self.lock = threading.Lock()
        self.mt5: Any = None
        self.error: Optional[str] = None

    def _attach(self) -> bool:
        if self.mt5 is not None:
            return True
        try:
            import MetaTrader5 as mt5
        except Exception as exc:
            self.error = "MetaTrader5 package missing ({0})".format(exc.__class__.__name__)
            return False
        if not mt5.initialize(path=self.path):
            self.error = "mt5.initialize failed: {0}".format(mt5.last_error())
            return False
        info = mt5.account_info()
        server = str(getattr(info, "server", "") or "")
        if not server.lower().startswith("eightcap"):
            self.error = "attached terminal is not Eightcap (server={0!r}); refusing".format(server)
            mt5.shutdown()
            return False
        log.info("MT5 attached read-only: account %s on %s via %s", getattr(info, "login", "?"), server, self.path)
        self.mt5 = mt5
        return True

    def bars(self, symbol: str, timeframe: str) -> Tuple[Optional[pd.DataFrame], Optional[str], Optional[str]]:
        """(rates, broker_symbol, problem)"""
        with self.lock:
            if not self._attach():
                return None, None, self.error
            mt5 = self.mt5
            tf_name = TF_NAMES.get(str(timeframe).upper())
            tf = getattr(mt5, tf_name, None) if tf_name else None
            if tf is None:
                return None, None, "unknown timeframe {0!r}".format(timeframe)
            try:
                names = [s.name for s in (mt5.symbols_get() or ())]
                broker = pick_symbol(symbol, names)
                if broker is None:
                    return None, None, "symbol {0!r} not found at the broker".format(symbol)
                rates = mt5.copy_rates_from_pos(broker, tf, 0, HISTORY_BARS)
            except Exception as exc:
                return None, None, "terminal error {0}".format(exc.__class__.__name__)
            if rates is None or len(rates) < 50:
                return None, broker, "not enough bars for {0} {1}".format(broker, timeframe)
            return pd.DataFrame(rates), broker, None

    def close(self) -> None:
        if self.mt5 is not None:
            self.mt5.shutdown()
            self.mt5 = None


def server_features(source: Any, symbol: str, timeframe: Optional[str]) -> Dict[str, Any]:
    """{'features': {...}|None, 'problem': str|None, 'garch_problem': str|None, 'symbol', 'timeframe'}"""
    tf = (timeframe or DEFAULT_TIMEFRAME)
    out: Dict[str, Any] = {"features": None, "problem": None, "garch_problem": None, "broker_symbol": None,
                           "timeframe": tf}
    if not symbol:
        out["problem"] = "request has no symbol"
        return out
    rates, broker, problem = source.bars(symbol, tf)
    out["broker_symbol"] = broker
    if problem:
        out["problem"] = problem
        return out
    feats, garch_problem = compute_og_features(rates)
    out["features"] = feats
    out["garch_problem"] = garch_problem
    return out


def blend2(entries: List[Dict[str, Any]], ea_features: Dict[str, Any], server: Dict[str, Any],
           gate: float) -> Dict[str, Any]:
    """Same blend as og.blend, but xgb_6 / avg_9feat read the server features."""
    results = []
    for e in entries:
        if e["name"] in SERVER_FEATURE_MODELS and not e["abstain"]:
            if server["features"] is None:
                results.append({"model": e["name"], "signal": "abstain",
                                "reason": "server features unavailable: {0}".format(server["problem"])})
                continue
            if "garch_vol" in e["features"] and "garch_vol" not in server["features"]:
                results.append({"model": e["name"], "signal": "abstain",
                                "reason": "garch unavailable: {0}".format(server["garch_problem"])})
                continue
            results.append(og.model_proba(e, server["features"]))
        else:
            results.append(og.model_proba(e, ea_features))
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
            best = max(og.SIGNALS, key=lambda s: r["proba"][s])
            votes.append({"model": r["model"], "signal": best, "confidence": round(r["proba"][best], 4),
                          "weight": r["weight"], "proba": {s: round(p, 4) for s, p in r["proba"].items()}})
        else:
            votes.append(dict(r))
    out["votes"] = votes
    out["abstained"] = [v["model"] for v in votes if v["signal"] == "abstain"]
    if not voters or total <= 0:
        out["reason"] = "no model is allowed to vote on this request"
        return out
    mix = {s: sum(r["weight"] * r["proba"][s] for r in voters) for s in og.SIGNALS}
    side = max(og.SIGNALS, key=lambda s: mix[s])
    out["blend"] = {s: round(p, 4) for s, p in mix.items()}
    out["confidence"] = round(mix[side], 4)
    if side == "hold":
        out["reason"] = "blend says hold"
        return out
    if mix[side] < gate:
        out["reason"] = "blend says {0} but confidence {1:.3f} < gate {2}".format(side, mix[side], gate)
        return out
    price = og._number(ea_features.get("price")) or og._number((server["features"] or {}).get("price")) or 0.0
    atr = og._number(ea_features.get("atr")) or og._number((server["features"] or {}).get("atr")) or 0.0
    if price <= 0 or atr <= 0:
        out["reason"] = "no price/atr for a stop"
        return out
    out["signal"] = side
    out["stop_loss"] = price - og.STOP_ATR_MULT * atr if side == "buy" else price + og.STOP_ATR_MULT * atr
    out["reason"] = "weighted blend"
    return out


def load_og_config(path: Path) -> Dict[str, Any]:
    with open(path, "r", encoding="utf-8") as fh:
        cfg = json.load(fh)
    src = path.name
    for key in ("AVG9_CLASS_MAP", "XGB6_CLASS_MAP"):
        log.info("config %s = %r (source: %s)", key, cfg.get(key), src)
    for name, w in (cfg.get("golden_weights") or {}).items():
        log.info("config golden_weights.%s = %r (source: %s)", name, w, src)
    log.info("config min_confidence_threshold = %r (source: %s; copied from config.json)",
             cfg.get("min_confidence_threshold"), src)
    return cfg


def make_handler(entries: List[Dict[str, Any]], gate: float, source: Any):
    lock = threading.Lock()

    class Handler(BaseHTTPRequestHandler):
        def _send(self, code: int, payload: dict, spaced: bool = True) -> None:
            body = og.render(payload, spaced)
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self) -> None:  # noqa: N802
            if self.path.split("?", 1)[0] == "/health":
                self._send(200, {
                    "status": "running", "server": "ai_server_golden_og2", "gate": gate,
                    "server_side_features_for": list(SERVER_FEATURE_MODELS), "arch_installed": arch_model is not None,
                    "models": [{"model": e["name"], "file": e["file"], "loaded": e["model"] is not None,
                                "votes": e["abstain"] is None and e["model"] is not None,
                                "abstain_reason": e["abstain"], "weight": e["weight"],
                                "columns": e["columns"]} for e in entries]})
                return
            self._send(404, {"status": "not_found"})

        def do_POST(self) -> None:  # noqa: N802
            path = self.path.split("?", 1)[0]
            length = int(self.headers.get("Content-Length") or 0)
            raw = self.rfile.read(length) if length else b""
            if path != "/predict":
                self._send(404, {"status": "not_found"})
                return
            raw = raw.rstrip(b"\x00").strip()
            try:
                payload = json.loads(raw.decode("utf-8") or "{}")
            except ValueError:
                payload = None
            if not isinstance(payload, dict):
                self._send(400, {"signal": "hold", "confidence": 0.0, "reason": "bad json"})
                return
            spaced = "timeframe" in payload
            ea_features = payload.get("features") if isinstance(payload.get("features"), dict) else payload
            with lock:
                server = server_features(source, str(payload.get("symbol") or ""), payload.get("timeframe"))
                result = blend2(entries, ea_features, server, gate)
            sf = server["features"]
            log.info("server features %s %s (broker %s): %s | garch: %s", payload.get("symbol"), server["timeframe"],
                     server["broker_symbol"],
                     json.dumps({k: round(v, 8) for k, v in sf.items()}) if sf else "none ({0})".format(server["problem"]),
                     server["garch_problem"] or ("ok" if sf else "n/a"))
            for v in result["votes"]:
                if v["signal"] == "abstain":
                    log.info("abstain %s: %s", v["model"], v.get("reason"))
            result["og_features"] = {k: round(v, 8) for k, v in sf.items()} if sf else None
            result["og_features_note"] = server["problem"] or server["garch_problem"]
            result.update({"symbol": payload.get("symbol"), "timeframe": payload.get("timeframe"),
                           "sentiment": "neutral", "endpoint": path})
            log.info("predict %s %s -> %s conf=%s voters=%s abstained=%s (%s)", result["symbol"],
                     server["timeframe"], result["signal"], result["confidence"], result["n_models"],
                     result["abstained"], result.get("reason"))
            self._send(200, result, spaced)

        def log_message(self, fmt: str, *args) -> None:
            return

    return Handler


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description="FXJEFE golden OG server v2 (server-side OG features)")
    ap.add_argument("--models-dir", required=True)
    ap.add_argument("--og-config", default=str(HERE / "og_server_config.json"))
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8092)
    ap.add_argument("--mt5-path", default=MT5_PATH)
    ap.add_argument("--log-file", default=None)
    args = ap.parse_args(argv)
    handlers: List[logging.Handler] = [logging.StreamHandler()]
    if args.log_file:
        handlers.append(logging.FileHandler(args.log_file, encoding="utf-8"))
    logging.basicConfig(level=logging.INFO, format="%(asctime)s [GOLDEN-OG2] %(levelname)s %(message)s", handlers=handlers)
    logging.getLogger("fxjefe.golden_og").setLevel(logging.INFO)
    if args.port in og.FORBIDDEN_PORTS:
        log.error("port %s is refused: live EAs send real orders there", args.port)
        return 2
    cfg = load_og_config(Path(args.og_config))
    gate = float(cfg.get("min_confidence_threshold", og.DEFAULT_GATE))
    if arch_model is None:
        log.warning("arch is NOT installed: garch_vol unavailable, xgb_6 and avg_9feat will abstain")
    entries = og.load_models(Path(args.models_dir), cfg)
    log.info("models_dir=%s gate=%s voting=%s abstaining=%s", args.models_dir, gate,
             [e["name"] for e in entries if e["model"] is not None and not e["abstain"]],
             {e["name"]: e["abstain"] for e in entries if e["abstain"]})
    source = Mt5Source(args.mt5_path)
    server = ThreadingHTTPServer((args.host, args.port), make_handler(entries, gate, source))
    print("golden OG2 server listening on {0}:{1}".format(args.host, args.port), flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
        source.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
