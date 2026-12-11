"""Veritabanı işlemleri. Her fonksiyon açık bir DB-API bağlantısı alır."""
import json
import re
from datetime import datetime

from . import guvenlik

EPOSTA_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


class IslemHatasi(ValueError):
    """Kullanıcıya gösterilecek, beklenen hata (yanlış şifre vb.)."""

    def __init__(self, mesaj: str, kod: int = 400):
        super().__init__(mesaj)
        self.kod = kod


def _kullanici(row):
    return {"id": row[0], "adSoyad": row[1], "eposta": row[2]}


def kayit_ol(con, ad_soyad: str, eposta: str, sifre: str) -> dict:
    eposta = eposta.strip().lower()
    ad_soyad = ad_soyad.strip()
    if not ad_soyad:
        raise IslemHatasi("Ad soyad boş olamaz.")
    if not EPOSTA_RE.match(eposta):
        raise IslemHatasi("Geçerli bir e-posta adresi girin.")
    if len(sifre) < 6:
        raise IslemHatasi("Şifre en az 6 karakter olmalı.")
    cur = con.cursor()
    cur.execute("SELECT Id FROM Kullanicilar WHERE Eposta = ?", (eposta,))
    if cur.fetchone():
        raise IslemHatasi("Bu e-posta ile kayıtlı bir hesap zaten var.", 409)
    cur.execute(
        "INSERT INTO Kullanicilar (AdSoyad, Eposta, SifreHash) VALUES (?, ?, ?)",
        (ad_soyad, eposta, guvenlik.sifre_ozeti(sifre)),
    )
    con.commit()
    cur.execute("SELECT Id, AdSoyad, Eposta FROM Kullanicilar WHERE Eposta = ?", (eposta,))
    k = _kullanici(cur.fetchone())
    return {"token": guvenlik.token_uret(k["id"]), "kullanici": k}


def giris_yap(con, eposta: str, sifre: str) -> dict:
    cur = con.cursor()
    cur.execute(
        "SELECT Id, AdSoyad, Eposta, SifreHash FROM Kullanicilar WHERE Eposta = ?",
        (eposta.strip().lower(),),
    )
    row = cur.fetchone()
    if not row or not guvenlik.sifre_dogru(sifre, row[3]):
        raise IslemHatasi("E-posta veya şifre hatalı.", 401)
    k = _kullanici(row)
    return {"token": guvenlik.token_uret(k["id"]), "kullanici": k}


def kullanici_getir(con, kullanici_id: int) -> dict | None:
    cur = con.cursor()
    cur.execute("SELECT Id, AdSoyad, Eposta FROM Kullanicilar WHERE Id = ?", (kullanici_id,))
    row = cur.fetchone()
    return _kullanici(row) if row else None


# ---- Abonelikler -------------------------------------------------------------

def abonelikleri_listele(con, kullanici_id: int) -> list[dict]:
    cur = con.cursor()
    cur.execute(
        "SELECT Veri FROM KullaniciAbonelikleri WHERE KullaniciId = ? "
        "ORDER BY GuncellemeTarihi DESC",
        (kullanici_id,),
    )
    return [json.loads(r[0]) for r in cur.fetchall()]


def _tarih(deger):
    if not deger:
        return None
    try:
        return datetime.fromisoformat(str(deger)).date().isoformat()
    except ValueError:
        return None


def abonelik_kaydet(con, kullanici_id: int, abonelik_id: str, veri: dict) -> None:
    """Varsa günceller, yoksa ekler. Uygulamadaki modelin tamamı Veri
    sütununda JSON olarak saklanır; sık sorgulanan alanlar ayrı sütunlardadır."""
    veri = {**veri, "id": abonelik_id}
    try:
        ucret = round(float(veri.get("amount", 0)), 2)
    except (TypeError, ValueError):
        raise IslemHatasi("Ücret sayı olmalı.")
    alanlar = (
        str(veri.get("name", ""))[:120] or "Abonelik",
        str(veri.get("category", ""))[:60],
        ucret,
        str(veri.get("currency", "TRY"))[:10],
        str(veri.get("billingCycle", "Aylık"))[:30],
        _tarih(veri.get("nextBillingDate")),
        1 if veri.get("isActive", True) else 0,
        json.dumps(veri, ensure_ascii=False),
        datetime.now().isoformat(sep=" ", timespec="seconds"),
    )
    cur = con.cursor()
    cur.execute(
        "UPDATE KullaniciAbonelikleri SET AbonelikAdi = ?, Kategori = ?, Ucret = ?, "
        "ParaBirimi = ?, YenilemePeriyodu = ?, SonrakiOdeme = ?, Aktif = ?, Veri = ?, "
        "GuncellemeTarihi = ? WHERE KullaniciId = ? AND AbonelikId = ?",
        alanlar + (kullanici_id, abonelik_id),
    )
    if cur.rowcount == 0:
        cur.execute(
            "INSERT INTO KullaniciAbonelikleri (AbonelikAdi, Kategori, Ucret, ParaBirimi, "
            "YenilemePeriyodu, SonrakiOdeme, Aktif, Veri, GuncellemeTarihi, KullaniciId, "
            "AbonelikId) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            alanlar + (kullanici_id, abonelik_id),
        )
    con.commit()


