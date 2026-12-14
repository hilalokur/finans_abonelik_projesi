"""E-posta doğrulama ve şifre sıfırlama kodlarının SMTP ile gönderilmesi.

Ayarlar backend/.env dosyasından okunur (bkz. .env.ornek). Şifreler kaynak koduna yazılmaz.
  SMTP_HOST      = smtp.gmail.com          (varsayılan)
  SMTP_PORT      = 465                     (varsayılan)
  SMTP_GUVENLIK  = ssl | starttls | yok    (tls=starttls, smtps=ssl; boşsa: 465 -> ssl, diğerleri -> starttls)
  SMTP_USER      = gonderen@gmail.com
  SMTP_PASS      = Google "Uygulama şifresi" (16 harf)
  SMTP_FROM      = Görünen gönderen (isteğe bağlı)
  EPOSTA_DEMO    = 1  -> SMTP yokken kodu sunucu penceresine yazar. YALNIZCA geliştirme
                         içindir; açıkken uydurma adreslerle de kayıt olunabilir.
"""
import logging
import os
import smtplib
import socket
import ssl
from email.message import EmailMessage
from email.utils import formataddr

_log = logging.getLogger("hesap.eposta")

UYGULAMA_ADI = "Akıllı Abonelik ve Finans Asistanı"


class EpostaHatasi(Exception):
    """Kullanıcıya gösterilecek, anlaşılır gönderim hatası."""

    def __init__(self, mesaj: str, kod: int = 502):
        super().__init__(mesaj)
        self.kod = kod


def yapilandirildi() -> bool:
    return bool(os.environ.get("SMTP_USER", "").strip() and smtp_sifresi())


def demo_izinli() -> bool:
    return os.environ.get("EPOSTA_DEMO", "").strip().lower() in ("1", "true", "evet")


def _govde(kod: str, amac: str, gecerlilik_dk: int) -> tuple[str, str, str]:
    """(konu, düz metin, HTML) döner."""
    if amac == "kayit":
        konu = f"{UYGULAMA_ADI} - E-posta doğrulama kodun"
        baslik = "E-posta adresini doğrula"
        aciklama = "Hesabını etkinleştirmek için uygulamaya şu kodu gir:"
        uyari = "Bu kaydı sen yapmadıysan bu e-postayı yok sayabilirsin; hesap etkinleşmez."
    elif amac == "eposta_degisikligi":
        konu = f"{UYGULAMA_ADI} - Yeni e-posta adresini onayla"
        baslik = "Yeni e-posta adresini onayla"
        aciklama = "Hesabının e-posta adresini bu adresle değiştirmek için uygulamaya şu kodu gir:"
        uyari = "Bu isteği sen yapmadıysan bu e-postayı yok sayabilirsin; hiçbir şey değişmez."
    else:
        konu = f"{UYGULAMA_ADI} - Şifre sıfırlama kodun"
        baslik = "Şifre sıfırlama"
        aciklama = "Şifreni sıfırlamak için uygulamaya şu kodu gir:"
        uyari = "Bu isteği sen yapmadıysan bu e-postayı yok sayabilirsin; şifren değişmez."
    duz = (
        f"Merhaba,\n\n{aciklama} {kod}\n\n"
        f"Kod {gecerlilik_dk} dakika geçerlidir ve yalnızca bir kez kullanılabilir. "
        f"Bu kodu kimseyle paylaşma.\n{uyari}\n\n{UYGULAMA_ADI}"
    )
    html = f"""<div style="font-family:Arial,sans-serif;background:#F7F5FD;padding:24px">
  <div style="max-width:440px;margin:auto;background:#fff;border:1px solid #E9E4F5;border-radius:16px;padding:28px">
    <h2 style="color:#1E1B2E;margin:0 0 8px">{baslik}</h2>
    <p style="color:#6E6A85;margin:0 0 18px">{aciklama}</p>
    <div style="font-size:32px;font-weight:bold;letter-spacing:10px;color:#7C3AED;background:#F1ECFD;
                border-radius:12px;padding:14px;text-align:center">{kod}</div>
    <p style="color:#6E6A85;font-size:13px;margin:18px 0 0">Kod <b>{gecerlilik_dk} dakika</b> geçerlidir ve
       yalnızca bir kez kullanılabilir. Bu kodu kimseyle paylaşma.<br>{uyari}</p>
    <p style="color:#7C3AED;font-size:13px;margin:18px 0 0">{UYGULAMA_ADI}</p>
  </div>
</div>"""
    return konu, duz, html


