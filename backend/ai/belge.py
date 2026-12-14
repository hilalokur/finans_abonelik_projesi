"""Ekstre dosyalarını işlem listesine çevirir: görsel, PDF ve CSV.

- Görsel (PNG/JPG): OCR (ocr.extract).
- PDF: Metin katmanı varsa (bankaların indirilebilir ekstreleri) satırlar doğrudan
  okunur; OCR'dan daha doğrudur. Metin yoksa (taranmış PDF) her sayfa 300 dpi
  görüntüye çevrilip OCR'dan geçirilir.
- CSV: İnternet bankacılığından indirilen hesap/kart hareketleri. Ayırıcı (; , tab),
  karakter kodlaması (UTF-8, Windows-1254), Türkçe tarih (15.06.2026) ve tutar
  (1.234,56) biçimleri otomatik tanınır.
Hepsi aynı biçimde işlem döndürür: date, merchant_raw, merchant, amount, currency,
known_subscription, match_score, line.
"""
import csv
import hashlib
import io
import re
from dataclasses import asdict
from typing import Optional

from . import kart, ocr
from .textutil import gorunen_ad, match_known_merchant, match_subscription, norm_merchant

MAX_PDF_PAGES = 20


def tur(data: bytes, filename: str = "") -> str:
    name = (filename or "").lower()
    if data[:5] == b"%PDF-" or name.endswith(".pdf"):
        return "pdf"
    if name.endswith((".csv", ".txt")):
        return "csv"
    if data[:3] == b"\xff\xd8\xff" or data[:8] == b"\x89PNG\r\n\x1a\n":
        return "gorsel"
    # uzantısız metin dosyası: satırlarda tarih + ayırıcı varsa CSV say
    try:
        head = data[:2000].decode("utf-8")
        if re.search(r"\d{1,2}[./-]\d{1,2}[./-]\d{2,4}", head) and re.search(r"[;,\t]", head):
            return "csv"
    except UnicodeDecodeError:
        pass
    return "gorsel"


def oku(data: bytes, filename: str = "") -> dict:
    """Dosyayı okur: {'tur', 'yontem', 'transactions', 'banka', 'kart', ...}.
    Her işleme ekstrenin ait olduğu kart eklenir ('card', ör. 'Garanti BBVA •••• 1234')."""
    t = tur(data, filename)
    if t == "pdf":
        out = pdf_oku(data)
    elif t == "csv":
        out = {"tur": "csv", "yontem": "csv", "transactions": csv_oku(data), "metin": _decode(data)[:4000]}
    else:
        r = ocr.extract(data)
        out = {"tur": "gorsel", "yontem": "ocr", "transactions": r["transactions"], "metin": r["text"]}
    metin = out.pop("metin", "")
    out["kaynak_id"] = hashlib.sha256(data).hexdigest()[:16]   # aynı dosya yeniden yüklenirse tanınır
    out["metin_var"] = bool(metin.strip())
    out["donem"] = donem_bul(metin)
    bilgi = kart.kart_bilgisi(metin, filename)
    out.update(bilgi)
    out["transactions"] = [t for t in out["transactions"] if not ozet_satiri_mi(t)]
    for sira, tx in enumerate(out["transactions"]):
        tx["card"] = bilgi["kart"]
        tx["kaynak"] = filename or "ekstre"   # kartı bulunamayan ekstreleri ayırmak için
        tx["kaynak_id"] = out["kaynak_id"]
        tx["sira"] = sira
        tx["gorunen_ad"] = gorunen_ad(tx.get("merchant") or "", tx.get("merchant_raw") or "")
        if out["donem"]:
            tx["donem"] = out["donem"]           # ekstre dönemi, ör. '01.11.2026 - 30.11.2026'
    return out


# Ekstrenin özet satırları (dönem, toplam borç, asgari ödeme...) işlem değildir.
_OZET = re.compile(
    r"(hesap kesim|son [öo]deme|d[öo]nem (borcu|i[çc]i|toplam)|toplam (bor[çc]|harcama|tutar)|"
    r"asgari|[öo]nceki (d[öo]nem|bakiye|ekstre)|ekstre (borcu|tutar|toplam)|kart limiti|"
    r"kullan[ıi]labilir limit|bakiye|devreden|statement|minimum payment|total due)",
    re.IGNORECASE,
)


_DONEM = re.compile(r"(\d{1,2}[./]\d{1,2}[./]\d{4})\s*[-–—]\s*(\d{1,2}[./]\d{1,2}[./]\d{4})")


