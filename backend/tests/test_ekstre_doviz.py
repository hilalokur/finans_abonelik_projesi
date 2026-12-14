"""Ekstre okuma testi: TL / USD / karışık para birimi / fotoğraf / CSV / bozuk dosya /
aynı ekstrenin tekrar yüklenmesi / birden çok ekstre.
Çalıştırma (backend klasöründe):  python tests/test_ekstre_doviz.py
Kur: ağ yoksa ya da TCMB'ye ulaşılamazsa gerçek davranış (kur yok -> TL'ye çevrilmez) test edilir.
Ayrıca 'kur var' durumu için TEST AMAÇLI kur değerleri yalnızca bu süreçte verilir (uygulamada kullanılmaz)."""
import asyncio, os, sys
BURASI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, BURASI); sys.path.insert(0, os.path.dirname(BURASI))
import ornek_ekstre_uret
from ai import router

KLASOR = ornek_ekstre_uret.KLASOR
ornek_ekstre_uret.uret()
hatalar = 0


def kontrol(ad, kosul, ayrinti=""):
    global hatalar
    print(("OK   " if kosul else "HATA ") + ad + (f"  [{ayrinti}]" if ayrinti != "" else ""))
    hatalar += 0 if kosul else 1


class Dosya:
    def __init__(self, ad):
        self.filename = ad
        self._v = open(os.path.join(KLASOR, ad), "rb").read()

    async def read(self):
        return self._v


def analiz(*adlar):
    return asyncio.run(router.ekstre_analiz([Dosya(a) for a in adlar], 3))


def islem(out, metin):
    return [t for t in out["transactions"] if metin in (t.get("merchant_raw") or "")]


# Kur kaynağı: TEST_KUR ortam değişkeni yoksa gerçek current_rates() kullanılır
gercek_kur = router.current_rates
TEST_KURU = {"USD": 42.0, "EUR": 49.0, "GBP": 56.0, "tarih": "2025-12-12", "kaynak": "TEST (gerçek kur değil)",
             "guncel": True}

print("== 1) Kur bulunamazsa (sunucu çevrimdışı): yanlış TL tutarı gösterilmemeli")
router.current_rates = lambda: {"kaynak": "yok", "guncel": False}
o = analiz("02_icloud_usd.pdf")
t = islem(o, "ICLOUD")
kontrol("iCloud satırı okundu", len(t) == 1)
kontrol("tutar 2.99 (299 ya da 2 değil)", t and t[0]["amount"] == 2.99, t and t[0]["amount"])
kontrol("para birimi USD olarak saklandı", t and t[0]["currency"] == "USD")
kontrol("kur yok -> tl_karsilik boş (None)", t and t[0]["tl_karsilik"] is None)
kontrol("özet: USD TL toplamına katılmadı, 'cevrilemeyen' içinde", o["ozet"]["cevrilemeyen"] == {"USD": 2.99}
        and o["ozet"]["toplam_harcama_tl"] == 0, o["ozet"]["cevrilemeyen"])
s = [c for c in o["subscriptions"] if c["merchant"] == "iCloud"]
kontrol("iCloud tek ödemeyle aday abonelik (onay bekler)", s and s[0]["single_payment"] is True, s and s[0]["merchant"])
kontrol("aday abonelikte TL karşılığı boş (kur yok)", s and s[0]["last_amount_tl"] is None)

router.current_rates = lambda: dict(TEST_KURU)
print("\n== 2) TL ekstre")
o = analiz("01_tl_ekstre.pdf")
kontrol("4 işlem", o["ozet"]["islem_sayisi"] == 4, o["ozet"]["islem_sayisi"])
kontrol("toplam 6.711,46 TL", o["ozet"]["toplam_harcama_tl"] == 6711.46, o["ozet"]["toplam_harcama_tl"])
kontrol("5.231,48 doğru okundu", any(x["amount"] == 5231.48 for x in o["transactions"]))
kontrol("Netflix ve Spotify aday", {c["merchant"] for c in o["subscriptions"]} >= {"Netflix", "Spotify"},
        sorted(c["merchant"] for c in o["subscriptions"]))
kontrol("abonelik + diğer = toplam", round(o["ozet"]["abonelik_toplami_tl"] + o["ozet"]["diger_toplam_tl"], 2)
        == o["ozet"]["toplam_harcama_tl"])
kontrol("dosya durumu 'okundu'", o["gorseller"][0]["durum"] == "okundu")

