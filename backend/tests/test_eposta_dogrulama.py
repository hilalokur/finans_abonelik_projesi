"""E-posta doğrulama (OTP) uçtan uca testi: geçici SQLite + sahte SMTP sunucusu.
Çalıştırma (backend klasöründe):  python tests/test_eposta_dogrulama.py
Gerçek e-posta göndermez, gerçek veritabanına dokunmaz."""
import os, sys, re, email, sqlite3, tempfile
BURASI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, BURASI); sys.path.insert(0, os.path.dirname(BURASI)); import sahte_smtp
GECICI = tempfile.mkdtemp()
DB = os.path.join(GECICI, "test.db"); ENV = os.path.join(GECICI, "test.env")
open(ENV, "w", encoding="utf-8").write('SMTP_HOST=127.0.0.1\nSMTP_GUVENLIK=yok\nSMTP_USER=test@ornek.com\nSMTP_PASS="dogru sifre"\n')
for k in ("SMTP_HOST", "SMTP_GUVENLIK", "SMTP_USER", "SMTP_PASS", "EPOSTA_DEMO"): os.environ.pop(k, None)
srv = sahte_smtp.baslat(); port = srv.server_address[1]
os.environ["SQLITE_PATH"] = DB; os.environ["DB_MODE"] = "sqlite"
os.environ["SMTP_PORT"] = str(port)
from hesap import ortam
print("1) .env yükleme:", ortam.env_yukle(ENV), "değişken | SMTP_PASS =", repr(os.environ["SMTP_PASS"]))
from hesap import db, servis, eposta, guvenlik
from datetime import datetime, timedelta

# Eski şema: özellikten ÖNCE kayıt olmuş kullanıcı (göç sonrası doğrulanmış sayılmalı)
c0 = sqlite3.connect(DB)
c0.executescript("CREATE TABLE Kullanicilar (Id INTEGER PRIMARY KEY AUTOINCREMENT, AdSoyad TEXT NOT NULL, Eposta TEXT NOT NULL UNIQUE, SifreHash TEXT NOT NULL, OlusturmaTarihi TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP);")
c0.execute("INSERT INTO Kullanicilar (AdSoyad,Eposta,SifreHash) VALUES (?,?,?)", ("Eski Kullanici","eski@ornek.com",guvenlik.sifre_ozeti("eski123"))); c0.commit(); c0.close()

con = db.baglan()
def gonderici(amac="kayit"):
    def g(a, k):
        try: return eposta.kod_gonder(a, k, amac=amac, gecerlilik_dk=servis.OTP_SURESI_DK)
        except eposta.EpostaHatasi as e: raise servis.IslemHatasi(str(e), e.kod)
    return g
def dene(ad, f, *a):
    try: r = f(con, *a); print(f"   {ad}: OK ->", {k: v for k, v in r.items() if k != "token"} if isinstance(r, dict) else r); return r
    except servis.IslemHatasi as e:
        con.rollback()  # gerçek API'de her istek kendi bağlantısını commit'siz kapatır
        print(f"   {ad}: HATA {e.kod} -> {e}"); return None
def son_kod(adres):
    m = [x for x in sahte_smtp.GELEN if adres in " ".join(x["to"])][-1]
    msg = email.message_from_string(m["data"])
    duz = [p for p in msg.walk() if p.get_content_type() == "text/plain"][0].get_payload(decode=True).decode()
    return re.search(r"\b(\d{6})\b", duz).group(1), msg["Subject"]
def db_satir(adres):
    return con.execute("SELECT EpostaDogrulandi, DogrulamaKodOzeti, DogrulamaSonGecerlilik, DogrulamaDeneme FROM Kullanicilar WHERE Eposta=?", (adres,)).fetchone()

print("2) Göç: eski kullanıcı ->", db_satir("eski@ornek.com")[0], "(1 = doğrulanmış)")
dene("eski kullanıcı girişi", servis.giris_yap, "eski@ornek.com", "eski123")

print("3) Biçim denetimi")
for a in ["ezgi@", "ezgi@gmail", "ezgi..y@gmail.com", "ezgi @gmail.com", "x@mailinator.com", "a@b.c"]:
    dene(f"'{a}'", servis.kayit_ol, "Ezgi", a, "123456", gonderici())

print("4) Kayıt + e-posta")
r = dene("kayıt", servis.kayit_ol, "Ezgi Yazıcı", "Ezgi@Ornek.com", "123456", gonderici())
kod, konu = son_kod("ezgi@ornek.com"); satir = db_satir("ezgi@ornek.com")
print("   gelen konu:", konu, "| kod 6 hane:", bool(re.fullmatch(r"\d{6}", kod)))
print("   veritabanı: doğrulandı =", satir[0], "| kod açık metin mi?", kod in str(satir), "| özet uzunluğu:", len(satir[1]))
kalan = (datetime.fromisoformat(satir[2]) - datetime.now()).total_seconds(); print(f"   geçerlilik: {kalan:.0f} sn (~300 olmalı)")
dene("doğrulamadan giriş", servis.giris_yap, "ezgi@ornek.com", "123456")
dene("aynı adresle yeniden kayıt (60 sn dolmadan)", servis.kayit_ol, "Baska Ad", "ezgi@ornek.com", "999999", gonderici())
print("   ad değişmedi mi?", con.execute("SELECT AdSoyad FROM Kullanicilar WHERE Eposta='ezgi@ornek.com'").fetchone()[0])
dene("hemen tekrar kod iste", servis.dogrulama_kodu_gonder, "ezgi@ornek.com", gonderici())

