"""Aylık abonelik gideri tahmini.

Modeller: naif (gelecek ay = bu ay), 3 aylık hareketli ortalama, Holt doğrusal üstel
düzeltme ve (kuruluysa) ARIMA (statsmodels) ile Prophet. En iyi model, kayan başlangıçlı
(rolling-origin) geriye dönük testte en düşük MAE'ye göre seçilir.
"""
import math
from collections import defaultdict
from datetime import date
import numpy as np

def _ym(s):
    return s[:7]

def monthly_totals(txs, rates=None, only_recurring_merchants=None):
    """İşlemleri ay bazında TL toplamına çevirir. rates: {'USD': 41.5, 'EUR': 48.0} ya da
    {'2025-03': {'USD': ..}} biçiminde aylık kurlar."""
    tot = defaultdict(float)
    for t in txs:
        if only_recurring_merchants is not None and t.get("merchant") not in only_recurring_merchants:
            continue
        cur = t.get("currency", "TRY")
        r = 1.0
        if cur not in ("TRY", "TL"):
            # Kur yoksa döviz tutarı TL sayılmaz (2,99 USD -> 2,99 TL gibi yanlış toplam oluşmasın)
            r = None
            if rates and _ym(t["date"]) in rates:
                r = rates[_ym(t["date"])].get(cur)
            elif rates:
                r = rates.get(cur)
            if not isinstance(r, (int, float)) or r <= 0:
                continue
        tot[_ym(t["date"])] += float(t["amount"]) * r
    months = sorted(tot)
    if not months:
        return [], []
    # boş ayları sıfırla doldur
    y0, m0 = map(int, months[0].split("-")); y1, m1 = map(int, months[-1].split("-"))
    keys = []
    while (y0, m0) <= (y1, m1):
        keys.append(f"{y0:04d}-{m0:02d}")
        m0 += 1
        if m0 > 12: y0, m0 = y0 + 1, 1
    return keys, [round(tot.get(k, 0.0), 2) for k in keys]

# ---------------- modeller ----------------
def naive(y, h):
    return [y[-1]] * h

def moving_average(y, h, k=3):
    return [float(np.mean(y[-k:]))] * h

def holt(y, h):
    """Holt doğrusal trend; alfa/beta ızgara aramasıyla seçilir."""
    y = np.asarray(y, float)
    if len(y) < 3:
        return naive(list(y), h)
    best = None
    for a in (0.2, 0.4, 0.6, 0.8, 1.0):
        for b in (0.0, 0.1, 0.2, 0.3):
            l, t, sse = y[0], y[1] - y[0], 0.0
            for x in y[1:]:
                f = l + t; sse += (x - f) ** 2
                ln = a * x + (1 - a) * (l + t); t = b * (ln - l) + (1 - b) * t; l = ln
            if best is None or sse < best[0]:
                best = (sse, l, t)
    _, l, t = best
    return [float(l + (i + 1) * t) for i in range(h)]

def arima(y, h):
    from statsmodels.tsa.arima.model import ARIMA  # isteğe bağlı bağımlılık
    m = ARIMA(np.asarray(y, float), order=(1, 1, 0)).fit()
    return [float(v) for v in m.forecast(h)]

def prophet(y, h, start_month):
    import pandas as pd
    from prophet import Prophet  # isteğe bağlı bağımlılık
    ds = pd.date_range(start=start_month + "-01", periods=len(y), freq="MS")
    m = Prophet(yearly_seasonality=False, weekly_seasonality=False, daily_seasonality=False)
    m.fit(pd.DataFrame({"ds": ds, "y": y}))
    fut = m.make_future_dataframe(periods=h, freq="MS")
    return [float(v) for v in m.predict(fut)["yhat"].tail(h)]

def available_models():
    models = {"naif": naive, "hareketli_ortalama": moving_average, "holt": holt}
    try:
        import statsmodels  # noqa: F401
        models["arima"] = arima
    except ImportError:
        pass
    try:
        import prophet as _p  # noqa: F401
        models["prophet"] = "prophet"
    except ImportError:
        pass
    return models

def _predict(name, fn, y, h, start_month):
    if fn == "prophet":
        return prophet(y, h, start_month)
    return fn(y, h)

def backtest(y, start_month, min_train=4):
    """Kayan başlangıçlı 1 adım ileri tahmin; model başına MAE, RMSE, MAPE."""
    res = {}
    for name, fn in available_models().items():
        errs, apes = [], []
        for t in range(min_train, len(y)):
            try:
                p = _predict(name, fn, y[:t], 1, start_month)[0]
            except Exception:
                errs = None; break
            errs.append(y[t] - p)
            if y[t] != 0:
                apes.append(abs(y[t] - p) / abs(y[t]))
        if not errs:
            continue
        e = np.asarray(errs)
        res[name] = {"MAE": round(float(np.mean(np.abs(e))), 2),
                     "RMSE": round(float(math.sqrt(np.mean(e ** 2))), 2),
                     "MAPE_%": round(100 * float(np.mean(apes)), 2) if apes else None,
                     "n": len(errs)}
    return res