def kod_gonder(alici: str, kod: str, amac: str = "sifirlama", gecerlilik_dk: int = 15) -> str:
    """Kodu e-postayla gönderir. Dönüş: 'eposta' (gönderildi) ya da 'konsol' (demo modu).
    Gönderilemezse EpostaHatasi (anlaşılır Türkçe mesaj) fırlatır."""
    if not yapilandirildi():
        if demo_izinli():
            etiket = "KAYIT DOĞRULAMA" if amac == "kayit" else "ŞİFRE SIFIRLAMA"
            print(f"\n[{etiket}] {alici} için kod: {kod}  (EPOSTA_DEMO açık, e-posta gönderilmedi)\n",
                  flush=True)
            return "konsol"
        _log.error("SMTP_USER / SMTP_PASS tanımlı değil (.env dosyasını kontrol edin).")
        raise EpostaHatasi(
            "E-posta gönderilemiyor: sunucuda e-posta ayarları yapılmamış. "
            "Lütfen uygulama yöneticisine bildir.", 503)

    konu, duz, html = _govde(kod, amac, gecerlilik_dk)
    kullanici = os.environ["SMTP_USER"].strip().strip("\"'")
    msg = EmailMessage()
    msg["Subject"] = konu
    msg["From"] = os.environ.get("SMTP_FROM") or formataddr((UYGULAMA_ADI, kullanici))
    msg["To"] = alici
    msg.set_content(duz)
    msg.add_alternative(html, subtype="html")

    host, port, guvenlik = smtp_ayarlari()
    # Önce ayarlardaki yöntem; ağ bir portu engelliyorsa diğer standart yöntem de denenir
    # (465/SSL <-> 587/STARTTLS). Giriş/alıcı hatalarında yeniden denenmez.
    denemeler = baglanti_denemeleri(port, guvenlik)
    son_hata: Exception | None = None
    for p, g in denemeler:
        try:
            _gonder(host, p, g, kullanici, msg)
            if (p, g) != (port, guvenlik):
                _log.warning("SMTP %s:%s/%s çalışmadı, %s/%s ile gönderildi. .env'de SMTP_PORT=%s "
                             "SMTP_GUVENLIK=%s yapmanız önerilir.", host, port, guvenlik, p, g, p, g)
            return "eposta"
        except smtplib.SMTPAuthenticationError as e:
            _log.error("SMTP giriş hatası: %s", e)
            raise EpostaHatasi(
                "E-posta sunucusu giriş bilgilerini kabul etmedi (SMTP kullanıcı adı veya "
                "uygulama şifresi hatalı). Lütfen uygulama yöneticisine bildir.", 503) from e
        except smtplib.SMTPRecipientsRefused as e:
            _log.warning("Alıcı reddedildi %s: %s", alici, e)
            raise EpostaHatasi(
                "Bu e-posta adresine gönderim yapılamadı. Adresi kontrol edip tekrar dene.", 400) from e
        except (smtplib.SMTPSenderRefused, smtplib.SMTPDataError) as e:
            _log.error("SMTP iletiyi reddetti: %s", e)
            raise EpostaHatasi(
                "E-posta sunucusu iletiyi reddetti. Birkaç dakika sonra tekrar dene.", 502) from e
        except smtplib.SMTPNotSupportedError as e:
            # "SMTP AUTH extension not supported by server": şifreleme açılmadan giriş
            # denendi (ör. 587 portunda STARTTLS yapılmadı). Sonraki yöntem denenir.
            _log.error("SMTP %s:%s/%s giriş desteklemiyor: %s", host, p, g, e)
            son_hata = e
            continue
        except (smtplib.SMTPConnectError, smtplib.SMTPServerDisconnected, socket.timeout,
                ConnectionError, OSError) as e:
            _log.error("SMTP sunucusuna bağlanılamadı (%s:%s/%s): %r", host, p, g, e)
            son_hata = e
            continue
        except smtplib.SMTPException as e:
            _log.error("SMTP hatası: %s", e)
            raise EpostaHatasi("Doğrulama e-postası gönderilemedi. Lütfen tekrar dene.", 502) from e
    if isinstance(son_hata, smtplib.SMTPNotSupportedError):
        raise EpostaHatasi(
            "E-posta sunucusu bu bağlantı türünde girişe izin vermiyor. Sunucu ayarlarında "
            "SMTP_GUVENLIK=starttls (port 587) ya da SMTP_GUVENLIK=ssl (port 465) olmalı.",
            503) from son_hata
    if isinstance(son_hata, ssl.SSLCertVerificationError):
        raise EpostaHatasi(
            "E-posta sunucusuyla güvenli bağlantı kurulamadı (sertifika doğrulanamadı). "
            "Sunucu bilgisayarındaki antivirüs ya da güvenlik duvarı bağlantıya karışıyor olabilir.",
            503) from son_hata
    if isinstance(son_hata, socket.gaierror):
        raise EpostaHatasi(
            "E-posta sunucusunun adresi bulunamadı. Sunucunun internet bağlantısını ve SMTP_HOST "
            "ayarını kontrol et.", 503) from son_hata
    raise EpostaHatasi(
        "E-posta sunucusuna bağlanılamadı. İnternet bağlantısını kontrol edip tekrar dene.",
        503) from son_hata


