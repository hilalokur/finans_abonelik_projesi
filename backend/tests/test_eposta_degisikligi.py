"""E-posta değişikliği testi: geçici SQLite + sahte SMTP. Gerçek e-posta göndermez.
Çalıştırma (backend klasöründe):  python tests/test_eposta_degisikligi.py"""
import os, sys, re, email, tempfile
BURASI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, BURASI); sys.path.insert(0, os.path.dirname(BURASI)); import sahte_smtp
GECICI = tempfile.mkdtemp()
for k in ("SMTP_HOST", "SMTP_GUVENLIK", "SMTP_USER", "SMTP_PASS", "EPOSTA_DEMO"): os.environ.pop(k, None)
srv = sahte_smtp.baslat()
os.environ.update(SQLITE_PATH=os.path.join(GECICI, "t.db"), DB_MODE="sqlite", SMTP_HOST="127.0.0.1",
                  SMTP_PORT=str(srv.server_address[1]), SMTP_GUVENLIK="yok", SMTP_USER="test@ornek.com",
                  SMTP_PASS="dogru sifre")
from hesap import db, servis, eposta, guvenlik
from datetime import datetime, timedelta

hatalar = 0
def kontrol(ad, k, x=""):
    global hatalar
    print(("OK   " if k else "HATA ") + ad + (f"  [{x}]" if x != "" else "")); hatalar += 0 if k else 1

con = db.baglan()
def gonder(amac):
    def g(a, k):
        try: return eposta.kod_gonder(a, k, amac=amac, gecerlilik_dk=servis.OTP_SURESI_DK)
        except eposta.EpostaHatasi as e: raise servis.IslemHatasi(str(e), e.kod)
    return g
def cagir(f, *a):
    try: return f(con, *a), None
    except servis.IslemHatasi as e:
        con.rollback(); return None, e
def son_kod(adres):
    m = [x for x in sahte_smtp.GELEN if adres in " ".join(x["to"])][-1]
    msg = email.message_from_string(m["data"])
    duz = [p for p in msg.walk() if p.get_content_type() == "text/plain"][0].get_payload(decode=True).decode()
    from email.header import decode_header, make_header
    return re.search(r"\b(\d{6})\b", duz).group(1), str(make_header(decode_header(msg["Subject"])))
def kilidi_ac(kid):  # 60 sn bekleme sınırını testte atla
    con.execute("UPDATE Kullanicilar SET DogrulamaSonGonderim = NULL WHERE Id = ?", (kid,)); con.commit()

# Hazırlık: doğrulanmış hesap + aboneliği + anket cevabı
servis.kayit_ol(con, "Ezgi", "eski@gmail.com", "sifre123", gonder("kayit"))
r = servis.eposta_dogrula(con, "eski@gmail.com", son_kod("eski@gmail.com")[0]); kid = r["kullanici"]["id"]
servis.abonelik_kaydet(con, kid, "netflix-1", {"name": "Netflix", "amount": 449.99, "currency": "TRY"})
servis.anket_kaydet(con, kid, [{"subscriptionId": "netflix-1", "month": "2026-12", "frequency": "daily", "value": "notWorth"}])
# başka doğrulanmış hesap ve yarım kalmış (doğrulanmamış) kayıt
servis.kayit_ol(con, "Baska", "dolu@gmail.com", "sifre123", gonder("kayit"))
servis.eposta_dogrula(con, "dolu@gmail.com", son_kod("dolu@gmail.com")[0])
servis.kayit_ol(con, "Yarim", "yarim@gmail.com", "sifre999", gonder("kayit"))

print("1) Ön kontroller")
_, e = cagir(servis.eposta_degisikligi_iste, kid, "yeni@gmail.com", "yanlis", gonder("eposta_degisikligi"))
kontrol("yanlış şifre reddedilir (401)", e and e.kod == 401, e)
_, e = cagir(servis.eposta_degisikligi_iste, kid, "eski@gmail.com", "sifre123", gonder("eposta_degisikligi"))
kontrol("aynı adres reddedilir", e and e.kod == 400, e)
_, e = cagir(servis.eposta_degisikligi_iste, kid, "dolu@gmail.com", "sifre123", gonder("eposta_degisikligi"))
kontrol("başka hesabın adresi reddedilir (409)", e and e.kod == 409, e)
_, e = cagir(servis.eposta_degisikligi_iste, kid, "x@mailinator.com", "sifre123", gonder("eposta_degisikligi"))
kontrol("geçici e-posta reddedilir", e and e.kod == 400, e)
_, e = cagir(servis.eposta_degisikligi_iste, kid, "yeni@", "sifre123", gonder("eposta_degisikligi"))
kontrol("geçersiz biçim reddedilir", e and e.kod == 400, e)

