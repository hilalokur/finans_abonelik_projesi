"""Test için örnek ekstre dosyaları üretir (tests/ornek_ekstreler/). Gerçek banka ekstresi DEĞİLDİR;
satırlar elle yazılmış örneklerdir. Uygulamada 'Ekstre Yükle' ile de denenebilir.
Çalıştırma (backend klasöründe): python tests/ornek_ekstre_uret.py"""
import glob, os
from PIL import Image, ImageDraw, ImageFont
from reportlab.lib.pagesizes import A4
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfgen import canvas

KLASOR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "ornek_ekstreler")
os.makedirs(KLASOR, exist_ok=True)


def _font_yolu():
    adaylar = glob.glob("/usr/share/fonts/**/DejaVuSans.ttf", recursive=True) + \
              [r"C:\Windows\Fonts\arial.ttf", "/Library/Fonts/Arial.ttf", "/System/Library/Fonts/Supplemental/Arial.ttf"]
    for a in adaylar:
        if os.path.exists(a):
            return a
    raise SystemExit("Türkçe karakterli bir TTF yazı tipi bulunamadı (DejaVuSans / Arial).")


FONT = _font_yolu()
pdfmetrics.registerFont(TTFont("TR", FONT))


def baslik(donem, kart="4321"):
    return ["ÖRNEK BANKA KREDİ KARTI EKSTRESİ", f"Kart No: 5555 **** **** {kart}",
            f"Hesap Kesim: {donem}", "", "İşlem Tarihi   Açıklama                                 Tutar"]


def pdf(ad, satirlar, donem="01.12.2025 - 31.12.2025", kart="4321"):
    c = canvas.Canvas(os.path.join(KLASOR, ad), pagesize=A4)
    c.setFont("TR", 10)
    y = 800
    for l in baslik(donem, kart) + satirlar:
        c.drawString(40, y, l); y -= 16
    c.save()


def gorsel(ad, satirlar, donem="01.12.2025 - 31.12.2025"):
    f = ImageFont.truetype(FONT, 30)
    img = Image.new("RGB", (1700, 120 + 50 * (len(satirlar) + 5)), "white")
    d = ImageDraw.Draw(img)
    y = 40
    for l in baslik(donem) + satirlar:
        d.text((40, y), l, fill="black", font=f); y += 50
    img.save(os.path.join(KLASOR, ad))


def uret():
    pdf("01_tl_ekstre.pdf", [
        "02.12.2025   MIGROS ISTANBUL                       1.150,00 TL",
        "05.12.2025   NETFLIX.COM                             229,99 TL",
        "09.12.2025   SPOTIFY AB                               99,99 TL",
        "15.12.2025   SHELL KADIKOY                         5.231,48 TL"])
    pdf("02_icloud_usd.pdf", [
        "05.12.2025   APPLE.COM/BILL ICLOUD+ CORK IE          2,99 USD"])
    pdf("03_karisik_para_birimi.pdf", [
        "03.12.2025   APPLE.COM/BILL ICLOUD                   $2.99",
        "04.12.2025   OPENAI *CHATGPT SUBSCR              USD 20.00",
        "06.12.2025   ADOBE *CREATIVE CLOUD                 €9.99",
        "07.12.2025   MICROSOFT*365                         9,99 EUR",
        "09.12.2025   GOOGLE *GOOGLE ONE                     2.99 USD",
        "10.12.2025   SPOTIFY AB                             £5.99",
        "11.12.2025   APPLE.COM/BILL                        49,99 TL",
        "12.12.2025   APPLE.COM/BILL ICLOUD+     2,99 USD    102,45 TL",
        "13.12.2025   MIGROS                              1.150,00 TL"])
    pdf("04_kasim_ekstresi.pdf", [
        "05.11.2025   APPLE.COM/BILL ICLOUD+ CORK IE          2,99 USD",
        "05.11.2025   NETFLIX.COM                             229,99 TL",
        "18.11.2025   MIGROS ISTANBUL                         842,10 TL"], donem="01.11.2025 - 30.11.2025")
    pdf("05_ay_adli_tarih.pdf", [
        "05 Ara 2025   APPLE.COM/BILL ICLOUD+                 2,99 USD",
        "07 Aralık 2025   STARBUCKS                           185,00 TL"])
    gorsel("06_fotograf_ekstre.png", [
        "05.12.2025   APPLE.COM/BILL ICLOUD+      2,99 USD",
        "08.12.2025   MIGROS ISTANBUL         1.150,00 TL",
        "12.12.2025   NETFLIX.COM               229,99 TL"])
    with open(os.path.join(KLASOR, "07_hesap_hareketleri.csv"), "w", encoding="utf-8") as f:
        f.write("Tarih;Açıklama;Tutar\n05.12.2025;APPLE.COM/BILL ICLOUD+;$2.99\n"
                "06.12.2025;ADOBE *CREATIVE CLOUD;€9,99\n08.12.2025;MIGROS;1.150,00 TL\n")
    with open(os.path.join(KLASOR, "08_bozuk.pdf"), "wb") as f:
        f.write(b"%PDF-1.4\nbu dosya bozuk\n")
    c = canvas.Canvas(os.path.join(KLASOR, "09_islemsiz.pdf"), pagesize=A4)
    c.setFont("TR", 12); c.drawString(40, 800, "Bu dönemde işlem bulunmamaktadır."); c.save()
    return sorted(os.listdir(KLASOR))


if __name__ == "__main__":
    for a in uret():
        print("üretildi:", a)