_SSL_ADLARI = {"ssl", "smtps", "ssl/tls", "implicit", "465"}
_STARTTLS_ADLARI = {"starttls", "start_tls", "start-tls", "tls", "587"}
_DUZ_ADLARI = {"yok", "none", "plain", "hayir", "hayır", "false", "0", "duz", "düz"}


def guvenlik_coz(port: int, deger: str | None) -> str:
    """SMTP_GUVENLIK değerini 'ssl' | 'starttls' | 'duz' yapar.
    Kabul edilen yazımlar: ssl/smtps/465 -> ssl; starttls/tls/587 -> starttls;
    yok/none/plain -> duz. Boş ya da tanınmayan değer: portuna göre (465 -> ssl, diğerleri -> starttls).
    Port 465 her zaman SSL ile açılır; 587'de şifrelemesiz giriş denenmez (Gmail AUTH vermez)."""
    d = (deger or "").strip().strip('"\'').lower()
    if d in _SSL_ADLARI:
        g = "ssl"
    elif d in _STARTTLS_ADLARI:
        g = "starttls"
    elif d in _DUZ_ADLARI:
        g = "duz"
    else:
        if d:
            _log.warning("SMTP_GUVENLIK=%r tanınmadı; port %s için varsayılan kullanılıyor.", deger, port)
        g = "ssl" if port == 465 else "starttls"
    if port == 465 and g != "ssl":
        g = "ssl"
    elif port == 587 and g == "duz":
        g = "starttls"
    return g


def smtp_ayarlari() -> tuple[str, int, str]:
    host = os.environ.get("SMTP_HOST", "smtp.gmail.com").strip().strip('"\'')
    try:
        port = int(str(os.environ.get("SMTP_PORT", "465")).strip().strip('"\''))
    except ValueError:
        _log.warning("SMTP_PORT sayı değil; 465 kullanılıyor.")
        port = 465
    return host, port, guvenlik_coz(port, os.environ.get("SMTP_GUVENLIK"))


def baglanti_denemeleri(port: int, guvenlik: str) -> list[tuple[int, str]]:
    d = [(port, guvenlik)]
    if guvenlik in ("ssl", "starttls"):
        d += [x for x in [(465, "ssl"), (587, "starttls")] if x != (port, guvenlik)]
    return d


def smtp_sifresi() -> str:
    """SMTP_PASS (Gmail uygulama şifresi boşluklu gösterilir; boşluklar silinir)."""
    return os.environ.get("SMTP_PASS", "").strip().strip('"\'').replace(" ", "")


def baglan(host: str, port: int, guvenlik: str, kullanici: str, zaman_asimi: int = 15) -> smtplib.SMTP:
    """Bağlanır ve giriş yapar: EHLO -> (STARTTLS -> EHLO) -> AUTH LOGIN.
    Dönen bağlantı açık kalır; çağıran kapatır."""
    if guvenlik == "ssl":
        s = smtplib.SMTP_SSL(host, port, context=ssl.create_default_context(), timeout=zaman_asimi)
    else:
        s = smtplib.SMTP(host, port, timeout=zaman_asimi)
    try:
        s.ehlo()
        if guvenlik == "starttls":
            if not s.has_extn("starttls"):
                raise smtplib.SMTPNotSupportedError(
                    f"{host}:{port} STARTTLS desteklemiyor")
            s.starttls(context=ssl.create_default_context())
            s.ehlo()                       # şifreli kanalda yeniden tanış: AUTH artık listelenir
        if not s.has_extn("auth"):
            raise smtplib.SMTPNotSupportedError(
                f"SMTP AUTH extension not supported by server ({host}:{port}/{guvenlik})")
        s.login(kullanici, smtp_sifresi())
        return s
    except BaseException:
        try:
            s.close()
        except Exception:
            pass
        raise


def _gonder(host: str, port: int, guvenlik: str, kullanici: str, msg: EmailMessage) -> None:
    s = baglan(host, port, guvenlik, kullanici)
    try:
        s.send_message(msg)
    finally:
        try:
            s.quit()
        except Exception:
            s.close()