def donem_bul(metin: str) -> Optional[str]:
    """Ekstre başlığındaki dönem aralığı ('01.11.2026 - 30.11.2026'); yoksa None."""
    for satir in (metin or "").splitlines()[:30]:
        m = _DONEM.search(satir)
        if m:
            return f"{m.group(1).replace('/', '.')} - {m.group(2).replace('/', '.')}"
    return None


def ozet_satiri_mi(tx: dict) -> bool:
    ad = f"{tx.get('merchant') or ''} {tx.get('merchant_raw') or ''}".strip()
    if not re.search(r"[A-Za-zÇĞİÖŞÜçğıöşü]", ad):   # ör. "30.11.2026": yalnız tarih/rakam
        return True
    return bool(_OZET.search(ad))


# ---------------------------------------------------------------- PDF
def pdf_oku(data: bytes) -> dict:
    try:
        import pdfplumber
    except ImportError as e:
        raise ValueError("PDF okumak için 'pip install pdfplumber' gerekli.") from e
    txs, yontem = [], set()
    try:
        pdf = pdfplumber.open(io.BytesIO(data))
    except Exception as e:
        raise ValueError("PDF açılamadı: dosya şifreli ya da bozuk olabilir. Bankanın sitesinden "
                         "ekstreyi yeniden indirip tekrar deneyin.") from e
    metin = ""
    metinli_bos = 0
    with pdf:
        toplam_sayfa = len(pdf.pages)
        pages = pdf.pages[:MAX_PDF_PAGES]
        for page in pages:
            text = page.extract_text() or ""
            if not metin and text.strip():
                metin = text
            satirlar = [ocr.parse_line(l) for l in text.splitlines()]
            satirlar = [s for s in satirlar if s]
            if satirlar:
                # metin katmanından okunan satır (tek işlemli sayfa dahil) OCR'dan daha doğrudur
                txs += [asdict(s) for s in satirlar]
                yontem.add("pdf_metin")
                continue
            if text.strip():
                metinli_bos += 1                 # metin var ama işlem satırı tanınmadı
            # metin katmanı yok / yetersiz: sayfayı görüntüye çevirip OCR
            img = page.to_image(resolution=300).original
            buf = io.BytesIO()
            img.convert("RGB").save(buf, format="PNG")
            r = ocr.extract(buf.getvalue())
            txs += r["transactions"]
            metin = metin or r["text"]
            yontem.add("pdf_ocr")
    out = {"tur": "pdf", "yontem": "+".join(sorted(yontem)) or "pdf", "sayfa": len(pages),
           "transactions": txs, "metin": metin}
    if toplam_sayfa > MAX_PDF_PAGES:
        out["uyari"] = f"PDF {toplam_sayfa} sayfa; yalnızca ilk {MAX_PDF_PAGES} sayfa okundu."
    if not txs:
        out["asama"] = ("islem_satiri" if metinli_bos else "ocr")
    return out


# ---------------------------------------------------------------- CSV
_DATE_PATTERNS = [
    (re.compile(r"^\s*(\d{1,2})[./-](\d{1,2})[./-](\d{4})"), "dmy"),
    (re.compile(r"^\s*(\d{4})-(\d{1,2})-(\d{1,2})"), "ymd"),
    (re.compile(r"^\s*(\d{1,2})[./-](\d{1,2})[./-](\d{2})\b"), "dmy2"),
]
_CUR = {"TL": "TRY", "TRY": "TRY", "₺": "TRY", "USD": "USD", "$": "USD", "EUR": "EUR", "€": "EUR", "GBP": "GBP", "£": "GBP"}


def _decode(data: bytes) -> str:
    for enc in ("utf-8-sig", "cp1254", "iso-8859-9", "latin-1"):
        try:
            return data.decode(enc)
        except UnicodeDecodeError:
            continue
    return data.decode("utf-8", errors="replace")


def _tarih(s: str) -> Optional[str]:
    for pat, kind in _DATE_PATTERNS:
        m = pat.match(s or "")
        if not m:
            continue
        a, b, c = (int(x) for x in m.groups())
        if kind == "ymd":
            y, mo, d = a, b, c
        else:
            d, mo, y = a, b, (c + 2000 if kind == "dmy2" else c)
        if 1 <= d <= 31 and 1 <= mo <= 12 and 2000 <= y <= 2100:
            return f"{y:04d}-{mo:02d}-{d:02d}"
    return None


