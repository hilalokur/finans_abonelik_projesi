"""Veritabanı işlemleri. Her fonksiyon açık bir DB-API bağlantısı alır."""
import json
import re
from datetime import datetime

from . import guvenlik

EPOSTA_RE = re.compile(
    r"^(?=.{6,254}$)(?=[^@]{1,64}@)"                 # toplam ve yerel kısım uzunluğu
    r"[A-Za-z0-9!#$%&'*+/=?^_`{|}~-]+(?:\.[A-Za-z0-9!#$%&'*+/=?^_`{|}~-]+)*"  # yerel kısım
    r"@(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,24}$"   # alan adı + uzantı
)


class IslemHatasi(ValueError):
    """Kullanıcıya gösterilecek, beklenen hata (yanlış şifre vb.)."""

    def __init__(self, mesaj: str, kod: int = 400):
        super().__init__(mesaj)
        self.kod = kod


def _kullanici(row):
    k = {"id": row[0], "adSoyad": row[1], "eposta": row[2]}
    if len(row) > 3:
        k["epostaDogrulandi"] = bool(row[3])
    return k


# Tek kullanımlık (geçici) e-posta servisleri: gerçek, kalıcı bir adres istenir.
GECICI_ALAN_ADLARI = {
    "mailinator.com", "yopmail.com", "guerrillamail.com", "10minutemail.com", "tempmail.com",
    "temp-mail.org", "trashmail.com", "sharklasers.com", "getnada.com", "dispostable.com",
    "maildrop.cc", "fakeinbox.com", "throwawaymail.com", "mohmal.com", "emailondeck.com",
}

# ---- E-posta doğrulama (OTP) ayarları ---------------------------------------------
OTP_SURESI_DK = 5          # kod 5 dakika geçerli
OTP_DENEME = 5             # en fazla 5 hatalı deneme
OTP_TEKRAR_SN = 60         # yeni kod en erken 60 saniye sonra
_KULLANICI_SEC = "SELECT Id, AdSoyad, Eposta, EpostaDogrulandi FROM Kullanicilar WHERE Eposta = ?"


def eposta_bicimi_dogru(eposta: str) -> bool:
    return bool(EPOSTA_RE.match(eposta)) and ".." not in eposta


def _kayit_bilgisini_dogrula(ad_soyad: str, eposta: str, sifre: str) -> tuple[str, str]:
    eposta = eposta.strip().lower()
    ad_soyad = ad_soyad.strip()
    if not ad_soyad:
        raise IslemHatasi("Ad soyad boş olamaz.")
    if len(ad_soyad) > 120:
        raise IslemHatasi("Ad soyad en fazla 120 karakter olabilir.")
    if not eposta_bicimi_dogru(eposta):
        raise IslemHatasi("Geçerli bir e-posta adresi girin.")
    if eposta.rsplit("@", 1)[1] in GECICI_ALAN_ADLARI:
        raise IslemHatasi("Geçici e-posta adresleri kabul edilmiyor; kullandığın gerçek adresini gir.")
    if len(sifre) < 6:
        raise IslemHatasi("Şifre en az 6 karakter olmalı.")
    return ad_soyad, eposta


def _otp_ozeti(eposta: str, kod: str) -> str:
    """Kod veritabanına açık metin yazılmaz; sunucunun gizli anahtarıyla HMAC-SHA256 özeti saklanır."""
    return guvenlik._imza(f"eposta-dogrulama:{eposta}:{kod}")


def _otp_temizle(cur, eposta: str) -> None:
    cur.execute("UPDATE Kullanicilar SET DogrulamaKodOzeti = NULL, DogrulamaSonGecerlilik = NULL, "
                "DogrulamaDeneme = 0 WHERE Eposta = ?", (eposta,))


