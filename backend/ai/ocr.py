"""Ekstre / dekont görsellerinden işlem satırlarını çıkaran OCR hattı.

Adımlar (Yimyam vd., 2020'deki akışa ek olarak eğim düzeltmesi):
 1. Gri tonlama
 2. Kontrast germe (yoğunluk aralığını 0-255'e yayma)
 3. Eğim düzeltme
 4. Otsu eşikleme ile ikilileştirme
 5. Tesseract (Türkçe + İngilizce)
 6. Alan ayrıştırma (tarih, açıklama, tutar, para birimi)
 7. Son işleme: OCR karakter hatalarının düzeltilmesi ve Levenshtein tabanlı
    satıcı sözlüğü eşleştirmesi
"""
import re
from dataclasses import dataclass, asdict, field
from typing import Optional

import cv2
import numpy as np
import pytesseract

from .textutil import match_subscription, match_known_merchant, norm_merchant

import os, shutil
TESS_LANG = "tur+eng"
# Windows'ta Tesseract PATH'te değilse varsayılan kurulum yerini kullan
if os.environ.get("TESSERACT_CMD"):
    pytesseract.pytesseract.tesseract_cmd = os.environ["TESSERACT_CMD"]
elif not shutil.which("tesseract") and os.path.exists(r"C:\Program Files\Tesseract-OCR\tesseract.exe"):
    pytesseract.pytesseract.tesseract_cmd = r"C:\Program Files\Tesseract-OCR\tesseract.exe"

# ---------------- ön işleme ----------------
def decode_image(data: bytes) -> np.ndarray:
    arr = np.frombuffer(data, np.uint8)
    img = cv2.imdecode(arr, cv2.IMREAD_COLOR)
    if img is None:
        raise ValueError("Görsel okunamadı (desteklenen biçimler: JPG, PNG).")
    return img

def contrast_stretch(gray: np.ndarray) -> np.ndarray:
    lo, hi = np.percentile(gray, (1, 99))
    if hi - lo < 1:
        return gray
    out = (gray.astype(np.float32) - lo) * 255.0 / (hi - lo)
    return np.clip(out, 0, 255).astype(np.uint8)

def estimate_skew(binary_inv: np.ndarray) -> float:
    """Metin piksellerinin yatay projeksiyon keskinliğine göre eğim açısı (derece)."""
    small = binary_inv
    scale = 1.0
    if binary_inv.shape[1] > 1000:
        scale = 1000 / binary_inv.shape[1]
        small = cv2.resize(binary_inv, None, fx=scale, fy=scale, interpolation=cv2.INTER_AREA)
    h, w = small.shape
    best_angle, best_score = 0.0, -1.0
    for angle in np.arange(-4.0, 4.01, 0.25):
        M = cv2.getRotationMatrix2D((w / 2, h / 2), angle, 1.0)
        rot = cv2.warpAffine(small, M, (w, h), flags=cv2.INTER_NEAREST, borderValue=0)
        proj = rot.sum(axis=1).astype(np.float64)
        score = np.sum((proj[1:] - proj[:-1]) ** 2)
        if score > best_score:
            best_angle, best_score = angle, score
    return float(best_angle)

def rotate(img: np.ndarray, angle: float) -> np.ndarray:
    if abs(angle) < 0.1:
        return img
    h, w = img.shape[:2]
    M = cv2.getRotationMatrix2D((w / 2, h / 2), angle, 1.0)
    return cv2.warpAffine(img, M, (w, h), flags=cv2.INTER_CUBIC, borderValue=255)

