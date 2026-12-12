"""Döviz kurları: 1 birim yabancı para = ? TL.

Kaynak sırası:
 1. TCMB (Türkiye Cumhuriyet Merkez Bankası) gösterge kurları
    https://www.tcmb.gov.tr/kurlar/today.xml  — "Döviz Satış" (ForexSelling).
    Hafta sonu ve tatilde son iş gününün bülteni döner.
 2. TCMB'ye ulaşılamazsa Avrupa Merkez Bankası referans kurları (Frankfurter).
 3. İkisine de ulaşılamazsa en son başarıyla alınan kur (diskte saklanır);
    yanıtta "guncel": false ve kurun tarihi belirtilir.
Kurlar 1 saat önbellekte tutulur.
"""
import json
import time
import xml.etree.ElementTree as ET
from datetime import datetime
from pathlib import Path

import requests

TCMB_URL = "https://www.tcmb.gov.tr/kurlar/today.xml"
FRANKFURTER_URL = "https://api.frankfurter.dev/v1/latest"
CURRENCIES = ("USD", "EUR", "GBP")
_SON_KUR = Path(__file__).resolve().parent.parent / ".son_kur.json"
_cache = {"t": 0.0, "rates": None}


def parse_tcmb(xml_text: str) -> dict:
    """TCMB today.xml içeriğini {'USD': 42.1, ..., 'tarih': 'YYYY-MM-DD'} yapar."""
    root = ET.fromstring(xml_text)
    out = {}
    for c in root.findall("Currency"):
        code = c.get("CurrencyCode") or c.get("Kod")
        if code not in CURRENCIES:
            continue
        unit = float((c.findtext("Unit") or "1").strip() or 1)
        selling = (c.findtext("ForexSelling") or "").strip()
        if selling:
            out[code] = round(float(selling) / unit, 4)
    tarih = root.get("Tarih")  # "09.12.2026"
    if tarih:
        out["tarih"] = datetime.strptime(tarih, "%d.%m.%Y").date().isoformat()
    if not all(k in out for k in CURRENCIES):
        raise ValueError("TCMB yanıtında USD/EUR/GBP bulunamadı")
    return out


def _from_tcmb() -> dict:
    r = requests.get(TCMB_URL, timeout=8, headers={"User-Agent": "AbonelikAsistani/1.0"})
    r.raise_for_status()
    return {**parse_tcmb(r.text), "kaynak": "TCMB"}


def _from_frankfurter() -> dict:
    r = requests.get(FRANKFURTER_URL, params={"base": "TRY", "symbols": ",".join(CURRENCIES)}, timeout=8)
    r.raise_for_status()
    j = r.json()
    out = {k: round(1 / float(v), 4) for k, v in j["rates"].items() if k in CURRENCIES and float(v) > 0}
    if not all(k in out for k in CURRENCIES):
        raise ValueError("Frankfurter yanıtı eksik")
    return {**out, "tarih": j.get("date"), "kaynak": "Avrupa Merkez Bankası (TCMB'ye ulaşılamadı)"}


def current_rates() -> dict:
    if _cache["rates"] and time.time() - _cache["t"] < 3600:
        return _cache["rates"]
    rates = None
    for kaynak in (_from_tcmb, _from_frankfurter):
        try:
            rates = {**kaynak(), "guncel": True}
            break
        except Exception:
            continue
    if rates:
        try:
            _SON_KUR.write_text(json.dumps(rates, ensure_ascii=False), encoding="utf8")
        except OSError:
            pass
    else:
        try:
            rates = {**json.loads(_SON_KUR.read_text(encoding="utf8")), "guncel": False}
        except (OSError, ValueError):
            # Hiç kur alınamadı: dövizli tutarlar TL'ye çevrilemez.
            rates = {"kaynak": "yok", "guncel": False}
    _cache.update(t=time.time(), rates=rates)
    return rates
