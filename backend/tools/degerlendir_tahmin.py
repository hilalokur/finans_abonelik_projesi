"""Tahmin modellerini sentetik kişilerin aylık abonelik gideri serilerinde karşılaştırır.
Döviz cinsinden abonelikler için SENTETİK aylık kurlar kullanılır (gerçek kur değildir).
Kullanım: python tools/degerlendir_tahmin.py data/sentetik_tespit/islemler.json
"""
import json, os, sys
from collections import defaultdict
import numpy as np
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from ai.forecast import monthly_totals, backtest, subscription_projection, fx_monthly_trend  # noqa: E402

def synthetic_rates():
    r, usd, eur = {}, 35.0, 37.0
    for m in range(1, 13):
        r[f"2025-{m:02d}"] = {"USD": round(usd, 2), "EUR": round(eur, 2)}
        usd *= 1.017; eur *= 1.02
    return r

def main():
    txs = json.load(open(sys.argv[1], encoding="utf-8"))
    by_user = defaultdict(list)
    for t in txs:
        if t["is_subscription"]:
            by_user[t["user"]].append(t)
    rates = synthetic_rates()
    agg = defaultdict(lambda: defaultdict(list))
    for u, rows in by_user.items():
        months, y = monthly_totals(rows, rates)
        if len(y) < 8:
            continue
        for name, m in backtest(y, months[0]).items():
            for k in ("MAE", "RMSE", "MAPE_%"):
                if m[k] is not None:
                    agg[name][k].append(m[k])
        # abonelik tabanlı projeksiyon: aynı kayan başlangıç noktalarında
        errs, apes = [], []
        for t in range(4, len(y)):
            p = subscription_projection(rows, months[t], rates, fx_monthly_trend(rates, months[t]))
            errs.append(y[t] - p)
            if y[t]: apes.append(abs(y[t] - p) / y[t])
        e = np.asarray(errs)
        agg["abonelik_bazli"]["MAE"].append(float(np.mean(np.abs(e))))
        agg["abonelik_bazli"]["RMSE"].append(float(np.sqrt(np.mean(e ** 2))))
        agg["abonelik_bazli"]["MAPE_%"].append(100 * float(np.mean(apes)))
    out = {n: {k: round(float(np.mean(v)), 2) for k, v in d.items()} for n, d in agg.items()}
    out["kisi_sayisi"] = len(agg["naif"]["MAE"])
    print(json.dumps(out, ensure_ascii=False, indent=1))
    json.dump(out, open(os.path.join(os.path.dirname(sys.argv[1]), "tahmin_raporu.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)

if __name__ == "__main__":
    main()
