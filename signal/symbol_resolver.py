#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Map plain or foreign-suffixed symbol names to the broker's own names.

Brokers add suffixes to the same instrument: Eightcap uses EURUSD.i, others use
EURUSD.r, EURUSD-ECN, EURUSD#, EURUSDm. base_symbol() strips any of these.
resolve_symbols() finds the terminal's name for each base: the exact name if the
terminal has it, otherwise a suffixed variant, preferring ".i" (Eightcap).
"""
from __future__ import annotations

from typing import Any, Dict, Iterable, List, Optional, Sequence

SEPARATORS = ".-_#!+"
PREFERRED_SUFFIXES = (".i",)


def base_symbol(name: str) -> str:
    """EURUSD.i, EURUSD.r, EURUSD-ECN, EURUSD#, EURUSDm -> EURUSD."""
    text = str(name or "").strip()
    for index, char in enumerate(text):
        if index > 0 and char in SEPARATORS:
            text = text[:index]
            break
    # Trailing lowercase run (EURUSDm, EURUSDpro) after an upper-case root.
    end = len(text)
    while end > 0 and text[end - 1].islower():
        end -= 1
    root = text[:end]
    if end < len(text) and len(root) >= 3 and root == root.upper():
        text = root
    return text.upper()


def _rank(candidate: str, base: str, preferred: Sequence[str]) -> tuple:
    if candidate.upper() == base:
        return (0, 0, len(candidate), candidate)
    suffix = candidate[len(base):] if candidate.upper().startswith(base) else candidate
    if suffix in preferred:
        return (1, list(preferred).index(suffix), len(candidate), candidate)
    return (2, 0, len(candidate), candidate)


def pick_symbol(wanted: str, available: Iterable[str],
                preferred: Sequence[str] = PREFERRED_SUFFIXES) -> Optional[str]:
    """The broker name for wanted among available, or None."""
    names = [str(n) for n in available]
    if wanted in names:
        return wanted
    base = base_symbol(wanted)
    candidates = [n for n in names if base_symbol(n) == base]
    if not candidates:
        return None
    return min(candidates, key=lambda n: _rank(n, base, preferred))


def resolve_symbols(mt5: Any, wanted: Iterable[str],
                    preferred: Sequence[str] = PREFERRED_SUFFIXES) -> Dict[str, Optional[str]]:
    """{configured name: broker name or None}. Selects each found symbol into Market Watch."""
    try:
        listed = mt5.symbols_get() or ()
    except Exception:
        listed = ()
    available: List[str] = [getattr(s, "name", s) for s in listed]
    out: Dict[str, Optional[str]] = {}
    for name in wanted:
        chosen = pick_symbol(name, available, preferred)
        if chosen is not None:
            try:
                mt5.symbol_select(chosen, True)
            except Exception:
                pass
        out[name] = chosen
    return out
