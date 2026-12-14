"""SMTP bağlantı kontrolü: e-posta neden gönderilemiyor?

Çalıştırma (backend klasöründe):
    python tools/smtp_kontrol.py                 -> bağlantı ve giriş denenir
    python tools/smtp_kontrol.py adres@gmail.com -> ayrıca bu adrese deneme e-postası gönderilir

Backend'in kullandığı bağlantı kodunu (hesap/eposta.py) aynen kullanır:
EHLO -> STARTTLS -> EHLO -> giriş (587) ya da SSL -> EHLO -> giriş (465).
.env dosyasındaki ayarları okur; şifreyi ekrana YAZMAZ (yalnızca uzunluğunu söyler).
"""
import os
import smtplib
import socket
import ssl
import sys
from email.message import EmailMessage
from pathlib import Path

KOK = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(KOK))
from hesap.ortam import env_yukle  # noqa: E402

yuklenen = env_yukle()
from hesap.eposta import baglanti_denemeleri, baglan, smtp_ayarlari, smtp_sifresi  # noqa: E402

host, port, guv = smtp_ayarlari()
ham_guv = os.environ.get("SMTP_GUVENLIK")
user = os.environ.get("SMTP_USER", "").strip().strip("\"'")
pw = smtp_sifresi()

print("=" * 64)
print(f".env dosyası: {'bulundu' if (KOK / '.env').is_file() else 'YOK (backend/.env.ornek dosyasını .env adıyla kopyalayın)'}"
      f" ({yuklenen} değişken yüklendi)")
print(f"SMTP_HOST={host}  SMTP_PORT={port}")
print(f"SMTP_GUVENLIK={ham_guv!r} -> kullanılacak yöntem: {guv}"
      + ("" if (ham_guv or "").strip().lower() == guv else "  (değer yorumlandı)"))
print(f"SMTP_USER={user or '(boş!)'}")
print(f"SMTP_PASS={'yüklendi' if pw else '(BOŞ! .env dosyasında SMTP_PASS yok)'}"
      f" ({len(pw)} karakter, boşluklar silindikten sonra; şifrenin kendisi gösterilmez)")
if pw and "gmail" in host and (len(pw) != 16 or not pw.isalpha()):
    print("UYARI: Gmail uygulama şifresi boşluksuz 16 harftir. Normal Gmail şifresi çalışmaz.")
print("=" * 64)
if not user or not pw:
    sys.exit(1)

# 1) DNS
try:
    ip = socket.gethostbyname(host)
    print(f"[1] DNS: {host} -> {ip}  (tamam)")
except OSError as e:
    print(f"[1] DNS HATASI: '{host}' bulunamadı ({e}). SMTP_HOST yanlış ya da internet yok.")
    sys.exit(1)

# 2-3) Bağlantı + EHLO/STARTTLS/EHLO + giriş
calisan = None
for p, g in baglanti_denemeleri(port, guv):
    etiket = f"port {p} / {g}"
    adimlar = "SSL -> EHLO -> giriş" if g == "ssl" else "EHLO -> STARTTLS -> EHLO -> giriş"
    try:
        s = baglan(host, p, g, user, zaman_asimi=12)
        print(f"[2] {etiket}: {adimlar}  (tamam, giriş başarılı)")
        calisan = (p, g, s)
        break
    except smtplib.SMTPAuthenticationError as e:
        print(f"[3] {etiket}: GİRİŞ REDDEDİLDİ: {e.smtp_code} "
              f"{(e.smtp_error or b'').decode(errors='ignore')[:160]}")
        print("    -> SMTP_USER / SMTP_PASS yanlış. Gmail'de 2 Adımlı Doğrulama açık olmalı ve "
              "16 harfli UYGULAMA şifresi kullanılmalı (myaccount.google.com/apppasswords).")
        sys.exit(1)
    except smtplib.SMTPNotSupportedError as e:
        print(f"[2] {etiket}: {e}")
        print("    -> Bu yöntemde sunucu girişe izin vermiyor; sıradaki yöntem deneniyor.")
    except ssl.SSLCertVerificationError as e:
        print(f"[2] {etiket}: SSL SERTİFİKA HATASI ({e.verify_message}).")
        print("    -> Genellikle antivirüsün 'e-posta / SSL tarama' özelliği bağlantıya karışıyor.")
    except ssl.SSLError as e:
        print(f"[2] {etiket}: SSL HATASI ({e}). Port ile güvenlik türü uyuşmuyor olabilir "
              "(465 -> ssl, 587 -> starttls).")
    except (socket.timeout, TimeoutError):
        print(f"[2] {etiket}: ZAMAN AŞIMI. Bu ağ ya da güvenlik duvarı bu portu engelliyor olabilir.")
    except ConnectionRefusedError:
        print(f"[2] {etiket}: BAĞLANTI REDDEDİLDİ. Port kapalı ya da güvenlik duvarı engelliyor.")
    except (OSError, smtplib.SMTPException) as e:
        print(f"[2] {etiket}: BAĞLANTI HATASI ({e}).")

if not calisan:
    print("\nSONUÇ: Hiçbir yöntemle giriş yapılamadı. Telefonun mobil verisini paylaşarak (hotspot) "
          "deneyin; orada çalışıyorsa sorun bulunduğunuz ağın e-posta portlarını engellemesidir.")
    sys.exit(1)

p, g, s = calisan
if (p, g) != (port, guv):
    print(f"\nÖNERİ: Ayarlarınızdaki yöntem çalışmadı ama port {p} / {g} çalıştı. .env dosyasında:\n"
          f"    SMTP_PORT={p}\n    SMTP_GUVENLIK={g}")

if len(sys.argv) > 1:
    msg = EmailMessage()
    msg["Subject"] = "SMTP deneme e-postası"
    msg["From"] = os.environ.get("SMTP_FROM") or user
    msg["To"] = sys.argv[1]
    msg.set_content("Bu bir deneme e-postasıdır. Görüyorsanız SMTP ayarları çalışıyor.")
    s.send_message(msg)
    print(f"[4] Deneme e-postası gönderildi: {sys.argv[1]} (spam klasörüne de bakın)")
s.quit()
print("\nSONUÇ: SMTP çalışıyor. Backend'i kapatıp yeniden başlatın, sonra kaydı tekrar deneyin.")