print("\n== 3) USD ekstre (tek satırlık sayfa) + TEST kuru")
o = analiz("02_icloud_usd.pdf")
t = islem(o, "ICLOUD")[0]
kontrol("PDF metin katmanından okundu (OCR'a düşmedi)", o["gorseller"][0]["yontem"] == "pdf_metin", o["gorseller"][0]["yontem"])
kontrol("TL karşılığı = 2.99 x 42.00 = 125.58", t["tl_karsilik"] == 125.58, t["tl_karsilik"])
s = [c for c in o["subscriptions"] if c["merchant"] == "iCloud"][0]
kontrol("abonelik kartı: orijinal 2.99 USD, TL 125.58, kur 42.0, kur tarihi", s["last_amount"] == 2.99 and
        s["currency"] == "USD" and s["last_amount_tl"] == 125.58 and s["kur"] == 42.0 and s["kur_tarihi"] == "2025-12-12")

print("\n== 4) Karışık para birimi ve yazım biçimleri")
o = analiz("03_karisik_para_birimi.pdf")
bek = {"ICLOUD": None, "CHATGPT": (20.0, "USD"), "ADOBE": (9.99, "EUR"), "MICROSOFT": (9.99, "EUR"),
       "GOOGLE": (2.99, "USD"), "SPOTIFY": (5.99, "GBP")}
for k, v in bek.items():
    if v is None:
        continue
    x = islem(o, k)
    kontrol(f"{k}: {v[0]} {v[1]}", len(x) == 1 and (x[0]["amount"], x[0]["currency"]) == v,
            [(y["amount"], y["currency"]) for y in x])
ic = islem(o, "ICLOUD")
kontrol("$2.99 -> 2.99 USD", any(x["amount"] == 2.99 and x["currency"] == "USD" and x["date"] == "2025-12-03" for x in ic))
cift = [x for x in ic if x["date"] == "2025-12-12"]
kontrol("'2,99 USD 102,45 TL' -> 2.99 USD (banka TL karşılığı 102.45 ayrıca saklandı)",
        cift and cift[0]["amount"] == 2.99 and cift[0]["currency"] == "USD" and cift[0].get("bank_try_amount") == 102.45,
        cift and (cift[0]["amount"], cift[0]["currency"], cift[0].get("bank_try_amount")))
ap = [x for x in o["transactions"] if x.get("merchant_raw") == "APPLE.COM/BILL"]
kontrol("yalnız 'APPLE.COM/BILL' iCloud diye GÖSTERİLMİYOR", ap and ap[0]["gorunen_ad"] == "Apple Servisleri",
        ap and ap[0]["gorunen_ad"])
kontrol("para birimleri ayrı toplandı (karıştırılmadı)", set(o["ozet"]["para_birimi_toplamlari"]) == {"TRY", "USD", "EUR", "GBP"},
        o["ozet"]["para_birimi_toplamlari"])
beklenen_tl = round(49.99 + 1150.00 + (2.99 + 20.00 + 2.99 + 2.99) * 42 + (9.99 + 9.99) * 49 + 5.99 * 56, 2)
kontrol(f"toplam TL = TL + dövizler x kur = {beklenen_tl}", abs(o["ozet"]["toplam_harcama_tl"] - beklenen_tl) < 0.05,
        o["ozet"]["toplam_harcama_tl"])
adlar = {c["merchant"] for c in o["subscriptions"]}
kontrol("abonelik adayları: iCloud, ChatGPT, Adobe, Microsoft 365, Google One, Spotify",
        adlar >= {"iCloud", "ChatGPT Plus", "Adobe Creative Cloud", "Microsoft 365", "Google One", "Spotify"}, sorted(adlar))
kontrol("MIGROS abonelik sayılmadı", "MIGROS" not in adlar)

print("\n== 5) Ay adıyla yazılmış tarih (05 Ara 2025)")
o = analiz("05_ay_adli_tarih.pdf")
kontrol("2 işlem, tarih 2025-12-05", o["ozet"]["islem_sayisi"] == 2 and any(x["date"] == "2025-12-05" for x in o["transactions"]),
        [(x["date"], x["amount"], x["currency"]) for x in o["transactions"]])

print("\n== 6) Fotoğraf ekstre (OCR)")
o = analiz("06_fotograf_ekstre.png")
x = islem(o, "ICLOUD")
kontrol("OCR ile okundu", o["gorseller"][0]["yontem"] == "ocr" and o["gorseller"][0]["durum"] == "okundu")
kontrol("OCR: iCloud 2.99 USD", x and x[0]["amount"] == 2.99 and x[0]["currency"] == "USD",
        [(y["merchant_raw"], y["amount"], y["currency"]) for y in o["transactions"]])
