"""Yinelenen (abonelik) ödeme tespiti.

İki aşama:
 1. Kural tabanlı: aynı satıcı, ±%10 tutar kararlılığı, haftalık / aylık / yıllık aralık.
 2. Makine öğrenmesi: satıcı grubunun öznitelikleriyle Rastgele Orman (yedek: Gradyan Artırma)
    sınıflandırıcı; olasılık skoru döner.
Hibrit karar: model varsa model olasılığı >= 0.5, yoksa kural sonucu.
"""
import json, os, pickle
from collections import defaultdict
from datetime import date
from statistics import mean, pstdev, median

import numpy as np

import re

from .catalog import ONE_OFF_MERCHANTS, by_name
from .textutil import gorunen_ad as _gorunen
from .textutil import match_subscription, match_known_merchant, norm_merchant

MODEL_PATH = os.path.join(os.path.dirname(__file__), "model_recurring.pkl")
FEATURES = ["n", "gap_median", "gap_cv", "monthly_share", "amount_cv", "amount_range_ratio",
            "day_of_month_std", "known_merchant", "span_days", "same_amount_share"]

def _d(s):
    return date.fromisoformat(s)

_REF = re.compile(r"\b[\w*/.-]*\d{3,}[\w*/.-]*\b")

def group_key(tx):
    raw = tx.get("merchant") or tx.get("merchant_raw", "")
    name, _ = match_subscription(raw)
    if name:
        return name
    # Bilinmeyen işyeri: her ay değişen referans/sipariş numaralarını at
    # ("KITAP KULUBU 81230" ve "KITAP KULUBU 82207" aynı işyeri sayılsın).
    key = norm_merchant(_REF.sub(" ", norm_merchant(raw)))
    return key or norm_merchant(raw)

_ONE_OFF = {norm_merchant(m) for m in ONE_OFF_MERCHANTS}
_SUB_WORDS = re.compile(r"\b(ABONELIK|ABONE|UYELIK|SUBSCR\w*|MEMBERSHIP|PREMIUM|AYLIK PLAN|MONTHLY)\b")

def _is_one_off(key):
    """Market, akaryakıt, yemek siparişi gibi abonelik olmayan bilinen işyeri mi?"""
    k = norm_merchant(key)
    return k in _ONE_OFF or match_known_merchant(k) is not None

def gorunen_ad(key, rows):
    """Kullanıcıya gösterilecek ad. "APPLE.COM/BILL" grubu (gruplama/ölçümler eskisi gibi "iCloud"
    anahtarıyla) yalnızca satırlardan birinde ICLOUD yazıyorsa "iCloud" diye gösterilir."""
    if key == "iCloud":
        if any(_gorunen(key, r.get("merchant_raw") or "") == "iCloud" for r in rows):
            return "iCloud"
        return "Apple Servisleri"
    return key

def group_transactions(txs):
    g = defaultdict(list)
    for t in txs:
        if t.get("date") and t.get("amount") is not None:
            g[group_key(t)].append(t)
    for k in g:
        g[k].sort(key=lambda t: t["date"])
    return g

def group_by_card(txs):
    """(işyeri, kart) bazında gruplar: farklı kartlardan yapılan ödemeler karışmaz."""
    g = defaultdict(list)
    for t in txs:
        if t.get("date") and t.get("amount") is not None:
            g[(group_key(t), t.get("card"))].append(t)
    for k in g:
        g[k].sort(key=lambda t: t["date"])
    return g

def features(rows, key):
    dates = [_d(r["date"]) for r in rows]
    amts = [float(r["amount"]) for r in rows]
    gaps = [(b - a).days for a, b in zip(dates, dates[1:])]
    n = len(rows)
    gm = median(gaps) if gaps else 0
    gcv = (pstdev(gaps) / mean(gaps)) if len(gaps) > 1 and mean(gaps) > 0 else (0 if gaps else 1)
    acv = pstdev(amts) / mean(amts) if mean(amts) > 0 else 0
    rng = (max(amts) - min(amts)) / mean(amts) if mean(amts) > 0 else 0
    common = max(amts.count(a) for a in set(amts)) / n
    return {
        "n": n,
        "gap_median": gm,
        "gap_cv": min(gcv, 3.0),
        "monthly_share": (sum(26 <= g <= 35 for g in gaps) / len(gaps)) if gaps else 0,
        "amount_cv": min(acv, 3.0),
        "amount_range_ratio": min(rng, 5.0),
        "day_of_month_std": pstdev([d.day for d in dates]) if n > 1 else 15,
        "known_merchant": 1 if match_subscription(key)[0] else 0,
        "span_days": (dates[-1] - dates[0]).days,
        "same_amount_share": common,
    }

def rule_decision(f):
    if f["n"] < 2:
        return False, None
    for name, lo, hi in (("haftalık", 6, 8), ("aylık", 26, 35), ("yıllık", 350, 380)):
        if lo <= f["gap_median"] <= hi and f["amount_range_ratio"] <= 0.30 and f["gap_cv"] <= 0.35:
            return True, name
    return False, None

def period_name(gm):
    if 6 <= gm <= 8: return "haftalık"
    if 26 <= gm <= 35: return "aylık"
    if 80 <= gm <= 100: return "3 aylık"
    if 350 <= gm <= 380: return "yıllık"
    return "düzensiz"

_model = None
def load_model():
    global _model
    if _model is None and os.path.exists(MODEL_PATH):
        try:
            with open(MODEL_PATH, "rb") as f:
                _model = pickle.load(f)
        except Exception:
            # farklı scikit-learn sürümü vb.: kural tabanlı yönteme düş;
            # modeli yeniden eğitmek için: python tools/egit_tespit.py ...
            _model = None
    return _model