def _otp_gonder(con, eposta: str, gonder) -> dict:
    """Yeni 6 haneli kod üretir, e-postayla gönderir ve özetini kaydeder.
    Önce gönderilir: gönderim başarısızsa veritabanında yeni kod oluşmaz, 60 sn kilidi başlamaz."""
    import secrets
    from datetime import timedelta
    cur = con.cursor()
    cur.execute("SELECT DogrulamaSonGonderim FROM Kullanicilar WHERE Eposta = ?", (eposta,))
    row = cur.fetchone()
    if row and row[0]:
        gecen = (_simdi() - datetime.fromisoformat(row[0])).total_seconds()
        if gecen < OTP_TEKRAR_SN:
            kalan = int(OTP_TEKRAR_SN - gecen) + 1
            raise IslemHatasi(f"Yeni kodu {kalan} saniye sonra isteyebilirsin.", 429)
    kod = f"{secrets.randbelow(1_000_000):06d}"          # kriptografik olarak güvenli rastgele
    gonderim = gonder(eposta, kod)
    simdi = _simdi()
    cur.execute(
        "UPDATE Kullanicilar SET DogrulamaKodOzeti = ?, DogrulamaSonGecerlilik = ?, DogrulamaDeneme = 0, "
        "DogrulamaSonGonderim = ? WHERE Eposta = ?",
        (_otp_ozeti(eposta, kod), (simdi + timedelta(minutes=OTP_SURESI_DK)).isoformat(timespec="seconds"),
         simdi.isoformat(timespec="seconds"), eposta),
    )
    con.commit()
    return {"durum": "dogrulama_gerekli", "eposta": eposta, "gonderim": gonderim,
            "gecerlilikSaniye": OTP_SURESI_DK * 60, "tekrarSaniye": OTP_TEKRAR_SN}


def kayit_ol(con, ad_soyad: str, eposta: str, sifre: str, gonder) -> dict:
    """Kayıt: hesap DOĞRULANMAMIŞ olarak oluşturulur ve e-postaya kod gönderilir.
    Kod doğrulanmadan giriş yapılamaz ve oturum anahtarı verilmez."""
    ad_soyad, eposta = _kayit_bilgisini_dogrula(ad_soyad, eposta, sifre)
    cur = con.cursor()
    cur.execute(_KULLANICI_SEC, (eposta,))
    row = cur.fetchone()
    if row and row[3]:
        raise IslemHatasi("Bu e-posta ile kayıtlı bir hesap zaten var.", 409)
    if row:
        # Daha önce başlatılmış ama doğrulanmamış kayıt: en son girilen bilgilerle güncelle.
        cur.execute("UPDATE Kullanicilar SET AdSoyad = ?, SifreHash = ? WHERE Eposta = ?",
                    (ad_soyad, guvenlik.sifre_ozeti(sifre), eposta))
    else:
        cur.execute(
            "INSERT INTO Kullanicilar (AdSoyad, Eposta, SifreHash, EpostaDogrulandi) VALUES (?, ?, ?, 0)",
            (ad_soyad, eposta, guvenlik.sifre_ozeti(sifre)),
        )
    # commit _otp_gonder'de, kod başarıyla gönderildikten sonra yapılır: 60 sn dolmadıysa
    # ya da e-posta gönderilemezse bu ekleme/güncelleme geri alınır (bağlantı commit'siz kapanır).
    return _otp_gonder(con, eposta, gonder)


def dogrulama_kodu_gonder(con, eposta: str, gonder) -> dict:
    """Doğrulanmamış hesap için yeni kod gönderir (60 sn sınırı)."""
    eposta = eposta.strip().lower()
    cur = con.cursor()
    cur.execute(_KULLANICI_SEC, (eposta,))
    row = cur.fetchone()
    if not row:
        raise IslemHatasi("Bu e-posta ile başlatılmış bir kayıt bulunamadı. Önce kayıt ol.", 404)
    if row[3]:
        raise IslemHatasi("Bu e-posta adresi zaten doğrulanmış. Giriş yapabilirsin.", 409)
    return _otp_gonder(con, eposta, gonder)