def abonelik_sil(con, kullanici_id: int, abonelik_id: str) -> None:
    cur = con.cursor()
    cur.execute(
        "DELETE FROM KullanimAnketi WHERE KullaniciId = ? AND AbonelikId = ?",
        (kullanici_id, abonelik_id),
    )
    cur.execute(
        "DELETE FROM KullaniciAbonelikleri WHERE KullaniciId = ? AND AbonelikId = ?",
        (kullanici_id, abonelik_id),
    )
    con.commit()


# ---- Kullanım anketi ---------------------------------------------------------

SIKLIKLAR = {"never", "monthly1to3", "weekly1to2", "weekly3to5", "daily"}
DEGERLER = {"worth", "unsure", "notWorth"}
AY_RE = re.compile(r"^\d{4}-\d{2}$")


def anket_listele(con, kullanici_id: int) -> list[dict]:
    cur = con.cursor()
    cur.execute(
        "SELECT AbonelikId, Ay, Siklik, Deger, CevapTarihi FROM KullanimAnketi "
        "WHERE KullaniciId = ? ORDER BY Ay",
        (kullanici_id,),
    )
    return [
        {
            "subscriptionId": r[0],
            "month": r[1],
            "frequency": r[2],
            "value": r[3],
            "answeredAt": str(r[4]).replace(" ", "T"),
        }
        for r in cur.fetchall()
    ]


def anket_kaydet(con, kullanici_id: int, cevaplar: list[dict]) -> int:
    cur = con.cursor()
    for c in cevaplar:
        if (
            c.get("frequency") not in SIKLIKLAR
            or c.get("value") not in DEGERLER
            or not AY_RE.match(str(c.get("month", "")))
        ):
            raise IslemHatasi("Anket cevabı geçersiz.")
        tarih = str(c.get("answeredAt") or datetime.now().isoformat())[:19].replace("T", " ")
        params = (c["frequency"], c["value"], tarih, kullanici_id, c["subscriptionId"], c["month"])
        cur.execute(
            "UPDATE KullanimAnketi SET Siklik = ?, Deger = ?, CevapTarihi = ? "
            "WHERE KullaniciId = ? AND AbonelikId = ? AND Ay = ?",
            params,
        )
        if cur.rowcount == 0:
            cur.execute(
                "INSERT INTO KullanimAnketi (Siklik, Deger, CevapTarihi, KullaniciId, "
                "AbonelikId, Ay) VALUES (?, ?, ?, ?, ?, ?)",
                params,
            )
    con.commit()
    return len(cevaplar)


# ---- Google ile giriş ----------------------------------------------------------

def google_giris(con, bilgi: dict, ad_soyad: str | None = None) -> dict:
    """Doğrulanmış Google bilgisiyle (e-posta) kullanıcıyı bulur ya da oluşturur.
    Google kullanıcılarının şifresi yoktur; SifreHash 'google' olarak yazılır ve
    bu değerle e-posta/şifre girişi yapılamaz."""
    eposta = str(bilgi.get("email", "")).strip().lower()
    if not EPOSTA_RE.match(eposta):
        raise IslemHatasi("Google hesabından e-posta alınamadı.", 401)
    cur = con.cursor()
    cur.execute("SELECT Id, AdSoyad, Eposta FROM Kullanicilar WHERE Eposta = ?", (eposta,))
    row = cur.fetchone()
    if not row:
        ad = (bilgi.get("name") or ad_soyad or eposta.split("@")[0]).strip()[:120]
        cur.execute(
            "INSERT INTO Kullanicilar (AdSoyad, Eposta, SifreHash) VALUES (?, ?, ?)",
            (ad, eposta, "google"),
        )
        con.commit()
        cur.execute("SELECT Id, AdSoyad, Eposta FROM Kullanicilar WHERE Eposta = ?", (eposta,))
        row = cur.fetchone()
    k = _kullanici(row)
    return {"token": guvenlik.token_uret(k["id"]), "kullanici": k}


