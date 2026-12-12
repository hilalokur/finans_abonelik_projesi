"""Sentetik kredi kartı ekstresi üretici.

Gerçek kişilere ait veri KULLANILMAZ. Kurgusal banka adları, kurgusal kart
numaraları ve rastgele harcamalarla ekstre görselleri üretir. Her görselin
yanına doğru cevabı (ground truth) içeren bir JSON yazar.

Kullanım:
    python tools/sentetik_veri.py --kisi 10 --ay 12 --cikti data/sentetik
"""
import argparse, json, math, os, random, sys
from datetime import date, timedelta
from PIL import Image, ImageDraw, ImageFilter, ImageFont

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from ai.catalog import SUBSCRIPTIONS, ONE_OFF_MERCHANTS  # noqa: E402

BANKS = ["MAVI BANK", "KUZEY FINANS BANKASI", "DELTA KATILIM", "ORNEK BANK A.S."]
FONT_CANDIDATES = {
    "regular": ["/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", "C:/Windows/Fonts/arial.ttf",
                "/Library/Fonts/Arial.ttf", "/System/Library/Fonts/Supplemental/Arial.ttf"],
    "bold": ["/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", "C:/Windows/Fonts/arialbd.ttf",
             "/Library/Fonts/Arial Bold.ttf", "/System/Library/Fonts/Supplemental/Arial Bold.ttf"],
    "mono": ["/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf", "C:/Windows/Fonts/consola.ttf",
             "/System/Library/Fonts/Menlo.ttc"],
    "sans2": ["/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf", "C:/Windows/Fonts/calibri.ttf",
              "/System/Library/Fonts/Helvetica.ttc"],
}

def font(kind, size):
    for p in FONT_CANDIDATES[kind]:
        if os.path.exists(p):
            return ImageFont.truetype(p, size)
    return ImageFont.load_default()