def preprocess(img: np.ndarray) -> np.ndarray:
    gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY) if img.ndim == 3 else img
    if gray.shape[1] < 1400:  # küçük görselleri büyüt
        f = 1400 / gray.shape[1]
        gray = cv2.resize(gray, None, fx=f, fy=f, interpolation=cv2.INTER_CUBIC)
    # düzensiz aydınlatma / gölge giderme
    bg = cv2.medianBlur(gray, 41)
    gray = cv2.divide(gray, bg, scale=255)
    gray = contrast_stretch(gray)
    _, inv = cv2.threshold(gray, 0, 255, cv2.THRESH_BINARY_INV + cv2.THRESH_OTSU)
    angle = estimate_skew(inv)
    gray = rotate(gray, angle)
    gray = cv2.fastNlMeansDenoising(gray, None, 10, 7, 21)
    _, binary = cv2.threshold(gray, 0, 255, cv2.THRESH_BINARY + cv2.THRESH_OTSU)
    return binary

def run_tesseract(img: np.ndarray) -> str:
    return pytesseract.image_to_string(img, lang=TESS_LANG, config="--psm 6")

# ---------------- ayrıştırma ----------------
@dataclass
class Transaction:
    date: Optional[str]          # YYYY-MM-DD
    merchant_raw: str
    merchant: str                # kanonik ad (bilinen abonelikse) ya da ham metin
    amount: Optional[float]
    currency: str
    known_subscription: bool = False
    match_score: float = 0.0
    line: str = ""
    # Dövizli işlemde bankanın aynı satırda gösterdiği TL karşılığı (ör. "2,99 USD 102,45 TL").
    # Asıl tutar/para birimi amount/currency alanında saklanır; bu alan yalnızca bilgi içindir.
    bank_try_amount: Optional[float] = None

DIGIT_FIX = str.maketrans({"O": "0", "o": "0", "D": "0", "Q": "0", "l": "1", "I": "1", "|": "1",
                           "i": "1", "S": "5", "s": "5", "B": "8", "Z": "2", "z": "2", "G": "6"})
CUR_MAP = {"TL": "TRY", "TRY": "TRY", "₺": "TRY", "USD": "USD", "$": "USD", "EUR": "EUR", "€": "EUR",
           "GBP": "GBP", "£": "GBP"}

DATE_RE = re.compile(r"^\s*([0-9OoDQlIi|SBZz]{1,2})\s*[./\-,]\s*([0-9OoDQlIi|SBZz]{1,2})\s*[./\-,]\s*([0-9OoDQlIi|SBZz]{4})")
AMT_RE = re.compile(r"(?<!\S)([0-9OolI|]{1,3}(?:\.[0-9OolI|]{3})*\s?[,.]\s?[0-9OolI|]{2})\s*([A-Za-z₺$€£]{1,4})?\s*$")
# Para birimi tutarın ÖNÜNDE: "$2.99", "USD 20.00", "€9,99", "£5.99"
_CUR_TOK = r"(?:[$€£₺]|USD|EUR|GBP|TRY|TL)"
PREFIX_AMT_RE = re.compile(r"(?:(?<=\s)|^)(" + _CUR_TOK + r")\s?(\d{1,3}(?:[.,]\d{3})*[.,]\d{2}|\d+[.,]\d{2})\s*$")
# Tutarın hemen önünde yalnız başına duran para birimi ("... USD 20.00")
TAIL_CUR_RE = re.compile(r"(?:^|\s)(" + _CUR_TOK + r")\s*$")
# Satır sonunda iki tutar: önce döviz, sonra bankanın TL karşılığı ("2,99 USD 102,45 TL")
FOREIGN_TAIL_RE = re.compile(
    r"(?:^|\s)(?:([$€£]|USD|EUR|GBP)\s?)?(\d{1,3}(?:[.,]\d{3})*[.,]\d{2}|\d+[.,]\d{2})\s?(USD|EUR|GBP|[$€£])?\s*$")
# Ay adıyla tarih: "05 Ara 2025", "5 Aralık 2025"
_AYLAR = {"oca": 1, "şub": 2, "sub": 2, "mar": 3, "nis": 4, "may": 5, "haz": 6, "tem": 7, "ağu": 8, "agu": 8,
          "eyl": 9, "eki": 10, "kas": 11, "ara": 12, "jan": 1, "feb": 2, "apr": 4, "jun": 6, "jul": 7,
          "aug": 8, "sep": 9, "oct": 10, "nov": 11, "dec": 12}