kontrol("OCR: 1.150,00 TL", any(y["amount"] == 1150.0 and y["currency"] == "TRY" for y in o["transactions"]))

print("\n== 7) CSV ($ ve € sembolleri)")
o = analiz("07_hesap_hareketleri.csv")
kontrol("$2.99 -> 2.99 USD, €9,99 -> 9.99 EUR",
        sorted((x["amount"], x["currency"]) for x in o["transactions"]) == [(2.99, "USD"), (9.99, "EUR"), (1150.0, "TRY")],
        sorted((x["amount"], x["currency"]) for x in o["transactions"]))

print("\n== 8) Bozuk ve işlemsiz dosya: sessiz boş sonuç yok")
o = analiz("01_tl_ekstre.pdf", "08_bozuk.pdf", "09_islemsiz.pdf")
d = {g["dosya"]: g for g in o["gorseller"]}
kontrol("3 dosyanın her biri için ayrı sonuç", len(o["gorseller"]) == 3)
kontrol("bozuk PDF: okunamadi + mesaj", d["08_bozuk.pdf"]["durum"] == "okunamadi" and d["08_bozuk.pdf"]["hata"], d["08_bozuk.pdf"].get("hata"))
kontrol("işlemsiz PDF: islem_yok + aşama 'islem_satiri'", d["09_islemsiz.pdf"]["durum"] == "islem_yok"
        and d["09_islemsiz.pdf"]["asama"] == "islem_satiri", d["09_islemsiz.pdf"].get("hata"))
kontrol("okunabilen dosyanın işlemleri yine de geldi", o["ozet"]["islem_sayisi"] == 4 and o["ozet"]["ekstre_sayisi"] == 1)

print("\n== 9) Aynı ekstre tekrar yükleniyor")
o = analiz("01_tl_ekstre.pdf", "01_tl_ekstre.pdf")
kontrol("aynı yüklemede iki kez: işlemler bir kez sayıldı", o["ozet"]["islem_sayisi"] == 4 and o["ozet"]["ekstre_sayisi"] == 1,
        o["ozet"]["islem_sayisi"])
kontrol("ikinci kopya 'ayni_dosya' olarak bildirildi", o["gorseller"][1]["durum"] == "ayni_dosya")
ilk = analiz("01_tl_ekstre.pdf")
tekrar = analiz("01_tl_ekstre.pdf")
from ai.router import RawTxList, islem_analiz
birlesik = islem_analiz(RawTxList(transactions=ilk["transactions"] + tekrar["transactions"]))
kontrol("ayrı zamanda tekrar yükleme (uygulamadaki birleştirme): 4 işlem, 1 ekstre",
        birlesik["ozet"]["islem_sayisi"] == 4 and birlesik["ozet"]["ekstre_sayisi"] == 1 and birlesik["ozet"]["mukerrer_atilan"] == 4,
        (birlesik["ozet"]["islem_sayisi"], birlesik["ozet"]["mukerrer_atilan"]))
kontrol("abonelik sayısı çiftlenmedi", len(birlesik["subscriptions"]) == len(ilk["subscriptions"]))

print("\n== 10) Birden çok ekstre (Kasım + Aralık)")
o = analiz("04_kasim_ekstresi.pdf", "02_icloud_usd.pdf", "01_tl_ekstre.pdf")
kontrol("3 ekstre analiz edildi", o["ozet"]["ekstre_sayisi"] == 3, o["ozet"]["ekstre_sayisi"])
s = [c for c in o["subscriptions"] if c["merchant"] == "iCloud"]
kontrol("iCloud iki ayda görüldü (2 ödeme, aylık)", s and s[0]["occurrences"] == 2 and s[0]["period"] == "aylık",
        s and (s[0]["occurrences"], s[0]["period"]))
n = [c for c in o["subscriptions"] if c["merchant"] == "Netflix"]
kontrol("Netflix iki ayda görüldü", n and n[0]["occurrences"] == 2)
kontrol("gelecek ay tahmini dövizli iCloud'u TL'ye çevirerek içeriyor",
        o["forecast"]["forecast"] and o["forecast"]["forecast"][0]["total"] >= round(2.99 * 42, 2),
        o["forecast"]["forecast"][:1])

router.current_rates = gercek_kur
print("\nSONUÇ:", "tüm kontroller geçti" if hatalar == 0 else f"{hatalar} kontrol başarısız")
sys.exit(1 if hatalar else 0)
