"""Ekstrenin hangi banka ve karta ait olduğunu bulur.

Ekstre başlığındaki banka adı (ör. "Garanti BBVA", "Akbank") ve maskelenmiş kart
numarasının son 4 hanesi ("**** **** **** 1234") okunur. Her işlem bu bilgiyle
etiketlenir; böylece farklı kartların ekstreleri birlikte yüklense de karışmaz
ve her aboneliğin hangi karttan çekildiği görünür. Kart numarasının yalnızca
son 4 hanesi tutulur.
"""
import re
from typing import Optional

from .textutil import norm_merchant

# (görünen ad, ekstrede geçebilecek yazımlar). Kart programı adları yalnızca tek
# bir bankaya aitse eklendi (ör. Axess = Akbank); "Bonus", "World" gibi birden
# çok bankanın kullandığı adlar bilerek yok.
BANKALAR = [
    ("Garanti BBVA", ["GARANTI BBVA", "GARANTI BANKASI", "GARANTI"]),
    ("Akbank", ["AKBANK", "AXESS", "WINGS"]),
    ("Yapı Kredi", ["YAPI KREDI", "YAPIKREDI"]),
    ("İş Bankası", ["TURKIYE IS BANKASI", "IS BANKASI", "ISBANK", "MAXIMUM"]),
    ("Ziraat Bankası", ["ZIRAAT", "BANKKART"]),
    ("Halkbank", ["HALKBANK", "HALK BANKASI", "PARAF"]),
    ("VakıfBank", ["VAKIFBANK", "VAKIF BANK", "VAKIFLAR BANKASI"]),
    ("QNB", ["QNB", "FINANSBANK", "CARDFINANS"]),
    ("DenizBank", ["DENIZBANK"]),
    ("TEB", ["TURK EKONOMI BANKASI", "TEB"]),
    ("ING", ["ING BANK"]),
    ("Enpara", ["ENPARA"]),
    ("Kuveyt Türk", ["KUVEYT TURK"]),
    ("Albaraka", ["ALBARAKA"]),
    ("HSBC", ["HSBC"]),
    ("Şekerbank", ["SEKERBANK"]),
    ("Odeabank", ["ODEABANK"]),
    # projedeki sentetik (kurgusal) ekstreler
    ("Mavi Bank", ["MAVI BANK"]),
    ("Kuzey Finans Bankası", ["KUZEY FINANS"]),
    ("Delta Katılım", ["DELTA KATILIM"]),
    ("Örnek Bank", ["ORNEK BANK"]),
]

_KART_SATIRI = re.compile(r"KART\s*(?:NO|NUMARASI)?", re.I)
_MASKE = re.compile(r"(?:[*xX•#]{2,}[\s-]*){1,4}(\d{4})\b")
_DORT = re.compile(r"(?<!\d)(\d{4})(?!\d)")


def banka_bul(metin: str, dosya_adi: str = "") -> Optional[str]:
    # işlem satırları (tarihle başlayan) banka aramasına girmez:
    # "GARANTI EMEKLILIK" gibi bir işyeri banka sanılmasın
    ham = [
        s.strip() for s in (metin or "").splitlines()
        if s.strip() and not re.match(r"\s*\d{1,4}[./-]\d{1,2}[./-]\d{1,4}", s)
    ]
    satirlar = [norm_merchant(s) for s in ham]
    baslik = " | ".join(satirlar[:15])  # banka adı başlıkta olur; işlem satırlarına karışmasın
    for ad, yazimlar in BANKALAR:
        for y in yazimlar:
            if re.search(rf"(?<![A-Z0-9]){re.escape(y)}(?![A-Z0-9])", baslik):
                return ad
    dosya = norm_merchant(re.sub(r"[_\-.]", " ", dosya_adi or ""))
    for ad, yazimlar in BANKALAR:
        if any(re.search(rf"(?<![A-Z0-9]){re.escape(y)}(?![A-Z0-9])", dosya) for y in yazimlar):
            return ad
    # listede olmayan banka: başlıkta "... BANK / BANKASI / KATILIM" geçen ilk satır
    for s, orijinal in zip(satirlar[:8], ham[:8]):
        if re.search(r"\b(BANK|BANKA|BANKASI|KATILIM)\b", s) and len(s) <= 40:
            return orijinal if not orijinal.isupper() else orijinal.title()
    return None


def kart_son4(metin: str) -> Optional[str]:
    satirlar = (metin or "").splitlines()
    for s in satirlar[:25]:
        if _KART_SATIRI.search(s):
            d = _DORT.findall(s)
            if d:
                return d[-1]
    m = _MASKE.search(metin or "")
    return m.group(1) if m else None


def etiket(banka: Optional[str], son4: Optional[str]) -> Optional[str]:
    if banka and son4:
        return f"{banka} •••• {son4}"
    if son4:
        return f"Kart •••• {son4}"
    return banka


def kart_bilgisi(metin: str, dosya_adi: str = "") -> dict:
    b, k = banka_bul(metin, dosya_adi), kart_son4(metin)
    return {"banka": b, "kart_son4": k, "kart": etiket(b, k)}