NAMED_DATE_RE = re.compile(r"^\s*(\d{1,2})\s+([A-Za-zÇĞİÖŞÜçğıöşü]{3,9})\.?\s+(\d{4})\b")
STRICT_DATE = re.compile(r"^\s*(\d{2})[./](\d{2})[./](\d{4})")
STRICT_AMT = re.compile(r"(\d{1,3}(?:\.\d{3})*,\d{2})\s*(TL|USD|EUR)\s*$")

def parse_amount(s: str) -> Optional[float]:
    s = s.translate(DIGIT_FIX).replace(" ", "")
    if "," in s and "." in s and s.rfind(".") > s.rfind(","):
        s = s.replace(",", "")            # İngilizce biçim: 1,234.56
    elif "," in s:
        s = s.replace(".", "").replace(",", ".")
    else:  # yalnızca nokta: son nokta ondalık ayırıcıdır
        parts = s.split(".")
        s = "".join(parts[:-1]) + "." + parts[-1] if len(parts) > 1 else s
    try:
        return round(float(s), 2)
    except ValueError:
        return None

def fix_currency(tok: Optional[str]) -> str:
    if not tok:
        return "TRY"
    t = tok.upper().replace("1", "L").replace("0", "O")
    if t in CUR_MAP:
        return CUR_MAP[t]
    best = min(["TL", "USD", "EUR", "GBP"], key=lambda c: sum(a != b for a, b in zip(t.ljust(3), c.ljust(3))))
    return CUR_MAP[best]

def parse_line(line: str, corrected: bool = True) -> Optional[Transaction]:
    line = line.strip()
    if corrected:
        # satır başı/sonundaki gürültü karakterlerini temizle ("- 26.12.2025 ...", "... 25,99TL |")
        line = re.sub(r"^[^0-9OoDQlIi|]{1,3}(?=[0-9OoDQlIi|]{1,2}\s*[./\-,])", "", line)
        line = re.sub(r"[^0-9A-Za-z₺$€£]+$", "", line)
        line = re.sub(r"(\d)(TL|USD|EUR|GBP)$", r"\1 \2", line)
    if len(line) < 10:
        return None
    if not corrected:
        dm, am = STRICT_DATE.match(line), STRICT_AMT.search(line)
        if not dm or not am:
            return None
        try:
            d, m, y = (int(g) for g in dm.groups())
            if not (1 <= d <= 31 and 1 <= m <= 12 and 2000 <= y <= 2100):
                return None
        except ValueError:
            return None
        amount = parse_amount(am.group(1))
        cur = CUR_MAP.get((am.group(2) or "TL").upper(), "TRY")
        merchant_raw = line[dm.end():am.start()].strip(" -:|")
        return Transaction(f"{y:04d}-{m:02d}-{d:02d}", merchant_raw, merchant_raw, amount, cur, False, 0.0, line)

    dm = DATE_RE.match(line)
    date = None
    if dm:
        try:
            d, m, y = (int(g.translate(DIGIT_FIX)) for g in dm.groups())
            if 1 <= d <= 31 and 1 <= m <= 12 and 2000 <= y <= 2100:
                date = f"{y:04d}-{m:02d}-{d:02d}"
        except ValueError:
            pass
        if date is None:
            return None
    else:
        nm = NAMED_DATE_RE.match(line)
        ay = _AYLAR.get(nm.group(2)[:3].lower()) if nm else None
        if not ay or not (1 <= int(nm.group(1)) <= 31 and 2000 <= int(nm.group(3)) <= 2100):
            return None
        dm, date = nm, f"{int(nm.group(3)):04d}-{ay:02d}-{int(nm.group(1)):02d}"

    am = AMT_RE.search(line)
    prefix_cur = None
    if not am:
        am = PREFIX_AMT_RE.search(line)          # "$2.99", "USD 20.00"
        if not am or am.start() < dm.end():
            return None
        prefix_cur, amount, cur = am.group(1), parse_amount(am.group(2)), fix_currency(am.group(1))
    else:
        amount = parse_amount(am.group(1))
        cur = fix_currency(am.group(2))
    merchant_raw = line[dm.end():am.start()].strip(" -:|")
    bank_try = None
    if prefix_cur is None and not am.group(2):
        # "... USD 20.00": para birimi tutarın önünde yazılmış
        tc = TAIL_CUR_RE.search(merchant_raw)
        if tc:
            cur = CUR_MAP[tc.group(1).upper()]
            merchant_raw = merchant_raw[:tc.start()].strip(" -:|")
    if cur == "TRY":
        # "... 2,99 USD 102,45 TL": asıl işlem dövizli, son tutar bankanın TL karşılığı
        ft = FOREIGN_TAIL_RE.search(merchant_raw)
        if ft and bool(ft.group(1)) != bool(ft.group(3)):
            bank_try = amount
            cur = CUR_MAP[(ft.group(1) or ft.group(3)).upper()]
            amount = parse_amount(ft.group(2))
            merchant_raw = merchant_raw[:ft.start()].strip(" -:|")
    merchant_raw = re.sub(r"\s+", " ", merchant_raw)
    name, score = match_subscription(merchant_raw)
    merchant = name or match_known_merchant(merchant_raw) or norm_merchant(merchant_raw)
    return Transaction(date, merchant_raw, merchant, amount, cur, name is not None, round(score, 3), line,
                       bank_try)