def eposta_dogrula(con, eposta: str, kod: str) -> dict:
    """Kodu doğrular. Doğruysa hesap etkinleşir, kod silinir (tek kullanımlık) ve oturum açılır."""
    import hmac
    eposta = eposta.strip().lower()
    kod = (kod or "").strip()
    cur = con.cursor()
    cur.execute("SELECT Id, AdSoyad, Eposta, EpostaDogrulandi, DogrulamaKodOzeti, DogrulamaSonGecerlilik, "
                "DogrulamaDeneme FROM Kullanicilar WHERE Eposta = ?", (eposta,))
    row = cur.fetchone()
    if not row:
        raise IslemHatasi("Bu e-posta ile başlatılmış bir kayıt bulunamadı. Önce kayıt ol.", 404)
    if row[3]:
        raise IslemHatasi("Bu e-posta adresi zaten doğrulanmış. Giriş yapabilirsin.", 409)
    ozet, son, deneme = row[4], row[5], row[6] or 0
    if not ozet or not son:
        raise IslemHatasi("Geçerli bir doğrulama kodu yok. Yeni kod iste.", 400)
    if deneme >= OTP_DENEME:
        _otp_temizle(cur, eposta); con.commit()
        raise IslemHatasi("Çok fazla hatalı deneme yapıldı. Yeni kod iste.", 429)
    if _simdi() > datetime.fromisoformat(son):
        _otp_temizle(cur, eposta); con.commit()
        raise IslemHatasi("Kodun süresi doldu. Yeni kod iste.", 400)
    if not (len(kod) == 6 and kod.isdigit() and hmac.compare_digest(ozet, _otp_ozeti(eposta, kod))):
        deneme += 1
        if deneme >= OTP_DENEME:
            _otp_temizle(cur, eposta); con.commit()
            raise IslemHatasi("Kod 5 kez hatalı girildi. Güvenliğin için kod iptal edildi; yeni kod iste.", 429)
        cur.execute("UPDATE Kullanicilar SET DogrulamaDeneme = ? WHERE Eposta = ?", (deneme, eposta))
        con.commit()
        raise IslemHatasi(f"Kod hatalı. Kalan deneme hakkın: {OTP_DENEME - deneme}", 400)
    cur.execute("UPDATE Kullanicilar SET EpostaDogrulandi = 1, EpostaDogrulamaTarihi = CURRENT_TIMESTAMP, "
                "DogrulamaKodOzeti = NULL, DogrulamaSonGecerlilik = NULL, DogrulamaDeneme = 0 "
                "WHERE Eposta = ?", (eposta,))
    con.commit()
    k = _kullanici((row[0], row[1], row[2], 1))
    return {"token": guvenlik.token_uret(k["id"]), "kullanici": k}


def giris_yap(con, eposta: str, sifre: str) -> dict:
    cur = con.cursor()
    cur.execute(
        "SELECT Id, AdSoyad, Eposta, SifreHash, EpostaDogrulandi FROM Kullanicilar WHERE Eposta = ?",
        (eposta.strip().lower(),),
    )
    row = cur.fetchone()
    if not row or not guvenlik.sifre_dogru(sifre, row[3]):
        raise IslemHatasi("E-posta veya şifre hatalı.", 401)
    if not row[4]:
        # 403 = doğrulanmamış hesap; uygulama bunu görünce doğrulama ekranını açar.
        raise IslemHatasi("E-posta adresin henüz doğrulanmadı. E-postana gelen kodu girerek "
                          "hesabını etkinleştir.", 403)
    k = _kullanici((row[0], row[1], row[2], row[4]))
    return {"token": guvenlik.token_uret(k["id"]), "kullanici": k}


def kullanici_getir(con, kullanici_id: int) -> dict | None:
    cur = con.cursor()
    cur.execute("SELECT Id, AdSoyad, Eposta, EpostaDogrulandi FROM Kullanicilar WHERE Id = ?",
                (kullanici_id,))
    row = cur.fetchone()
    # Doğrulanmamış hesap oturum açmış sayılmaz.
    return _kullanici(row) if row and row[3] else None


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
    """Google'ın DOĞRULADIĞI e-postayla kullanıcıyı bulur ya da oluşturur.
    Google e-postayı zaten doğruladığı için bu hesaplara OTP gönderilmez; doğrudan
    'doğrulanmış' sayılır. Google kullanıcılarının şifresi yoktur (SifreHash = 'google')."""
    eposta = str(bilgi.get("email", "")).strip().lower()
    if not eposta_bicimi_dogru(eposta):
        raise IslemHatasi("Google hesabından e-posta alınamadı.", 401)
    if str(bilgi.get("email_verified", "")).lower() not in ("true", "1"):
        raise IslemHatasi("Google bu e-posta adresini doğrulanmış olarak bildirmedi. "
                          "Doğrulanmış bir Google hesabıyla dene.", 401)
    cur = con.cursor()
    cur.execute(_KULLANICI_SEC, (eposta,))
    row = cur.fetchone()
    if not row:
        ad = (bilgi.get("name") or ad_soyad or eposta.split("@")[0]).strip()[:120]
        cur.execute(
            "INSERT INTO Kullanicilar (AdSoyad, Eposta, SifreHash, EpostaDogrulandi, EpostaDogrulamaTarihi) "
            "VALUES (?, ?, ?, 1, CURRENT_TIMESTAMP)",
            (ad, eposta, "google"),
        )
        con.commit()
    elif not row[3]:
        # Bu adresle başlatılmış ama doğrulanmamış bir şifreli kayıt var. Adresin sahibi
        # Google ile kanıtlandı: hesabı doğrula ve başkasının girmiş olabileceği şifreyi
        # geçersiz kıl (hesap ele geçirme önlemi). Şifre gerekirse "Şifremi unuttum" ile alınır.
        cur.execute("UPDATE Kullanicilar SET EpostaDogrulandi = 1, EpostaDogrulamaTarihi = CURRENT_TIMESTAMP, "
                    "SifreHash = 'google', DogrulamaKodOzeti = NULL, DogrulamaSonGecerlilik = NULL, "
                    "DogrulamaDeneme = 0 WHERE Eposta = ?", (eposta,))
        con.commit()
    cur.execute(_KULLANICI_SEC, (eposta,))
    k = _kullanici(cur.fetchone())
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
    if not eposta_bicimi_dogru(eposta):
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
    gonderim = gonder(eposta, kod)  # gönderilemezse kayıt geri alınır (commit yok)
    con.commit()
    return {"durum": "ok", "gonderim": gonderim}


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
    # Kod e-postaya geldiği için adresin sahibi kanıtlandı: hesap doğrulanmış sayılır.
    cur.execute("UPDATE Kullanicilar SET SifreHash = ?, EpostaDogrulandi = 1, "
                "EpostaDogrulamaTarihi = COALESCE(EpostaDogrulamaTarihi, CURRENT_TIMESTAMP) WHERE Eposta = ?",
                (guvenlik.sifre_ozeti(yeni_sifre), eposta))
    cur.execute("DELETE FROM SifreSifirlama WHERE Eposta = ?", (eposta,))
    con.commit()
    return giris_yap(con, eposta, yeni_sifre)


