"""Şifre özeti (PBKDF2) ve imzalı oturum anahtarı (token).

Şifreler veritabanında asla açık tutulmaz: rastgele tuz + PBKDF2-SHA256.
Token biçimi: <kullanıcıId>.<bitişZamanı>.<HMAC imzası>
"""
import base64
import hashlib
import hmac
import os
import secrets
import time
from pathlib import Path

ITERASYON = 200_000
TOKEN_SURESI = 30 * 24 * 3600  # 30 gün
_ANAHTAR_DOSYASI = Path(__file__).resolve().parent.parent / ".gizli_anahtar"


def _gizli_anahtar() -> bytes:
    env = os.environ.get("APP_SECRET")
    if env:
        return env.encode()
    if not _ANAHTAR_DOSYASI.exists():
        _ANAHTAR_DOSYASI.write_text(secrets.token_hex(32), encoding="utf8")
    return _ANAHTAR_DOSYASI.read_text(encoding="utf8").strip().encode()


def sifre_ozeti(sifre: str) -> str:
    tuz = secrets.token_bytes(16)
    ozet = hashlib.pbkdf2_hmac("sha256", sifre.encode(), tuz, ITERASYON)
    return "pbkdf2_sha256${}${}${}".format(
        ITERASYON,
        base64.b64encode(tuz).decode(),
        base64.b64encode(ozet).decode(),
    )


def sifre_dogru(sifre: str, kayitli: str) -> bool:
    try:
        _, it, tuz, ozet = kayitli.split("$")
        hesap = hashlib.pbkdf2_hmac(
            "sha256", sifre.encode(), base64.b64decode(tuz), int(it)
        )
        return hmac.compare_digest(hesap, base64.b64decode(ozet))
    except (ValueError, TypeError):
        return False


def _imza(mesaj: str) -> str:
    return hmac.new(_gizli_anahtar(), mesaj.encode(), hashlib.sha256).hexdigest()


def token_uret(kullanici_id: int) -> str:
    mesaj = f"{kullanici_id}.{int(time.time()) + TOKEN_SURESI}"
    return f"{mesaj}.{_imza(mesaj)}"


def token_coz(token: str) -> int | None:
    try:
        kid, bitis, imza = token.split(".")
    except ValueError:
        return None
    if not hmac.compare_digest(imza, _imza(f"{kid}.{bitis}")):
        return None
    if int(bitis) < time.time():
        return None
    return int(kid)


# ---- Google anahtarı doğrulama -------------------------------------------------

GOOGLE_TOKENINFO = "https://oauth2.googleapis.com/tokeninfo"


def google_dogrula(id_token: str | None, access_token: str | None) -> dict:
    """Google'ın tokeninfo servisiyle anahtarı doğrular; {email, name} döner.

    GOOGLE_CLIENT_ID ortam değişkeni verilmişse anahtarın bu uygulama için
    üretildiği (aud/azp) de kontrol edilir.
    """
    import requests  # main.py zaten kullanıyor

    if id_token:
        params = {"id_token": id_token}
    elif access_token:
        params = {"access_token": access_token}
    else:
        raise ValueError("Google anahtarı gönderilmedi.")
    try:
        r = requests.get(GOOGLE_TOKENINFO, params=params, timeout=10)
    except requests.RequestException as e:
        raise ValueError(f"Google'a ulaşılamadı: {e}") from e
    if r.status_code != 200:
        raise ValueError("Google anahtarı geçersiz veya süresi dolmuş.")
    bilgi = r.json()
    istemci = os.environ.get("GOOGLE_CLIENT_ID")
    if istemci and istemci not in (bilgi.get("aud"), bilgi.get("azp")):
        raise ValueError("Google anahtarı bu uygulama için üretilmemiş.")
    # Google'ın e-postayı doğruladığı açıkça bildirilmeli; alan yoksa da kabul edilmez.
    if str(bilgi.get("email_verified", "")).lower() not in ("true", "1"):
        raise ValueError("Google e-posta adresi doğrulanmamış.")
    return bilgi