def _last_price_change(rows):
    """En son fiyat değişikliği: {'old', 'new', 'date', 'pct'} ya da None."""
    for prev, cur in zip(reversed(rows[:-1]), reversed(rows)):
        a, b = float(prev["amount"]), float(cur["amount"])
        if a > 0 and abs(b - a) / a > 0.01:
            return {"old": a, "new": b, "date": cur["date"], "pct": round(100 * (b - a) / a, 1)}
    return None

def period_days(gm):
    """Tahmin için dönem uzunluğu (gün)."""
    name = period_name(gm)
    return {"haftalık": 7, "aylık": None, "3 aylık": 91, "yıllık": 365}.get(name, gm or 30)

def detect(txs, use_model=True):
    """İşlem listesinden yinelenen ödeme adaylarını döndürür."""
    model = load_model() if use_model else None
    dates = [t["date"] for t in txs if t.get("date")]
    ref = _d(max(dates)) if dates else None
    out = []
    for (key, card), rows in group_by_card(txs).items():
        if len(rows) < 2:
            continue
        f = features(rows, key)
        # Yanlış alarmı önle: bilinen tek seferlik işyerleri (market, akaryakıt...)
        # abonelik sayılmaz; bilinmeyen işyerinde en az 3 ödeme gerekir.
        if not f["known_merchant"] and (
            _is_one_off(key)
            or (len(rows) < 3 and not _SUB_WORDS.search(norm_merchant(key)))
        ):
            continue
        rule, _ = rule_decision(f)
        if model is not None:
            prob = float(model.predict_proba(np.array([[f[k] for k in FEATURES]]))[0][1])
            # Model aylık örneklerle eğitildi; seyrek (yıllık/3 aylık) desenlerde
            # bilinen bir abonelik için kural da kabul edilir.
            is_rec = prob >= 0.5 or (rule and bool(f["known_merchant"]))
            if is_rec and prob < 0.5:
                prob = 0.6
        else:
            prob = 1.0 if rule else 0.0
            is_rec = rule
        if not is_rec:
            continue
        last = rows[-1]
        amts = [float(r["amount"]) for r in rows]
        # Aktiflik: son ödemeden bu yana bir dönem + 12 gün tolerans geçmediyse
        tol = 380 if f["gap_median"] > 300 else (f["gap_median"] or 30) + 12
        active = ref is None or (ref - _d(last["date"])).days <= tol
        out.append({
            "merchant": gorunen_ad(key, rows),
            "grup": key,
            "card": card,
            "known_subscription": bool(f["known_merchant"]),
            "occurrences": len(rows),
            "period": period_name(f["gap_median"]),
            "gap_days": f["gap_median"],
            "average_amount": round(mean(amts), 2),
            "last_amount": float(last["amount"]),
            "currency": last.get("currency", "TRY"),
            "last_date": last["date"],
            "price_changed": f["amount_range_ratio"] > 0.01,
            "price_change": _last_price_change(rows),
            "confidence": round(prob, 3),
            "rule_match": rule,
            "active": active,
        })
    # Bilinen abonelik servisleri (Netflix, Spotify...) tek ödemede bile listelenir:
    # tek bir ekstrede her abonelik genelde bir kez geçer; tekrar şartı yalnızca
    # bilinmeyen işyerleri için aranır (yanlış alarmı önlemek için).
    found = {(c["grup"], c.get("card")) for c in out}
    first = _d(min(dates)) if dates else None
    span = (ref - first).days if ref and first else 0
    for (key, card), rows in group_by_card(txs).items():
        if (key, card) in found:
            continue
        # Birden çok ödemesi olup model/kural tarafından reddedilen grup düzensizdir
        # (ör. aynı mağazadan birkaç tek seferlik alım); yeniden eklenmez.
        if len(rows) > 1:
            continue
        # Birkaç aylık veride, yalnızca bir kez ve son aydan önce görülen ödeme
        # tek seferlik alım sayılır (ör. App Store'dan tek oyun). Son ayda ilk kez
        # görülen ödeme ise yeni başlamış bir abonelik olabilir.
        if span > 45 and len(rows) == 1 and (ref - _d(rows[0]["date"])).days > 35:
            continue
        name, score = match_subscription(key)
        if not name:
            # Listede olmayan ama adı abonelik olduğunu söyleyen işyeri
            if _SUB_WORDS.search(norm_merchant(key)) and not _is_one_off(key):
                score = 0.5
            else:
                continue
        info = (by_name(name) if name else None) or {}
        period_d = info.get("period", 30)
        last = rows[-1]
        amts = [float(r["amount"]) for r in rows]
        tol = (380 if period_d > 300 else period_d + 12)
        active = ref is None or (ref - _d(last["date"])).days <= tol
        out.append({
            "merchant": gorunen_ad(key, rows),
            "grup": key,
            "card": card,
            "known_subscription": bool(name),
            "occurrences": len(rows),
            "period": period_name(period_d),
            "gap_days": period_d,
            "average_amount": round(mean(amts), 2),
            "last_amount": float(last["amount"]),
            "currency": last.get("currency", "TRY"),
            "last_date": last["date"],
            "price_changed": len(rows) > 1 and (max(amts) - min(amts)) / max(amts) > 0.01,
            "price_change": _last_price_change(rows) if len(rows) > 1 else None,
            # tek ödeme: tekrar henüz görülmedi, güven bilinen servis eşleşmesine dayanır
            "confidence": round(0.6 + 0.2 * min(1.0, score), 3),
            "rule_match": False,
            "single_payment": len(rows) == 1,
            "new_subscription": span > 45 and len(rows) == 1,
            "active": active,
        })
    out.sort(key=lambda c: (not c["active"], -c["confidence"], c["merchant"]))
    return out