print("5) Hatalı denemeler")
yanlis = "000000" if kod != "000000" else "111111"
for i in range(4): dene(f"yanlış kod {i+1}", servis.eposta_dogrula, "ezgi@ornek.com", yanlis)
dene("DOĞRU kod ama 5. denemeden önce", servis.eposta_dogrula, "ezgi@ornek.com", kod)
print("   (doğru kod 5. denemede kabul edildi; şimdi baştan 5 hatayı deneyelim)")

print("6) 5 hatalı deneme sınırı (yeni hesap)")
dene("kayıt", servis.kayit_ol, "Ali", "ali@ornek.com", "abcdef", gonderici()); kod2, _ = son_kod("ali@ornek.com")
y2 = "000000" if kod2 != "000000" else "111111"
for i in range(5): dene(f"yanlış {i+1}", servis.eposta_dogrula, "ali@ornek.com", y2)
dene("artık doğru kod da geçmemeli", servis.eposta_dogrula, "ali@ornek.com", kod2)

print("7) 60 sn sonra yeni kod (zaman ileri alınarak)")
gercek = servis._simdi; servis._simdi = lambda: gercek() + timedelta(seconds=61)
dene("yeni kod iste", servis.dogrulama_kodu_gonder, "ali@ornek.com", gonderici()); kod3, _ = son_kod("ali@ornek.com")
dene("ESKİ kod (geçersiz olmalı)", servis.eposta_dogrula, "ali@ornek.com", kod2) if kod2 != kod3 else None
print("8) Süre dolması (5 dk + 1 sn)")
servis._simdi = lambda: gercek() + timedelta(seconds=61 + 301)
dene("süresi dolmuş kod", servis.eposta_dogrula, "ali@ornek.com", kod3)
servis._simdi = gercek

print("9) Tek kullanımlık + giriş")
r = dene("ezgi giriş (doğrulandıktan sonra)", servis.giris_yap, "ezgi@ornek.com", "123456")
dene("aynı kodu tekrar kullan", servis.eposta_dogrula, "ezgi@ornek.com", kod)
dene("doğrulanmış adrese yeniden kayıt", servis.kayit_ol, "Ezgi", "ezgi@ornek.com", "123456", gonderici())
dene("/ben (doğrulanmamış ali)", lambda c, i: servis.kullanici_getir(c, i) or {"sonuc": "None (oturum yok)"},
     con.execute("SELECT Id FROM Kullanicilar WHERE Eposta='ali@ornek.com'").fetchone()[0])

print("10) Google")
dene("email_verified yok", servis.google_giris, {"email": "g@gmail.com"})
dene("email_verified=false", servis.google_giris, {"email": "g@gmail.com", "email_verified": "false"})
n = len(sahte_smtp.GELEN)
dene("yeni Google kullanıcısı", servis.google_giris, {"email": "g@gmail.com", "email_verified": "true", "name": "G Kisi"})
print("   Google için e-posta gönderildi mi?", len(sahte_smtp.GELEN) != n, "| doğrulandı =", db_satir("g@gmail.com")[0])
dene("Ali (doğrulanmamış) Google ile giriş", servis.google_giris, {"email": "ali@ornek.com", "email_verified": "true"})
print("   ali doğrulandı =", db_satir("ali@ornek.com")[0], "| eski şifresi iptal:", con.execute("SELECT SifreHash FROM Kullanicilar WHERE Eposta='ali@ornek.com'").fetchone()[0])
dene("ali eski şifreyle giriş", servis.giris_yap, "ali@ornek.com", "abcdef")

print("11) E-posta gönderim hataları")
dene("alıcı reddedildi", servis.kayit_ol, "R", "reddet@ornek.com", "123456", gonderici())
print("   reddedilen adres için hesap oluştu mu?", db_satir("reddet@ornek.com") is not None)
os.environ["SMTP_PASS"] = "yanlis"; dene("yanlış SMTP şifresi", servis.kayit_ol, "S", "s1@ornek.com", "123456", gonderici())
os.environ["SMTP_PASS"] = "dogru sifre"; os.environ["SMTP_PORT"] = "1"; dene("sunucu kapalı", servis.kayit_ol, "S", "s2@ornek.com", "123456", gonderici())
os.environ["SMTP_PORT"] = str(port); p = os.environ.pop("SMTP_PASS"); dene("SMTP ayarı yok", servis.kayit_ol, "S", "s3@ornek.com", "123456", gonderici())
os.environ["SMTP_PASS"] = p
print("12) Şifre sıfırlama hâlâ çalışıyor mu")
dene("sıfırlama kodu", servis.sifirlama_kodu_iste, "eski@ornek.com", gonderici("sifirlama")); k4, konu4 = son_kod("eski@ornek.com"); print("   konu:", konu4)
dene("yeni şifre", servis.sifre_sifirla, "eski@ornek.com", k4, "yeni1234")