def extract(data: bytes, mode: str = "improved") -> dict:
    """mode='improved': ön işleme + son işleme; mode='raw': doğrudan Tesseract."""
    img = decode_image(data)
    if mode == "raw":
        gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
        text = run_tesseract(gray)
        txs = [parse_line(l, corrected=False) for l in text.splitlines()]
    else:
        text = run_tesseract(preprocess(img))
        txs = [parse_line(l, corrected=True) for l in text.splitlines()]
    txs = [t for t in txs if t is not None]
    return {"text": text, "transactions": [asdict(t) for t in txs]}

# ---------------- tekli fiş / dekont ----------------
RECEIPT_AMT = re.compile(r"(?:₺|\b(?:TRY|TL|USD|EUR)\b)\s*([0-9][0-9.,]*)|([0-9][0-9.,]*\d)\s*(₺|\b(?:TRY|TL|USD|EUR)\b)", re.I)
RECEIPT_DATE = re.compile(r"\b(\d{1,2})[./-](\d{1,2})[./-](\d{4})\b")

def parse_receipt(text: str, transactions: list) -> dict:
    """Tek bir fiş/dekont için servis, tutar, para birimi ve tarih seçer."""
    if transactions:
        best = next((t for t in transactions if t["known_subscription"]), transactions[0])
        return {"service": best["merchant"], "amount": best["amount"],
                "currency": best["currency"], "date": best["date"]}
    service = None
    for line in text.splitlines():
        name, _ = match_subscription(line)
        if name:
            service = name; break
    amount, currency = None, "TRY"
    ms = list(RECEIPT_AMT.finditer(text))
    if ms:
        m = ms[-1]
        amount = parse_amount(m.group(1) or m.group(2))
        cur_tok = re.search(r"TRY|TL|USD|EUR|₺", m.group(0), re.I)
        currency = fix_currency(cur_tok.group(0)) if cur_tok else "TRY"
    d = None
    dm = RECEIPT_DATE.search(text)
    if dm:
        dd, mm, yy = map(int, dm.groups())
        if 1 <= dd <= 31 and 1 <= mm <= 12:
            d = f"{yy:04d}-{mm:02d}-{dd:02d}"
    return {"service": service, "amount": amount, "currency": currency, "date": d}