def _tutar(s: str) -> Optional[float]:
    """'1.234,56' / '-149,99 TL' / '1,234.56' / '(25.00)' -> float."""
    if s is None:
        return None
    t = s.strip().replace(" ", "").replace(" ", "")
    neg = t.startswith("-") or t.startswith("(") or t.endswith("-")
    t = re.sub(r"[^0-9.,]", "", t)
    if not t or not re.search(r"\d", t):
        return None
    if "," in t and "." in t:
        # son görülen ayırıcı ondalık ayırıcıdır
        if t.rfind(",") > t.rfind("."):
            t = t.replace(".", "").replace(",", ".")
        else:
            t = t.replace(",", "")
    elif "," in t:
        t = t.replace(",", ".") if re.search(r",\d{1,2}$", t) else t.replace(",", "")
    elif t.count(".") > 1 or re.search(r"\.\d{3}$", t):
        t = t.replace(".", "")  # 1.234 (binlik)
    try:
        v = float(t)
    except ValueError:
        return None
    return -v if neg else v


def _para_birimi(row: list, tutar_hucresi: str = "") -> str:
    # Önce tutar hücresindeki sembol/kod ("$2.99", "€9,99", "2,99 USD")
    t = (tutar_hucresi or "").strip().upper()
    for k, v in _CUR.items():
        if (len(k) == 1 and k in t) or (len(k) >= 2 and re.search(rf"(?<![A-Z]){re.escape(k)}(?![A-Z])", t)):
            return v
    for cell in row:
        c = (cell or "").strip().upper()
        if c in _CUR:
            return _CUR[c]
        for k, v in _CUR.items():
            if len(k) >= 2 and re.search(rf"\b{re.escape(k)}\b", c):
                return v
    return "TRY"


def csv_oku(data: bytes) -> list:
    text = _decode(data)
    sample = text[:5000]
    try:
        delim = csv.Sniffer().sniff(sample, delimiters=";,\t|").delimiter
    except csv.Error:
        delim = ";" if sample.count(";") >= sample.count(",") else ","
    rows = [r for r in csv.reader(io.StringIO(text), delimiter=delim) if any(c.strip() for c in r)]
    if not rows:
        return []

    # Sütunları içeriğe göre bul: tarih, tutar, açıklama
    width = max(len(r) for r in rows)
    def col(i):
        return [r[i] if i < len(r) else "" for r in rows]
    date_col = max(range(width), key=lambda i: sum(_tarih(c) is not None for c in col(i)))
    if sum(_tarih(c) is not None for c in col(date_col)) == 0:
        return []
    def amount_score(i):
        return sum(1 for c in col(i) if _tutar(c) is not None and re.search(r"[.,]\d{2}\b", c or ""))
    amount_cols = [i for i in range(width) if i != date_col and amount_score(i) > 0]
    if not amount_cols:
        return []
    # birden çok tutar sütunu varsa (Tutar / Bakiye) başlığa bak, yoksa ilkini al
    header = [c.lower() for c in rows[0]]
    def is_balance(i):
        return i < len(header) and re.search(r"bakiye|balance", header[i])
    amount_cols.sort(key=lambda i: (bool(is_balance(i)), -amount_score(i)))
    amount_col = amount_cols[0]
    desc_col = max(
        (i for i in range(width) if i not in (date_col, amount_col)),
        key=lambda i: sum(len(re.sub(r"[^A-Za-zÇĞİÖŞÜçğıöşü]", "", c)) for c in col(i)),
        default=None,
    )

    parsed = []
    for r in rows:
        if date_col >= len(r) or amount_col >= len(r):
            continue
        d = _tarih(r[date_col])
        a = _tutar(r[amount_col])
        if not d or a is None or a == 0:
            continue
        desc = (r[desc_col] if desc_col is not None and desc_col < len(r) else "").strip()
        parsed.append((d, desc, a, _para_birimi(r, r[amount_col]), delim.join(r)))
    if not parsed:
        return []
    # Hesap hareketlerinde giderler eksi, gelirler artı yazılır: ikisi de varsa
    # yalnızca giderler alınır. Kart ekstrelerinde hepsi artıdır.
    has_neg = any(a < 0 for _, _, a, _, _ in parsed)
    out = []
    for d, desc, a, cur, line in parsed:
        if has_neg and a > 0:
            continue
        name, score = match_subscription(desc)
        merchant = name or match_known_merchant(desc) or norm_merchant(desc)
        out.append({
            "date": d, "merchant_raw": desc, "merchant": merchant, "amount": round(abs(a), 2),
            "currency": cur, "known_subscription": name is not None,
            "match_score": round(score, 3), "line": line,
        })
    return out
