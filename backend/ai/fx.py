"""Döviz kurları: 1 birim yabancı para = ? TL.

Kaynak sırası:
 1. TCMB (Türkiye Cumhuriyet Merkez Bankası) gösterge kurları
    https://www.tcmb.gov.tr/kurlar/today.xml  — "Döviz Satış" (ForexSelling).
    Hafta sonu ve tatilde son iş gününün bülteni döner.
 2. TCMB'ye ulaşılamazsa Avrupa Merkez Bankası referans kurları (Frankfurter).
 3. İkisine de ulaşılamazsa en son başarıyla alınan kur (diskte saklanır);
    yanıtta "guncel": false ve kurun tarihi belirtilir.
TCMB'den alınan kur 30 dakika, yedek kaynaktan alınan kur 5 dakika önbellekte tutulur
(yedeğe düşüldüyse TCMB kısa süre sonra yeniden denenir).
"""
import json
import logging
import time
import xml.etree.ElementTree as ET
from datetime import date, datetime, timedelta
from pathlib import Path

import requests

# Antivirüs / kurum ağı HTTPS trafiğini kendi sertifikasıyla denetliyorsa Python'un
# sertifika listesi bunu tanımaz ve TCMB'ye bağlanılamaz. truststore kuruluysa
# Windows/macOS'un kendi sertifika deposu kullanılır (doğrulama kapatılmaz).
try:
    import truststore
    truststore.inject_into_ssl()
except Exception:  # kurulu değilse varsayılan davranış
    pass

_log = logging.getLogger("ai.fx")
_HEADERS = {"User-Agent": "Mozilla/5.0 (AbonelikAsistani)", "Accept": "application/xml,text/xml,*/*"}
TCMB_GUN_URL = "https://www.tcmb.gov.tr/kurlar/{ym}/{dmy}.xml"
_son_tcmb_hatasi = {"mesaj": None}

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
    """Önce today.xml; olmazsa son 5 günün tarihli bültenleri (hafta sonu/tatil)."""
    adresler = [TCMB_URL] + [TCMB_GUN_URL.format(ym=g.strftime("%Y%m"), dmy=g.strftime("%d%m%Y"))
                             for g in (date.today() - timedelta(days=i) for i in range(6))]
    son = None
    for url in adresler:
        try:
            r = requests.get(url, timeout=10, headers=_HEADERS)
            if r.status_code == 404:
                continue
            r.raise_for_status()
            out = {**parse_tcmb(r.text), "kaynak": "TCMB"}
            _son_tcmb_hatasi["mesaj"] = None
            return out
        except Exception as e:
            son = e
            if isinstance(e, (requests.exceptions.SSLError, requests.exceptions.ConnectionError)):
                break          # ağ/sertifika sorunu: diğer adresler de aynı hatayı verir
    raise son or ValueError("TCMB bülteni bulunamadı")


def _hata_aciklamasi(e: Exception) -> str:
    if isinstance(e, requests.exceptions.SSLError):
        return ("TCMB'ye SSL sertifika hatası nedeniyle bağlanılamadı (çoğunlukla antivirüsün HTTPS "
                "taraması). Çözüm: pip install truststore")
    if isinstance(e, requests.exceptions.Timeout):
        return "TCMB zamanında yanıt vermedi."
    if isinstance(e, requests.exceptions.ConnectionError):
        return "TCMB'ye bağlanılamadı (internet bağlantısı ya da güvenlik duvarı)."
    return f"TCMB yanıtı okunamadı: {type(e).__name__}"


def _from_frankfurter() -> dict:
    r = requests.get(FRANKFURTER_URL, params={"base": "TRY", "symbols": ",".join(CURRENCIES)}, timeout=8)
    r.raise_for_status()
    j = r.json()
    out = {k: round(1 / float(v), 4) for k, v in j["rates"].items() if k in CURRENCIES and float(v) > 0}
    if not all(k in out for k in CURRENCIES):
        raise ValueError("Frankfurter yanıtı eksik")
    return {**out, "tarih": j.get("date"), "kaynak": "Avrupa Merkez Bankası (TCMB'ye ulaşılamadı)"}


def current_rates() -> dict:
    if _cache["rates"]:
        sure = 1800 if _cache["rates"].get("kaynak") == "TCMB" else 300
        if time.time() - _cache["t"] < sure:
            return _cache["rates"]
    rates = None
    try:
        rates = {**_from_tcmb(), "guncel": True}
    except Exception as e:
        _son_tcmb_hatasi["mesaj"] = _hata_aciklamasi(e)
        _log.warning("TCMB kuru alınamadı: %s (%s)", _son_tcmb_hatasi["mesaj"], e)
        try:
            rates = {**_from_frankfurter(), "guncel": True}
        except Exception as e2:
            _log.warning("Yedek kur kaynağına da ulaşılamadı: %s", e2)
    if rates and _son_tcmb_hatasi["mesaj"] and rates.get("kaynak") != "TCMB":
        rates["tcmb_hatasi"] = _son_tcmb_hatasi["mesaj"]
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