# ---- E-posta değişikliği -------------------------------------------------------------
# Kod YENİ adrese gönderilir; doğru girilince yalnızca Eposta alanı değişir. Kullanıcı
# kimliği (Id) aynı kaldığı için abonelikler, anket cevapları ve tüm kayıtlar korunur.

def _degisim_ozeti(kid: int, yeni: str, kod: str) -> str:
    return guvenlik._imza(f"eposta-degisikligi:{kid}:{yeni}:{kod}")


def _degisim_temizle(cur, kid: int) -> None:
    cur.execute("UPDATE Kullanicilar SET YeniEposta = NULL, DogrulamaKodOzeti = NULL, "
                "DogrulamaSonGecerlilik = NULL, DogrulamaDeneme = 0 WHERE Id = ?", (kid,))


def eposta_degisikligi_iste(con, kid: int, yeni_eposta: str, sifre: str, gonder) -> dict:
    """Mevcut şifre doğrulanır, yeni adrese 6 haneli kod gönderilir (60 sn sınırı)."""
    import secrets
    from datetime import timedelta
    yeni = (yeni_eposta or "").strip().lower()
    if not eposta_bicimi_dogru(yeni):
        raise IslemHatasi("Geçerli bir e-posta adresi girin.")
    if yeni.rsplit("@", 1)[1] in GECICI_ALAN_ADLARI:
        raise IslemHatasi("Geçici e-posta adresleri kabul edilmiyor; kullandığın gerçek adresini gir.")
    cur = con.cursor()
    cur.execute("SELECT Id, Eposta, SifreHash, EpostaDogrulandi, DogrulamaSonGonderim "
                "FROM Kullanicilar WHERE Id = ?", (kid,))
    row = cur.fetchone()
    if not row or not row[3]:
        raise IslemHatasi("Oturumun süresi doldu, tekrar giriş yapın.", 401)
    if row[2] == "google":
        raise IslemHatasi("Bu hesap Google ile açıldı; e-posta adresi Google hesabından gelir. "
                          "Başka bir Google hesabıyla giriş yapabilirsin.", 400)
    if not guvenlik.sifre_dogru(sifre or "", row[2]):
        raise IslemHatasi("Mevcut şifren hatalı.", 401)
    if yeni == row[1]:
        raise IslemHatasi("Yeni e-posta, şu anki adresinle aynı.")
    cur.execute(_KULLANICI_SEC, (yeni,))
    baska = cur.fetchone()
    if baska and baska[3]:
        raise IslemHatasi("Bu e-posta adresi başka bir hesapta kullanılıyor.", 409)
    if row[4]:
        gecen = (_simdi() - datetime.fromisoformat(row[4])).total_seconds()
        if gecen < OTP_TEKRAR_SN:
            raise IslemHatasi(f"Yeni kodu {int(OTP_TEKRAR_SN - gecen) + 1} saniye sonra isteyebilirsin.", 429)
    kod = f"{secrets.randbelow(1_000_000):06d}"
    gonderim = gonder(yeni, kod)          # gönderilemezse hiçbir şey kaydedilmez
    simdi = _simdi()
    cur.execute(
        "UPDATE Kullanicilar SET YeniEposta = ?, DogrulamaKodOzeti = ?, DogrulamaSonGecerlilik = ?, "
        "DogrulamaDeneme = 0, DogrulamaSonGonderim = ? WHERE Id = ?",
        (yeni, _degisim_ozeti(kid, yeni, kod),
         (simdi + timedelta(minutes=OTP_SURESI_DK)).isoformat(timespec="seconds"),
         simdi.isoformat(timespec="seconds"), kid),
    )
    con.commit()
    return {"durum": "onay_gerekli", "yeniEposta": yeni, "gonderim": gonderim,
            "gecerlilikSaniye": OTP_SURESI_DK * 60, "tekrarSaniye": OTP_TEKRAR_SN}