# ---------------- işlem üretimi ----------------
def user_transactions(rng, months, start):
    """Bir kurgusal kişinin `months` aylık işlemleri."""
    subs = rng.sample(SUBSCRIPTIONS, rng.randint(3, 7))
    txs = []
    end = add_months(start, months)
    for s in subs:
        alias = rng.choice(s["aliases"])
        day = rng.randint(1, 28)
        price = s["price"]
        first = rng.randint(0, max(0, months // 3))          # geç başlayan abonelik
        cancel = rng.random() < 0.2 and months > 4           # bazıları iptal edilir
        last = rng.randint(first + 3, months) if cancel else months
        raise_at = rng.randint(first + 1, months) if rng.random() < 0.4 else None
        for m in range(first, last):
            d = add_months(start, m).replace(day=day)
            d += timedelta(days=rng.choice([0, 0, 0, 1, 2, -1]))   # ödeme günü kayması
            if raise_at is not None and m >= raise_at:
                p = round(price * 1.25, 2)
            else:
                p = price
            txs.append({"date": d.isoformat(), "merchant_raw": alias, "merchant": s["name"],
                        "amount": p, "currency": s["currency"], "is_subscription": 1})
    # tek seferlik harcamalar
    n_one = rng.randint(6, 12) * months
    for _ in range(n_one):
        d = start + timedelta(days=rng.randint(0, (end - start).days - 1))
        m = rng.choice(ONE_OFF_MERCHANTS)
        amt = round(math.exp(rng.uniform(math.log(25), math.log(3500))), 2)
        txs.append({"date": d.isoformat(), "merchant_raw": m, "merchant": m,
                    "amount": amt, "currency": "TRY", "is_subscription": 0})
    # katalogda OLMAYAN abonelikler (zor pozitif örnek): modelin yalnızca bilinen adlara
    # bakmasını engeller
    for _ in range(rng.randint(0, 2)):
        nm = rng.choice(["DIJITAL GAZETE ABONELIK", "BULUTYEDEK YAZILIM", "DIL OKULU ONLINE",
                         "OYUN KULUBU UYELIK", "PODCAST PLUS", "HABER PORTALI PREMIUM",
                         "KODLAMA AKADEMI", "FOTO DEPO HIZMET"])
        price = round(rng.uniform(30, 400), 2); day = rng.randint(1, 28)
        first = rng.randint(0, months // 2)
        for m in range(first, months):
            d = add_months(start, m).replace(day=day) + timedelta(days=rng.choice([0, 0, 1, -1, 2]))
            txs.append({"date": d.isoformat(), "merchant_raw": nm, "merchant": nm,
                        "amount": price, "currency": "TRY", "is_subscription": 1})
    # bilinen şirketlerden TEK SEFERLİK alımlar (zor negatif örnek): ör. uygulama satın alma
    for _ in range(rng.randint(0, 6)):
        nm = rng.choice(["APPLE.COM/BILL", "GOOGLE *GOOGLE ONE", "AMZN PRIME", "SPOTIFY"])
        d = start + timedelta(days=rng.randint(0, (end - start).days - 1))
        txs.append({"date": d.isoformat(), "merchant_raw": nm, "merchant": nm,
                    "amount": round(rng.uniform(15, 900), 2), "currency": "TRY", "is_subscription": 0})
    # aynı yerden düzenli ama abonelik olmayan alışveriş (zor negatif örnek)
    if rng.random() < 0.6:
        m = rng.choice(["MIGROS", "SHELL", "ISTANBULKART DOLUM"])
        for k in range(months):
            d = add_months(start, k).replace(day=rng.randint(1, 28))
            txs.append({"date": d.isoformat(), "merchant_raw": m, "merchant": m,
                        "amount": round(rng.uniform(150, 1800), 2), "currency": "TRY",
                        "is_subscription": 0})
    txs.sort(key=lambda t: t["date"])
    return txs

def add_months(d, n):
    y, m = divmod(d.month - 1 + n, 12)
    return date(d.year + y, m + 1, 1)

# ---------------- biçimlendirme ----------------
def fmt_amount(a, style):
    s = f"{a:,.2f}".replace(",", "X").replace(".", ",").replace("X", ".")
    return s

def fmt_date(d, style):
    y, m, dd = d.split("-")
    return {"dot": f"{dd}.{m}.{y}", "slash": f"{dd}/{m}/{y}"}[style]

TEMPLATES = [
    {"date": "dot", "cur_pos": "after", "font": "regular", "cols": ("İşlem Tarihi", "Açıklama", "Tutar")},
    {"date": "slash", "cur_pos": "after", "font": "sans2", "cols": ("Tarih", "İşlem", "Tutar")},
    {"date": "dot", "cur_pos": "after", "font": "mono", "cols": ("TARİH", "AÇIKLAMA", "TUTAR")},
]

def line_text(t, tpl):
    cur = "TL" if t["currency"] == "TRY" else t["currency"]
    return fmt_date(t["date"], tpl["date"]), t["merchant_raw"], f"{fmt_amount(t['amount'], tpl)} {cur}"

def render_page(rows, tpl, bank, period, card, rng):
    W, H = 1240, 1754  # A4 @150 dpi
    img = Image.new("RGB", (W, H), "white")
    dr = ImageDraw.Draw(img)
    fb, fr = font("bold", 34), font(tpl["font"], 24)
    dr.text((80, 70), bank, fill=(20, 40, 90), font=fb)
    dr.text((80, 125), "KREDİ KARTI HESAP ÖZETİ", fill="black", font=font("bold", 26))
    dr.text((80, 170), f"Kart No: {card}", fill="black", font=fr)
    dr.text((80, 205), f"Hesap Dönemi: {period}", fill="black", font=fr)
    dr.text((80, 240), "Ad Soyad: ********", fill="black", font=fr)
    y = 320
    x_cols = [80, 320, 1150]
    dr.rectangle([70, y - 10, W - 70, y + 38], fill=(230, 235, 245))
    dr.text((x_cols[0], y), tpl["cols"][0], fill="black", font=font("bold", 24))
    dr.text((x_cols[1], y), tpl["cols"][1], fill="black", font=font("bold", 24))
    tw = dr.textlength(tpl["cols"][2], font=font("bold", 24))
    dr.text((x_cols[2] - tw, y), tpl["cols"][2], fill="black", font=font("bold", 24))
    y += 62
    lines = []
    for t in rows:
        a, b, c = line_text(t, tpl)
        dr.text((x_cols[0], y), a, fill="black", font=fr)
        dr.text((x_cols[1], y), b, fill="black", font=fr)
        cw = dr.textlength(c, font=fr)
        dr.text((x_cols[2] - cw, y), c, fill="black", font=fr)
        lines.append(f"{a} {b} {c}")
        y += 44
    return img, lines

def degrade(img, rng, level):
    """Düşük kalite: döndürme, bulanıklık, küçültme, gürültü, JPEG."""
    if level == "iyi":
        return img
    img = img.rotate(rng.uniform(-2.5, 2.5), expand=True, fillcolor="white")
    img = img.filter(ImageFilter.GaussianBlur(rng.uniform(0.6, 1.3)))
    w, h = img.size
    s = rng.uniform(0.55, 0.75)
    img = img.resize((int(w * s), int(h * s))).resize((w, h))
    px = img.load()
    for _ in range(int(w * h * 0.002)):
        x, y = rng.randrange(w), rng.randrange(h)
        v = rng.randint(80, 200)
        px[x, y] = (v, v, v)
    # hafif gölge
    shade = Image.new("L", img.size, 0)
    sd = ImageDraw.Draw(shade)
    sd.rectangle([0, 0, w // 3, h], fill=40)
    shade = shade.filter(ImageFilter.GaussianBlur(120))
    dark = Image.new("RGB", img.size, (0, 0, 0))
    img = Image.composite(dark, img, shade)
    return img

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--kisi", type=int, default=10)
    ap.add_argument("--ay", type=int, default=12)
    ap.add_argument("--cikti", default="data/sentetik")
    ap.add_argument("--dusuk-oran", type=float, default=0.4, help="düşük kaliteli görsel oranı")
    ap.add_argument("--tohum", type=int, default=42)
    ap.add_argument("--sadece-islem", action="store_true", help="görsel üretme, yalnızca işlem JSON'u")
    a = ap.parse_args()
    rng = random.Random(a.tohum)
    os.makedirs(os.path.join(a.cikti, "gorseller"), exist_ok=True)
    start = date(2025, 1, 1)
    index, all_tx = [], []
    for k in range(a.kisi):
        uid = f"kisi{k+1:02d}"
        txs = user_transactions(rng, a.ay, start)
        for t in txs:
            t["user"] = uid
        all_tx += txs
        if a.sadece_islem:
            continue
        bank, tpl = rng.choice(BANKS), rng.choice(TEMPLATES)
        card = f"**** **** **** {rng.randint(1000, 9999)}"
        for m in range(a.ay):
            ms = add_months(start, m); me = add_months(start, m + 1)
            rows = [t for t in txs if ms.isoformat() <= t["date"] < me.isoformat()]
            # ekstre sayfası ~28 satır alır; fazlaysa sayfalara böl
            for p in range(0, len(rows), 28):
                chunk = rows[p:p + 28]
                period = f"{ms.strftime('%d.%m.%Y')} - {(me - timedelta(days=1)).strftime('%d.%m.%Y')}"
                img, lines = render_page(chunk, tpl, bank, period, card, rng)
                level = "dusuk" if rng.random() < a.dusuk_oran else "iyi"
                img = degrade(img, rng, level)
                name = f"{uid}_{ms.strftime('%Y%m')}_s{p//28+1}_{level}"
                path = os.path.join(a.cikti, "gorseller", name + ".jpg")
                img.save(path, quality=90 if level == "iyi" else 45)
                gt = {"gorsel": os.path.basename(path), "kalite": level, "sablon": TEMPLATES.index(tpl),
                      "satirlar": lines,
                      "islemler": [{k2: t[k2] for k2 in ("date", "merchant_raw", "merchant", "amount", "currency")} for t in chunk]}
                with open(os.path.join(a.cikti, "gorseller", name + ".json"), "w", encoding="utf-8") as f:
                    json.dump(gt, f, ensure_ascii=False, indent=1)
                index.append(gt["gorsel"])
    with open(os.path.join(a.cikti, "islemler.json"), "w", encoding="utf-8") as f:
        json.dump(all_tx, f, ensure_ascii=False, indent=1)
    print(f"{len(index)} görsel, {len(all_tx)} işlem -> {a.cikti}")

if __name__ == "__main__":
    main()
