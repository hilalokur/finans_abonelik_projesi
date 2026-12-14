"""/hesap uç noktaları: kayıt, giriş, kullanıcının abonelikleri ve anket cevapları."""
from typing import Any, List, Optional

from fastapi import APIRouter, Depends, Header, HTTPException
from pydantic import BaseModel

from . import db, eposta, guvenlik, servis

router = APIRouter(prefix="/hesap", tags=["hesap"])


class KayitIstegi(BaseModel):
    adSoyad: str
    eposta: str
    sifre: str


class KayitOnayi(BaseModel):
    eposta: str
    kod: str


class GirisIstegi(BaseModel):
    eposta: str
    sifre: str


class GoogleIstegi(BaseModel):
    idToken: Optional[str] = None
    accessToken: Optional[str] = None
    adSoyad: Optional[str] = None


class SifirlamaIstegi(BaseModel):
    eposta: str


class SifirlamaOnayi(BaseModel):
    eposta: str
    kod: str
    yeniSifre: str


class EpostaDegisikligi(BaseModel):
    yeniEposta: str
    sifre: str


class KodOnayi(BaseModel):
    kod: str


class AnketCevabi(BaseModel):
    subscriptionId: str
    month: str
    frequency: str
    value: str
    answeredAt: Optional[str] = None


def _calistir(fonksiyon, *args):
    try:
        con = db.baglan()
    except db.VeritabaniHatasi as e:
        raise HTTPException(503, str(e))
    try:
        return fonksiyon(con, *args)
    except servis.IslemHatasi as e:
        raise HTTPException(e.kod, str(e))
    finally:
        con.close()


def oturum(authorization: Optional[str] = Header(default=None)) -> int:
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(401, "Oturum açmanız gerekiyor.")
    kid = guvenlik.token_coz(authorization[7:].strip())
    if kid is None:
        raise HTTPException(401, "Oturumun süresi doldu, tekrar giriş yapın.")
    return kid


@router.get("/saglik")
def saglik():
    _calistir(lambda con: con.cursor().execute("SELECT 1"))
    return {
        "durum": "ok",
        "veritabani": "SQL Server" if db.mod() == "mssql" else "SQLite (yerel dosya)",
    }


def _kod_gonderici(amac: str, gecerlilik_dk: int):
    """E-posta gönderim hatalarını kullanıcıya gösterilecek anlaşılır mesaja çevirir."""
    def gonder(alici, kod):
        try:
            return eposta.kod_gonder(alici, kod, amac=amac, gecerlilik_dk=gecerlilik_dk)
        except eposta.EpostaHatasi as e:
            raise servis.IslemHatasi(str(e), e.kod)
    return gonder


@router.post("/kayit")
def kayit(istek: KayitIstegi):
    """Kayıt: hesap doğrulanmamış olarak açılır ve e-postaya 6 haneli kod gönderilir.
    Oturum anahtarı verilmez; kod doğrulanınca (/hesap/dogrulama/onayla) verilir."""
    return _calistir(servis.kayit_ol, istek.adSoyad, istek.eposta, istek.sifre,
                     _kod_gonderici("kayit", servis.OTP_SURESI_DK))


@router.post("/dogrulama/gonder")
def dogrulama_gonder(istek: SifirlamaIstegi):
    """Doğrulanmamış hesaba yeni kod gönderir (en erken 60 saniyede bir)."""
    return _calistir(servis.dogrulama_kodu_gonder, istek.eposta,
                     _kod_gonderici("kayit", servis.OTP_SURESI_DK))


@router.post("/dogrulama/onayla")
def dogrulama_onayla(istek: KayitOnayi):
    """Kod doğruysa hesap etkinleşir ve oturum açılır."""
    return _calistir(servis.eposta_dogrula, istek.eposta, istek.kod)


@router.post("/giris")
def giris(istek: GirisIstegi):
    return _calistir(servis.giris_yap, istek.eposta, istek.sifre)


@router.post("/google")
def google(istek: GoogleIstegi):
    try:
        bilgi = guvenlik.google_dogrula(istek.idToken, istek.accessToken)
    except ValueError as e:
        raise HTTPException(401, str(e))
    return _calistir(servis.google_giris, bilgi, istek.adSoyad)


@router.post("/sifre-sifirla/iste")
def sifre_sifirla_iste(istek: SifirlamaIstegi):
    sonuc = _calistir(servis.sifirlama_kodu_iste, istek.eposta,
                      _kod_gonderici("sifirlama", servis.KOD_SURESI_DK))
    # Kayıtlı olmayan e-postaya da aynı yanıt: hangi adreslerin kayıtlı olduğu anlaşılmasın
    sonuc.setdefault("gonderim", "konsol" if eposta.demo_izinli() and not eposta.yapilandirildi()
                     else "eposta")
    return sonuc


@router.post("/sifre-sifirla/onayla")
def sifre_sifirla_onayla(istek: SifirlamaOnayi):
    return _calistir(servis.sifre_sifirla, istek.eposta, istek.kod, istek.yeniSifre)


@router.get("/ben")
def ben(kid: int = Depends(oturum)):
    k = _calistir(servis.kullanici_getir, kid)
    if not k:
        raise HTTPException(401, "Kullanıcı bulunamadı.")
    return {"kullanici": k}


@router.post("/eposta-degistir/iste")
def eposta_degistir_iste(istek: EpostaDegisikligi, kid: int = Depends(oturum)):
    """Giriş yapmış kullanıcı: şifre doğrulanır, YENİ adrese 6 haneli kod gönderilir."""
    return _calistir(servis.eposta_degisikligi_iste, kid, istek.yeniEposta, istek.sifre,
                     _kod_gonderici("eposta_degisikligi", servis.OTP_SURESI_DK))


@router.post("/eposta-degistir/onayla")
def eposta_degistir_onayla(istek: KodOnayi, kid: int = Depends(oturum)):
    """Kod doğruysa e-posta değişir; abonelikler ve tüm kayıtlar aynı hesapta kalır."""
    return _calistir(servis.eposta_degisikligi_onayla, kid, istek.kod)


@router.get("/abonelikler")
def abonelikler(kid: int = Depends(oturum)):
    return {"abonelikler": _calistir(servis.abonelikleri_listele, kid)}


@router.put("/abonelikler/{abonelik_id}")
def abonelik_kaydet(abonelik_id: str, veri: dict[str, Any], kid: int = Depends(oturum)):
    _calistir(servis.abonelik_kaydet, kid, abonelik_id, veri)
    return {"durum": "ok"}


@router.delete("/abonelikler/{abonelik_id}")
def abonelik_sil(abonelik_id: str, kid: int = Depends(oturum)):
    _calistir(servis.abonelik_sil, kid, abonelik_id)
    return {"durum": "ok"}


@router.get("/anket")
def anket(kid: int = Depends(oturum)):
    return {"cevaplar": _calistir(servis.anket_listele, kid)}


@router.post("/anket")
def anket_kaydet(cevaplar: List[AnketCevabi], kid: int = Depends(oturum)):
    n = _calistir(servis.anket_kaydet, kid, [c.model_dump() for c in cevaplar])
    return {"kaydedilen": n}
