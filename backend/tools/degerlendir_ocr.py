"""OCR doğruluk ölçümü: ham Tesseract ile iyileştirilmiş hattı karşılaştırır.

Ölçütler: alan bazlı doğruluk (tarih, satıcı, tutar, para birimi, tüm alanlar),
satır bulma oranı ve karakter hata oranı (CER). Kalite (iyi/düşük) ayrı raporlanır.
Kullanım: python tools/degerlendir_ocr.py data/sentetik/gorseller [--limit N]
"""
import argparse, glob, json, os, sys
from concurrent.futures import ProcessPoolExecutor
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from ai import ocr                      # noqa: E402
from ai.textutil import levenshtein, norm_merchant  # noqa: E402

FIELDS = ["date", "merchant", "amount", "currency"]

def align(gt, pred):
    """Her doğru satıra en iyi tahmin satırını (tarih+tutar benzerliği) eşle."""
    used, pairs = set(), []
    for g in gt:
        best, bs = None, -1
        for i, p in enumerate(pred):
            if i in used:
                continue
            s = (p["date"] == g["date"]) * 2 + (p["amount"] == g["amount"]) * 2 \
                + (norm_merchant(p["merchant_raw"]) == norm_merchant(g["merchant_raw"]))
            if s > bs:
                best, bs = i, s
        if best is not None and bs > 0:
            used.add(best); pairs.append((g, pred[best]))
        else:
            pairs.append((g, None))
    return pairs

def cer(gt_lines, text):
    lines = [l.strip() for l in text.splitlines() if l.strip()]
    tot = dist = 0
    for g in gt_lines:
        d = min((levenshtein(g, l) for l in lines), default=len(g))
        dist += min(d, len(g)); tot += len(g)
    return dist, tot

def score_one(path):
    gt = json.load(open(path[:-4] + ".json", encoding="utf-8"))
    data = open(path, "rb").read()
    out = {"kalite": gt["kalite"]}
    for mode in ("raw", "improved"):
        r = ocr.extract(data, mode)
        pairs = align(gt["islemler"], r["transactions"])
        c = {f: 0 for f in FIELDS}; c["all"] = 0; c["found"] = 0
        for g, p in pairs:
            if p is None:
                continue
            c["found"] += 1
            ok = {"date": p["date"] == g["date"],
                  "amount": p["amount"] is not None and abs(p["amount"] - g["amount"]) < 0.005,
                  "currency": p["currency"] == g["currency"],
                  "merchant": (p["merchant"] == g["merchant"]) if mode == "improved"
                              else norm_merchant(p["merchant_raw"]) == norm_merchant(g["merchant_raw"])}
            for f in FIELDS:
                c[f] += ok[f]
            c["all"] += all(ok.values())
        d, t = cer(gt["satirlar"], r["text"])
        out[mode] = {"n": len(gt["islemler"]), **c, "cer_d": d, "cer_t": t}
    return out

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("klasor"); ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--rapor", default="")
    a = ap.parse_args()
    files = sorted(glob.glob(os.path.join(a.klasor, "*.jpg")))
    if a.limit:
        files = files[:a.limit]
    with ProcessPoolExecutor() as ex:
        res = list(ex.map(score_one, files))
    report = {}
    for q in ("iyi", "dusuk", "tumu"):
        sub = [r for r in res if q == "tumu" or r["kalite"] == q]
        if not sub:
            continue
        report[q] = {"gorsel": len(sub)}
        for mode in ("raw", "improved"):
            n = sum(r[mode]["n"] for r in sub)
            agg = {k: sum(r[mode][k] for r in sub) for k in FIELDS + ["all", "found", "cer_d", "cer_t"]}
            report[q][mode] = {
                "satir": n,
                "satir_bulma_%": round(100 * agg["found"] / n, 1),
                **{f"{f}_%": round(100 * agg[f] / n, 1) for f in FIELDS},
                "tum_alanlar_%": round(100 * agg["all"] / n, 1),
                "ortalama_alan_%": round(100 * sum(agg[f] for f in FIELDS) / (4 * n), 1),
                "CER_%": round(100 * agg["cer_d"] / agg["cer_t"], 2),
            }
    print(json.dumps(report, ensure_ascii=False, indent=1))
    if a.rapor:
        json.dump(report, open(a.rapor, "w", encoding="utf-8"), ensure_ascii=False, indent=1)

if __name__ == "__main__":
    main()