# ---- Şifre sıfırlama -------------------------------------------------------------

KOD_SURESI_DK = 15
KOD_DENEME = 5
TEKRAR_ISTEME_SN = 60


def _kod_ozeti(eposta: str, kod: str) -> str:
    return guvenlik._imza(f"sifirlama:{eposta}:{kod}")


def _simdi():
    return datetime.now()


def sifirlama_kodu_iste(con, eposta: str, gonder) -> dict:
    """Kayıtlı e-postaya 6 haneli kod üretir ve gönderir.
    Güvenlik: e-postanın kayıtlı olup olmadığı yanıttan anlaşılmaz."""
    import secrets
    from datetime import timedelta
    eposta = eposta.strip().lower()
    if not EPOSTA_RE.match(eposta):
        raise IslemHatasi("Geçerli bir e-posta adresi girin.")
    cur = con.cursor()
    cur.execute("SELECT OlusturmaTarihi FROM SifreSifirlama WHERE Eposta = ?", (eposta,))
    row = cur.fetchone()
    if row and (_simdi() - datetime.fromisoformat(row[0])).total_seconds() < TEKRAR_ISTEME_SN:
        raise IslemHatasi("Yeni kod istemeden önce 1 dakika bekleyin.", 429)
    cur.execute("SELECT Id FROM Kullanicilar WHERE Eposta = ?", (eposta,))
    if not cur.fetchone():
        return {"durum": "ok"}  # kayıtlı değil: sessizce aynı yanıt
    kod = f"{secrets.randbelow(1_000_000):06d}"
    simdi = _simdi()
    params = (_kod_ozeti(eposta, kod), (simdi + timedelta(minutes=KOD_SURESI_DK)).isoformat(timespec="seconds"),
              simdi.isoformat(timespec="seconds"), eposta)
    cur.execute("UPDATE SifreSifirlama SET KodOzeti = ?, SonGecerlilik = ?, Deneme = 0, OlusturmaTarihi = ? "
                "WHERE Eposta = ?", params)
    if cur.rowcount == 0:
        cur.execute("INSERT INTO SifreSifirlama (KodOzeti, SonGecerlilik, OlusturmaTarihi, Eposta) "
                    "VALUES (?, ?, ?, ?)", params)
    con.commit()
    return {"durum": "ok", "gonderim": gonder(eposta, kod)}


def sifre_sifirla(con, eposta: str, kod: str, yeni_sifre: str) -> dict:
    eposta = eposta.strip().lower()
    if len(yeni_sifre) < 6:
        raise IslemHatasi("Şifre en az 6 karakter olmalı.")
    cur = con.cursor()
    cur.execute("SELECT KodOzeti, SonGecerlilik, Deneme FROM SifreSifirlama WHERE Eposta = ?", (eposta,))
    row = cur.fetchone()
    hata = IslemHatasi("Kod hatalı ya da süresi dolmuş. Yeni kod isteyin.", 400)
    if not row:
        raise hata
    ozet, son, deneme = row
    if deneme >= KOD_DENEME or _simdi() > datetime.fromisoformat(son):
        cur.execute("DELETE FROM SifreSifirlama WHERE Eposta = ?", (eposta,)); con.commit()
        raise hata
    import hmac
    if not hmac.compare_digest(ozet, _kod_ozeti(eposta, kod.strip())):
        cur.execute("UPDATE SifreSifirlama SET Deneme = Deneme + 1 WHERE Eposta = ?", (eposta,)); con.commit()
        kalan = KOD_DENEME - deneme - 1
        raise IslemHatasi(f"Kod hatalı. {kalan} deneme hakkın kaldı." if kalan > 0 else hata.args[0], 400)
    cur.execute("UPDATE Kullanicilar SET SifreHash = ? WHERE Eposta = ?", (guvenlik.sifre_ozeti(yeni_sifre), eposta))
    cur.execute("DELETE FROM SifreSifirlama WHERE Eposta = ?", (eposta,))
    con.commit()
    return giris_yap(con, eposta, yeni_sifre)
