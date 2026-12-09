#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Live model features from MT5 bars, by name.

The indicator formulas are the ones the models were trained on
(saturnsync/mt5_generate_features.py): 2000 bars, the same periods, the same
fills. garch_vol follows full_pipeline.py (20-bar std of returns * sqrt(252)).
Lag columns are the previous bar's value. Sentiment is 0.0 for symbols outside
the training sentiment map, which is what TextBlob gave "Neutral" in training.

Nothing here sends orders.
"""
from __future__ import annotations

import logging
from typing import Any, Dict, Optional

import numpy as np
import pandas as pd

log = logging.getLogger("fxjefe.features")

HISTORY_BARS = 2000
LAG_SOURCES = (
    "price", "atr", "ema_diff", "rsi", "garch_vol", "macd_diff", "bb_position", "roc",
    "momentum", "realized_vol", "adx", "supertrend", "dpo", "sentiment",
)
TIMEFRAME_NAMES = {
    "M1": "TIMEFRAME_M1", "M5": "TIMEFRAME_M5", "M15": "TIMEFRAME_M15", "M30": "TIMEFRAME_M30",
    "H1": "TIMEFRAME_H1", "H4": "TIMEFRAME_H4", "D1": "TIMEFRAME_D1",
}


def _rsi(c: pd.Series, period: int = 14) -> pd.Series:
    delta = c.diff()
    gain = delta.where(delta > 0, 0.0).rolling(period, min_periods=1).mean()
    loss = (-delta.where(delta < 0, 0.0)).rolling(period, min_periods=1).mean()
    rs = gain / loss.replace(0, np.nan)
    return (100 - 100 / (1 + rs)).fillna(50.0)


def _ema(s: pd.Series, span: int) -> pd.Series:
    return s.ewm(span=span, adjust=False).mean()


def _atr(h: pd.Series, l: pd.Series, c: pd.Series, period: int = 14) -> pd.Series:
    tr = pd.concat([h - l, (h - c.shift(1)).abs(), (l - c.shift(1)).abs()], axis=1).max(axis=1)
    return tr.rolling(period, min_periods=1).mean()


def _supertrend(h: pd.Series, l: pd.Series, c: pd.Series, period: int = 10, mult: float = 3.0) -> pd.Series:
    atr = _atr(h, l, c, period).to_numpy()
    hl2 = ((h + l) / 2).to_numpy()
    upper = hl2 + mult * atr
    lower = hl2 - mult * atr
    close = c.to_numpy()
    st = np.zeros(len(close))
    direction = 1
    for i in range(1, len(close)):
        if close[i] > upper[i - 1]:
            direction = 1
        elif close[i] < lower[i - 1]:
            direction = -1
        st[i] = lower[i] if direction == 1 else upper[i]
    return pd.Series(st, index=c.index)


def _sar(h: pd.Series, l: pd.Series, af_start: float = 0.02, af_max: float = 0.2) -> pd.Series:
    high = h.to_numpy()
    low = l.to_numpy()
    n = len(high)
    sar = np.zeros(n)
    if n == 0:
        return pd.Series(sar, index=h.index)
    bull, af, ep = True, af_start, high[0]
    sar[0] = low[0]
    for i in range(1, n):
        sar[i] = sar[i - 1] + af * (ep - sar[i - 1])
        if bull:
            if low[i] < sar[i]:
                bull, sar[i], ep, af = False, ep, low[i], af_start
            elif high[i] > ep:
                ep, af = high[i], min(af + af_start, af_max)
        else:
            if high[i] > sar[i]:
                bull, sar[i], ep, af = True, ep, high[i], af_start
            elif low[i] < ep:
                ep, af = low[i], min(af + af_start, af_max)
    return pd.Series(sar, index=h.index)


def compute_features(rates: pd.DataFrame, spread: float = 0.0, sentiment: float = 0.0) -> pd.DataFrame:
    """Return one row per bar with every named model feature."""
    df = pd.DataFrame(index=rates.index)
    h = rates["high"].astype(float)
    l = rates["low"].astype(float)
    c = rates["close"].astype(float)
    v = rates["tick_volume"].astype(float)

    df["price"] = c
    df["atr"] = _atr(h, l, c, 14)
    ema_fast, ema_slow = _ema(c, 12), _ema(c, 26)
    df["ema_diff"] = ema_fast - ema_slow
    df["rsi"] = _rsi(c, 14)
    macd = ema_fast - ema_slow
    df["macd_diff"] = macd - _ema(macd, 9)
    vwap = ((c * v).cumsum() / v.cumsum().replace(0, np.nan)).fillna(c)
    df["vwap"] = vwap
    df["price_vwap_diff"] = c - vwap
    sma20 = c.rolling(20, min_periods=1).mean()
    std20 = c.rolling(20, min_periods=1).std().replace(0, np.nan)
    df["bb_position"] = ((c - sma20) / (2 * std20) + 0.5).fillna(0.5)
    prev10 = c.shift(10)
    df["roc"] = ((c - prev10) / prev10.replace(0, np.nan)).fillna(0.0)
    low14, high14 = l.rolling(14, min_periods=1).min(), h.rolling(14, min_periods=1).max()
    rng14 = (high14 - low14).replace(0, np.nan)
    df["stochastic"] = (100 * (c - low14) / rng14).fillna(50.0)
    tp = (h + l + c) / 3
    tp_sma = tp.rolling(20, min_periods=1).mean()
    mad = tp.rolling(20, min_periods=1).apply(lambda x: np.mean(np.abs(x - np.mean(x))), raw=True)
    df["cci"] = ((tp - tp_sma) / (0.015 * mad.replace(0, np.nan))).fillna(0.0)
    df["williams"] = (-100 * (high14 - c) / rng14).fillna(-50.0)
    df["momentum"] = c.diff(10).fillna(0.0)
    returns = c.pct_change()
    df["realized_vol"] = returns.rolling(14, min_periods=1).std().fillna(0.0)
    hl_ema = (h - l).ewm(span=10, adjust=False).mean()
    hl_prev = hl_ema.shift(10)
    df["chaikin_vol"] = ((hl_ema - hl_prev) / hl_prev.replace(0, np.nan) * 100).fillna(0.0)
    up, down = h.diff(), -l.diff()
    plus_dm = up.where((up > down) & (up > 0), 0.0)
    minus_dm = down.where((down > up) & (down > 0), 0.0)
    atr14 = df["atr"].replace(0, np.nan)
    plus_di = 100 * (plus_dm.rolling(14, min_periods=1).mean() / atr14)
    minus_di = 100 * (minus_dm.rolling(14, min_periods=1).mean() / atr14)
    dx = 100 * (plus_di - minus_di).abs() / (plus_di + minus_di).replace(0, np.nan)
    df["adx"] = dx.rolling(14, min_periods=1).mean().fillna(25.0)
    pos = returns.where(returns > 0, 0.0).rolling(10, min_periods=1).std()
    neg = returns.where(returns < 0, 0.0).rolling(10, min_periods=1).std()
    df["rvi"] = (pos / (pos + neg).replace(0, np.nan)).fillna(0.0)
    direction = np.sign(c.diff().fillna(0.0))
    df["obv"] = (direction * v).cumsum()
    mfm = (((c - l) - (h - c)) / (h - l).replace(0, np.nan)).fillna(0.0)
    df["ad_line"] = (mfm * v).cumsum()
    df["volume_delta"] = v.diff().fillna(0.0)
    vs, vl = v.ewm(span=5, adjust=False).mean(), v.ewm(span=20, adjust=False).mean()
    df["vol_osc"] = ((vs - vl) / vl.replace(0, np.nan) * 100).fillna(0.0)
    df["supertrend"] = _supertrend(h, l, c, 10, 3.0)
    half, full = c.rolling(4, min_periods=1).mean(), c.rolling(9, min_periods=1).mean()
    df["hma"] = (2 * half - full).rolling(3, min_periods=1).mean()
    df["ichimoku_tenkan"] = (h.rolling(9, min_periods=1).max() + l.rolling(9, min_periods=1).min()) / 2
    df["sar"] = _sar(h, l)
    df["dpo"] = (c - c.rolling(20, min_periods=1).mean().shift(11)).fillna(0.0)
    df["spread"] = float(spread)
    df["sentiment"] = float(sentiment)
    df["garch_vol"] = (returns.rolling(20).std() * np.sqrt(252)).fillna(0.0)
    for name in LAG_SOURCES:
        df[name + "_lag1"] = df[name].shift(1).fillna(df[name])
    return df


def latest_features(mt5: Any, symbol: str, timeframe: str, bars: int = HISTORY_BARS) -> Optional[Dict[str, float]]:
    """Features for the last CLOSED bar of symbol/timeframe, or None when the terminal has no data."""
    const_name = TIMEFRAME_NAMES.get(str(timeframe).upper())
    tf = getattr(mt5, const_name, None) if const_name else None
    if tf is None:
        log.info("features: unknown timeframe %s", timeframe)
        return None
    try:
        mt5.symbol_select(symbol, True)
        # start_pos=1 skips the bar still forming, so features match closed training bars
        rates = mt5.copy_rates_from_pos(symbol, tf, 1, bars)
        info = mt5.symbol_info(symbol)
    except Exception as exc:
        log.info("features: terminal error for %s %s (%s)", symbol, timeframe, exc.__class__.__name__)
        return None
    if rates is None or len(rates) < 50:
        log.info("features: not enough bars for %s %s", symbol, timeframe)
        return None
    frame = pd.DataFrame(rates)
    spread = 0.0
    if info is not None:
        point = float(getattr(info, "point", 0.0) or 0.0)
        spread = float(getattr(info, "spread", 0) or 0) * point
    out = compute_features(frame, spread=spread, sentiment=0.0)
    row = out.iloc[-1]
    return {name: float(row[name]) for name in out.columns}
