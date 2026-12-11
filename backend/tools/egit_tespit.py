"""Yinelenen ödeme sınıflandırıcısını sentetik veriyle eğitir ve değerlendirir.

Kişi bazında ayırma yapılır (aynı kişinin verisi hem eğitimde hem testte olmaz).
Kural tabanlı yöntem ile hibrit (kural + Rastgele Orman) karşılaştırılır; fark McNemar
testiyle raporlanır.
Kullanım: python tools/egit_tespit.py data/sentetik_tespit/islemler.json
"""
import json, os, pickle, sys
from collections import defaultdict
import numpy as np
from sklearn.ensemble import RandomForestClassifier, GradientBoostingClassifier
from sklearn.metrics import precision_recall_fscore_support
from sklearn.model_selection import GroupKFold
from scipy.stats import binomtest
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from ai.recurring import FEATURES, features, group_transactions, rule_decision, MODEL_PATH  # noqa

def build(txs):
    by_user = defaultdict(list)
    for t in txs:
        by_user[t["user"]].append(t)
    X, y, groups, rules = [], [], [], []
    for u, rows in by_user.items():
        for key, g in group_transactions(rows).items():
            if len(g) < 2:
                continue
            f = features(g, key)
            X.append([f[k] for k in FEATURES])
            y.append(int(sum(r["is_subscription"] for r in g) > len(g) / 2))
            groups.append(u)
            rules.append(int(rule_decision(f)[0]))
    return np.array(X), np.array(y), np.array(groups), np.array(rules)

def prf(y, p):
    pr, rc, f1, _ = precision_recall_fscore_support(y, p, average="binary", zero_division=0)
    return {"kesinlik": round(pr, 3), "duyarlilik": round(rc, 3), "F1": round(f1, 3)}

def main():
    txs = json.load(open(sys.argv[1], encoding="utf-8"))
    X, y, g, rules = build(txs)
    print(f"{len(y)} satıcı grubu, {y.sum()} abonelik, {len(set(g))} kişi")
    res = {"kural": prf(y, rules)}
    for name, mk in (("rastgele_orman", lambda: RandomForestClassifier(300, random_state=0, class_weight="balanced")),
                     ("gradyan_artirma", lambda: GradientBoostingClassifier(random_state=0))):
        pred = np.zeros_like(y)
        for tr, te in GroupKFold(5).split(X, y, g):
            m = mk().fit(X[tr], y[tr]); pred[te] = m.predict(X[te])
        res[name] = prf(y, pred)
        if name == "rastgele_orman":
            rf_pred = pred
    # McNemar: kural vs rastgele orman
    b = int(((rules == y) & (rf_pred != y)).sum()); c = int(((rules != y) & (rf_pred == y)).sum())
    res["mcnemar_kural_vs_RO"] = {"b": b, "c": c, "p": round(binomtest(min(b, c), b + c, 0.5).pvalue, 4) if b + c else 1.0}
    print(json.dumps(res, ensure_ascii=False, indent=1))
    final = RandomForestClassifier(300, random_state=0, class_weight="balanced").fit(X, y)
    with open(MODEL_PATH, "wb") as f:
        pickle.dump(final, f)
    imp = sorted(zip(FEATURES, final.feature_importances_), key=lambda t: -t[1])
    print("öznitelik önemleri:", [(k, round(v, 3)) for k, v in imp])
    json.dump(res, open(os.path.join(os.path.dirname(sys.argv[1]), "tespit_raporu.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)

if __name__ == "__main__":
    main()