def eposta_degisikligi_onayla(con, kid: int, kod: str) -> dict:
    """Kod doğruysa hesabın e-postası yeni adresle değişir; tüm veriler aynı hesapta kalır."""
    import hmac
    kod = (kod or "").strip()
    cur = con.cursor()
    cur.execute("SELECT Id, AdSoyad, Eposta, EpostaDogrulandi, YeniEposta, DogrulamaKodOzeti, "
                "DogrulamaSonGecerlilik, DogrulamaDeneme FROM Kullanicilar WHERE Id = ?", (kid,))
    row = cur.fetchone()
    if not row or not row[3]:
        raise IslemHatasi("Oturumun süresi doldu, tekrar giriş yapın.", 401)
    yeni, ozet, son, deneme = row[4], row[5], row[6], row[7] or 0
    if not yeni or not ozet or not son:
        raise IslemHatasi("Onay bekleyen bir e-posta değişikliği yok. Yeniden başlat.", 400)
    if deneme >= OTP_DENEME:
        _degisim_temizle(cur, kid); con.commit()
        raise IslemHatasi("Çok fazla hatalı deneme yapıldı. Yeni kod iste.", 429)
    if _simdi() > datetime.fromisoformat(son):
        _degisim_temizle(cur, kid); con.commit()
        raise IslemHatasi("Kodun süresi doldu. Yeni kod iste.", 400)
    if not (len(kod) == 6 and kod.isdigit() and hmac.compare_digest(ozet, _degisim_ozeti(kid, yeni, kod))):
        deneme += 1
        if deneme >= OTP_DENEME:
            _degisim_temizle(cur, kid); con.commit()
            raise IslemHatasi("Kod 5 kez hatalı girildi. Güvenliğin için kod iptal edildi; yeni kod iste.", 429)
        cur.execute("UPDATE Kullanicilar SET DogrulamaDeneme = ? WHERE Id = ?", (deneme, kid))
        con.commit()
        raise IslemHatasi(f"Kod hatalı. Kalan deneme hakkın: {OTP_DENEME - deneme}", 400)
    # Kod doğru: adres bu arada başka bir hesapta doğrulanmış olabilir
    cur.execute(_KULLANICI_SEC, (yeni,))
    baska = cur.fetchone()
    if baska and baska[0] != kid:
        if baska[3]:
            _degisim_temizle(cur, kid); con.commit()
            raise IslemHatasi("Bu e-posta adresi başka bir hesapta kullanılıyor.", 409)
        # Yarım kalmış (doğrulanmamış) kayıt: hiç giriş yapılamadığı için verisi yok, silinir.
        cur.execute("DELETE FROM Kullanicilar WHERE Id = ?", (baska[0],))
    eski = row[2]
    cur.execute("UPDATE Kullanicilar SET Eposta = ?, EpostaDogrulamaTarihi = CURRENT_TIMESTAMP WHERE Id = ?",
                (yeni, kid))
    _degisim_temizle(cur, kid)
    cur.execute("DELETE FROM SifreSifirlama WHERE Eposta = ?", (eski,))   # eski adrese ait bekleyen kodlar
    con.commit()
    return {"kullanici": _kullanici((row[0], row[1], yeni, 1))}
