"""Şifre sıfırlama kodunun e-postayla gönderilmesi (SMTP).

Ortam değişkenleri (Gmail örneği):
  SMTP_USER  = gonderen@gmail.com
  SMTP_PASS  = Google hesabında oluşturulan 16 haneli "Uygulama şifresi"
  SMTP_HOST  = smtp.gmail.com   (varsayılan)
  SMTP_PORT  = 465              (varsayılan, SSL)
Ayarlanmamışsa e-posta gönderilmez; kod demo amaçlı sunucu penceresine yazılır.
"""
import os
import smtplib
import ssl
from email.message import EmailMessage


def yapilandirildi() -> bool:
    return bool(os.environ.get("SMTP_USER") and os.environ.get("SMTP_PASS"))


def kod_gonder(alici: str, kod: str) -> str:
    """Kodu gönderir. Dönüş: 'eposta' ya da 'konsol' (SMTP ayarlı değilse)."""
    if not yapilandirildi():
        print(f"\n[ŞİFRE SIFIRLAMA] {alici} için kod: {kod}  (SMTP ayarlı değil, demo modu)\n", flush=True)
        return "konsol"
    msg = EmailMessage()
    msg["Subject"] = "Akıllı Abonelik Finans Asistanı - Şifre sıfırlama kodu"
    msg["From"] = os.environ.get("SMTP_FROM", os.environ["SMTP_USER"])
    msg["To"] = alici
    msg.set_content(
        f"Merhaba,\n\nŞifre sıfırlama kodun: {kod}\n\n"
        "Kod 15 dakika geçerlidir. Bu isteği sen yapmadıysan bu e-postayı yok sayabilirsin; "
        "şifren değişmez.\n\nAkıllı Abonelik Finans Asistanı"
    )
    host = os.environ.get("SMTP_HOST", "smtp.gmail.com")
    port = int(os.environ.get("SMTP_PORT", "465"))
    with smtplib.SMTP_SSL(host, port, context=ssl.create_default_context(), timeout=15) as s:
        s.login(os.environ["SMTP_USER"], os.environ["SMTP_PASS"])
        s.send_message(msg)
    return "eposta"
