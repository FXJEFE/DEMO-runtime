#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""One pass over configured symbols and timeframes.

Paper mode records the decision and does not call order_send.
order_send runs in the default live mode after the FTMO gate has cleared.
Pass --paper or --dry-run to skip order_send.
"""
from __future__ import annotations

import json
import logging
import math
import urllib.error
import urllib.request
from typing import Any, Dict, List, Optional, Tuple

from feature_hash import align_feature_vector
from fxjefe_paths import TIMEFRAMES_DEFAULT, mql5_layout
from margin_precheck import guard_lot
from path_resolver import stage_main
from symbol_resolver import base_symbol, resolve_symbols

log = logging.getLogger("fxjefe.strategy")


def sentiment_score(symbol: str, ctx: Dict[str, Any]) -> Tuple[float, str]:
    """Pluggable sentiment. Neutral when no scorer is available. Never raises into paper mode."""
    fn = ctx.get("sentiment_fn")
    if fn is None:
        return 0.0, "neutral"
    try:
        value = fn(symbol)
    except Exception as exc:
        log.info("sentiment unavailable for %s (%s); using neutral", symbol, exc.__class__.__name__)
        return 0.0, "neutral"
    if isinstance(value, tuple) and len(value) == 2:
        try:
            return float(value[0]), str(value[1])
        except (TypeError, ValueError):
            return 0.0, "neutral"
    try:
        return float(value), "scored"
    except (TypeError, ValueError):
        return 0.0, "neutral"


def _http_json(url: str, payload: Optional[Dict[str, Any]] = None, timeout: float = 3.0) -> Optional[Dict[str, Any]]:
    data = None
    headers = {}
    if payload is not None:
        data = json.dumps(payload).encode("utf-8")
        headers["Content-Type"] = "application/json"
    request = urllib.request.Request(url, data=data, headers=headers)
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            raw = response.read().decode("utf-8")
    except (urllib.error.URLError, ValueError, TimeoutError):
        return None
    try:
        body = json.loads(raw)
    except ValueError:
        return None
    return body if isinstance(body, dict) else None


def server_signal(ctx: Dict[str, Any], symbol: str, timeframe: str, features: Dict[str, float]) -> Optional[Dict[str, Any]]:
    rules = ctx.get("ftmo") or {}
    cfg = ctx.get("config") if isinstance(ctx.get("config"), dict) else {}
    base = str(rules.get("ai_server_url") or cfg.get("ai_server_url") or "").rstrip("/")
    path = str(rules.get("predict_path") or "/predict")
    if not path.startswith("/"):
        path = "/" + path
    if not base:
        return None
    health = _http_json(base + "/health")
    if not health or health.get("status") != "running":
        return None
    return _http_json(base + path, {"symbol": symbol, "timeframe": timeframe, "features": features})


def _direction(value: Any) -> str:
    text = str(value or "").strip().lower()
    if text in ("buy", "sell"):
        return text
    return "hold"


def combine_signal(ctx: Dict[str, Any], symbol: str, timeframe: str) -> Dict[str, Any]:
    cfg = ctx.get("config") if isinstance(ctx.get("config"), dict) else {}
    rules = ctx.get("ftmo") or {}
    contract = [str(name) for name in (cfg.get("features") or [])]
    raw = ctx.get("feature_row") if isinstance(ctx.get("feature_row"), dict) else {}
    if not raw and ctx.get("mt5_connected") and ctx.get("mt5") is not None:
        # Live features from the terminal's closed bars, by name (see live_features.py).
        from live_features import latest_features
        raw = latest_features(ctx["mt5"], symbol, timeframe) or {}
    if raw:
        # Models are fed by name on the server; send every computed feature unpadded,
        # so a missing feature makes that model hold instead of seeing a 0.0.
        features = {str(k): v for k, v in raw.items()}
    else:
        # No feature data at all: send nothing rather than a zero-filled vector.
        features = {}
    if contract:
        missing = [name for name in contract if name not in features]
        if raw and missing:
            log.info("features %s %s: contract names not computed: %s", symbol, timeframe, missing[:8])
    remote = server_signal(ctx, symbol, timeframe, features) if features else None
    local = ctx.get("local_prediction") if isinstance(ctx.get("local_prediction"), dict) else None
    score, sentiment_label = sentiment_score(symbol, ctx)
    min_confidence = float(cfg.get("min_confidence_threshold", rules.get("min_confidence", 0.77)))
    votes = []
    if remote:
        votes.append((_direction(remote.get("signal")), float(remote.get("confidence") or 0.0), "server"))
    if local:
        votes.append((_direction(local.get("signal")), float(local.get("confidence") or 0.0), "local"))
    directional = [item for item in votes if item[0] in ("buy", "sell") and item[1] >= min_confidence]
    sides = {item[0] for item in directional}
    if len(sides) == 1:
        side = next(iter(sides))
        confidence = min(item[1] for item in directional)
    else:
        side, confidence = "hold", 0.0
    stop_loss = None
    if side in ("buy", "sell"):
        for source in (remote, local):
            if source and _direction(source.get("signal")) == side and source.get("stop_loss"):
                try:
                    stop_loss = float(source["stop_loss"])
                except (TypeError, ValueError):
                    stop_loss = None
                if stop_loss:
                    break
    return {
        "symbol": symbol,
        "timeframe": timeframe,
        "signal": side,
        "confidence": confidence,
        "stop_loss": stop_loss,
        "server_confidence": float(remote.get("confidence") or 0.0) if remote else None,
        "server_reason": remote.get("reason") if remote else ("no features" if not features else "server unavailable"),
        "sentiment": sentiment_label,
        "sentiment_score": score,
        "min_confidence": min_confidence,
        "features": features,
    }


def _reference_equity(ctx: Dict[str, Any]) -> float:
    account = ctx.get("account") or {}
    rules = ctx.get("ftmo") or {}
    for value in (account.get("equity"), account.get("balance"), rules.get("account_balance_ref")):
        if value is not None:
            try:
                number = float(value)
            except (TypeError, ValueError):
                continue
            if number > 0:
                return number
    return 0.0


def desired_lot(
    ctx: Dict[str, Any],
    symbol: str,
    side: str,
    price: float,
    stop_loss: Optional[float],
) -> Tuple[float, Dict[str, Any]]:
    """Size the position from risk_percent alone.

    lot = (equity * risk_percent / 100) / (money lost per lot if stop_loss is hit).
    max_position_size is not used. The result is rounded DOWN to the broker volume
    step and limited to the broker volume_max, so the risk taken never exceeds
    risk_percent. Below the broker volume_min the trade is skipped, not rounded up.
    Without a stop, a terminal quote, or symbol tick data the size is 0 (fail closed).
    """
    rules = ctx.get("ftmo") or {}
    risk = float(rules.get("risk_percent") or 0.0)
    equity = _reference_equity(ctx)
    info: Dict[str, Any] = {"risk_percent": risk, "equity": equity}
    if risk <= 0 or equity <= 0:
        info["reason"] = "risk_percent or equity not set"
        return 0.0, info
    if not stop_loss or price <= 0:
        info["reason"] = "no stop_loss or price; cannot size by risk"
        return 0.0, info
    distance = (price - stop_loss) if side == "buy" else (stop_loss - price)
    if distance <= 0:
        info["reason"] = "stop_loss is on the wrong side of price"
        return 0.0, info
    mt5 = ctx.get("mt5") if ctx.get("mt5_connected") else None
    sym = None
    if mt5 is not None:
        try:
            sym = mt5.symbol_info(symbol)
        except Exception:
            sym = None
    tick_size = float(getattr(sym, "trade_tick_size", 0.0) or 0.0) if sym is not None else 0.0
    tick_value = 0.0
    if sym is not None:
        tick_value = float(getattr(sym, "trade_tick_value_loss", 0.0) or 0.0) or float(
            getattr(sym, "trade_tick_value", 0.0) or 0.0
        )
    if tick_size <= 0 or tick_value <= 0:
        info["reason"] = "no tick size/value from terminal"
        return 0.0, info
    step = float(getattr(sym, "volume_step", 0.0) or 0.0) or 0.01
    vmin = float(getattr(sym, "volume_min", 0.0) or 0.0) or step
    vmax = float(getattr(sym, "volume_max", 0.0) or 0.0)
    risk_money = equity * risk / 100.0
    loss_per_lot = distance / tick_size * tick_value
    raw = risk_money / loss_per_lot
    lot = math.floor(raw / step + 1e-9) * step
    if vmax > 0:
        lot = min(lot, vmax)
    lot = round(lot, 8)
    info.update({
        "risk_money": round(risk_money, 2),
        "stop_distance": distance,
        "loss_per_lot": round(loss_per_lot, 4),
        "raw_lot": raw,
        "volume_step": step,
        "volume_min": vmin,
        "volume_max": vmax,
    })
    if lot < vmin - 1e-12:
        info["reason"] = "risk-sized lot {0:.6f} is below broker minimum {1}".format(raw, vmin)
        return 0.0, info
    info["reason"] = "ok"
    return lot, info


def _margin_inputs(ctx: Dict[str, Any], symbol: str, lot: float, price: float) -> Tuple[float, float, float, float]:
    """Return margin_per_lot, notional_per_lot, margin_used, free_margin."""
    account = ctx.get("account") or {}
    equity = _reference_equity(ctx)
    margin_used = float(account.get("margin") or 0.0)
    free = account.get("margin_free")
    if free is None:
        free = equity - margin_used
    mt5 = ctx.get("mt5") if ctx.get("mt5_connected") else None
    margin_per_lot = 0.0
    notional_per_lot = 0.0
    if mt5 is not None and lot > 0 and price > 0:
        try:
            info = mt5.symbol_info(symbol)
            contract = float(getattr(info, "trade_contract_size", 0.0) or 0.0) if info is not None else 0.0
            notional_per_lot = contract * price
            order_type = mt5.ORDER_TYPE_BUY
            calc = mt5.order_calc_margin(order_type, symbol, 1.0, price)
            if calc is not None and float(calc) > 0:
                margin_per_lot = float(calc)
        except Exception as exc:
            log.info("order_calc_margin unavailable for %s (%s)", symbol, exc.__class__.__name__)
    if margin_per_lot <= 0 and notional_per_lot <= 0 and equity > 0 and lot > 0:
        # No terminal quote: budget margin as a fraction of equity and let the guard shrink it.
        margin_per_lot = equity * (float((ctx.get("ftmo") or {}).get("risk_percent") or 0.0) / 100.0) / lot
    return margin_per_lot, notional_per_lot, margin_used, float(free)


def _price(ctx: Dict[str, Any], symbol: str, side: str) -> Optional[float]:
    mt5 = ctx.get("mt5") if ctx.get("mt5_connected") else None
    if mt5 is None:
        return None
    try:
        tick = mt5.symbol_info_tick(symbol)
    except Exception:
        return None
    if tick is None:
        return None
    return float(tick.ask if side == "buy" else tick.bid)


def send_live_order(
    mt5: Any, symbol: str, side: str, lot: float, price: float, stop_loss: Optional[float] = None
) -> Any:
    request = {
        "action": mt5.TRADE_ACTION_DEAL,
        "symbol": symbol,
        "volume": float(lot),
        "type": mt5.ORDER_TYPE_BUY if side == "buy" else mt5.ORDER_TYPE_SELL,
        "price": float(price),
        "type_time": mt5.ORDER_TIME_GTC,
        "type_filling": mt5.ORDER_FILLING_IOC,
    }
    if stop_loss:
        # Risk-based sizing assumes this stop; the order must carry it.
        request["sl"] = float(stop_loss)
    return mt5.order_send(request)


def _record(ctx: Dict[str, Any], row: Dict[str, Any]) -> None:
    log_dir = ctx["project_root"] / "Logs"
    log_dir.mkdir(parents=True, exist_ok=True)
    with (log_dir / "paper_orders.jsonl").open("a", encoding="utf-8") as handle:
        handle.write(json.dumps(row) + "\n")


def broker_symbols(ctx: Dict[str, Any], symbols: List[str]) -> List[str]:
    """Configured names -> this terminal's names (EURUSD or EURUSD.r -> EURUSD.i on Eightcap).

    Without a connected terminal the names are used as configured. A name the
    terminal has in no form is dropped. Two names for one instrument trade once.
    """
    mt5 = ctx.get("mt5")
    if mt5 is None or not ctx.get("mt5_connected"):
        return list(symbols)
    resolved = resolve_symbols(mt5, symbols)
    out: List[str] = []
    for name in symbols:
        broker = resolved.get(name)
        if broker is None:
            log.warning("symbol %s (base %s) not on this terminal; skipped", name, base_symbol(name))
            continue
        if broker != name:
            log.info("symbol %s -> %s", name, broker)
        if broker not in out:
            out.append(broker)
    return out


def run(ctx: Dict[str, Any]) -> int:
    dry_run = bool(ctx.get("dry_run", False))
    rules = ctx.get("ftmo") or {}
    ctx["order_sent"] = False
    ctx["close_positions"] = bool(rules.get("close_positions_on_stop"))
    layout = mql5_layout(rules)
    log.info(
        "MQL5 root=%s Experts=%s Include=%s Files=%s",
        layout["root"],
        layout["Experts"],
        layout["Include"],
        layout["Files"],
    )
    if ctx.get("block_new_entries") or not ctx.get("ftmo_clear"):
        log.info(
            "execution: no new entries (ftmo_clear=%s block_new_entries=%s). Open positions are not closed.",
            ctx.get("ftmo_clear"),
            ctx.get("block_new_entries"),
        )
        return 0 if dry_run or ctx.get("block_new_entries") or not ctx.get("signal_emit") else 1
    symbols = [str(item) for item in (rules.get("symbols") or []) if str(item).strip()]
    timeframes = [str(item) for item in (rules.get("timeframes") or list(TIMEFRAMES_DEFAULT))]
    if not symbols:
        log.info("execution: no symbols configured; no orders")
        return 0
    if not ctx.get("signal_emit"):
        log.info("execution: signal gate did not emit; no orders")
        return 0
    symbols = broker_symbols(ctx, symbols)
    if not symbols:
        log.info("execution: no configured symbol exists on this terminal; no orders")
        return 0
    equity = _reference_equity(ctx)
    min_level = float(rules.get("min_margin_level_percent") or 300.0)
    max_leverage = float(rules.get("max_leverage") or 0.0)
    for symbol in symbols:
        for timeframe in timeframes:
            decision = combine_signal(ctx, symbol, timeframe)
            log.info(
                "signal %s %s %s confidence=%s server_confidence=%s (%s) sentiment=%s",
                symbol,
                timeframe,
                decision["signal"],
                decision["confidence"],
                decision.get("server_confidence"),
                decision.get("server_reason"),
                decision["sentiment"],
            )
            if decision["signal"] not in ("buy", "sell"):
                continue
            price = _price(ctx, symbol, decision["signal"]) or 0.0
            lot, sizing = desired_lot(ctx, symbol, decision["signal"], price, decision.get("stop_loss"))
            if lot <= 0:
                log.info("risk sizing skipped %s %s: %s", symbol, timeframe, sizing.get("reason"))
                continue
            step = float(sizing.get("volume_step") or 0.01)
            margin_per_lot, notional_per_lot, margin_used, free_margin = _margin_inputs(ctx, symbol, lot, price)
            guarded = guard_lot(
                lot,
                equity,
                margin_used,
                free_margin,
                margin_per_lot,
                notional_per_lot,
                min_level,
                lot,  # cap is the risk-sized lot itself; the guard can only shrink it
                max_leverage,
                volume_step=step,
            )
            vmin = float(sizing.get("volume_min") or step)
            if guarded <= 0 or guarded < vmin - 1e-12:
                log.info("margin guard skipped %s %s (level floor %s)", symbol, timeframe, min_level)
                continue
            if dry_run:
                _record(ctx, {
                    "paper": True,
                    "order_send": False,
                    "symbol": symbol,
                    "timeframe": timeframe,
                    "side": decision["signal"],
                    "confidence": decision["confidence"],
                    "price": price,
                    "stop_loss": decision.get("stop_loss"),
                    "lot": guarded,
                    "risk_percent": sizing.get("risk_percent"),
                    "risk_money": sizing.get("risk_money"),
                })
                log.info(
                    "paper intent %s %s %s lot=%s sl=%s risk=%s%% (%s); order_send not called",
                    symbol, timeframe, decision["signal"], guarded, decision.get("stop_loss"),
                    sizing.get("risk_percent"), sizing.get("risk_money"),
                )
                continue
            mt5 = ctx.get("mt5")
            if mt5 is None or price <= 0:
                log.error("live order refused for %s; terminal price is unavailable", symbol)
                return 1
            result = send_live_order(mt5, symbol, decision["signal"], guarded, price, decision.get("stop_loss"))
            ctx["order_sent"] = True
            log.info("order_send %s %s lot=%s result=%s", symbol, decision["signal"], guarded, getattr(result, "retcode", result))
    return 0


def main(argv=None) -> int:
    return stage_main(run, argv)


if __name__ == "__main__":
    raise SystemExit(main())