def forecast(months, y, h=3):
    """En iyi modeli seçip gelecek h ayı tahmin eder."""
    if len(y) == 0:
        return {"error": "Tahmin için en az bir aylık veri gerekli."}
    # 8 aydan kısa seride geriye dönük test çok az noktaya dayanır; güvenilir değildir
    bt = backtest(y, months[0]) if len(y) >= 8 else {}
    best = min(bt, key=lambda k: bt[k]["MAE"]) if bt else "naif"
    fn = available_models()[best]
    preds = [max(0.0, round(v, 2)) for v in _predict(best, fn, y, h, months[0])]
    y0, m0 = map(int, months[-1].split("-"))
    fut = []
    for _ in range(h):
        m0 += 1
        if m0 > 12: y0, m0 = y0 + 1, 1
        fut.append(f"{y0:04d}-{m0:02d}")
    return {"history": [{"month": m, "total": v} for m, v in zip(months, y)],
            "forecast": [{"month": m, "total": v} for m, v in zip(fut, preds)],
            "model": best, "backtest": bt}

# ---------------- abonelik tabanlı projeksiyon (hibrit) ----------------
def _month_add(ym, k):
    y, m = map(int, ym.split("-")); m += k
    while m > 12: y, m = y + 1, m - 12
    while m < 1: y, m = y - 1, m + 12
    return f"{y:04d}-{m:02d}"

def subscription_projection(sub_txs, target_month, rates=None, fx_trend=None, active_days=40):
    """target_month toplamını, o aydan önce aktif görünen aboneliklerin son tutarlarından
    tahmin eder. Dövizli tutarlar son kurla çevrilip aylık kur eğilimiyle büyütülür."""
    start = target_month + "-01"
    from datetime import date as _date
    t0 = _date.fromisoformat(start)
    last = {}
    for t in sub_txs:
        if t["date"] < start:
            k = t.get("merchant")
            if k not in last or t["date"] > last[k]["date"]:
                last[k] = t
    total = 0.0
    prev_m = _month_add(target_month, -1)
    for t in last.values():
        if (t0 - _date.fromisoformat(t["date"])).days > active_days:
            continue  # son ödemesi eski: iptal edilmiş sayılır
        cur = t.get("currency", "TRY"); r = 1.0
        if cur != "TRY" and rates:
            base = rates.get(prev_m, rates.get(t["date"][:7], {}))
            r = base.get(cur, 1.0) * (1 + (fx_trend or {}).get(cur, 0.0))
        total += float(t["amount"]) * r
    return round(total, 2)

def fx_monthly_trend(rates, upto_month, k=3):
    """Son k ayın ortalama aylık kur değişimi (ör. USD için +%1,7)."""
    ms = sorted(m for m in rates if m < upto_month)[-(k + 1):]
    out = {}
    for cur in ("USD", "EUR"):
        v = [rates[m][cur] for m in ms if cur in rates[m]]
        if len(v) >= 2:
            out[cur] = (v[-1] / v[0]) ** (1 / (len(v) - 1)) - 1
    return out


# ---------------- ödeme takvimine dayalı projeksiyon ----------------
def schedule_projection(subs, months, rates=None):
    """Her aktif abonelik için son ödeme tarihinden itibaren dönemine göre gelecek
    ödeme günlerini üretir ve verilen aylara düşen tutarları toplar (TL).
    subs: detect() çıktısı (last_date, last_amount, currency, gap_days, period)."""
    from datetime import date as _date, timedelta
    import calendar
    out = {m: 0.0 for m in months}
    if not months:
        return out
    end_y, end_m = map(int, months[-1].split("-"))
    end = _date(end_y, end_m, calendar.monthrange(end_y, end_m)[1])
    for s in subs:
        cur = s.get("currency", "TRY")
        r = 1.0 if cur in ("TRY", "TL") else (rates or {}).get(cur)
        if not isinstance(r, (int, float)) or r <= 0:
            continue                      # kur yok: yanlış TL tutarı üretme
        r = float(r)
        amount = float(s["last_amount"]) * r
        d = _date.fromisoformat(s["last_date"])
        period = s.get("period")
        step_days = {"haftalık": 7, "3 aylık": None, "yıllık": None}.get(period, None)
        for _ in range(600):
            if period == "aylık" or period not in ("haftalık", "3 aylık", "yıllık"):
                months_step = 1
            elif period == "3 aylık":
                months_step = 3
            elif period == "yıllık":
                months_step = 12
            else:
                months_step = 0
            if months_step:
                y, m = d.year, d.month + months_step
                while m > 12: y, m = y + 1, m - 12
                day = min(_date.fromisoformat(s["last_date"]).day, calendar.monthrange(y, m)[1])
                d = _date(y, m, day)
            else:
                d = d + timedelta(days=step_days)
            if d > end:
                break
            key = f"{d.year:04d}-{d.month:02d}"
            if key in out:
                out[key] += amount
    return {k: round(v, 2) for k, v in out.items()}
