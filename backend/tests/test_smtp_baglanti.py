"""SMTP bağlantı testi: SMTP_GUVENLIK yorumu ve Gmail benzeri 587/STARTTLS sırası.
Çalıştırma (backend klasöründe): python tests/test_smtp_baglanti.py
Not: Gerçek Gmail'e bağlanmaz; gerçek deneme için tools/smtp_kontrol.py kullanılır."""
import os, ssl, subprocess, sys, tempfile
BURASI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, BURASI); sys.path.insert(0, os.path.dirname(BURASI))
import sahte_smtp_tls as srvmod
from hesap import eposta, ortam

tmp = tempfile.mkdtemp()
cert, key = os.path.join(tmp, "c.pem"), os.path.join(tmp, "k.pem")
subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", key, "-out", cert,
                "-days", "1", "-subj", "/CN=localhost", "-addext", "subjectAltName=IP:127.0.0.1"],
               check=True, capture_output=True)
# Test sertifikasına güven (yalnızca bu süreçte): gerçek kodda varsayılan doğrulama aynen çalışır
_orj = ssl.create_default_context
ssl.create_default_context = lambda *a, **k: _orj(cafile=cert)

hatalar = 0
def kontrol(ad, kosul, ayrinti=""):
    global hatalar
    print(("OK   " if kosul else "HATA ") + ad + (f"  [{ayrinti}]" if ayrinti else ""))
    hatalar += 0 if kosul else 1

print("1) SMTP_GUVENLIK değerlerinin yorumu")
for port, deger, bekl in [(465, "ssl", "ssl"), (465, "SSL ", "ssl"), (465, "starttls", "ssl"), (465, None, "ssl"),
                          (587, "starttls", "starttls"), (587, "STARTTLS ", "starttls"), (587, "tls", "starttls"),
                          (587, '"tls"', "starttls"), (587, "yok", "starttls"), (587, None, "starttls"),
                          (587, "ssl", "ssl"), (587, "bilinmeyen", "starttls"), (25, "yok", "duz"), (2525, "none", "duz")]:
    kontrol(f"port={port} SMTP_GUVENLIK={deger!r} -> {bekl}", eposta.guvenlik_coz(port, deger) == bekl,
            eposta.guvenlik_coz(port, deger))

print("2) SMTP_PASS .env dosyasından yükleniyor mu (şifre yazdırılmaz)")
env = os.path.join(tmp, ".env")
open(env, "w", encoding="utf-8").write('SMTP_USER=test@gmail.com\nSMTP_PASS="abcd efgh ijkl mnop"\n')
for k in ("SMTP_USER", "SMTP_PASS", "SMTP_HOST", "SMTP_PORT", "SMTP_GUVENLIK", "EPOSTA_DEMO"):
    os.environ.pop(k, None)
ortam.env_yukle(env)
kontrol("SMTP_PASS yüklendi, tırnak ve boşluk temizlendi (16 karakter)", len(eposta.smtp_sifresi()) == 16)
kontrol("yapilandirildi() == True", eposta.yapilandirildi())

srv = srvmod.baslat(cert, key); port = srv.server_address[1]
os.environ.update(SMTP_HOST="127.0.0.1", SMTP_PORT=str(port))

print("3) Gmail benzeri sunucu, SMTP_GUVENLIK=tls (eski kodda 'SMTP AUTH extension not supported')")
os.environ["SMTP_GUVENLIK"] = "tls"
srvmod.KOMUTLAR.clear()
try:
    sonuc = eposta.kod_gonder("alici@ornek.com", "123456", "kayit", 5)
    kontrol("kod gönderildi", sonuc == "eposta")
except eposta.EpostaHatasi as e:
    kontrol("kod gönderildi", False, str(e))
sira = [k for k in srvmod.KOMUTLAR if k in ("EHLO", "STARTTLS", "AUTH")][:4]
kontrol("sıra EHLO -> STARTTLS -> EHLO -> AUTH", sira == ["EHLO", "STARTTLS", "EHLO", "AUTH"], " -> ".join(sira))
kontrol("ileti sunucuya ulaştı ve kodu içeriyor", "123456" in srvmod.GELEN[-1].get("govde", ""))

print("4) Şifrelemesiz giriş zorlanırsa (SMTP_GUVENLIK=yok, 587 dışı port): anlaşılır hata, sahte başarı yok")
os.environ["SMTP_GUVENLIK"] = "yok"
try:
    eposta.kod_gonder("alici@ornek.com", "654321", "kayit", 5)
    kontrol("hata verildi", False)
except eposta.EpostaHatasi as e:
    kontrol("hata verildi (503) ve STARTTLS/SSL önerildi", e.kod == 503 and "starttls" in str(e).lower(), str(e))

print("5) Yanlış uygulama şifresi")
os.environ["SMTP_GUVENLIK"] = "starttls"; os.environ["SMTP_PASS"] = "yanlis sifre yanlis"
try:
    eposta.kod_gonder("alici@ornek.com", "111111", "kayit", 5)
    kontrol("hata verildi", False)
except eposta.EpostaHatasi as e:
    kontrol("giriş hatası 503", e.kod == 503 and "giriş" in str(e), str(e))

print("\nSONUÇ:", "tüm kontroller geçti" if hatalar == 0 else f"{hatalar} kontrol başarısız")
sys.exit(1 if hatalar else 0)