print("2) Kod yeni adrese gider, değişiklik onaylanmadan hiçbir şey değişmez")
kilidi_ac(kid)   # kayıt kodu az önce gönderildi; gerçekte kullanıcı en az 60 sn sonra dener
r, e = cagir(servis.eposta_degisikligi_iste, kid, "Yeni@Gmail.com ", "sifre123", gonder("eposta_degisikligi"))
kontrol("kod istendi", r and r["yeniEposta"] == "yeni@gmail.com", e or r)
kod, konu = son_kod("yeni@gmail.com")
kontrol("e-posta yeni adrese gitti, konu doğru", "Yeni e-posta adresini onayla" in konu, konu)
kontrol("eski adresle giriş hâlâ çalışıyor", cagir(servis.giris_yap, "eski@gmail.com", "sifre123")[0] is not None)
_, e = cagir(servis.eposta_degisikligi_iste, kid, "yeni@gmail.com", "sifre123", gonder("eposta_degisikligi"))
kontrol("60 sn dolmadan yeni kod istenemez (429)", e and e.kod == 429, e)

print("3) Yanlış kod")
_, e = cagir(servis.eposta_degisikligi_onayla, kid, "000000" if kod != "000000" else "111111")
kontrol("yanlış kod: kalan hak bildirilir", e and "Kalan deneme hakkın: 4" in str(e), e)

print("4) Doğru kod")
r, e = cagir(servis.eposta_degisikligi_onayla, kid, kod)
kontrol("e-posta değişti", r and r["kullanici"]["eposta"] == "yeni@gmail.com" and r["kullanici"]["id"] == kid, e or r)
kontrol("yeni adresle giriş", cagir(servis.giris_yap, "yeni@gmail.com", "sifre123")[0] is not None)
kontrol("eski adresle giriş artık yok", cagir(servis.giris_yap, "eski@gmail.com", "sifre123")[1] is not None)
kontrol("abonelikler aynı hesapta", [a.get("name") for a in servis.abonelikleri_listele(con, kid)] == ["Netflix"],
        servis.abonelikleri_listele(con, kid))
kontrol("anket cevapları aynı hesapta", len(servis.anket_listele(con, kid)) == 1)
kontrol("oturum aynı (kullanıcı kimliği değişmedi)", servis.kullanici_getir(con, kid)["eposta"] == "yeni@gmail.com")
_, e = cagir(servis.eposta_degisikligi_onayla, kid, kod)
kontrol("kod tek kullanımlık", e is not None, e)

print("5) Yarım kalmış kayıttaki adrese geçiş")
kilidi_ac(kid)
cagir(servis.eposta_degisikligi_iste, kid, "yarim@gmail.com", "sifre123", gonder("eposta_degisikligi"))
r, e = cagir(servis.eposta_degisikligi_onayla, kid, son_kod("yarim@gmail.com")[0])
kontrol("doğrulanmamış eski kayıt silinip adres alındı", r and r["kullanici"]["eposta"] == "yarim@gmail.com", e or r)
kontrol("abonelikler yine yerinde", len(servis.abonelikleri_listele(con, kid)) == 1)

print("6) 5 hatalı deneme ve süre dolması")
kilidi_ac(kid)
cagir(servis.eposta_degisikligi_iste, kid, "son@gmail.com", "sifre123", gonder("eposta_degisikligi"))
dogru = son_kod("son@gmail.com")[0]; yanlis = "123456" if dogru != "123456" else "654321"
for _ in range(4): cagir(servis.eposta_degisikligi_onayla, kid, yanlis)
_, e = cagir(servis.eposta_degisikligi_onayla, kid, yanlis)
kontrol("5. hatada kod iptal (429)", e and e.kod == 429, e)
_, e = cagir(servis.eposta_degisikligi_onayla, kid, dogru)
kontrol("iptal edilen kod artık çalışmıyor", e is not None, e)
kilidi_ac(kid)
cagir(servis.eposta_degisikligi_iste, kid, "son@gmail.com", "sifre123", gonder("eposta_degisikligi"))
con.execute("UPDATE Kullanicilar SET DogrulamaSonGecerlilik = ? WHERE Id = ?",
            ((datetime.now() - timedelta(minutes=1)).isoformat(timespec="seconds"), kid)); con.commit()
_, e = cagir(servis.eposta_degisikligi_onayla, kid, son_kod("son@gmail.com")[0])
kontrol("süresi dolan kod reddedilir", e and "süresi doldu" in str(e), e)

print("7) E-posta gönderilemezse")
kilidi_ac(kid)
_, e = cagir(servis.eposta_degisikligi_iste, kid, "reddet@gmail.com", "sifre123", gonder("eposta_degisikligi"))
kontrol("hata döner, bekleyen değişiklik oluşmaz", e is not None and
        con.execute("SELECT YeniEposta FROM Kullanicilar WHERE Id=?", (kid,)).fetchone()[0] is None, e)

print("8) Google ile açılmış hesap")
con.execute("INSERT INTO Kullanicilar (AdSoyad, Eposta, SifreHash, EpostaDogrulandi) VALUES ('G','g@gmail.com','google',1)"); con.commit()
gid = con.execute("SELECT Id FROM Kullanicilar WHERE Eposta='g@gmail.com'").fetchone()[0]
_, e = cagir(servis.eposta_degisikligi_iste, gid, "g2@gmail.com", "x", gonder("eposta_degisikligi"))
kontrol("Google hesabında açıklamalı ret", e and "Google" in str(e), e)

print("\nSONUÇ:", "tüm kontroller geçti" if hatalar == 0 else f"{hatalar} kontrol başarısız"); sys.exit(1 if hatalar else 0)
