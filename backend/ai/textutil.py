"""Levenshtein uzaklığı ve satıcı adı eşleştirme."""
import re
from .catalog import alias_table, ONE_OFF_MERCHANTS

def levenshtein(a: str, b: str) -> int:
    if a == b:
        return 0
    if len(a) < len(b):
        a, b = b, a
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        cur = [i]
        for j, cb in enumerate(b, 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (ca != cb)))
        prev = cur
    return prev[-1]

def similarity(a: str, b: str) -> float:
    if not a and not b:
        return 1.0
    return 1 - levenshtein(a, b) / max(len(a), len(b))

_TR = str.maketrans("İIŞĞÜÖÇışğüöç", "IISGUOCisguoc")

def norm_merchant(s: str) -> str:
    s = s.translate(_TR).upper()
    s = re.sub(r"[^A-Z0-9*.&/+ ]", "", s)
    return re.sub(r"\s+", " ", s).strip()

_ALIASES = {norm_merchant(k): v for k, v in alias_table().items()}

def match_subscription(raw: str, threshold: float = 0.75):
    """Ekstredeki satıcı yazısını bilinen bir aboneliğe eşler.
    Dönüş: (kanonik_ad | None, benzerlik)"""
    n = norm_merchant(raw)
    if not n:
        return None, 0.0
    if n in _ALIASES:
        return _ALIASES[n], 1.0
    best, score = None, 0.0
    for alias, name in _ALIASES.items():
        sc = similarity(n, alias)
        # takma ad, satırın içinde geçiyorsa (ör. 'NETFLIX.COM ISTANBUL')
        if len(alias) >= 5 and alias in n:
            # birden çok yazım geçiyorsa en uzun (en belirgin) olan kazanır:
            # "APPLE.COM/BILL ICLOUD+" -> iCloud, yalnız "APPLE.COM/BILL" -> Apple Servisleri
            sc = max(sc, 0.9 + min(len(alias), 60) / 1000)
        if sc > score:
            best, score = name, sc
    return (best, score) if score >= threshold else (None, score)

_KNOWN = {norm_merchant(m): m for m in ONE_OFF_MERCHANTS}

def match_known_merchant(raw: str, threshold: float = 0.8):
    """Abonelik olmayan bilinen işyerleri için sözlük düzeltmesi (ör. 'DER' -> 'D&R')."""
    n = norm_merchant(raw)
    if n in _KNOWN:
        return _KNOWN[n]
    best, score = None, 0.0
    for k, v in _KNOWN.items():
        sc = similarity(n, k)
        if sc > score:
            best, score = v, sc
    # kısa adlarda (<=4 harf) tek harf hatasına izin ver
    if best and (score >= threshold or (len(n) <= 4 and levenshtein(n, norm_merchant(best)) <= 1)):
        return best
    return None


def gorunen_ad(merchant: str, merchant_raw: str = "") -> str:
    """Kullanıcıya gösterilecek ad. "APPLE.COM/BILL" iCloud olarak eşleşir (katalog/ölçümler değişmesin
    diye) ama satırda ICLOUD yazmıyorsa hangi Apple hizmeti olduğu bilinemez: "Apple Servisleri" denir."""
    if merchant == "iCloud" and merchant_raw and "ICLOUD" not in norm_merchant(merchant_raw):
        return "Apple Servisleri"
    return merchant
